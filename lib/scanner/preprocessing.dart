import 'dart:math';
import 'dart:typed_data';
import 'package:image/image.dart' as im;
import '../data/rules.dart';

const maxBytes = 16 * 1024 * 1024;
String mediaType(Uint8List data) {
  if (data.length > maxBytes) throw const Problem('Choose a file up to 16 MB.');
  bool starts(List<int> sig) =>
      data.length >= sig.length && sig.indexed.every((e) => data[e.$1] == e.$2);
  if (starts([255, 216, 255])) return 'image/jpeg';
  if (starts([137, 80, 78, 71, 13, 10, 26, 10])) return 'image/png';
  if (starts('%PDF-'.codeUnits)) return 'application/pdf';
  throw const Problem('Choose a JPG, PNG or PDF.');
}

void checkPixels(int w, int h) {
  if (w < 1 || h < 1 || w > 25000000 ~/ h) {
    throw const Problem('Choose a smaller image or page.');
  }
}

im.Image decode(Uint8List bytes) {
  final decoder = im.findDecoderForData(bytes);
  if (decoder is! im.JpegDecoder && decoder is! im.PngDecoder) {
    throw const Problem('Cannot open this photo.');
  }
  final info = decoder!.startDecode(bytes);
  if (info == null) throw const Problem('Choose another photo.');
  checkPixels(info.width, info.height);
  final image = decoder.decodeFrame(0);
  if (image == null) throw const Problem('Choose another photo.');
  return im.bakeOrientation(image);
}

im.Image scaled(im.Image page, int limit) {
  if (max(page.width, page.height) <= limit) return page;
  return im.copyResize(
    page,
    width: page.width >= page.height ? limit : null,
    height: page.height > page.width ? limit : null,
    interpolation: im.Interpolation.average,
  );
}

double sharpness(im.Image gray) {
  final small = scaled(gray, 1200);
  final w = small.width, h = small.height;
  if (w < 3 || h < 3) return 0;
  double sum = 0, squares = 0;
  final bytes = small.getBytes(order: im.ChannelOrder.red);
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final i = y * w + x;
      final l =
          bytes[i - 1] +
          bytes[i + 1] +
          bytes[i - w] +
          bytes[i + w] -
          4 * bytes[i];
      sum += l;
      squares += l * l;
    }
  }
  final n = (w - 2) * (h - 2);
  return squares / n - pow(sum / n, 2);
}

// Conservative bright-paper boundary. Reject marginal crops and busy backgrounds.
im.Image rectify(im.Image gray) {
  final small = scaled(gray, 600);
  final w = small.width, h = small.height;
  if (min(w, h) < 40) return gray;
  final p = small.getBytes(order: im.ChannelOrder.red);
  final corners = [p.first, p[w - 1], p[p.length - w], p.last]..sort();
  if (corners.last > 160) return gray;
  final cutoff = (corners.last + 230) ~/ 2;
  final pts = List.generate(4, (_) => const Point(0, 0)),
      best = List.filled(4, -100000);
  var area = 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (p[y * w + x] < cutoff) continue;
      area++;
      final scores = [-x - y, x - y, x + y, y - x];
      for (var i = 0; i < 4; i++) {
        if (scores[i] > best[i]) {
          best[i] = scores[i];
          pts[i] = Point(x, y);
        }
      }
    }
  }
  if (area < w * h * .5 ||
      pts.any((q) => q.x < 4 || q.y < 4 || q.x > w - 5 || q.y > h - 5)) {
    return gray;
  }
  final lens = <double>[];
  double twice = 0;
  for (var i = 0; i < 4; i++) {
    final a = pts[i], b = pts[(i + 1) % 4], c = pts[(i + 2) % 4];
    if ((b.x - a.x) * (c.y - b.y) <= (c.x - b.x) * (b.y - a.y)) return gray;
    lens.add(a.distanceTo(b));
    twice += a.x * b.y - a.y * b.x;
  }
  if (twice < 1.28 * w * h) return gray;
  for (var i = 0; i < 2; i++) {
    if (min(lens[i], lens[i + 2]) < .8 * max(lens[i], lens[i + 2])) return gray;
  }
  final scale = gray.width / w;
  im.Point point(int i) => im.Point(pts[i].x * scale, pts[i].y * scale);
  return im.copyRectify(
    gray,
    topLeft: point(0),
    topRight: point(1),
    bottomRight: point(2),
    bottomLeft: point(3),
    interpolation: im.Interpolation.linear,
    toImage: im.Image(
      width: (max(lens[0], lens[2]) * scale).round(),
      height: (max(lens[1], lens[3]) * scale).round(),
      numChannels: 1,
    ),
  );
}

