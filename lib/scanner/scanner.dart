import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as im;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfx/pdfx.dart';
import '../data/ledger.dart';
import '../data/rules.dart';
import 'audit.dart';
import 'hybrid.dart';
import 'layout.dart';
import 'offline_ocr.dart';
import 'preprocessing.dart';

Future<Directory> receiptDir(String folder) async {
  if (!RegExp(r'^[a-zA-Z0-9_-]{24}$').hasMatch(folder)) {
    throw const Problem('Cannot find the original.');
  }
  return Directory(
    p.join((await getApplicationSupportDirectory()).path, 'receipts', folder),
  );
}

Future<(Uint8List, String, String)> inspectFile(String path) async {
  final file = File(path);
  if (await file.length() > maxBytes) {
    throw const Problem('Choose a file up to 16 MB.');
  }
  final bytes = await file.readAsBytes();
  return (bytes, mediaType(bytes), sha256.convert(bytes).toString());
}

enum PhotoChoice { retake, gallery, review, cancel }

class ScanInterrupted implements Exception {
  final PhotoChoice choice;
  const ScanInterrupted(this.choice);
}

typedef BlurPrompt = Future<PhotoChoice> Function();

Future<Json> scanFile(
  Ledger ledger,
  int term,
  String path,
  void Function(String) progress, {
  BlurPrompt? onBlur,
}) async {
  progress('Checking file');
  final (bytes, type, hash) = await Isolate.run(() => inspectFile(path));
  final previous = await ledger.byHash(hash);
  if (previous != null) return previous;
  final folder = requestId(), dir = await receiptDir(folder);
  await dir.create(recursive: true);
  var keep = false;
  try {
    final token = RootIsolateToken.instance!;
    final model = (await rootBundle.load(
      'assets/models/receipt_hybrid_v2.onnx',
    )).buffer.asUint8List();
    final String calibration = await rootBundle.loadString(
      'assets/models/calibration_v2.json',
    );
    final root = dir.path;
    progress('Reading receipt');
    final stopwatch = Stopwatch()..start();
    final result = await _process(
      token,
      root,
      bytes,
      type,
      model,
      calibration,
      progress,
      onBlur,
      stopwatch,
    );
    result.$1['extractor_meta']['scan_ms'] = stopwatch.elapsedMilliseconds;
    final saved = await ledger.register(
      term,
      hash,
      folder,
      p.basename(path),
      type,
      result.$1,
      result.$2,
    );
    keep = saved['file_path'] == folder;
    progress('Ready');
    return saved;
  } finally {
    if (!keep && await dir.exists()) await dir.delete(recursive: true);
  }
}

// Asset loading belongs to the root isolate. Request the second reader only
// when needed, so ordinary scans never have to load its weights.
Future<(Json, Json)> _process(
  RootIsolateToken token,
  String root,
  Uint8List bytes,
  String type,
  Uint8List model,
  String calibration,
  void Function(String) progress,
  BlurPrompt? onBlur,
  Stopwatch stopwatch,
) async {
  final requests = ReceivePort();
  final channel = requests.sendPort;
  final recognizer = TextRecognizer();
  requests.listen((request) async {
    if (request is SendPort) {
      stopwatch.stop();
      try {
        request.send(await onBlur?.call() ?? PhotoChoice.review);
      } catch (_) {
        request.send(PhotoChoice.cancel);
      } finally {
        stopwatch.start();
      }
      return;
    }
    final (reply, input, page) = request as (SendPort, InputImage?, int);
    try {
      if (input == null) {
        progress('Taking a closer look');
        reply.send(await loadReaderModels());
      } else {
        reply.send(await _recognize(recognizer, input, page));
      }
    } catch (_) {
      reply.send(null);
    }
  });
  try {
    return await _runWorker(
      token,
      root,
      bytes,
      type,
      model,
      calibration,
      channel,
    );
  } finally {
    requests.close();
    await _closeReader(recognizer);
  }
}

// Keep the UI callback, which captures a State and a database, outside the
// closure sent to the worker.
Future<(Json, Json)> _runWorker(
  RootIsolateToken token,
  String root,
  Uint8List bytes,
  String type,
  Uint8List model,
  String calibration,
  SendPort channel,
) => Isolate.run(() {
  if (type == 'application/pdf') {
    BackgroundIsolateBinaryMessenger.ensureInitialized(token);
  }
  Future<T> request<T>(InputImage? input, int page) async {
    final reply = ReceivePort();
    try {
      channel.send((reply.sendPort, input, page));
      final result = await reply.first.timeout(const Duration(seconds: 12));
      if (result == null) throw const Problem('Reader unavailable.');
      return result as T;
    } finally {
      reply.close();
    }
  }

  return readDocument(
    root,
    bytes,
    type,
    model,
    jsonDecode(calibration),
    onBlur: () async {
      // The student can take as long as needed to choose a better photo.
      final reply = ReceivePort();
      try {
        channel.send(reply.sendPort);
        return await reply.first as PhotoChoice;
      } finally {
        reply.close();
      }
    },
    loadReader: () => request<ReaderModels>(null, 0),
    recognize: (input, page) => request<Rows>(input, page),
  );
});

