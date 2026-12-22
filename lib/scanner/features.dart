import 'dart:math';
import 'dart:typed_data';
import 'package:hashlib/hashlib.dart' show Blake2b;
import 'package:unorm_dart/unorm_dart.dart' as unicode;
import '../data/rules.dart';
import 'patterns.dart';

const months = {
  'JAN': 1,
  'FEB': 2,
  'MAR': 3,
  'APR': 4,
  'MAY': 5,
  'MEI': 5,
  'JUN': 6,
  'JUL': 7,
  'AUG': 8,
  'OGO': 8,
  'SEP': 9,
  'OCT': 10,
  'OKT': 10,
  'NOV': 11,
  'DEC': 12,
  'DIS': 12,
};
RegExp rx(String s) => RegExp(s, caseSensitive: false);
int alpha(String s) => RegExp(r'\p{L}', unicode: true).allMatches(s).length;
String canonical(String? s) => clean(
  unicode
      .nfkc(s ?? '')
      .toUpperCase()
      .replaceAll(RegExp(r'\bSDN\.\s*BHD\.?'), 'SDN BHD')
      .replaceAll(RegExp(r'\bBHD\.'), 'BHD'),
).replaceAll(RegExp(r'^[ ,.;:-]+|[ ,.;:-]+$'), '');
String? malaysianDate(String text) {
  final s = unicode
      .nfkc(text)
      .replaceAll(rx(r'\b0ct\b'), 'Oct')
      .replaceAll(rx(r'(?<=\d)o(?=[/\-.\d])'), '0')
      .replaceAll(rx(r'(?<=[/\-.\d])o(?=\d|[/\-.]|$)'), '0');
  for (final pattern in [reDateIso, reDateTxt, reDateMonthFirst, reDateNum]) {
    for (final m in pattern.allMatches(s)) {
      final first = pattern == reDateMonthFirst, ymd = pattern == reDateIso;
      var d = int.parse(
        m[ymd
            ? 3
            : first
            ? 2
            : 1]!,
      );
      final month = m[first ? 1 : 2]!;
      var mo = months[month.toUpperCase()] ?? int.parse(month);
      final year = m[ymd ? 1 : 3]!;
      final y = int.parse(year) + (year.length == 2 ? 2000 : 0);
      if (mo > 12 && d <= 12 && pattern == reDateNum) {
        (mo, d) = (d, mo);
      }
      final value = DateTime.utc(y, mo, d);
      if (y >= 1995 &&
          y <= 2100 &&
          value.year == y &&
          value.month == mo &&
          value.day == d) {
        return iso(value);
      }
      if (pattern != reDateNum) break;
    }
  }
  return null;
}

int? ocrMoney(String token) {
  var s = token
      .trim()
      .replaceFirst(rx(r'^(?:MYR|RM|\$)\s*'), '')
      .replaceAll(' ', '');
  if (RegExp(r'^-?[0-9oOlIsS,]+[.,][0-9oOlIsS]{2}$').hasMatch(s)) {
    s = s
        .replaceAll(RegExp('[oO]'), '0')
        .replaceAll(RegExp('[lI]'), '1')
        .replaceAll(RegExp('[sS]'), '5');
  }
  s = RegExp(r'^-?\d+,\d{2}$').hasMatch(s)
      ? s.replaceAll(',', '.')
      : s.replaceAll(',', '');
  try {
    return sen(s, zero: true, signed: true);
  } on Problem {
    return null;
  }
}

double flag(bool b) => b ? 1 : 0;
bool totalRow(String s) =>
    reGrandTotal.hasMatch(s) &&
    !reSubtotal.hasMatch(s) &&
    !reNonMoneyTotal.hasMatch(s);
