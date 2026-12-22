import 'rules.dart';

/// One purchase is debited once. Distribute the final printed total according
/// to the net price of the items in each category. Largest remainders get the
/// spare sen, with category ID breaking ties independently of item order.
Map<int, int> allocateReceipt(Rows items, int total, int fallback) {
  if (total <= 0) throw const Problem('Check the printed total.', 'Amount');
  final weights = <int, int>{};
  var missing = false;
  for (final item in items) {
    final id = item['category_id'] as int? ?? fallback;
    final line = item['line_total_sen'] as int?;
    if (line == null) missing = true;
    weights[id] = (weights[id] ?? 0) + (line ?? 0);
  }
  if (weights.isEmpty) return {fallback: total};
  if (weights.length == 1) return {weights.keys.single: total};
  if (missing) {
    throw const Problem(
      'Enter each line total to split this purchase between categories.',
      'Items',
    );
  }
  final sum = weights.values.reduce((a, b) => a + b);
  if (sum <= 0 || weights.values.any((n) => n < 0)) {
    throw const Problem(
      'Check item prices. Assign each discount to the category it reduces.',
      'Items',
    );
  }
  final divisor = BigInt.from(sum);
  final shares = <int, int>{};
  final remainders = <int, BigInt>{};
  var remaining = total;
  for (final entry in weights.entries) {
    final product = BigInt.from(total) * BigInt.from(entry.value);
    shares[entry.key] = (product ~/ divisor).toInt();
    remaining -= shares[entry.key]!;
    remainders[entry.key] = product % divisor;
  }
  final order = weights.keys.toList()
    ..sort((a, b) {
      final priority = remainders[b]!.compareTo(remainders[a]!);
      return priority == 0 ? a.compareTo(b) : priority;
    });
  for (final id in order.take(remaining)) {
    shares[id] = shares[id]! + 1;
  }
  return shares;
}

// Only suggest categories the student has actually configured. If a phrase
// points to multiple categories, a manual choice is safer than guessing.
final _hints = [
  (
    'food|meals?|dining|makanan|groceries|food and drinks',
    'nasi|ayam|mee|mi goreng|bihun|maggi|roti|telur|susu|kopi|teh|milo|minuman|air mineral|ikan|laksa|kuih|makan|bread|milk|coffee|tea|chicken|rice|eggs?|noodles?|water|juice|burger|pizza|sandwich|lunch|breakfast|dinner|snack|biscuits?|chocolate|apples?|banana|yogurt',
  ),
  (
    'transport|transportation|travel|pengangkutan|fuel',
    'rapidkl|rapid kl|mrt|lrt|ktm|train fare|bus fare|bus ticket|tiket bas|tambang|grabcar|taxi|teksi|parking|parkir|petrol|diesel|ron95|ron97|toll|tol',
  ),
  (
    'academic|academics|education|study|studies|pelajaran|akademik|stationery',
    'textbook|notebook|exercise book|pencil|ballpoint|pen|highlighter|eraser|ruler|stationery|photocopy|printing|a4 paper|buku|pensel|pemadam|alat tulis|kertas|fotostat',
  ),
  (
    'mobile and data|data|mobile|telefon|internet|phone',
    'prepaid|data plan|internet pass|top up|mobile data|reload|hotlink|celcom|digi|umobile|tambah nilai',
  ),
  (
    'personal|personal care|toiletries|peribadi',
    'shampoo|syampu|soap|sabun|toothbrush|toothpaste|ubat gigi|berus gigi|tissue|tisu|deodorant|face wash|body wash|sanitary pads',
  ),
].map((pair) => (RegExp('^(?:${pair.$1})\$'), RegExp(r'\b(?:' + pair.$2 + r')\b'))).toList();

String _words(String s) => normalized(
  s.replaceAll('&', ' and '),
).replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();

int? suggestCategory(String description, Map<int, String> categories) {
  final text = _words(description);
  if (text.isEmpty) return null;
  final matches = <int>{};
  for (final entry in categories.entries) {
    final name = _words(entry.value);
    if (name.length >= 3 && name == text) matches.add(entry.key);
    for (final (category, item) in _hints) {
      if (category.hasMatch(name) && item.hasMatch(text)) {
        matches.add(entry.key);
      }
    }
  }
  return matches.length == 1 ? matches.single : null;
}
