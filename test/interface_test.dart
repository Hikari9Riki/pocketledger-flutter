import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pocketledger_mobile/ui/app.dart';
import 'package:pocketledger_mobile/scanner/scanner.dart';
import 'package:pocketledger_mobile/data/rules.dart';
import 'fixture.dart';

void main() {
  late Fixture f;
  late Session session;
  late Json doc;
  setUp(() async {
    f = Fixture();
    await f.seed();
    doc = {...await f.draft(), 'page_count': 2};
    session = Session(f.ledger);
    await session.load();
  });
  tearDown(() async {
    await f.close();
  });
  Future<void> size(WidgetTester t, double width) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 850);
    addTearDown(t.view.reset);
  }

  Widget app(Widget child, {double scale = 1}) => MaterialApp(
    home: Builder(
      builder: (c) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child,
      ),
    ),
  );
  for (final width in [320, 360, 390, 430, 600, 840, 1280]) {
    testWidgets(
      'F24 Home, expenses, funding, budget at $width dp and 200% text',
      (t) async {
        await size(t, width.toDouble());
        for (final scale in [1.0, 2.0]) {
          await t.pumpWidget(app(Shell(session), scale: scale));
          await t.pumpAndSettle();
          for (var i = 0; i < 4; i++) {
            session.change(i);
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
            if (i == 0) {
              expect(find.text('RM950.00'), findsWidgets);
              expect(
                find.byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is SpendingPainter,
                ),
                findsOneWidget,
              );
            }
          }
          expect(
            find.byType(NavigationRail),
            width >= 840 ? findsOneWidget : findsNothing,
          );
        }
      },
    );
  }
  testWidgets('F24 week and category strips persist during 150 ms row change', (
    t,
  ) async {
    await size(t, 360);
    session.change(1);
    await t.pumpWidget(app(Shell(session)));
    await t.pumpAndSettle();
    final strip = find.byKey(const Key('weeks'));
    final list = find.descendant(of: strip, matching: find.byType(ListView));
    final controller = t.widget<ListView>(list).controller!;
    await t.drag(list, const Offset(-1600, 0));
    await t.pumpAndSettle();
    expect(controller.offset, greaterThan(500));
    await t.tap(find.descendant(of: strip, matching: find.text('W14')));
    await t.pump();
    expect(session.w, 14);
    expect(
      t
          .widgetList<AnimatedSwitcher>(find.byType(AnimatedSwitcher))
          .any((w) => w.duration.inMilliseconds == 150),
      isTrue,
    );
    await t.pumpAndSettle();
    final previous = controller.offset;
    await t.tap(
      find.descendant(
        of: find.byKey(const Key('categories')),
        matching: find.text('Food'),
      ),
    );
    await t.pumpAndSettle();
    expect(session.cat, f.food);
    expect(controller.offset, previous);
    expect(t.widget<ListView>(list).controller, same(controller));
    expect(find.text('No matching purchases.'), findsOneWidget);
  });
  for (final button in ['Take photo', 'Choose photo']) {
    testWidgets('F4 $button offers retry and reopens the chosen source', (
      t,
    ) async {
      await size(t, 360);
      int camera = 0, gallery = 0;
      await t.pumpWidget(
        app(
          Scan(
            session,
            camera: () async => ++camera == 1 ? 'camera.jpg' : null,
            gallery: () async => ++gallery == 1 ? 'gallery.png' : null,
            scan: (_, _, image, progress, {onBlur}) async {
              throw ScanInterrupted(await onBlur!());
            },
          ),
        ),
      );
      await t.tap(find.text(button));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('Photo looks blurry'), findsOneWidget);
      expect(find.textContaining('miss items'), findsOneWidget);
      expect(find.text('Use this photo'), findsOneWidget);
      final take = button == 'Take photo';
      await t.tap(find.text(take ? 'Retake photo' : 'Choose another photo'));
      await t.pumpAndSettle();
      expect(take ? camera : gallery, 2);
      expect(find.text('Photo looks blurry'), findsNothing);
      expect(find.text('Take photo'), findsOneWidget);
    });
    testWidgets(
      'F1 $button does not blame the camera for a processing failure',
      (t) async {
        await size(t, 360);
        String? received;
        await t.pumpWidget(
          app(
            Scan(
              session,
              camera: () async => 'camera.jpg',
              gallery: () async => 'gallery.png',
              scan: (_, _, image, progress, {onBlur}) async {
                received = image;
                progress('Reading receipt');
                throw PlatformException(code: 'processing');
              },
            ),
          ),
        );
        await t.tap(find.text(button));
        await t.pumpAndSettle();
        expect(received, button == 'Take photo' ? 'camera.jpg' : 'gallery.png');
        expect(find.textContaining('Camera unavailable'), findsNothing);
        expect(
          find.textContaining('Could not open this receipt'),
          findsOneWidget,
        );
        expect(find.text('Enter manually'), findsOneWidget);
      },
    );
  }
  testWidgets(
    'F5 item suggestion is editable and manual choices survive renaming',
    (t) async {
      await size(t, 360);
      final data = review(total: 3000);
      data['items'][0]['line_total_sen'] = 2000;
      data['items'].add({
        'description': 'Bus fare',
        'quantity': '1',
        'line_total_sen': 1000,
      });
      await t.pumpWidget(
        app(
          Review(
            session,
            document: {...doc, 'confirmed_json': jsonEncode(data)},
            expense: {'revision': 1, 'total_sen': 3000},
          ),
        ),
      );
      await t.pumpAndSettle();
      final dropdowns = find.byType(DropdownButtonFormField<int>);
      expect(dropdowns, findsNWidgets(2));
      expect(find.text('Item category · Suggested'), findsNWidgets(2));
      expect(find.text('RM20.00'), findsOneWidget);
      expect(find.text('RM10.00'), findsOneWidget);
      await t.ensureVisible(dropdowns.first);
      await t.pumpAndSettle();
      await t.tap(dropdowns.first);
      await t.pumpAndSettle();
      await t.tap(find.text('Transport').last);
      await t.pumpAndSettle();
      expect(find.text('RM30.00'), findsNWidgets(2));
      await t.enterText(
        find.widgetWithText(TextFormField, 'Lunch'),
        'Nasi lemak',
      );
      await t.pump();
      expect(find.text('RM30.00'), findsNWidgets(2));
      expect(find.text('Item category · Suggested'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('F24 denied camera retains photo, PDF and manual choices', (
    t,
  ) async {
    await size(t, 360);
    await t.pumpWidget(
      app(
        Scan(
          session,
          camera: () async =>
              throw PlatformException(code: 'camera_access_denied'),
        ),
      ),
    );
    await t.tap(find.text('Take photo'));
    await t.pumpAndSettle();
    expect(find.textContaining('Camera unavailable'), findsOneWidget);
    for (final s in ['Choose photo', 'Choose file', 'Enter manually']) {
      expect(find.text(s), findsOneWidget);
    }
  });
  testWidgets(
    'F24 mid-review pause persists changes and resize preserves fields',
    (t) async {
      await size(t, 360);
      await t.pumpWidget(app(Review(session, document: doc)));
      await t.pumpAndSettle();
      await t.tap(find.text('View original'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Next page'));
      await t.tap(find.text('Enhanced'));
      await t.pumpAndSettle();
      expect(find.text('2 / 2'), findsOneWidget);
      final original = t.widget<Original>(find.byType(Original));
      original.evidence!.zoom.value = Matrix4.diagonal3Values(2, 2, 1);
      Navigator.pop(t.element(find.byType(Original)));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField).first, 'My Cafe');
      await t.pump();
      await t.runAsync(() async {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
        ]) {
          t.binding.handleAppLifecycleStateChanged(state);
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
        for (final state in [
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          t.binding.handleAppLifecycleStateChanged(state);
        }
      });
      await t.pumpAndSettle();
      t.view.physicalSize = const Size(980, 850);
      await t.pumpAndSettle();
      expect(find.text('My Cafe'), findsOneWidget);
      expect(find.byType(Original), findsOneWidget);
      await t.pumpWidget(app(Review(session, document: doc), scale: 2));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final saved = await t.runAsync(() => f.ledger.receipt(doc['receipt_id']));
      final snapshot = jsonDecode(saved!['draft_json']);
      expect(snapshot['items'][0]['category_id'], f.food);
      expect(snapshot['page'], 2);
      expect(snapshot['enhanced'], true);
      expect(snapshot['zoom'][0], 2.0);
      expect(snapshot['header']['company_name'], 'My Cafe');
    },
  );
  testWidgets('F24 manual and setup forms scale at phone width', (t) async {
    await size(t, 360);
    for (final view in [
      TermForm(session),
      Review(session),
      FundingForm(session),
    ]) {
      await t.pumpWidget(
        app(
          view is FundingForm
              ? Scaffold(body: SingleChildScrollView(child: view))
              : view,
          scale: 2,
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  });
}
