import 'dart:convert';
import 'dart:io';
import 'package:pocketledger_mobile/data/ledger.dart';
import 'package:pocketledger_mobile/data/rules.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const day = '2026-10-28', start = '2026-10-05', end = '2027-01-10';
Json review({int? total = 2850}) => {
  'header': {'date': day, 'company_name': 'Campus Cafe'},
  'summary': {'total_sen': total},
  'items': [
    {
      'description': 'Lunch',
      'quantity': '1',
      'unit_price_sen': 2850,
      'line_total_sen': 2850,
    },
  ],
  'page_count': 1,
  'raw_rows': ['Campus Cafe', 'Lunch 28.50', 'TOTAL 28.50'],
};

class Fixture {
  late Ledger ledger;
  late int term, food, bus, aid;
  final dir = Directory.systemTemp.createTempSync('pocket-test');
  String get dbPath => '${dir.path}/test.db';
  Future<void> open() async {
    sqfliteFfiInit();
    ledger = await Ledger.open(factory: databaseFactoryFfi, path: dbPath);
  }

  Future<void> seed({String firstDay = start}) async {
    await open();
    term = await ledger.create('Semester 1', firstDay, 10000, [
      {'category_name': 'Food', 'planned_sen': 70000},
      {'category_name': 'Transport', 'planned_sen': 70000},
    ], key: 'term');
    final categories = (await ledger.budget(term)).categories;
    food = categories.first['category_id'];
    bus = categories.last['category_id'];
    await ledger.fund(
      term,
      'Scholarship',
      'Scholarship',
      120000,
      received: firstDay,
      key: 'scholarship',
    );
    aid = await ledger.fund(
      term,
      'PTPTN',
      'PTPTN',
      200000,
      expected: day,
      key: 'pending',
    );
    await ledger.purchase(
      term,
      food,
      'Food Court',
      firstDay,
      20000,
      key: 'food',
    );
    await ledger.purchase(term, bus, 'Bus', firstDay, 15000, key: 'bus');
  }

  Future<Budget> read([String date = day]) => ledger.budget(term, asOf: date);
  Future<Json> draft([String hash = 'sample']) => ledger.register(
    term,
    hash,
    requestId(),
    'test.png',
    'image/png',
    review(total: null),
    {},
  );
  Future<int> confirm(
    Json d, {
    String key = 'save',
    int value = 2850,
    Json? checked,
  }) => ledger.purchase(
    term,
    food,
    'Campus Cafe',
    day,
    value,
    receiptId: d['receipt_id'],
    revision: d['draft_revision'],
    review: checked ?? review(),
    key: key,
  );
  Future<void> close() async {
    await ledger.db.close();
    await dir.delete(recursive: true);
  }
}

Rows references() =>
    (jsonDecode(File('test/reference.json').readAsStringSync()) as List)
        .cast<Json>();