List<double> signals(String text) {
  final t = text.trim(), n = max(1, t.runes.length), a = alpha(t);
  return [
    min(1, t.runes.length / 60),
    RegExp(r'\p{Nd}', unicode: true).allMatches(t).length / n,
    a / n,
    RegExp(r'\p{Lu}', unicode: true).allMatches(t).length / max(1, a),
    flag(t.contains(',')),
    for (final p in [
      reMoneyCand,
      rx(r'\b(?:RM|MYR)\b'),
      reCompanySuffix,
      reAddressHint,
      rePostcode,
      reHeaderNoise,
      reSsm,
      reSeparator,
    ])
      flag(p.hasMatch(t)),
    flag(malaysianDate(t) != null),
    flag(reDateKeyword.hasMatch(t)),
    flag(totalRow(t)),
    for (final p in [
      reSubtotal,
      reCash,
      reChange,
      reTax,
      reRounding,
      reDiscount,
      reQtyUnitRow,
    ])
      flag(p.hasMatch(t)),
    flag(reItemHdr.allMatches(t).length >= 2),
  ];
}

final _blake = Blake2b(4);
List<double> grams(String text) {
  var t = text
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9 ]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\d'), '0');
  t = '^${t.substring(0, min(48, t.length))}\$';
  final bins = Float32List(40);
  for (final k in [3, 4]) {
    for (var j = 0; j + k <= t.length; j++) {
      final bytes = _blake.convert(t.substring(j, j + k).codeUnits).bytes;
      final h = ByteData.sublistView(bytes).getUint32(0);
      bins[h % 40] += h.isEven ? 1 : -1;
    }
  }
  final norm = Float32List.fromList([
    sqrt(bins.fold<double>(0, (a, x) => a + x * x)),
  ]).first;
  return norm == 0 ? bins : bins.map((x) => x / norm).toList();
}

class Bounds {
  final double left, top, right, bottom;
  double get height => max(1, bottom - top);
  Bounds(this.left, this.top, this.right, this.bottom);
  factory Bounds.of(Json row) {
    final words = (row['words'] as List?)?.cast<Json>() ?? [];
    if (words.isEmpty) return Bounds(0, 0, 0, 1);
    double edge(String key, double Function(double, double) op) =>
        words.map((w) => (w[key] as num).toDouble()).reduce(op);
    return Bounds(
      edge('left', min),
      edge('top', min),
      edge('right', max),
      edge('bottom', max),
    );
  }
}

class Candidate {
  final int row, value;
  final String token;
  final bool last, prefix;
  final double position;
  Candidate(
    this.row,
    this.value,
    this.token,
    this.last,
    this.prefix,
    this.position,
  );
}

