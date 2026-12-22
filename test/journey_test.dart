import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketledger_mobile/ui/app.dart';
import 'package:pocketledger_mobile/data/rules.dart';
import 'fixture.dart';

void main() {
  final capture = Platform.environment['POCKETLEDGER_PREVIEWS'] == '1';
  final key = GlobalKey();
  late Fixture fixture;
  setUp(() async {
    fixture = Fixture();
    await fixture.seed(firstDay: plus(today(), -78));
    await fixture.draft();
    if (capture) {
      final dir = Platform.environment['FLUTTER_ROOT']!;
      final fonts = '$dir/bin/cache/artifacts/material_fonts';
      for (final (name, files) in [
        (
          'Roboto',
          ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf'],
        ),
        ('MaterialIcons', ['materialicons-regular.otf']),
      ]) {
        final loader = FontLoader(name);
        for (final file in files) {
          loader.addFont(
            Future.value(
              ByteData.sublistView(File('$fonts/$file').readAsBytesSync()),
            ),
          );
        }
        await loader.load();
      }
    }
  });
  tearDown(() async => fixture.close());
  Future<void> shot(WidgetTester t, String name) async {
    if (!capture) return;
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject() as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.5);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await Directory('build/previews').create(recursive: true);
      await File(
        'build/previews/$name.png',
      ).writeAsBytes(png!.buffer.asUint8List());
      image.dispose();
    });
  }

  testWidgets(
    'App launch, manual entry, commit, saved detail and funding sheet',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      Future<void> waitFor(Finder finder) async {
        for (var i = 0; i < 60 && finder.evaluate().isEmpty; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
          await t.pump(const Duration(milliseconds: 50));
        }
        expect(finder, findsWidgets);
        await t.pumpAndSettle();
      }

      Future<void> tap(String label) async {
        final target = find.text(label).first;
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        await t.pumpAndSettle();
      }

      await t.pumpWidget(
        RepaintBoundary(key: key, child: PocketLedger(fixture.ledger)),
      );
      await waitFor(find.text('Available now'));
      await shot(t, 'home');
      await tap('Scan');
      await shot(t, 'scan');
      await t.pageBack();
      await t.pumpAndSettle();
      await tap('Manual');
      expect(find.text('Add manually'), findsOneWidget);
      await shot(t, 'manual');
      await t.enterText(find.byType(TextFormField).first, 'Nasi Kerabu');
      await t.enterText(find.byType(TextFormField).at(1), '7.50');
      await t.tap(find.byType(DropdownButtonFormField<int>));
      await t.pumpAndSettle();
      await t.tap(find.text('Food').last);
      await t.pumpAndSettle();
      await tap('Save expense');
      await waitFor(find.text('RM942.50'));
      await tap('Expenses');
      await shot(t, 'expenses');
      await tap('Nasi Kerabu');
      expect(find.text('Purchase'), findsOneWidget);
      await tap('Close');
      await tap('Funding');
      await shot(t, 'funding');
      await tap('Mark received');
      expect(find.text('Still pending'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).first, '500.00');
      await tap('Save');
      await waitFor(find.text('RM1,442.50'));
      await tap('Budget');
      await shot(t, 'budget');
      await tap('Home');
      await tap('Awaiting review');
      await shot(t, 'review');
      expect(find.text('Item category · Suggested'), findsOneWidget);
      if (capture) {
        await t.ensureVisible(find.text('Items (1)'));
        await shot(t, 'item');
        await t.ensureVisible(find.byType(TextFormField).first);
        await t.pumpAndSettle();
      }
      await t.enterText(find.byType(TextFormField).first, 'Campus Bakery');
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await tap('Finish later');
      await waitFor(find.text('Awaiting review'));
      expect(find.text('Campus Bakery'), findsWidgets);
      await tap('Awaiting review');
      expect(find.text('Campus Bakery'), findsOneWidget);
      expect(find.text('Review'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
