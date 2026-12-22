import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pocketledger_mobile/data/ledger.dart';
import 'package:pocketledger_mobile/data/rules.dart';
import 'package:pocketledger_mobile/scanner/scanner.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('F1 F2 F17 F18 F23 Android offline pipeline and ledger restart', (
    tester,
  ) async {
    final dir = await (await getTemporaryDirectory()).createTemp('offline-');
    final dbPath = p.join(dir.path, 'verification.db');
    final dirs = <Directory>[];
    var ledger = await Ledger.open(path: dbPath);
    addTearDown(() async {
      await ledger.db.close();
      await deleteDatabase(dbPath);
      for (final d in dirs) {
        if (await d.exists()) await d.delete(recursive: true);
      }
      await dir.delete(recursive: true);
    });
    final id = await ledger.create('Semester 1', '2026-10-05', 10000, [
      {'category_name': 'Food', 'planned_sen': 70000},
    ], key: 'setup');
    final category =
        (await ledger.budget(id)).categories.first['category_id'] as int;
    const lines = [
      'CAMPUS CAFE',
      '28/10/2026',
      'ITEM   PRICE',
      'LUNCH   28.50',
      'TOTAL   28.50',
    ];
    final image = im.Image(width: 520, height: 640);
    im.fill(image, color: im.ColorRgb8(255, 255, 255));
    for (final (i, line) in lines.indexed) {
      im.drawString(
        image,
        line,
        font: im.arial48,
        x: 30,
        y: 40 + i * 100,
        color: im.ColorRgb8(0, 0, 0),
      );
    }
    final pdf = pw.Document();
    for (final group in [lines.take(4), lines.skip(4)]) {
      pdf.addPage(
        pw.Page(
          pageFormat: const PdfPageFormat(300, 430, marginAll: 24),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final label in group)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 16),
                  child: pw.Text(
                    label,
                    style: const pw.TextStyle(fontSize: 22),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    final report = <String, dynamic>{};
    for (final (ext, bytes) in [
      ('png', im.encodePng(image)),
      ('jpg', im.encodeJpg(image)),
      ('pdf', await pdf.save()),
    ]) {
      final file = await File(
        p.join(dir.path, 'receipt.$ext'),
      ).writeAsBytes(bytes);
      final timer = Stopwatch()..start();
      final doc = await scanFile(ledger, id, file.path, (_) {});
      final folder = await receiptDir(doc['file_path']);
      dirs.add(folder);
      final draft = jsonDecode(doc['draft_json']);
      report[ext] = {
        'elapsed_ms': timer.elapsedMilliseconds,
        'rss_bytes': ProcessInfo.currentRss,
        'pass': draft['extractor_meta']['pass_used'],
        'total': draft['summary']['total_sen'],
      };
      binding.reportData = report;
      expect(draft['extractor_meta']['onnx_applied'], true);
      expect(draft['header']['company_name'], isNotEmpty);
      expect(draft['summary']['total_sen'], 2850);
      expect(doc['page_count'], ext == 'pdf' ? 2 : 1);
      expect(
        (await ledger.budget(id, asOf: '2026-10-28')).spent,
        ext == 'png' ? 0 : 2850,
      );
      for (var i = 1; i <= doc['page_count']; i++) {
        expect(
          await File(p.join(folder.path, '$i-original.png')).exists(),
          isTrue,
        );
      }
      if (ext == 'png') {
        draft['total_only_confirmed'] = true;
        await ledger.purchase(
          id,
          category,
          'Campus Cafe',
          '2026-10-28',
          2850,
          receiptId: doc['receipt_id'],
          revision: 1,
          key: 'confirmed',
          review: draft,
        );
        expect(
          (await scanFile(ledger, id, file.path, (_) {}))['status'],
          'confirmed',
        );
      }
    }
    await expectLater(
      ledger.purchase(
        id,
        category,
        'Campus Cafe',
        '2026-10-28',
        2850,
        key: 'repeat',
      ),
      throwsA(isA<Duplicate>()),
    );
    final aid = await ledger.fund(
      id,
      'PTPTN',
      'PTPTN',
      200000,
      key: 'expected',
    );
    await ledger.receive(aid, 50000, '2026-10-28', key: 'payment');
    await ledger.purchase(
      id,
      category,
      'Stall',
      '2026-11-16',
      750,
      key: 'stall',
    );
    await ledger.db.close();
    ledger = await Ledger.open(path: dbPath);
    final budget = await ledger.budget(id, asOf: '2026-11-16');
    expect(budget.available, 56400);
    expect(budget.pending, 150000);
    expect(budget.filter(w: 7).sum('total_sen'), 750);
    expect(budget.drafts, hasLength(2));
    for (final d in dirs) {
      expect(await File(p.join(d.path, 'original')).exists(), isTrue);
    }
  });
}