// The prepared page is already upright and grayscale. Send the luminance
// plane directly, with neutral chroma and even row dimensions for NV21.
// This avoids a second Android file decode and EXIF rotation.
InputImage _input(im.Image gray) {
  final w = (gray.width + 1) & ~1, h = (gray.height + 1) & ~1;
  final bytes = Uint8List(w * h * 3 ~/ 2);
  final plane = gray.getBytes(order: im.ChannelOrder.red);
  bytes.fillRange(0, w * h, 255);
  for (var y = 0; y < gray.height; y++) {
    bytes.setRange(y * w, y * w + gray.width, plane, y * gray.width);
  }
  bytes.fillRange(w * h, bytes.length, 128);
  return InputImage.fromBytes(
    bytes: bytes,
    metadata: InputImageMetadata(
      size: Size(w.toDouble(), h.toDouble()),
      rotation: InputImageRotation.rotation0deg,
      format: InputImageFormat.nv21,
      bytesPerRow: w,
    ),
  );
}

Future<Rows> _recognize(
  TextRecognizer recognizer,
  InputImage input,
  int page,
) async {
  final text = await recognizer.processImage(input);
  return [
    for (final block in text.blocks)
      for (final line in block.lines)
        {
          'text': line.text,
          'confidence': line.confidence ?? .8,
          'page': page,
          'polygon': line.cornerPoints.length == 4
              ? [
                  for (final pt in line.cornerPoints) [pt.x, pt.y],
                ]
              : [
                  for (final pt in [
                    line.boundingBox.topLeft,
                    line.boundingBox.topRight,
                    line.boundingBox.bottomRight,
                    line.boundingBox.bottomLeft,
                  ])
                    [pt.dx, pt.dy],
                ],
        },
  ];
}

Future<Uint8List> renderPage(PdfDocument doc, int index) async {
  final page = await doc.getPage(index);
  try {
    final w = (page.width * 200 / 72).ceil(),
        h = (page.height * 200 / 72).ceil();
    checkPixels(w, h);
    final image = await page.render(
      width: w.toDouble(),
      height: h.toDouble(),
      format: PdfPageImageFormat.png,
      backgroundColor: '#FFFFFF',
    );
    if (image == null) throw const Problem('Cannot read this page.');
    return image.bytes;
  } finally {
    await page.close();
  }
}

