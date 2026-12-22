import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:pocketledger_mobile/data/ledger.dart';
import 'package:pocketledger_mobile/data/rules.dart';
import 'package:pocketledger_mobile/scanner/audit.dart';
import 'package:pocketledger_mobile/scanner/layout.dart';
import 'package:pocketledger_mobile/scanner/preprocessing.dart';
import 'package:pocketledger_mobile/scanner/scanner.dart';
import 'fixture.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' show databaseFactoryFfi;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Fixture f;
  late Ledger l;
  final invalid = throwsA(isA<Problem>()),
      duplicate = throwsA(isA<Duplicate>());
  setUp(() async {
    f = Fixture();
    await f.seed();
    l = f.ledger;
  });
  tearDown(() async => f.close());

  test(
    'F1 JPG and PNG decoding, recognized rows to drafts, no debit',
    () async {
      final image = im.Image(width: 256, height: 480);
      im.fill(image, color: im.ColorRgb8(255, 255, 255));
      im.drawString(
        image,
        'CAFE 28.50',
        font: im.arial24,
        x: 5,
        y: 10,
        color: im.ColorRgb8(0, 0, 0),
      );
      final boxes = (references().first['boxes'] as List).cast<Json>();
      for (final bytes in [im.encodeJpg(image), im.encodePng(image)]) {
        final type = mediaType(bytes);
        final page = decode(bytes);
        expect(scaled(page, 120).height, 120);
        final gray = page.convert(numChannels: 1);
        expect(sharpness(gray), greaterThan(0));
        expect(enhanced(gray).width, 256);
        expect(enhanced(gray, faded: true).width, 256);
        final draft = parseRows(rowsFromBoxes(boxes, 1));
        expect(draft['summary']['total_sen'], 2850);
        expect(draft['items'], hasLength(2));
        await l.register(
          f.term,
          sha256.convert(bytes).toString(),
          requestId(),
          'receipt',
          type,
          draft,
          {'boxes': boxes},
        );
      }
      expect((await f.read()).drafts, hasLength(2));
      expect((await f.read()).available, 95000);
    },
  );
  test('F2 ordered PDF page results form a single draft', () async {
    expect(
      mediaType(Uint8List.fromList('%PDF-1.7'.codeUnits)),
      'application/pdf',
    );
    final boxes = (references().first['boxes'] as List).cast<Json>();
    final rows = [
      ...rowsFromBoxes(boxes.take(7).toList(), 1),
      ...rowsFromBoxes(boxes.skip(7).toList(), 2),
    ];
    final d = parseRows(rows)..['page_count'] = 2;
    expect(d['summary']['total_sen'], 2850);
    expect(d['items'], hasLength(2));
    final r = await l.register(
      f.term,
      'pdf',
      requestId(),
      'receipt.pdf',
      'application/pdf',
      d,
      {'rows': rows},
    );
    expect(r['page_count'], 2);
    expect((await f.read()).drafts, hasLength(1));
  });
  test('F3 malformed and oversize rejected before writes', () async {
    final file = File('${f.dir.path}/bad');
    await file.writeAsString('bad file');
    await expectLater(inspectFile(file.path), invalid);
    expect(
      () => decode(Uint8List.fromList([255, 216, 255])),
      throwsA(anything),
    );
    expect(() => mediaType(Uint8List(maxBytes + 1)), invalid);
    expect(() => checkPixels(5001, 5000), invalid);
    expect((await f.read()).drafts, isEmpty);
    expect((await f.read()).available, 95000);
  });
  test('F4 blur and missing amount require manual correction', () async {
    final d = review(total: null)
      ..['blur_score'] = sharpness(
        im.Image(width: 50, height: 100, numChannels: 1),
      );
    expect(audit(d)['flags'], containsAll(['blur', 'missing_total']));
    expect(
      audit(d)['field_warnings']['total_rm'],
      'Enter the total printed on the receipt.',
    );
    expect(d['summary']['total_sen'], isNull);
    d['items'] = [];
    await expectLater(f.confirm(await f.draft(), checked: d), invalid);
  });
  test('F5 corrected amount, date, audit and financial example', () async {
    final doc = await f.draft();
    final wrong = review(total: 650)..['header'] = {'date': '2026-01-01'};
    final id = await f.confirm(doc, checked: wrong);
    final b = await f.read();
    expect(b.available, 92150);
    expect(b.planned - b.spent, 102150);
    expect(70000 - b.toDate(f.food).sum('total_sen'), 47150);
    expect(
      b.expenses.firstWhere((t) => t['transaction_id'] == id)['duplicate_hash'],
      fingerprint('Campus Cafe', day, 2850),
    );
    final finalDraft = jsonDecode(
      (await l.receipt(doc['receipt_id']))['confirmed_json'],
    );
    expect(finalDraft['audit']['math_passed'], true);
    expect(finalDraft['header']['date'], day);
    await l.receive(f.aid, 50000, day, key: 'pay');
    expect((await f.read()).available, 142150);
  });
  test('F6 exact file opens one existing document and expense', () async {
    final file = await File(
      '${f.dir.path}/source',
    ).writeAsBytes(im.encodePng(im.Image(width: 10, height: 10)));
    final hash = (await inspectFile(file.path)).$3;
    final doc = await f.draft(hash);
    expect(
      (await scanFile(l, f.term, file.path, (_) {}))['receipt_id'],
      doc['receipt_id'],
    );
    await f.confirm(doc);
    expect(
      (await scanFile(l, f.term, file.path, (_) {}))['status'],
      'confirmed',
    );
    expect(await l.db.query(receiptTable), hasLength(1));
    expect((await f.read()).expenses, hasLength(3));
  });
  test('F7 re-encoded and manually entered matches are blocked', () async {
    await f.confirm(await f.draft());
    await expectLater(
      f.confirm(await f.draft('retake'), key: 'other'),
      duplicate,
    );
    await expectLater(
      l.purchase(
        f.term,
        f.food,
        '  CAMPUS   Ｃafe ',
        day,
        2850,
        key: 'other manual',
      ),
      duplicate,
    );
  });
  test('F8 distinct reference and explicit reason required', () async {
    Future<int> lunch(String ref, String key, [String? why]) => l.purchase(
      f.term,
      f.food,
      'Stall',
      day,
      750,
      key: key,
      reference: ref,
      reason: why,
    );
    await lunch('INV1', 'a');
    await expectLater(lunch('INV2', 'b'), duplicate);
    await lunch('INV2', 'b', 'Dinner');
    await expectLater(lunch('inv2', 'c', 'again'), duplicate);
    expect((await f.read()).available, 93500);
  });
  test('F9 simultaneous saves and interrupted retries debit once', () async {
    final d = await f.draft();
    final results = await Future.wait([f.confirm(d), f.confirm(d)]);
    expect(results.toSet(), hasLength(1));
    await expectLater(f.confirm(d, key: 'conflict'), invalid);
    await expectLater(f.confirm(d, value: 3000), invalid);
    expect((await f.read()).available, 92150);
  });
  test('F10 pending aid excluded', () async {
    await l.fund(f.term, 'Zakat', 'Expected', 50000, key: 'expected');
    final b = await f.read();
    expect(b.pending, 250000);
    expect(b.available, 95000);
  });
  test('F11 full receipt resubmission', () async {
    for (var i = 0; i < 2; i++) {
      await l.receive(f.aid, 200000, day, key: 'receive');
    }
    expect((await f.read()).available, 295000);
    expect((await f.read()).pending, 0);
  });
  test('F12 partial payment, retry and competing requests', () async {
    for (var i = 0; i < 2; i++) {
      await l.receive(f.aid, 50000, day, key: 'receive');
    }
    final b = await f.read();
    expect(b.available, 145000);
    expect(b.pending, 150000);
    expect(b.funding, hasLength(3));
    Future<bool> race(String key) async {
      try {
        await l.receive(f.aid, 150000, day, key: key);
        return true;
      } on Problem {
        return false;
      }
    }

    expect(
      (await Future.wait([race('1'), race('2')])).where((x) => x),
      hasLength(1),
    );
    expect((await f.read()).available, 295000);
  });
  test('F13 inclusive boundaries and exact split', () async {
    for (final d in ['2026-10-04', '2027-01-11']) {
      await expectLater(
        l.purchase(f.term, f.food, 'Outside', d, 100, key: d),
        invalid,
      );
    }
    for (final d in [start, end]) {
      await l.purchase(f.term, f.food, 'Inside', d, 100, key: d);
    }
    expect(week(start, start), 1);
    expect(week(start, end), 14);
    final plan = List.generate(14, (i) => allocation(10000, i + 1));
    expect(plan.take(4), everyElement(715));
    expect(plan.skip(4), everyElement(714));
    expect(plan.reduce((a, b) => a + b), 10000);
    expect((await f.read()).available, 94900);
  });
  test('F14 manual lunch updates Food', () async {
    await l.purchase(f.term, f.food, 'Stall', day, 750, key: 'manual');
    final b = await f.read();
    expect(b.available, 94250);
    expect(b.toDate(f.food).sum('total_sen'), 20750);
    expect(b.expenses.first['receipt_id'], isNull);
  });
  test('F15 cash shortfall and overspend', () async {
    await l.purchase(f.term, f.food, 'Meal', day, 100000, key: 'huge');
    final b = await f.read();
    expect(b.available, -5000);
    expect(
      remaining(70000 - b.toDate(f.food).sum('total_sen')),
      'RM500.00 over plan',
    );
    final next = await l.create(
      'Next',
      '2027-01-11',
      0,
      [],
      previous: f.term,
      key: 'close',
    );
    expect((await l.budget(next)).opening, 0);
  });
  test('F16 close once, preserve plans and history', () async {
    await l.purchase(f.term, f.food, 'Meal', day, 85000, key: 'meal');
    Future<int> close(String key) =>
        l.create('Next', '2027-01-11', 0, [], previous: f.term, key: key);
    final next = await close('x');
    expect(await close('x'), next);
    await expectLater(close('y'), invalid);
    expect((await l.budget(next)).opening, 10000);
    expect((await l.budget(next)).planned, 140000);
    expect((await f.read()).closed, true);
    expect((await l.terms()).length, 2);
  });
  test('F17 database reopen and backup restore', () async {
    final doc = await f.draft();
    await l.draftChange(doc['receipt_id'], 1, review());
    await expectLater(l.draftChange(doc['receipt_id'], 1, null), invalid);
    await l.db.close();
    final backup = await File(f.dbPath).copy('${f.dir.path}/restored.db');
    await f.open();
    final restored = await Ledger.open(
      factory: databaseFactoryFfi,
      path: backup.path,
    );
    final b = await restored.budget(f.term, asOf: day);
    expect(b.available, 95000);
    expect(b.drafts.single['draft_revision'], 2);
    expect(b.expenses, hasLength(2));
    expect(b.pending, 200000);
    expect((await f.read()).planned, b.planned);
    await restored.db.close();
  });
  test('F18 offline bundle integrity and release manifest contract', () async {
    final data = await rootBundle.load('assets/models/receipt_hybrid_v2.onnx');
    expect(
      sha256.convert(data.buffer.asUint8List()).toString(),
      '73db48b9e0407ce3e99f5698abb87d532ca9f5dd77141f193e36713f9faadd90',
    );
    final calibration = await rootBundle.load(
      'assets/models/calibration_v2.json',
    );
    expect(
      sha256.convert(calibration.buffer.asUint8List()).toString(),
      '6209f7c4116a4a3ff11fd442fea5eba11f366f1bdf0400d3941f5293222214aa',
    );
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('android.permission.INTERNET" tools:node="remove"'),
    );
  });
  test('F19 holiday counted in week 7', () async {
    await l.purchase(f.term, f.food, 'Break', '2026-11-16', 750, key: 'break');
    final b = await f.read('2026-11-23');
    expect(b.current, 8);
    expect(b.filter(w: 7).sum('total_sen'), 750);
    expect(b.end, end);
  });
  test('F20 edit receipt and retry, preserve evidence', () async {
    final d = await f.draft(), id = await f.confirm(d);
    expect((await f.read()).available, 92150);
    for (var i = 0; i < 2; i++) {
      await l.purchase(
        f.term,
        f.food,
        'Campus Cafe',
        day,
        2650,
        key: 'fix',
        edit: id,
        revision: 1,
        review: review()..['total_only_confirmed'] = true,
      );
    }
    final b = await f.read();
    expect(b.available, 92350);
    expect(b.expenses.first['revision'], 2);
    expect(b.expenses.first['receipt_id'], d['receipt_id']);
    expect((await l.receipt(d['receipt_id']))['file_hash'], 'sample');
  });
  test('F21 move week and category, reject stale and closed edits', () async {
    final id = await l.purchase(f.term, f.food, 'Tea', day, 1000, key: 'tea');
    Future<int> move(String key, int rev) => l.purchase(
      f.term,
      f.bus,
      'Tea',
      '2026-11-16',
      1000,
      key: key,
      edit: id,
      revision: rev,
    );
    await move('move', 1);
    await expectLater(move('stale', 1), invalid);
    final b = await f.read(end);
    expect(b.filter(w: 4, category: f.food), isEmpty);
    expect(b.filter(w: 7, category: f.bus).sum('total_sen'), 1000);
    expect(b.spent, 36000);
    await l.create('Next', '2027-01-11', 0, [], previous: f.term, key: 'close');
    await expectLater(move('closed', 2), invalid);
  });
  test(
    'F22 distinct time and edit recheck against all other purchases',
    () async {
      final id = await l.purchase(
        f.term,
        f.food,
        'Meal',
        day,
        750,
        key: 'm1',
        time: '12:30',
      );
      await expectLater(
        l.purchase(
          f.term,
          f.food,
          'Meal',
          day,
          750,
          key: 'm2',
          time: '12:30:00',
          reason: 'second',
        ),
        duplicate,
      );
      await l.purchase(
        f.term,
        f.food,
        'Meal',
        day,
        750,
        key: 'm2',
        time: '18:30',
        reason: 'Dinner',
      );
      await expectLater(
        l.purchase(
          f.term,
          f.food,
          'Meal',
          day,
          750,
          key: 'edit',
          edit: id,
          revision: 1,
          time: '18:30',
          reason: 'Dinner',
        ),
        duplicate,
      );
      expect((await f.read()).filter(w: 4).sum('total_sen'), 1500);
    },
  );
  test('F23 host journey rehearsal with local files and restart', () async {
    final bytes = im.encodeJpg(im.Image(width: 100, height: 120));
    final file = await File('${f.dir.path}/original').writeAsBytes(bytes);
    final (_, _, hash) = await Isolate.run(() => inspectFile(file.path));
    final d = await f.draft(hash);
    await f.confirm(d);
    expect(
      (await scanFile(l, f.term, file.path, (_) {}))['status'],
      'confirmed',
    );
    await l.receive(f.aid, 50000, day, key: 'aid');
    await l.db.close();
    await f.open();
    expect((await f.read()).available, 142150);
    expect((await f.ledger.byHash(hash))!['status'], 'confirmed');
    expect(await file.readAsBytes(), bytes);
  });
  test(
    'Failed insert rolls back receipt, rejects wrong category and invoice reuse',
    () async {
      final d = await f.draft();
      await l.db.execute(
        "CREATE TRIGGER fail_insert BEFORE INSERT ON expense_transaction BEGIN SELECT RAISE(ABORT,'failure'); END",
      );
      await expectLater(f.confirm(d), throwsA(anything));
      expect((await f.read()).drafts, hasLength(1));
      expect((await f.read()).available, 95000);
      await l.db.execute('DROP TRIGGER fail_insert');
      await f.confirm(d);
      final other = await l.create('Other', '2027-01-11', 0, [
        {'category_name': 'Music', 'planned_sen': 0},
      ], key: 'other');
      await expectLater(
        l.purchase(other, f.food, 'Stall', '2027-01-11', 100, key: 'wrong'),
        invalid,
      );
      await expectLater(
        l.purchase(
          f.term,
          f.food,
          'Stall',
          day,
          100,
          key: 'missing',
          receiptId: 999,
          revision: 1,
        ),
        invalid,
      );
      for (final shop in ['A', 'B']) {
        await l.purchase(
          f.term,
          f.food,
          shop,
          day,
          250,
          key: shop,
          reference: 'ABC',
        );
      }
      await expectLater(
        l.purchase(
          f.term,
          f.food,
          'A',
          day,
          450,
          key: 'copy',
          reference: 'abc',
          time: '14:00',
          reason: 'test',
        ),
        duplicate,
      );
    },
  );
  test(
    'F7 merchant and reference use Unicode normalization and full case folding',
    () {
      expect(
        fingerprint('  ＣＡＦÉ\u0085Straße', day, 2850),
        fingerprint('cafe\u0301 STRASSE', day, 2850),
      );
      expect(invoiceKey('İ', 'ᾈ-Σ'), invoiceKey('i\u0307', 'ἀι-ς'));
      expect(invoiceKey('İ', 'A'), isNot(invoiceKey('I', 'A')));
    },
  );
  test('strict money, date, audit and overlapping dates', () async {
    expect(sen('RM 1,421.50'), 142150);
    for (final bad in ['NaN', '1.234', '-2', '0', '2e5', '12,34']) {
      expect(() => sen(bad), invalid);
    }
    expect(() => date('2026-02-29'), invalid);
    final d = review()
      ..['summary'] = {
        'subtotal_sen': 2700,
        'rounding_sen': -5,
        'tax_sen': 20,
        'tax_inclusive': true,
        'discount_sen': -100,
        'service_sen': 50,
        'total_sen': 2795,
        'cash_paid_sen': 3000,
        'change_sen': 205,
      };
    expect(audit(d)['math_passed'], true);
    expect(audit(d)['subtotal_mismatch'], true);
    expect(audit(d)['cash_check'], true);
    await expectLater(l.create('Overlap', end, 0, [], key: 'overlap'), invalid);
  });
}