// Estimate paper brightness using a 21 × 21 elliptical closing at reduced resolution.
// Horizontal running extrema avoid a full neighbourhood scan for every pixel.
Uint8List _normalizePaper(im.Image gray) {
  final w = gray.width, h = gray.height, ds = max(2, min(w, h) ~/ 250);
  final sw = max(1, w ~/ ds), sh = max(1, h ~/ ds);
  final small = im.copyResize(
    gray,
    width: sw,
    height: sh,
    interpolation: im.Interpolation.average,
  );
  Uint8List extrema(Uint8List source, bool dilate) {
    final out = Uint8List(sw * sh), queue = Int32List(sw);
    if (!dilate) out.fillRange(0, out.length, 255);
    for (var dy = -10; dy <= 10; dy++) {
      final radius = sqrt(100 - dy * dy).round();
      for (var y = max(0, -dy); y < min(sh, sh - dy); y++) {
        final row = (y + dy) * sw;
        var head = 0, tail = 0, right = 0;
        for (var x = 0; x < sw; x++) {
          while (head < tail && queue[head] < x - radius) {
            head++;
          }
          while (right < sw && right <= x + radius) {
            final value = source[row + right];
            while (head < tail) {
              final prev = source[row + queue[tail - 1]];
              if (dilate ? prev > value : prev < value) break;
              tail--;
            }
            queue[tail++] = right++;
          }
          final index = y * sw + x, v = source[row + queue[head]];
          if (dilate ? v > out[index] : v < out[index]) out[index] = v;
        }
      }
    }
    return out;
  }

  final paper = extrema(
    extrema(small.getBytes(order: im.ChannelOrder.red), true),
    false,
  );
  final bg = im.Image.fromBytes(
    width: sw,
    height: sh,
    bytes: paper.buffer,
    numChannels: 1,
  );
  final light = im
      .copyResize(
        bg,
        width: w,
        height: h,
        interpolation: im.Interpolation.linear,
      )
      .getBytes(order: im.ChannelOrder.red);
  final src = gray.getBytes(order: im.ChannelOrder.red);
  return Uint8List.fromList(
    List.generate(
      src.length,
      (i) => min(255, src[i] * 245 ~/ max(1, light[i])),
      growable: false,
    ),
  );
}

// Contrast-limited adaptive histogram equalisation, 8 × 8 tiles with bilinear interpolation.
im.Image enhanced(im.Image gray, {bool faded = false}) {
  final w = gray.width, h = gray.height, tw = (w + 7) ~/ 8, th = (h + 7) ~/ 8;
  final data = faded
      ? _normalizePaper(gray)
      : gray.getBytes(order: im.ChannelOrder.red);
  final tables = List.generate(64, (i) => Int32List(256));
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      tables[(y ~/ th) * 8 + x ~/ tw][data[y * w + x]]++;
    }
  }
  final clip = max(1, ((faded ? 2.6 : 1.5) * tw * th / 256).floor());
  for (final hist in tables) {
    var excess = 0;
    for (var k = 0; k < 256; k++) {
      if (hist[k] > clip) {
        excess += hist[k] - clip;
        hist[k] = clip;
      }
    }
    var sum = 0;
    for (var k = 0; k < 256; k++) {
      sum +=
          hist[k] +
          excess ~/ 256 +
          ((k + 1) * (excess % 256) ~/ 256 - k * (excess % 256) ~/ 256);
      hist[k] = sum;
    }
    for (var k = 0; k < 256; k++) {
      hist[k] = (255 * hist[k] / max(1, sum)).round();
    }
  }
  final result = im.Image(width: w, height: h, numChannels: 1);
  final dest = result.data!.toUint8List();
  for (var y = 0; y < h; y++) {
    final fy = (y / th - .5).clamp(0.0, 7.0),
        a = fy.floor() * 8,
        b = fy.ceil() * 8,
        dy = fy - fy.floor();
    for (var x = 0; x < w; x++) {
      final fx = (x / tw - .5).clamp(0.0, 7.0),
          l = fx.floor(),
          r = fx.ceil(),
          dx = fx - l;
      final i = y * w + x, v = data[i];
      final adj =
          (tables[a + l][v] * (1 - dx) + tables[a + r][v] * dx) * (1 - dy) +
          (tables[b + l][v] * (1 - dx) + tables[b + r][v] * dx) * dy;
      dest[i] = faded ? adj.round() : ((v + adj) / 2).round();
    }
  }
  if (faded) {
    final smooth = im
        .gaussianBlur(result.clone(), radius: 2)
        .data!
        .toUint8List();
    for (var i = 0; i < dest.length; i++) {
      dest[i] = (1.35 * dest[i] - .35 * smooth[i]).round().clamp(0, 255);
    }
  }
  return result;
}

double skew(Rows boxes) {
  final angles = <(double, double)>[];
  for (final box in boxes) {
    final List p = box['polygon'];
    if (p.length != 4 || box['confidence'] < .5 || box['text'].length < 4) {
      continue;
    }
    double length(int j) =>
        sqrt(pow(p[j][0] - p[0][0], 2) + pow(p[j][1] - p[0][1], 2));
    final w = length(1);
    if (w < max(30, 2.2 * length(3))) continue;
    final degrees = atan2(p[1][1] - p[0][1], p[1][0] - p[0][0]) * 180 / pi;
    if (degrees.abs() <= 18) angles.add((degrees, w));
  }
  if (angles.length < 3) return 0;
  angles.sort((a, b) => a.$1.compareTo(b.$1));
  var half = angles.fold<double>(0, (sum, x) => sum + x.$2) / 2;
  for (final a in angles) {
    half -= a.$2;
    if (half <= 0) return (a.$1 * 100).round() / 100;
  }
  return 0;
}
