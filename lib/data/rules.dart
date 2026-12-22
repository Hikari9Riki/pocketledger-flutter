import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:intl/intl.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;
import 'case_fold.dart';

typedef Json = Map<String, dynamic>;
typedef Rows = List<Json>;

class Problem implements Exception {
  final String message;
  final String? field;
  const Problem(this.message, [this.field]);
  @override
  String toString() => message;
}

class Duplicate extends Problem {
  final Rows matches;
  final bool sameInvoice;
  Duplicate(this.matches, this.sameInvoice)
    : super(
        sameInvoice
            ? 'This reference is already saved.'
            : 'Check the reference or purchase time and explain the difference.',
      );
}

String requestId() {
  final random = Random.secure();
  return base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
}

String clean(Object? value) =>
    (value?.toString() ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
String requiredText(Object? value, String field, [int length = 120]) {
  final s = clean(value);
  if (s.isEmpty || s.length > length) {
    throw Problem('Enter $field using 1–$length characters.', field);
  }
  return s;
}

String? optional(Object? value, [int limit = 300]) {
  final s = clean(value);
  return s.isEmpty ? null : s.substring(0, min(limit, s.length));
}

int sen(
  Object? value, {
  bool signed = false,
  bool zero = false,
  String field = 'Amount',
}) {
  final input = clean(
    value,
  ).replaceFirst(RegExp(r'^(MYR|RM)\s*', caseSensitive: false), '');
  final m = RegExp(
    r'^(-?)(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?$',
  ).firstMatch(input);
  if (m == null) throw Problem('Enter an amount like 28.50.', field);
  final n = int.tryParse(
    '${m[1]}${m[2]!.replaceAll(',', '')}${(m[3] ?? '').padRight(2, '0')}',
  );
  if (n == null || n.abs() > 999999999999999) {
    throw Problem('Check this amount.', field);
  }
  if (!signed && n < 0 || !zero && n == 0) {
    throw Problem(
      zero ? 'Enter RM0.00 or more.' : 'Enter more than RM0.00.',
      field,
    );
  }
  return n;
}

String amount(int? n) => n == null
    ? ''
    : '${n < 0 ? '-' : ''}${n.abs() ~/ 100}.${(n.abs() % 100).toString().padLeft(2, '0')}';
String rm(int n) =>
    '${n < 0 ? '-' : ''}RM${NumberFormat('#,##0', 'en_US').format(n.abs() ~/ 100)}.${(n.abs() % 100).toString().padLeft(2, '0')}';
String remaining(int n) =>
    '${rm(n.abs())} ${n < 0 ? "over plan" : "remaining"}';

String iso(DateTime date) => date.toIso8601String().substring(0, 10);
String today() => iso(DateTime.now().toUtc().add(const Duration(hours: 8)));
DateTime date(String s, [String field = 'Date']) {
  final d = DateTime.tryParse('${s}T00:00:00Z');
  if (d == null || d.year < 1 || d.year > 9999 || iso(d) != s) {
    throw Problem('Choose a valid date.', field);
  }
  return d;
}

String display(String? s) => s == null || s.isEmpty
    ? '—'
    : DateFormat('d MMM yyyy', 'en_US').format(date(s));
String plus(String s, int days) => iso(date(s).add(Duration(days: days)));
int week(String start, String day) {
  final days = date(day).difference(date(start)).inDays;
  if (days < 0 || days > 97) {
    throw Problem(
      'Choose a date from ${display(start)} to ${display(plus(start, 97))}.',
      'Date',
    );
  }
  return days ~/ 7 + 1;
}

int allocation(int total, int w) => total ~/ 14 + (w <= total % 14 ? 1 : 0);
String? timeOf(Object? input) {
  final s = optional(input);
  if (s != null &&
      !RegExp(r'^([01]\d|2[0-3]):[0-5]\d(:[0-5]\d)?$').hasMatch(s)) {
    throw const Problem('Use 24-hour time, like 18:40.', 'Time');
  }
  return s;
}

String canonicalTime(String? t) =>
    t != null && t.length == 8 && t.endsWith(':00')
    ? t.substring(0, 5)
    : t ?? '';
String normalized(String? s) => caseFold(unicode.nfkc(s ?? ''))
    .split(
      RegExp(
        r'[\x09-\x0d\x1c-\x20\x85\xa0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000]+',
      ),
    )
    .where((word) => word.isNotEmpty)
    .join(' ');
String digest(Object? value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();
String fingerprint(String merchant, String day, int total) =>
    digest(['v1', normalized(merchant), day, total, 'MYR']);
String? invoiceKey(String merchant, String? reference) =>
    normalized(reference).isEmpty
    ? null
    : digest(['inv-v1', normalized(merchant), normalized(reference)]);

String identity(
  Rows matches,
  String hash,
  String? key,
  String? ref,
  String? time,
  String? reason,
) {
  if (matches.isEmpty) return hash;
  final same = key != null && matches.any((m) => m['invoice_key'] == key);
  final inv = normalized(ref), t = canonicalTime(time);
  final distinctRef =
      inv.isNotEmpty && !matches.any((m) => normalized(m['invoice_id']) == inv);
  final distinctTime =
      t.isNotEmpty &&
      !matches.any((m) => canonicalTime(m['transaction_time']) == t);
  if (same || reason == null || !distinctRef && !distinctTime) {
    throw Duplicate(matches, same);
  }
  return digest([
    'resolved-v1',
    hash,
    distinctRef ? inv : '',
    distinctTime ? t : '',
  ]);
}

extension Totals on Iterable<Json> {
  int sum(String field) => fold<int>(0, (a, b) => a + (b[field] as int? ?? 0));
}
