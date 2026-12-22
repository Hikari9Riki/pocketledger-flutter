import '../data/rules.dart';

bool looksBlurry(num sharpness) => sharpness < 60;

Json audit(Json draft) {
  final Json h = draft['header'],
      s = draft['summary'],
      stats = draft['ocr_stats'] ?? {};
  final items = (draft['items'] as List).cast<Json>().where(
    (i) => i['line_total_sen'] != null,
  );
  final flags = <String>[], warnings = <String, String>{};
  if (clean(h['company_name']).isEmpty) {
    flags.add('company_name');
    warnings['merchant_name'] = 'Enter the merchant or stall name.';
  }
  try {
    date(h['date'] ?? '');
  } on Problem {
    flags.add('date');
    warnings['transaction_date'] = 'Choose the printed date.';
  }
  final int? total = s['total_sen'];
  if (total == null || total <= 0) {
    flags.add(total == null ? 'missing_total' : 'invalid_total');
    warnings['total_rm'] = total == null
        ? 'Enter the total printed on the receipt.'
        : 'Enter more than RM0.00.';
  }
  final sum = items.sum('line_total_sen');
  final expected =
      (sum +
              (s['discount_sen'] ?? 0) +
              (s['service_sen'] ?? 0) +
              (s['tax_inclusive'] == true ? 0 : s['tax_sen'] ?? 0) +
              (s['rounding_sen'] ?? 0))
          .toInt();
  final subtotal =
      items.isNotEmpty && s['subtotal_sen'] != null && sum != s['subtotal_sen'];
  if (subtotal) {
    flags.add('subtotal');
    warnings['subtotal'] = 'Subtotal differs from ${rm(sum)} in items.';
  }
  final diff = items.isNotEmpty && total != null ? total - expected : null;
  if (diff != 0) {
    flags.add('math');
    if (diff != null) {
      warnings['items'] =
          'Items and adjustments ${rm(expected)} · Receipt ${rm(total!)} · ${rm(diff.abs())} difference';
    } else if (items.isEmpty) {
      warnings['items'] = 'Add items or confirm the printed total.';
    }
  }
  bool? cash;
  if (s['cash_paid_sen'] != null && s['change_sen'] != null && total != null) {
    cash = s['cash_paid_sen'] - (s['change_sen'] as int).abs() == total;
    if (!cash) {
      flags.add('cash_mismatch');
      warnings['cash'] = 'Check cash and change.';
    }
  }
  if (looksBlurry(draft['blur_score'] ?? 100)) {
    flags.add('blur');
    warnings['general'] =
        'This image looks blurry. Check for missing items and incorrect prices before saving.';
  }
  if ((stats['box_count'] ?? 0) == 0 || (stats['min_confidence'] ?? 0) < .65) {
    flags.add('ocr');
    warnings['general'] ??= 'Check the merchant, date and total.';
  }
  final confidence = double.parse(
    ((stats['mean_confidence'] ?? 0) * (diff == 0 ? 1.0 : .5)).toStringAsFixed(
      3,
    ),
  );
  return {
    'math_passed': diff == 0,
    'subtotal_mismatch': subtotal,
    'cash_check': cash,
    'items_sum_sen': sum,
    'expected_total_sen': expected,
    'difference_sen': diff,
    'confidence': confidence,
    'flags': flags,
    'field_warnings': warnings,
    'review_required': true,
    'low_confidence_flag':
        confidence < .8 ||
            flags.any((f) => !['cash_mismatch', 'invalid_total'].contains(f))
        ? 1
        : 0,
  };
}