Future<(Json, Json)> readDocument(
  String root,
  Uint8List bytes,
  String type,
  Uint8List model,
  Json calibration, {
  BlurPrompt? onBlur,
  Future<ReaderModels> Function() loadReader = loadReaderModels,
  Future<Rows> Function(InputImage, int)? recognize,
}) async {
  await File(p.join(root, 'original')).writeAsBytes(bytes, flush: true);
  final recognizer = recognize == null ? TextRecognizer() : null;
  final hybrid = Hybrid(model, calibration);
  OfflineReader? fallback;
  var platformFailed = false, fallbackFailed = false;
  Future<Rows> read(im.Image image, int index) async {
    if (!platformFailed) {
      try {
        final input = _input(image);
        final lines =
            await (recognize != null
                    ? recognize(input, index)
                    : _recognize(recognizer!, input, index))
                .timeout(const Duration(seconds: 12));
        if (lines.any((line) => clean(line['text']).isNotEmpty)) return lines;
      } on Exception {
        platformFailed = true;
      }
    }
    if (fallbackFailed) return [];
    try {
      final reader = fallback ??= OfflineReader(await loadReader());
      return reader.read(image, index);
    } catch (_) {
      // Keep the original and an editable review even if neither engine can
      // read this page. Never turn an unread amount into a zero-value expense.
      fallbackFailed = true;
      return [];
    }
  }

  PdfDocument? doc;
  try {
    if (type == 'application/pdf') doc = await PdfDocument.openData(bytes);
    final count = doc?.pagesCount ?? 1;
    if (count < 1 || count > 5) {
      throw const Problem('Choose a receipt with 1 to 5 pages.');
    }
    final standard = <Json>[], transforms = <Json>[];
    double blur = double.infinity, maxAngle = 0;
    var warped = false;
    String file(int i, String variant) => p.join(root, '$i-$variant.png');
    for (var i = 1; i <= count; i++) {
      final raw = decode(doc == null ? bytes : await renderPage(doc, i));
      final preview = scaled(raw, 1800);
      await File(
        file(i, 'original'),
      ).writeAsBytes(im.encodePng(preview, level: 2));
      final gray = preview.convert(numChannels: 1, format: im.Format.uint8);
      final score = sharpness(gray);
      if (doc == null && looksBlurry(score) && onBlur != null) {
        final choice = await onBlur();
        if (choice != PhotoChoice.review) throw ScanInterrupted(choice);
      }
      blur = min(blur, score);
      final cropped = rectify(gray);
      final page = scaled(
        cropped,
        min(cropped.width, cropped.height) /
                    max(cropped.width, cropped.height) >
                .6
            ? 1200
            : 1800,
      );
      var ready = enhanced(page), faded = enhanced(page, faded: true);
      final out = File(file(i, 'enhanced'));
      await out.writeAsBytes(im.encodePng(ready, level: 2));
      var boxes = await read(ready, i);
      final angle = skew(boxes);
      if (angle.abs() >= 1.5) {
        if (angle.abs() > maxAngle.abs()) maxAngle = angle;
        ready = im.copyRotate(
          ready,
          angle: -angle,
          interpolation: im.Interpolation.linear,
        );
        faded = im.copyRotate(
          faded,
          angle: -angle,
          interpolation: im.Interpolation.linear,
        );
        await out.writeAsBytes(im.encodePng(ready, level: 2));
        boxes = await read(ready, i);
      }
      await File(file(i, 'faded')).writeAsBytes(im.encodePng(faded, level: 2));
      warped = warped || !identical(gray, cropped) || angle.abs() >= 1.5;
      transforms.add({
        'page': i,
        'blur': score,
        'rectified': !identical(gray, cropped),
        'deskew': angle.abs() >= 1.5 ? angle : 0,
        'width': ready.width,
        'height': ready.height,
      });
      standard.addAll(boxes);
    }
    (Json, Json) evaluate(Rows boxes) {
      final rows = <Json>[
        for (var i = 1; i <= count; i++)
          ...rowsFromBoxes(boxes.where((b) => b['page'] == i).toList(), i),
      ];
      return (
        hybrid.extract(rows, boxes, blur: blur, warped: warped, pages: count),
        <String, dynamic>{
          'boxes': boxes,
          'rows': rows,
          'transforms': transforms,
          'page_count': count,
        },
      );
    }

    var (draft, raw) = evaluate(standard);
    final Json h = draft['header'],
        s = draft['summary'],
        conf = draft['extractor_meta']['field_confidences'];
    var pass = maxAngle == 0 ? 'standard' : 'standard_deskew';
    if (s['total_sen'] == null ||
        h['date'] == null ||
        h['company_name'] == null ||
        conf['total_sen'] < .42) {
      final faded = <Json>[];
      for (var i = 1; i <= count; i++) {
        final page = decode(await File(file(i, 'faded')).readAsBytes());
        faded.addAll(await read(page, i));
      }
      final alt = evaluate(faded);
      if (betterPass(alt.$1, draft)) {
        (draft, raw) = alt;
        pass = 'faded_enhanced';
      } else {
        for (final (section, key) in [
          ('header', 'date'),
          ('summary', 'total_sen'),
        ]) {
          if (draft[section][key] == null && alt.$1[section][key] != null) {
            draft[section][key] = alt.$1[section][key];
            conf[key] = alt.$1['extractor_meta']['field_confidences'][key];
            draft['audit'] = audit(draft);
          }
        }
      }
    }
    for (var i = 1; i <= count; i++) {
      final tmp = File(file(i, 'faded'));
      if (pass == 'faded_enhanced') await tmp.copy(file(i, 'enhanced'));
      await tmp.delete();
    }
    draft['extractor_meta'].addAll({
      'pass_used': pass,
      'deskew_deg': maxAngle,
      'platform_reader_failed': platformFailed,
      'fallback_used': fallback != null,
      'fallback_failed': fallbackFailed,
    });
    if (count > 1) {
      final pages = <int>{
        for (final row in raw['rows'])
          if (RegExp(
            r'\b(total|jumlah)\b.*\d+[.,]\d\d',
            caseSensitive: false,
          ).hasMatch(row['text']))
            row['page'],
      };
      if (pages.length > 1) draft['multiple_totals'] = true;
    }
    return (draft, raw);
  } finally {
    fallback?.close();
    hybrid.close();
    await doc?.close();
    if (recognizer != null) await _closeReader(recognizer);
  }
}

Future<void> _closeReader(TextRecognizer recognizer) async {
  try {
    await recognizer.close().timeout(const Duration(seconds: 2));
  } on Exception {
    // A failed channel teardown must not discard a completed receipt.
  }
}
