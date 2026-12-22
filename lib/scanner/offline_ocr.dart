import 'dart:convert';
import 'dart:ffi';
import 'dart:math';
import 'dart:typed_data';
import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as im;
import 'package:onnxruntime/onnxruntime.dart';
// The public tensor.value API boxes 18,710 floats per character position.
// Read the CPU tensor in place while its owning OrtValue is still alive.
// ignore: implementation_imports
import 'package:onnxruntime/src/bindings/onnxruntime_bindings_generated.dart'
    as ort;
import '../data/rules.dart';

typedef ReaderModels = ({
  Uint8List detector,
  Uint8List recognizer,
  String characters,
});

Future<ReaderModels> loadReaderModels() async {
  Future<Uint8List> bytes(String asset) async =>
      Uint8List.sublistView(await rootBundle.load('assets/ocr/$asset'));
  return (
    detector: await bytes('PP-OCRv6_det_small.onnx'),
    recognizer: await bytes('PP-OCRv6_rec_small.onnx'),
    characters: utf8.decode(await bytes('characters.txt')),
  );
}

// Both packaged PP-OCR models have a single float32 input and output.
// The callback must finish consuming the view before we release that output.
T _run<T>(
  OrtSession session,
  Float32List input,
  int w,
  int h,
  T Function(Float32List) consume,
) {
  final options = OrtRunOptions();
  final tensor = OrtValueTensor.createTensorWithDataList(input, [1, 3, h, w]);
  final api = OrtEnv.instance.ortApiPtr.ref;
  final shape = calloc<Pointer<ort.OrtTensorTypeAndShapeInfo>>();
  final length = calloc<Size>();
  final data = calloc<Pointer<Void>>();
  List<OrtValue?> outputs = [];
  try {
    outputs = session.run(options, {session.inputNames.single: tensor});
    final out = outputs.single!.ptr;
    OrtStatus.checkOrtStatus(
      api.GetTensorTypeAndShape.asFunction<
        ort.OrtStatusPtr Function(
          Pointer<ort.OrtValue>,
          Pointer<Pointer<ort.OrtTensorTypeAndShapeInfo>>,
        )
      >()(out, shape),
    );
    OrtStatus.checkOrtStatus(
      api.GetTensorShapeElementCount.asFunction<
        ort.OrtStatusPtr Function(
          Pointer<ort.OrtTensorTypeAndShapeInfo>,
          Pointer<Size>,
        )
      >()(shape.value, length),
    );
    OrtStatus.checkOrtStatus(
      api.GetTensorMutableData.asFunction<
        ort.OrtStatusPtr Function(Pointer<ort.OrtValue>, Pointer<Pointer<Void>>)
      >()(out, data),
    );
    return consume(data.value.cast<Float>().asTypedList(length.value));
  } finally {
    if (shape.value != nullptr) {
      api.ReleaseTensorTypeAndShapeInfo.asFunction<
        void Function(Pointer<ort.OrtTensorTypeAndShapeInfo>)
      >()(shape.value);
    }
    calloc.free(shape);
    calloc.free(length);
    calloc.free(data);
    for (final out in outputs) {
      out?.release();
    }
    tensor.release();
    options.release();
  }
}

typedef _Region = ({int x, int y, int w, int h});