class Features {
  final Rows rows;
  final List<Candidate> candidates = [];
  final List<Float32List> rowVectors = [], moneyVectors = [];
  String text(int i) => i < 0 || i >= rows.length ? '' : rows[i]['text'];
  Features(this.rows, Json summary, int items) {
    if (rows.isEmpty) return;
    final bounds = rows.map(Bounds.of).toList();
    final x = bounds.map((r) => r.left).reduce(min),
        y = bounds.map((r) => r.top).reduce(min);
    final width = max(1.0, bounds.map((r) => r.right).reduce(max) - x),
        height = max(1.0, bounds.map((r) => r.bottom).reduce(max) - y);
    final median = (bounds.map((r) => r.height).toList()
      ..sort())[rows.length ~/ 2];
    final sig = rows.map((r) => signals(r['text'])).toList();
    List<double> context(int i) => [
      for (final j in [7, 8, 9, 10, 11, 13, 15, 16, 17, 19])
        i < 0 || i >= rows.length ? 0 : sig[i][j],
    ];
    final cash = <int>{}, change = <int>{};
    var lastTotal = -1;
    for (var i = 0; i < rows.length; i++) {
      final b = bounds[i], t = text(i);
      final center = ((b.left + b.right) / 2 - x) / width;
      rowVectors.add(
        Float32List.fromList([
          i / max(1, rows.length - 1),
          flag(i <= 2),
          flag(i <= 5),
          ((b.top + b.bottom) / 2 - y) / height,
          (b.left - x) / width,
          (b.right - x) / width,
          center,
          (center - .5).abs(),
          (b.right - b.left) / width,
          min(3.0, b.height / median) / 3,
          ((rows[i]['mean_conf'] ?? 80) / 100).clamp(0.0, 1.0),
          ...sig[i],
          min(1, RegExp(r'\S+').allMatches(t).length / 12),
          ...context(i - 1),
          ...context(i + 1),
          ...grams(t),
        ]),
      );
      if (totalRow(t)) lastTotal = i;
      final matches = reMoneyCand.allMatches(t);
      final found = <(String, int, int, int)>[];
      for (final m in matches) {
        final v = ocrMoney(m[1]!);
        if (v == null) continue;
        if (reChange.hasMatch(t)) {
          change.add(v.abs());
        } else if (v > 0 && reCash.hasMatch(t)) {
          cash.add(v);
        }
        if (v > 0 && v < 5000000) found.add((m[1]!, v, m.start, m.end));
      }
      if (matches.isEmpty && reGrandTotal.hasMatch(t) && t.length >= 6) {
        var start = t.lastIndexOf(' ') - 6;
        if (start < 0) start = max(0, start + t.length);
        final m = reMoneySplit.firstMatch(t.substring(start));
        if (m != null) {
          final token = '${m[1]}.${m[2]}', v = ocrMoney(token) ?? 0;
          if (v > 0 && v < 5000000) found.add((token, v, m.start, m.end));
        }
      }
      for (final (j, f) in found.indexed) {
        candidates.add(
          Candidate(
            i,
            f.$2,
            f.$1,
            j == found.length - 1,
            reRmPrefix.hasMatch(t.substring(max(0, f.$3 - 6), f.$3)),
            f.$4 / t.length,
          ),
        );
      }
    }
    if (candidates.isEmpty) return;
    bool tender(String t) => reCash.hasMatch(t) || reChange.hasMatch(t);
    final counts = <int, int>{};
    var largest = 0, nonTender = 0;
    for (final c in candidates) {
      counts[c.value] = (counts[c.value] ?? 0) + 1;
      largest = max(largest, c.value);
      if (!tender(text(c.row))) nonTender = max(nonTender, c.value);
    }
    if (nonTender == 0) nonTender = largest;
    final adj = [
      'discount',
      'tax',
      'service',
      'rounding',
    ].fold<int>(0, (a, k) => a + (summary['${k}_sen'] as int? ?? 0));
    for (final c in candidates) {
      final i = c.row,
          v = c.value,
          t = text(i),
          prev = text(i - 1),
          r = rowVectors[i];
      final gt = totalRow(t), only = alpha(t) <= 3;
      bool matches(int? n) => n != null && n > 0 && (v - n - adj).abs() <= 1;
      moneyVectors.add(
        Float32List.fromList([
          r[0],
          r[3],
          flag(r[3] >= .4),
          flag(r[3] >= .6),
          r[4],
          r[5],
          r[9],
          flag(c.last),
          c.position,
          flag(c.prefix),
          r[10],
          flag(gt),
          flag(gt && reTotalIncl.hasMatch(t)),
          for (final p in [
            reTotalExcl,
            reSubtotal,
            reCash,
            reChange,
            reTax,
            reService,
            reRounding,
            reDiscount,
            reNonMoneyTotal,
            reQtyUnitRow,
            reHeaderNoise,
          ])
            flag(p.hasMatch(t)),
          flag(totalRow(prev)),
          flag(totalRow(text(i - 2))),
          flag(reSubtotal.hasMatch(prev)),
          flag(reCash.hasMatch(prev)),
          flag(tender(text(i + 1))),
          flag(only),
          lastTotal == i
              ? 1
              : lastTotal >= 0 && (i - lastTotal).abs() == 1
              ? 0.5
              : 0.0,
          flag(lastTotal >= 0 && i > lastTotal),
          flag(matches(items)),
          flag(matches(summary['subtotal_sen'])),
          flag(cash.any((a) => change.contains(a - v))),
          flag(v == nonTender && !tender(t)),
          min(1.5, v / nonTender),
          min(1, v / largest),
          min(1, log(1 + v / 100) / 8),
          min(1, (counts[v]! - 1) / 3),
          flag(gt && c.last),
          flag(gt && !tender(t)),
          flag(gt && r[3] >= .45),
          flag(totalRow(prev) && only),
          flag(v % 100 == 0 && v <= 1500 && reTax.hasMatch(t)),
          flag(v <= 10 && reRounding.hasMatch(t)),
          flag(c.token.contains(RegExp('[.,]'))),
          flag(v % 5 == 0),
        ]),
      );
    }
  }
}
