import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:pocketledger_mobile/scanner/scanner.dart';
import 'fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dll =
      Platform.environment['ORT_DLL'] ??
      '../Project Development FYP 1 v2/.venv/Lib/site-packages/onnxruntime/capi/onnxruntime.dll';
  final hasRuntime = !Platform.isWindows || File(dll).existsSync();
  setUpAll(() {
    if (Platform.isWindows && hasRuntime) {
      DynamicLibrary.open(File(dll).absolute.path);
    }
  });
  final page = im.Image(width: 521, height: 641);
  im.fill(page, color: im.ColorRgb8(255, 255, 255));
  for (final (i, line) in [
    'CAMPUS CAFE',
    '28/10/2026',
    'LUNCH   28.50',
    'TOTAL   28.50',
  ].indexed) {
    im.drawString(
      page,
      line,
      font: im.arial48,
      x: 30,
      y: 40 + i * 100,
      color: im.ColorRgb8(0, 0, 0),
    );
  }
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('google_mlkit_text_recognizer');
  test(
    'F4 blurred photo waits before reading, retries cleanly and allows review',
    () async {
      final f = Fixture();
      await f.seed();
      addTearDown(f.close);
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (call) async => f.dir.path);
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'vision#startTextRecognizer') reads++;
        throw PlatformException(code: 'TextRecognizerError');
      });
      final blurry = im.gaussianBlur(im.Image.from(page), radius: 12);
      final file = await File(
        '${f.dir.path}/blur.png',
      ).writeAsBytes(im.encodePng(blurry));
      for (final choice in [
        PhotoChoice.retake,
        PhotoChoice.gallery,
        PhotoChoice.cancel,
      ]) {
        await expectLater(
          scanFile(
            f.ledger,
            f.term,
            file.path,
            (_) {},
            onBlur: () async => choice,
          ),
          throwsA(
            isA<ScanInterrupted>().having((e) => e.choice, 'choice', choice),
          ),
        );
        expect(reads, 0);
        expect((await f.read()).drafts, isEmpty);
        expect(Directory('${f.dir.path}/receipts').listSync(), isEmpty);
      }
      final doc = await scanFile(
        f.ledger,
        f.term,
        file.path,
        (_) {},
        onBlur: () async => PhotoChoice.review,
      );
      final draft = jsonDecode(doc['draft_json']);
      expect(draft['audit']['flags'], contains('blur'));
      expect(draft['audit']['field_warnings']['general'], contains('blurry'));
      expect((await f.read()).available, 95000);
    },
    skip: hasRuntime ? false : 'Set ORT_DLL to ONNX Runtime 1.22+',
  );
  for (final jpeg in [true, false]) {
    test(
      'F1 ${jpeg ? 'camera JPG' : 'gallery PNG'} survives a failed reader and teardown',
      () async {
        final dir = Directory.systemTemp.createTempSync('scan-');
        addTearDown(() => dir.delete(recursive: true));
        final bytes = jpeg ? im.encodeJpg(page) : im.encodePng(page);
        var attempts = 0;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'vision#startTextRecognizer') {
            attempts++;
            final input = call.arguments['imageData'];
            expect(input['type'], 'bytes');
            expect(input['metadata']['width'], 522);
            expect(input['metadata']['height'], 642);
            expect(input['bytes'].length, 522 * 642 * 3 ~/ 2);
            expect(input['metadata']['image_format'], 17);
            if (!jpeg) return {'text': '', 'blocks': []};
          }
          throw PlatformException(code: 'TextRecognizerError');
        });
        final (draft, raw) = await readDocument(
          dir.path,
          bytes,
          jpeg ? 'image/jpeg' : 'image/png',
          File('assets/models/receipt_hybrid_v2.onnx').readAsBytesSync(),
          jsonDecode(
            File('assets/models/calibration_v2.json').readAsStringSync(),
          ),
        );
        expect(attempts, 1);
        expect(draft['extractor_meta']['fallback_used'], true);
        expect(draft['extractor_meta']['onnx_applied'], true);
        expect(draft['summary']['total_sen'], 2850);
        expect(draft['header']['date'], '2026-10-28');
        expect(raw['boxes'], isNotEmpty);
        expect(File('${dir.path}/original').readAsBytesSync(), bytes);
        expect(File('${dir.path}/1-original.png').existsSync(), true);
        expect(File('${dir.path}/1-enhanced.png').existsSync(), true);
      },
      skip: hasRuntime ? false : 'Set ORT_DLL to ONNX Runtime 1.22+',
    );
  }

  test(
    'F1 real worker loads backup models on demand and keeps a single draft',
    () async {
      final f = Fixture();
      await f.seed();
      addTearDown(f.close);
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      messenger.setMockMethodCallHandler(paths, (call) async => f.dir.path);
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => throw PlatformException(code: 'TextRecognizerError'),
      );
      final file = await File(
        '${f.dir.path}/purchase.jpg',
      ).writeAsBytes(im.encodeJpg(page));
      final stages = <String>[];
      final first = await scanFile(
        f.ledger,
        f.term,
        file.path,
        stages.add,
        onBlur: () async => PhotoChoice.cancel,
      );
      final draft = jsonDecode(first['draft_json']);
      expect(draft['extractor_meta']['fallback_used'], true);
      expect(draft['summary']['total_sen'], 2850);
      expect(stages, contains('Taking a closer look'));
      final second = await scanFile(f.ledger, f.term, file.path, stages.add);
      expect(second['receipt_id'], first['receipt_id']);
      final budget = await f.read();
      expect(budget.available, 95000);
      expect(budget.drafts, hasLength(1));
    },
    skip: hasRuntime ? false : 'Set ORT_DLL to ONNX Runtime 1.22+',
  );
}