// Threshold the detector's probability map and find connected ink regions.
// Expand the compact detector mask back to the extent of each printed line.
List<_Region> _regions(Float32List map, int w, int h, im.Image page) {
  if (map.length != w * h) throw StateError('Unexpected text detector shape');
  final marked = Uint8List(map.length);
  final queue = Int32List(map.length);
  final found = <_Region>[];
  for (var start = 0; start < map.length; start++) {
    if (marked[start] != 0 || map[start] < .3) continue;
    var l = w, r = 0, t = h, b = 0, tail = 1;
    var sum = 0.0;
    queue[0] = start;
    marked[start] = 1;
    for (var head = 0; head < tail; head++) {
      final i = queue[head], x = i % w, y = i ~/ w;
      l = min(l, x);
      r = max(r, x);
      t = min(t, y);
      b = max(b, y);
      sum += map[i];
      for (var j = max(0, y - 1); j <= min(h - 1, y + 1); j++) {
        for (var k = max(0, x - 1); k <= min(w - 1, x + 1); k++) {
          final n = j * w + k;
          if (marked[n] == 0 && map[n] >= .3) {
            marked[n] = 1;
            queue[tail++] = n;
          }
        }
      }
    }
    final dx = r - l + 1, dy = b - t + 1;
    if (min(dx, dy) < 3 || tail < 12 || sum / tail < .50) continue;
    final pad = 1.6 * dx * dy / (2 * (dx + dy));
    final x = max(0, ((l - pad) * page.width / w).floor());
    final y = max(0, ((t - pad) * page.height / h).floor());
    final right = min(page.width, ((r + 1 + pad) * page.width / w).ceil());
    final bottom = min(page.height, ((b + 1 + pad) * page.height / h).ceil());
    if (right - x < 4 || bottom - y < 4 || bottom - y > 3 * (right - x)) {
      continue;
    }
    found.add((x: x, y: y, w: right - x, h: bottom - y));
    if (found.length == 180) break;
  }
  return found;
}

Float32List _pixels(im.Image gray, int w, int h, {int? stride}) {
  final resized = im.copyResize(
    gray,
    width: w,
    height: h,
    interpolation: im.Interpolation.linear,
  );
  final pixels = resized.getBytes(order: im.ChannelOrder.red);
  final width = stride ?? w;
  final plane = width * h;
  final values = Float32List(plane * 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      values[y * width + x] = pixels[y * w + x] / 127.5 - 1;
    }
  }
  values.setRange(plane, plane * 2, values);
  values.setRange(plane * 2, plane * 3, values);
  return values;
}

/// Fallback for Android devices where the platform reader fails or reports no
/// text. Runs entirely in the same Dart worker as preprocessing and the head.
class OfflineReader {
  final _options = OrtSessionOptions()
    ..setIntraOpNumThreads(2)
    ..setInterOpNumThreads(1);
  final List<String> alphabet;
  final ReaderModels models;
  OrtSession? _det, _rec;
  OfflineReader(this.models)
    : alphabet = ['', ...models.characters.split('\n'), ' '];

  void close() {
    _rec?.release();
    _det?.release();
    _options.release();
  }

  (String, double) _decode(Float32List probs) {
    final classes = alphabet.length;
    if (probs.length % classes != 0 || classes != 18710) {
      throw StateError('Unexpected character table');
    }
    var previous = -1, count = 0;
    var sum = 0.0;
    final result = StringBuffer();
    for (var i = 0; i < probs.length; i += classes) {
      var best = 0;
      for (var j = 1; j < classes; j++) {
        if (probs[i + j] > probs[i + best]) best = j;
      }
      if (best != 0 && best != previous) {
        result.write(alphabet[best]);
        sum += probs[i + best];
        count++;
      }
      previous = best;
    }
    return (result.toString().trim(), sum / max(1, count));
  }

  Rows read(im.Image image, int page) {
    final scale = min(1.0, 1280 / max(image.width, image.height));
    int align(int pixels) => max(32, (pixels * scale / 32).round() * 32);
    final w = align(image.width), h = align(image.height);
    final regions = _run(
      _det ??= OrtSession.fromBuffer(models.detector, _options),
      _pixels(image, w, h),
      w,
      h,
      (result) => _regions(result, w, h, image),
    );
    final boxes = <Json>[];
    for (final box in regions) {
      final crop = im.copyCrop(
        image,
        x: box.x,
        y: box.y,
        width: box.w,
        height: box.h,
      );
      final width = (48 * box.w / box.h).ceil().clamp(8, 960);
      final stride = max(96, ((width + 31) ~/ 32) * 32);
      final (text, confidence) = _run(
        _rec ??= OrtSession.fromBuffer(models.recognizer, _options),
        _pixels(crop, width, 48, stride: stride),
        stride,
        48,
        _decode,
      );
      if (text.isEmpty || confidence < .5) continue;
      final x = box.x, y = box.y, r = x + box.w, b = y + box.h;
      boxes.add({
        'text': text,
        'confidence': confidence,
        'page': page,
        'polygon': [
          [x, y],
          [r, y],
          [r, b],
          [x, b],
        ],
      });
    }
    return boxes;
  }
}
