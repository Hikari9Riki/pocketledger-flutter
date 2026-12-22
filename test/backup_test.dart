import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketledger_mobile/data/backup.dart';
import 'package:pocketledger_mobile/data/ledger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'F17 closed ZIP backup restores linked original and confirmed total',
    () async {
      final fixture = Fixture();
      await fixture.seed();
      addTearDown(fixture.close);
      final root = fixture.dir.path;
      final bytes = [1, 7, 2, 9, 0, 7], hash = sha256.convert(bytes).toString();
      final doc = await fixture.draft(hash);
      final id = await fixture.confirm(doc);
      final originals = Directory('$root/receipts');
      final folder = await Directory(
        '${originals.path}/${doc['file_path']}',
      ).create(recursive: true);
      await File('${folder.path}/original').writeAsBytes(bytes);
      await fixture.ledger.db.close();
      final zip = File('$root/ledger.zip'),
          target = Directory('$root/recovered');
      await LocalBackup.save(File(fixture.dbPath), originals, zip);
      await LocalBackup.restore(zip, target);
      await fixture.open();
      final restored = await Ledger.open(
        factory: databaseFactoryFfi,
        path: '${target.path}/ledger.db',
      );
      try {
        final b = await restored.budget(fixture.term, asOf: day);
        expect(b.available, 92150);
        final linked = await restored.receipt(
          b.expenses.firstWhere((t) => t['transaction_id'] == id)['receipt_id'],
        );
        final original = File(
          '${target.path}/receipts/${linked['file_path']}/original',
        );
        expect(
          sha256.convert(await original.readAsBytes()).toString(),
          linked['file_hash'],
        );
        expect(await restored.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      } finally {
        await restored.db.close();
      }
    },
  );
}
