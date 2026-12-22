import 'dart:convert';
import 'dart:io';
import 'dart:ffi';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as im;
import 'package:pocketledger_mobile/scanner/scanner.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketledger_mobile/data/rules.dart';
import 'package:pocketledger_mobile/scanner/features.dart';
import 'package:pocketledger_mobile/scanner/hybrid.dart';
import 'package:pocketledger_mobile/scanner/layout.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cases =
      (jsonDecode(File('test/reference.json').readAsStringSync()) as List)
          .cast<Json>();
  setUpAll(() {
    if (Platform.isWindows) {
      final packages =
          jsonDecode(
                File('.dart_tool/package_config.json').readAsStringSync(),
              )['packages']
              as List;
      final uri = Uri.parse(
        packages.firstWhere((p) => p['name'] == 'onnxruntime')['rootUri'],
      );
      DynamicLibrary.open('${uri.toFilePath()}/windows/onnxruntime.dll');
    }
  });
  test(
    'F1 F2 worker body with native OCR and renderer channels simulated',
    () async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final dir = Directory.systemTemp.createTempSync('document-test');
      addTearDown(() => dir.delete(recursive: true));
      final page = im.Image(width: 320, height: 400);
      im.fill(page, color: im.ColorRgb8(255, 255, 255));
      final png = im.encodePng(page);
      var current = 0;
      messenger.setMockMethodCallHandler(
        const MethodChannel('io.scer.pdf_renderer'),
        (call) async {
          switch (call.method) {
            case 'open.document.data':
              return {'id': 'receipt', 'pagesCount': 2};
            case 'open.page':
              current = call.arguments['page'];
              return {'id': current.toString(), 'width': 115, 'height': 144};
            case 'render':
              return {
                'id': current.toString(),
                'data': png,
                'width': 320,
                'height': 400,
              };
            case 'close.document':
            case 'close.page':
              return null;
            default:
              fail(call.method);
          }
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('google_mlkit_text_recognizer'),
        (call) async {
          if (call.method == 'vision#closeTextRecognizer') return null;
          final all = (cases.first['boxes'] as List).cast<Json>();
          final boxes = current == 0
              ? all
              : current == 1
              ? all.take(7)
              : all.skip(7);
          final lines = [
            for (final b in boxes)
              {
                'text': b['text'],
                'confidence': b['confidence'],
                'points': [
                  for (final p in b['polygon']) {'x': p[0], 'y': p[1]},
                ],
                'rect': {},
                'elements': [],
                'recognizedLanguages': ['en'],
              },
          ];
          return {
            'text': 'Campus',
            'blocks': [
              {...lines.first, 'lines': lines},
            ],
          };
        },
      );
      for (final (type, bytes) in [
        ('image/png', png),
        ('image/jpeg', im.encodeJpg(page)),
        ('application/pdf', Uint8List.fromList('%PDF-1.7'.codeUnits)),
      ]) {
        final (draft, raw) = await readDocument(
          dir.path,
          bytes,
          type,
          File('assets/models/receipt_hybrid_v2.onnx').readAsBytesSync(),
          jsonDecode(
            File('assets/models/calibration_v2.json').readAsStringSync(),
          ),
        );
        expect(draft['summary']['total_sen'], 2850);
        expect(draft['extractor_meta']['onnx_applied'], true);
        expect(draft['items'], hasLength(2));
        expect(raw['boxes'].last['page'], type == 'application/pdf' ? 2 : 1);
        expect(File('${dir.path}/original').readAsBytesSync(), bytes);
        expect(
          File('${dir.path}/${draft['page_count']}-enhanced.png').existsSync(),
          true,
        );
        expect(() => jsonEncode(draft), returnsNormally);
      }
    },
  );
  test(
    'F4 both readers unavailable leaves a reviewable original and no invented total',
    () async {
      final dir = Directory.systemTemp.createTempSync('unread-');
      addTearDown(() => dir.delete(recursive: true));
      final bytes = im.encodePng(im.Image(width: 120, height: 160));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('google_mlkit_text_recognizer'),
            (call) async =>
                throw PlatformException(code: 'TextRecognizerError'),
          );
      final (draft, _) = await readDocument(
        dir.path,
        bytes,
        'image/png',
        File('assets/models/receipt_hybrid_v2.onnx').readAsBytesSync(),
        jsonDecode(
          File('assets/models/calibration_v2.json').readAsStringSync(),
        ),
        loadReader: () async => throw StateError('Unavailable'),
      );
      expect(draft['summary']['total_sen'], isNull);
      expect(draft['audit']['review_required'], isTrue);
      expect(draft['extractor_meta']['fallback_failed'], isTrue);
      expect(File('${dir.path}/original').readAsBytesSync(), bytes);
      expect(File('${dir.path}/1-original.png').existsSync(), isTrue);
    },
  );
  for (final (index, sample) in cases.indexed) {
    test(
      'v2 Python reference $index • spatial rows, 96/48 floats and ONNX',
      () {
        final boxes = (sample['boxes'] as List).cast<Json>();
        final rows = rowsFromBoxes(boxes, 1);
        final base = parseRows(rows);
        final features = Features(
          rows,
          base['summary'],
          (base['items'] as Rows).sum('line_total_sen'),
        );
        for (final (vectors, key) in [
          (features.rowVectors, 'row'),
          (features.moneyVectors, 'money'),
        ]) {
          expect(vectors.length, sample[key].length);
          for (final (i, row) in vectors.indexed) {
            expect(row.length, sample[key][i].length);
            for (final (j, x) in row.indexed) {
              expect(
                x,
                closeTo(sample[key][i][j], 1e-6),
                reason: '$key $i at $j',
              );
            }
          }
        }
        final model = Hybrid(
          File('assets/models/receipt_hybrid_v2.onnx').readAsBytesSync(),
          jsonDecode(
            File('assets/models/calibration_v2.json').readAsStringSync(),
          ),
        );
        try {
          final draft = model.extract(rows, boxes);
          expect(draft['header'], sample['header']);
          expect(draft['summary'], sample['summary']);
          expect(
            draft['extractor_meta']['field_confidences'],
            sample['confidence'],
          );
          expect(draft['items'].length, sample['items'].length);
          for (final (i, item) in (draft['items'] as Rows).indexed) {
            final expected = sample['items'][i];
            for (final k in [
              'description',
              'unit_price_sen',
              'line_total_sen',
            ]) {
              expect(item[k], expected[k]);
            }
            expect(
              num.parse(item['quantity']),
              num.parse(expected['quantity']),
            );
          }
        } finally {
          model.close();
        }
      },
    );
  }
}
