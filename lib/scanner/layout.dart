import 'dart:math';
import '../data/rules.dart';
import 'features.dart';
import 'patterns.dart';

String joined(Iterable<Json> words) =>
    words.map((w) => w['text']).join(' ').trim();
Rows rowsFromBoxes(Rows boxes, int page) {
  final regions = <(double, double, double, double, double, String, double)>[];
  for (final b in boxes) {
    final points = b['polygon'] as List;
    if (points.isEmpty || clean(b['text']).isEmpty) continue;
    final xs = points.map((p) => (p[0] as num).toDouble()),
        ys = points.map((p) => (p[1] as num).toDouble());
    final top = ys.reduce(min), bottom = ys.reduce(max);
    regions.add((
      (top + bottom) / 2,
      xs.reduce(min),
      top,
      xs.reduce(max),
      bottom,
      b['text'],
      (b['confidence'] as num).toDouble(),
    ));
  }
  regions.sort(
    (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : a.$1.compareTo(b.$1),
  );
  final groups = <Rows>[];
  double mid = 0, high = 0;
  for (final (center, x, y, right, bottom, s, confidence) in regions) {
    final h = max(1.0, bottom - y);
    if (groups.isEmpty || (center - mid).abs() > .52 * min(h, high)) {
      mid = center;
      high = h;
      groups.add([]);
    }
    for (final m in RegExp(r'\S+').allMatches(s)) {
      final l = x + (right - x) * m.start / s.length,
          r = x + (right - x) * m.end / s.length;
      groups.last.add({
        'text': m[0],
        'left': l,
        'right': r,
        'width': r - l,
        'top': y,
        'bottom': bottom,
        'height': h,
        'conf': 100 * confidence,
      });
    }
  }
  return groups.map<Json>((g) {
    g.sort((a, b) => a['left'].compareTo(b['left']));
    return {
      'words': g,
      'page': page,
      'text': joined(g),
      'mean_conf': g.fold<double>(0, (a, w) => a + w['conf']) / g.length,
    };
  }).toList();
}

int? _price(String t, {bool strict = true}) {
  final s = t.replaceFirst(rx(r'^(?:MYR|RM)'), '').replaceAll(',', '.');
  if (!RegExp(
    strict ? r'^-?\d+\.\d{2}$' : r'^-?\d+(?:\.\d{2})?$',
  ).hasMatch(s)) {
    return null;
  }
  return ocrMoney(s);
}

String _qty(num n) => n == n.round() ? n.round().toString() : n.toString();
Json _item(String name, num q, int unit, int total) => {
  'description': name,
  'quantity': _qty(q),
  'unit_price_sen': unit,
  'line_total_sen': total,
};
Rows? numberedItems(Rows rows) {
  final heading = rows.indexWhere(
    (r) =>
        rx(r'^Item\s+Price\s+Qty(?:\s+Total\s*\(MYR\))?$').hasMatch(r['text']),
  );
  if (heading < 0 || heading + 1 >= rows.length) return null;
  final header = <Json>[
    ...rows[heading]['words'],
    ...rows[heading + 1]['words'],
  ];
  final qty = header.where((w) => w['text'].toLowerCase() == 'qty').firstOrNull;
  final total = header
      .where((w) => w['text'].toLowerCase().startsWith('total'))
      .firstOrNull;
  if (qty == null || total == null) return null;
  final left = qty['left'] - qty['height'],
      right = (qty['right'] + total['left']) / 2;
  final items = <Json>[], prices = <int>[];
  for (final r in rows.skip(heading + 1)) {
    if (rx(r'\b(?:sub\s*total|subtal|grand\s+total)\b').hasMatch(r['text'])) {
      break;
    }
    final words = (r['words'] as List).cast<Json>();
    final unit = joined(words.where((w) => w['left'] < left));
    final m = RegExp(
      r'^(\d+)[.)]\s+(.+)$',
    ).firstMatch(joined(words.where((w) => w['left'] < right)));
    if (m != null) {
      if (int.parse(m[1]!) != items.length + 1) return null;
      items.add(_item(m[2]!, 1, 0, 0));
    } else if (items.isNotEmpty && RegExp(r'^\d+[.,]\d{2}$').hasMatch(unit)) {
      items.last['unit_price_sen'] = _price(unit);
    }
    for (final w in words) {
      if (w['left'] > right && RegExp(r'^\d+[.,]\d{2}$').hasMatch(w['text'])) {
        prices.add(_price(w['text']) ?? 0);
      }
      if (items.isNotEmpty &&
          w['left'] >= left &&
          w['left'] <= right &&
          RegExp(r'^\d+$').hasMatch(w['text'])) {
        items.last['quantity'] = w['text'];
      }
    }
  }
  if (items.isEmpty || items.length != prices.length) return null;
  for (final (i, item) in items.indexed) {
    if ((item['unit_price_sen'] ?? 0) <= 0 ||
        item['unit_price_sen'] * int.parse(item['quantity']) != prices[i]) {
      return null;
    }
    item['line_total_sen'] = prices[i];
  }
  return items;
}

// Quantity columns can represent weight to 3 decimal places. Compute every
// monetary product and quotient in fixed point with round-to-nearest-even.
int _thousandths(num q) {
  final split = q.toString().split('.');
  return int.parse(split.first) * 1000 +
      (split.length == 1 ? 0 : int.parse(split.last.padRight(3, '0')));
}

int _roundRatio(int n, int d) {
  final q = n.abs() ~/ d, r = n.abs() % d;
  return n.sign * (q + (2 * r > d || 2 * r == d && q.isOdd ? 1 : 0));
}

typedef Parts = ({int? price, num? qty, int? unit, String name});
Parts splitRow(Json row, num median) {
  final words = List<Json>.from(row['words']);
  String last() => words.last['text'];
  String prev() => words[words.length - 2]['text'];
  while (words.length > 1 && taxFlag.hasMatch(last())) {
    words.removeLast();
  }
  int? price = words.isEmpty ? null : _price(last()), unit;
  num? qty;
  if (price != null) {
    words.removeLast();
  } else if (words.length >= 2 &&
      RegExp(r'^\d{1,5}[.,]?$').hasMatch(prev()) &&
      RegExp(r'^\d{2}$').hasMatch(last())) {
    final a = words[words.length - 2];
    if (words.last['left'] - a['right'] < max(a['height'] as num, 1) * 1.2) {
      price = _price('${prev().replaceAll(RegExp('[.,]'), '')}.${last()}');
      words.length -= 2;
    }
  }
  if (price != null && words.isNotEmpty) {
    if (currency.hasMatch(last())) {
      words.removeLast();
    } else if (['-', '~', '—', '–'].contains(last())) {
      price = -price.abs();
      words.removeLast();
    }
    final multiplier = RegExp(
      r'(?:^|\s)(\d{1,4}(?:\.\d{1,3})?)( ?)[xX×*@]$',
    ).firstMatch(joined(words));
    if (multiplier != null && num.parse(multiplier[1]!) > 0) {
      qty = num.parse(multiplier[1]!);
      unit = price;
      price = _roundRatio(_thousandths(qty) * unit, 1000);
      words.length -= multiplier[2]!.isEmpty ? 1 : 2;
    }
    if (qty == null && words.isNotEmpty) {
      final m = rx(r'^(\d+[.,]\d{2})[*×x≠](\d+)$').firstMatch(last());
      if (m != null && int.parse(m[2]!) > 0) {
        unit = _price(m[1]!);
        qty = int.parse(m[2]!);
        words.removeLast();
      }
    }
    if (qty == null) {
      final m = qtyExpr.allMatches(joined(words)).lastOrNull;
      if (m != null && num.parse(m[1]!) > 0 && (_price(m[2]!) ?? 0) > 0) {
        qty = num.parse(m[1]!);
        unit = _price(m[2]!);
        var pos = 0;
        words.removeWhere((w) {
          final begin = pos;
          pos += (w['text'] as String).length + 1;
          return begin >= m.start || pos - 1 > m.start && alpha(w['text']) == 0;
        });
      }
    }
    if (qty == null && words.length >= 3) {
      final u = _price(last()), s = prev().replaceAll(RegExp(r'[xX*]+$'), '');
      if (u != null &&
          RegExp(r'^\d{1,4}(?:\.\d{1,3})?$').hasMatch(s) &&
          num.parse(s) > 0 &&
          (_thousandths(num.parse(s)) * u - price * 1000).abs() <= 6000) {
        qty = num.parse(s);
        unit = u;
        words.length -= 2;
      }
    }
    if (qty == null && words.length >= 2) {
      final u = _price(last()) ?? 0;
      if (u > 0 && price > 0) {
        final q = _roundRatio(price, u);
        if ((price - q * u).abs() * 50 < u && q >= 1 && q <= 999) {
          qty = q;
          unit = u;
          words.removeLast();
        }
      }
    }
    if (qty == null &&
        words.length >= 2 &&
        RegExp(r'^\d{1,3}$').hasMatch(last()) &&
        int.parse(last()) > 0 &&
        words.last['left'] - words[words.length - 2]['right'] > 1.8 * median) {
      qty = int.parse(last());
      unit = _roundRatio(price * 1000, _thousandths(qty));
      words.removeLast();
    }
  }
  while (words.isNotEmpty &&
      rx(
        r'^(?:\d{5,14}|(?:SN|S/N|SKU|PLU|CODE|ART)[:#.]?\S*)$',
      ).hasMatch(words.first['text'])) {
    words.removeAt(0);
  }
  while (words.isNotEmpty && RegExp(r'^\d{7,14}$').hasMatch(last())) {
    words.removeLast();
  }
  return (price: price, qty: qty, unit: unit, name: joined(words));
}

String? _key(String t) =>
    keys.keys.where((k) => keys[k]!.hasMatch(t)).firstOrNull;
void _aligned(Rows rows, Json totals) {
  final labels = <String>[], values = <int>[];
  void read(Json row) {
    for (final w in row['words']) {
      if (RegExp(r'^-?\d+[.,]\d{2}$').hasMatch(w['text'])) {
        values.add(_price(w['text']) ?? 0);
      }
    }
  }

  for (final (i, r) in rows.indexed) {
    final key = _key(r['text']);
    if (labels.isEmpty) {
      if (key != 'subtotal') continue;
      if (i > 0 && rx(r'^\d+\s+Q\w+').hasMatch(rows[i - 1]['text'])) {
        read(rows[i - 1]);
      }
    }
    if (key != null) {
      if (labels.contains(key)) return;
      labels.add(key);
    } else if (!RegExp(r'^[-\d.,\s]+$').hasMatch(r['text'])) {
      break;
    }
    read(r);
    if (labels.last == 'change' && values.length >= labels.length) break;
  }
  if (labels.length != values.length ||
      !labels.toSet().containsAll([
        'subtotal',
        'total',
        'cash_paid',
        'change',
      ])) {
    return;
  }
  final m = Map.fromIterables(labels, values);
  final adj = [
    'rounding',
    'tax',
    'service',
    'discount',
  ].fold<int>(0, (a, k) => a + (m[k] ?? 0));
  if (m['subtotal']! + adj == m['total'] &&
      m['cash_paid']! - m['change']!.abs() == m['total']) {
    for (final k in labels) {
      totals['${k}_sen'] = m[k];
    }
  }
}

(String, String?)? _layoutDate(String t) {
  final monthFirst = rx(
    r'\b(JAN|FEB|MAR|APR|MAY|MEI|JUN|JUL|AUG|OGO|SEP|OCT|OKT|NOV|DEC|DIS)[a-z]*\s+(\d{1,2})[,.]?\s*(20\d{2})',
  ).firstMatch(t.replaceAll(rx(r'\b0ct\b'), 'Oct'));
  if (monthFirst != null) {
    t = '${monthFirst[2]} ${monthFirst[1]} ${monthFirst[3]} ${t.substring(monthFirst.end)}';
  }
  final first = dateIso.firstMatch(t), txt = dateTxt.firstMatch(t);
  final m = first ?? txt ?? dateNum.firstMatch(t);
  if (m == null) return null;
  final y = m[first == null ? 3 : 1]!;
  final year = y.length >= 4
      ? int.parse(y.substring(0, 4))
      : 2000 + int.parse(y.substring(y.length - 2));
  var day = int.parse(m[first == null ? 1 : 3]!),
      mo = months[m[2]!.toUpperCase()] ?? int.parse(m[2]!);
  if (first == null && txt == null && mo > 12 && day <= 12) {
    (day, mo) = (mo, day);
  }
  if (year < 2000 || year > 2100 || mo < 1 || mo > 12 || day < 1 || day > 31) {
    return null;
  }
  return (
    '$year-${mo.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}',
    _time(t.substring(m.end)),
  );
}

String? _time(String t) {
  final m = timeRe.firstMatch(t);
  if (m == null) return null;
  var h = int.parse(m[1]!);
  if (m[3]?.toUpperCase() == 'PM' && h < 12) h += 12;
  return h == 0 && m[2] == '00'
      ? null
      : '${h.toString().padLeft(2, "0")}:${m[2]}';
}

Json parseRows(Rows rows) {
  final heights = <num>[
    for (final r in rows)
      for (final w in r['words'])
        if (alpha(w['text']) + RegExp(r'\d').allMatches(w['text']).length >= 2)
          w['height'],
  ]..sort();
  final median = heights.isEmpty ? 24 : heights[heights.length ~/ 2];
  final address = <String>[], buffer = <String>[], items = <Json>[];
  String? merchant, invoice, day, time, pending, ssm, tin;
  var zone = 'header';
  final totals = <String, dynamic>{
    for (final k in keys.keys)
      '${k}_sen': ['discount', 'service', 'tax', 'rounding'].contains(k)
          ? 0
          : null,
    'tax_inclusive': false,
  };
  for (final (i, row) in rows.indexed) {
    String t = row['text'].trim();
    if (t.isEmpty ||
        rx(r'^(?:(?:Invoice|Receipt)$|Payment type\s*:)').hasMatch(t)) {
      continue;
    }
    if (items.isEmpty &&
        !RegExp(r'\d').hasMatch(t) &&
        (rx(r'^(?:item price|qty item|item qty)\b').hasMatch(t) ||
            zone == 'body' && rx(r'^(?:total|price)\s*\(MYR\)$').hasMatch(t))) {
      zone = 'body';
      buffer.clear();
      continue;
    }
    if (separator.hasMatch(t)) {
      buffer.clear();
      if (zone == 'header' && merchant != null) zone = 'body';
      continue;
    }
    var meta = false;
    final reg = ssmNew.firstMatch(t) ?? ssmOld.firstMatch(t);
    if (ssm == null && reg != null) {
      ssm = reg[0];
      meta = true;
      final before = t
          .substring(0, reg.start)
          .replaceFirst(RegExp(r'[ (\[-]+$'), '');
      if (zone == 'header' &&
          merchant == null &&
          alpha(before) >= 3 &&
          !headerMeta.hasMatch(before)) {
        merchant = before;
      }
    }
    if (tin == null && tinRe.hasMatch(t)) {
      tin = tinRe.firstMatch(t)![0];
      meta = true;
    }
    final inv = invoiceRe.firstMatch(t)?[1];
    if (invoice == null && inv != null && RegExp(r'\d').hasMatch(inv)) {
      invoice = inv
          .replaceAll(RegExp('[—–]'), '-')
          .replaceAll(RegExp(r'^-+|-+$'), '')
          .toUpperCase();
      meta = true;
    }
    if (day == null) {
      final parsed = _layoutDate(t);
      if (parsed != null) {
        (day, time) = parsed;
        meta = true;
      }
    }
    if (day != null &&
        time == null &&
        rx(r'\b(?:TIME|MASA)\b').hasMatch(t) &&
        timeRe.hasMatch(t)) {
      time = _time(t);
      meta = true;
    }
    if (meta ||
        zone == 'header' && merchant == null && headerMeta.hasMatch(t)) {
      continue;
    }
    if (zone == 'body' && items.isNotEmpty) {
      final m = rx(
        r'^(?:PROMO|DISCOUNT|DISKAUN)\b.*?(-\s*\d+[.,]\d{2})(?:\s*[*×x]\s*(\d+))?\s*$',
      ).firstMatch(t);
      if (m != null) {
        final item = items.last;
        if (item['line_total_sen'] ==
            _roundRatio(
              _thousandths(num.parse(item['quantity'])) *
                  (item['unit_price_sen'] as int),
              1000,
            )) {
          item['line_total_sen'] +=
              (ocrMoney(m[1]!) ?? 0) * int.parse(m[2] ?? '1');
        }
        continue;
      }
      if (rx(r'^PROMO\b').hasMatch(t) &&
          t.contains('*') &&
          !RegExp(r'\s\d+[.,]\d{2}$').hasMatch(t)) {
        continue;
      }
    }
    if (zone != 'header' && footer.hasMatch(t) && _key(t) == null) {
      zone = 'footer';
      continue;
    }
    if (zone == 'footer' && _key(t) == null && pending == null) continue;
    final count = nonMoneyTotal.firstMatch(t);
    if (count != null) {
      final tail = t.substring(count.end), k = _key(tail);
      if (k == null) continue;
      t = tail.substring(keys[k]!.firstMatch(tail)!.start);
    }
    if (zone == 'summary' &&
        rx(r'^(?:lotal|fatal|jotal)\s+\d+[.,]\d{2}$').hasMatch(t)) {
      t = 'Total ${t.split(' ').last}';
    }
    final a = splitRow(row, median), k = _key(t);
    int? v = a.price;
    if (k != null && row['words'].isNotEmpty) {
      v ??= _price(row['words'].last['text'], strict: false);
    }
    if (k != null &&
        (zone != 'header' || ['subtotal', 'total'].contains(k) && v != null)) {
      if (k == 'tax' &&
          v != null &&
          totals['total_sen'] != null &&
          v >= totals['total_sen']) {
        continue;
      }
      if (v == null) {
        pending = k;
      } else {
        if (k != 'rounding' || v.abs() <= 10) {
          totals['${k}_sen'] = k == 'discount'
              ? -v.abs()
              : ['subtotal', 'total'].contains(k)
              ? v.abs()
              : v;
        }
        pending = null;
      }
      zone = 'summary';
      buffer.clear();
      continue;
    }
    if (pending != null && v != null && alpha(a.name) < 2) {
      totals['${pending}_sen'] = ['subtotal', 'total'].contains(pending)
          ? v.abs()
          : v;
      pending = null;
      continue;
    }
    pending = null;
    if (zone == 'summary') continue;
    final n = tableWords.allMatches(t).length;
    final heading = n >= 2 && n * 2 >= t.split(RegExp(r'\s+')).length;
    if (zone == 'header') {
      if (v == null) {
        if (merchant == null) {
          if (alpha(t) >= 3 &&
              !headerMeta.hasMatch(t) &&
              (row['mean_conf'] ?? 80) >= 35) {
            merchant = t
                .replaceAll(RegExp(r'(?<=[A-Za-z])[!|](?=\s|$)'), 'I')
                .replaceAll(RegExp(r"[^A-Za-z0-9\s&.\-'()@]"), '')
                .trim();
          }
          continue;
        }
        if (address.isEmpty &&
            companySuffix.hasMatch(t) &&
            !addressHint.hasMatch(t) &&
            i <= 4) {
          merchant = '$merchant $t';
          continue;
        }
        if (headerMeta.hasMatch(t)) continue;
        if (heading) {
          zone = 'body';
          continue;
        }
        if (invoice == null &&
            day == null &&
            (addressHint.hasMatch(t) || address.length < 3)) {
          address.add(t);
          continue;
        }
      }
      zone = 'body';
    }
    if (v == null) {
      if (!heading && !headerMeta.hasMatch(t) && alpha(a.name) >= 2) {
        buffer.add(a.name);
        if (buffer.length > 3) buffer.removeAt(0);
      }
      continue;
    }
    if (alpha(a.name) >= 2) buffer.add(a.name);
    if (buffer.isEmpty &&
        items.isNotEmpty &&
        a.qty != null &&
        (items.last['line_total_sen'] - v).abs() <= 6) {
      items.last.addAll({'quantity': _qty(a.qty!), 'unit_price_sen': a.unit});
    } else {
      if (buffer.isEmpty && items.isNotEmpty && v < 0) {
        buffer.add('ITEM DISCOUNT');
      }
      var name = buffer
          .join(' ')
          .trim()
          .replaceFirst(RegExp(r'^(?:#\d+|\d{1,3}[.)])\s+'), '')
          .replaceAll(RegExp(r"[^A-Za-z0-9\s\-./()&'%+#,]"), ' ')
          .trim();
      final lead = rx(r'^(\d{1,2})\s*[x*]?\s+([A-Z].*)$').firstMatch(name);
      final q = int.tryParse(lead?[1] ?? '') ?? 0;
      if (q > 0) name = lead![2]!;
      name = clean(
        name,
      ).replaceAll(RegExp(r'^[ .,-]+|[ .,-]+$'), '').toUpperCase();
      final qty = a.qty ?? (q > 0 ? q : 1);
      if (alpha(name) >= 2 && v != 0) {
        items.add(
          _item(
            name,
            qty,
            a.unit ?? _roundRatio(v * 1000, _thousandths(qty)),
            v,
          ),
        );
      }
    }
    buffer.clear();
  }
  _aligned(rows, totals);
  return {
    'header': {
      'company_name': merchant,
      'date': day,
      'time': time,
      'invoice_id': invoice,
      'address': address.isEmpty ? null : address.join(', '),
    },
    'summary': totals,
    'items': numberedItems(rows) ?? items,
  };
}
