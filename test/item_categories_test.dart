import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketledger_mobile/data/allocations.dart';
import 'package:pocketledger_mobile/data/rules.dart';
import 'fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Only suggest an unambiguous category in the current plan', () {
    const plan = {
      1: 'Food',
      2: 'Transport',
      3: 'Academic',
      4: 'Mobile & Data',
      5: 'Personal',
    };
    expect(suggestCategory('NASI LEMAK 2x', plan), 1);
    expect(suggestCategory('Rapid KL', plan), 2);
    expect(suggestCategory('BUKU LATIHAN', plan), 3);
    expect(suggestCategory('Mobile data 5GB', plan), 4);
    expect(suggestCategory('Toothpaste 100g', plan), 5);
    expect(suggestCategory('PEN & MILK', plan), isNull);
    expect(suggestCategory('UNLISTED 2392', plan), isNull);
    expect(suggestCategory('Milk', {1: 'Food', 2: 'Groceries'}), isNull);
    expect(suggestCategory('Taxi', {1: 'Food'}), isNull);
  });

  Json line(int id, int? price) => {
    'category_id': id,
    'line_total_sen': price,
    'quantity': '1',
    'description': 'Product',
  };
  test(
    'Exact sen even for adjustments, ties, discounts and reordered rows',
    () {
      final lines = [line(1, 110), line(1, -10), line(2, 100), line(3, 100)];
      expect(allocateReceipt(lines, 302, 1), {1: 101, 2: 101, 3: 100});
      expect(allocateReceipt(lines.reversed.toList(), 302, 1), {
        1: 101,
        2: 101,
        3: 100,
      });
      for (var total = 1; total < 500; total++) {
        expect(
          allocateReceipt(lines, total, 1).values.reduce((a, b) => a + b),
          total,
        );
      }
      expect(allocateReceipt([], 302, 1), {1: 302});
      expect(
        () => allocateReceipt([line(1, -1), line(2, 5)], 4, 1),
        throwsA(isA<Problem>()),
      );
    },
  );

  group('Item category ledger', () {
    late Fixture f;
    setUp(() async {
      f = Fixture();
      await f.seed();
    });
    tearDown(() => f.close());
    test('F5 F9 F20 category filters, retry and edit keep one debit', () async {
      final draft = await f.draft();
      final checked = review(
        total: 3180,
      )..['items'] = [line(f.food, 1600), line(f.bus, 1000), line(f.food, 400)];
      checked['summary']['tax_sen'] = 180;
      final id = await f.confirm(draft, value: 3180, checked: checked);
      expect(await f.confirm(draft, value: 3180, checked: checked), id);
      await f.ledger.db.close();
      await f.open();
      final b = await f.read();
      expect(b.available, 91820);
      expect(b.spent, 38180);
      expect(b.toDate(f.food).sum('total_sen'), 22120);
      expect(b.toDate(f.bus).sum('total_sen'), 16060);
      expect(b.filter(w: 4).single['total_sen'], 3180);
      final share = b.filter(w: 4, category: f.bus).single;
      expect(share['total_sen'], 1060);
      expect(share['purchase']['total_sen'], 3180);
      final original = await f.ledger.purchaseDetails(id);
      expect(original['category_name'], 'Food + Transport');
      final confirmed = jsonDecode(
        (await f.ledger.receipt(draft['receipt_id']))['confirmed_json'],
      );
      expect(confirmed['items'][1]['category_id'], f.bus);
      confirmed['items'][1]['category_id'] = f.food;
      await f.ledger.purchase(
        f.term,
        f.food,
        'Campus Cafe',
        day,
        3180,
        key: 'edit',
        edit: id,
        revision: original['revision'],
        review: confirmed,
      );
      final after = await f.read();
      expect(after.available, 91820);
      expect(after.filter(w: 4, category: f.bus), isEmpty);
      expect(after.filter(w: 4, category: f.food).single['total_sen'], 3180);
      expect(after.expenses, hasLength(3));
    });
    test(
      'Unknown category and missing prices block split atomically',
      () async {
        final draft = await f.draft();
        for (final lines in [
          [line(f.food, 1850), line(9999, 1000)],
          [line(f.food, 1850), line(f.bus, null)],
        ]) {
          await expectLater(
            f.confirm(draft, checked: review()..['items'] = lines),
            throwsA(isA<Problem>()),
          );
          expect((await f.read()).drafts, hasLength(1));
          expect((await f.read()).available, 95000);
        }
      },
    );
    test(
      'Upgrade an existing v1 ledger preserves old categories and balance',
      () async {
        final db = f.ledger.db;
        await db.execute('DROP TABLE expense_allocation');
        await db.execute('DROP INDEX idx_transaction_semester');
        await db.execute('PRAGMA user_version = 1');
        await db.close();
        await f.open();
        final b = await f.read();
        expect(b.available, 95000);
        expect(b.toDate(f.food).sum('total_sen'), 20000);
        expect(b.toDate(f.bus).sum('total_sen'), 15000);
        expect(await f.ledger.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      },
    );
  });
}
