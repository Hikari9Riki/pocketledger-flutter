import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as path;
import '../data/ledger.dart';
import '../data/allocations.dart';
import '../data/rules.dart';
import '../scanner/scanner.dart';
import '../scanner/audit.dart';

part 'dashboard.dart';
part 'forms.dart';
part 'review.dart';

const green = Color(0xff006858),
    ink = Color(0xff172b38),
    muted = Color(0xff485e6b),
    page = Color(0xfff5f8fa),
    mint = Color(0xffe5f6ed),
    red = Color(0xff9c2832),
    sand = Color(0xfffff2cf),
    amber = Color(0xff774900);
const titleStyle = TextStyle(
  fontSize: 18,
  fontWeight: FontWeight.w700,
  color: ink,
);
const caption = TextStyle(fontSize: 14, color: muted);
const figures = TextStyle(
  fontFeatures: [FontFeature.tabularFigures()],
  fontSize: 16,
  fontWeight: FontWeight.w700,
  color: ink,
);
const gap = SizedBox(height: 12), space = SizedBox(height: 20);
const standard = Cubic(.2, 0, 0, 1);
Duration motion(BuildContext c, int ms) => MediaQuery.disableAnimationsOf(c)
    ? Duration.zero
    : Duration(milliseconds: ms);
bool large(BuildContext c) => MediaQuery.textScalerOf(c).scale(16) > 22;
bool wide(BuildContext c) => MediaQuery.sizeOf(c).width >= 600 && !large(c);
void notify(BuildContext c, String text) => ScaffoldMessenger.of(c)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));
String message(Object e) => e is Problem
    ? e.message
    : 'Could not save. Check your details and try again.';
Future<T?> sheet<T>(BuildContext c, Widget child) => showModalBottomSheet<T>(
  context: c,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: Colors.white,
  sheetAnimationStyle: AnimationStyle(
    duration: motion(c, 260),
    reverseDuration: motion(c, 180),
  ),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: SizedBox(width: double.infinity, child: child),
      ),
    ),
  ),
);
Widget panel(List<Widget> children, {Color color = Colors.white}) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(16),
    boxShadow: const [
      BoxShadow(color: Color(0x0d172b38), offset: Offset(0, 2), blurRadius: 8),
    ],
  ),
  child: Material(
    type: MaterialType.transparency,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  ),
);
Widget warning(String text) => Container(
  width: double.infinity,
  margin: const EdgeInsets.symmetric(vertical: 6),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: sand,
    borderRadius: BorderRadius.circular(12),
  ),
  child: Text(text, style: const TextStyle(color: amber)),
);
Widget pair(String label, String value, {Color color = ink}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: LayoutBuilder(
    builder: (c, b) {
      final t = Text(
        value,
        style: figures.copyWith(color: color),
        textAlign: TextAlign.right,
      );
      return large(c) || b.maxWidth < 260
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: caption),
                t,
              ],
            )
          : Row(
              children: [
                Expanded(child: Text(label, style: caption)),
                Flexible(
                  child: Align(alignment: Alignment.centerRight, child: t),
                ),
              ],
            );
    },
  ),
);
Widget action(String text, VoidCallback? onPressed, {IconData? icon}) =>
    SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (icon != null) Icon(icon, size: 20),
            Text(text, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
Widget heading(String title, [String? link, VoidCallback? onTap]) => SizedBox(
  width: double.infinity,
  child: Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      Text(title, style: titleStyle),
      if (link != null) TextButton(onPressed: onTap, child: Text(link)),
    ],
  ),
);
Widget screen(String title, Widget body) => Scaffold(
  appBar: AppBar(title: Text(title)),
  body: SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: body,
      ),
    ),
  ),
);
Widget scroll(
  List<Widget> children, {
  ScrollController? controller,
  Key? key,
}) => SingleChildScrollView(
  key: key,
  controller: controller,
  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  ),
);

class Session extends ChangeNotifier {
  final Ledger ledger;
  Session(this.ledger);
  Rows terms = [];
  Budget? budget;
  int? w, cat;
  int tab = 0;
  bool loaded = false;
  Future<void> load([int? term]) async {
    terms = await ledger.terms();
    if (terms.isNotEmpty) {
      final id =
          term ??
          budget?.id ??
          (terms.firstWhere(
                (t) => t['status'] == 'open',
                orElse: () => terms.first,
              )['semester_id']
              as int);
      if (id != budget?.id) {
        w = null;
        cat = null;
        tab = 0;
      }
      budget = await ledger.budget(id);
      if (!budget!.categories.any((c) => c['category_id'] == cat)) cat = null;
    }
    loaded = true;
    notifyListeners();
  }

  void change(int i) {
    tab = i;
    notifyListeners();
  }

  void expenses({int? week, int? category}) {
    w = week;
    cat = category;
    change(1);
  }
}

class PocketLedger extends StatefulWidget {
  final Ledger ledger;
  const PocketLedger(this.ledger, {super.key});
  @override
  State<PocketLedger> createState() => _AppState();
}

class _AppState extends State<PocketLedger> {
  late final session = Session(widget.ledger)..load();
  late final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(path: '/home', builder: (_, _) => Shell(session)),
      GoRoute(path: '/semesters', builder: (_, _) => TermForm(session)),
      GoRoute(
        path: '/semesters/:id/categories',
        builder: (_, _) => TermForm(session, edit: true),
      ),
      GoRoute(
        path: '/semesters/:id/close',
        builder: (_, _) => TermForm(session, closing: true),
      ),
      GoRoute(
        path: '/scan',
        builder: (_, state) => Scan(session, initial: state.extra as String?),
      ),
      GoRoute(path: '/manual', builder: (_, _) => Review(session)),
      GoRoute(
        path: '/review/:id',
        builder: (_, state) => Review(session, document: state.extra as Json),
      ),
      GoRoute(
        path: '/expenses/:id/edit',
        builder: (_, state) {
          final extra = state.extra as Json;
          return Review(
            session,
            expense: extra['expense'],
            document: extra['document'],
          );
        },
      ),
    ],
  );
  @override
  void dispose() {
    router.dispose();
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'PocketLedger',
    debugShowCheckedModeBanner: false,
    routerConfig: router,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: page,
      colorScheme: ColorScheme.fromSeed(seedColor: green).copyWith(
        primary: green,
        onPrimary: Colors.white,
        surface: Colors.white,
        onSurface: ink,
        onSurfaceVariant: muted,
        error: red,
        secondaryContainer: mint,
        onSecondaryContainer: green,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: page,
        foregroundColor: ink,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: mint,
      ),
      dividerColor: const Color(0xffdce5eb),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        errorMaxLines: 4,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xff1554b0), width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    ),
  );
}

class Shell extends StatefulWidget {
  final Session s;
  const Shell(this.s, {super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  Session get s => widget.s;
  static const labels = ['Home', 'Expenses', 'Funding', 'Budget'];
  static const icons = [
    Icons.home_outlined,
    Icons.receipt_long_outlined,
    Icons.account_balance_outlined,
    Icons.pie_chart_outline,
  ];
  @override
  void initState() {
    super.initState();
    if (Platform.isAndroid) recover();
  }

  Future<void> recover() async {
    try {
      final lost = await ImagePicker().retrieveLostData();
      if (lost.files?.isNotEmpty == true && mounted) {
        if (!s.loaded) await s.load();
        if (mounted && s.budget?.closed == false) {
          context.push('/scan', extra: lost.files!.first.path);
        }
      }
    } on PlatformException {
      if (mounted) notify(context, 'Choose the photo again.');
    }
  }

  Future<void> selectTerm() async {
    final id = await sheet<int>(
      context,
      Builder(
        builder: (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading('Semesters'),
            gap,
            for (final t in s.terms)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  t['status'] == 'closed'
                      ? Icons.lock_outline
                      : Icons.calendar_month_outlined,
                ),
                title: Text(t['semester_name']),
                subtitle: Text(
                  '${display(t['start_date'])} – ${display(t['end_date'])}${t['status'] == 'closed' ? ' · Closed' : ''}',
                ),
                onTap: () => Navigator.pop(c, t['semester_id']),
              ),
            gap,
            action('New semester', () => Navigator.pop(c, 0)),
          ],
        ),
      ),
    );
    if (!mounted || id == null) return;
    if (id == 0) {
      context.push('/semesters');
    } else {
      await s.load(id);
    }
  }

  Future<void> add() async {
    final route = await sheet<String>(
      context,
      Builder(
        builder: (c) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            heading('Add expense'),
            gap,
            ListTile(
              leading: const Icon(Icons.document_scanner_outlined),
              title: const Text('Scan receipt'),
              subtitle: const Text('Camera, gallery or PDF'),
              onTap: () => Navigator.pop(c, '/scan'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Add manually'),
              onTap: () => Navigator.pop(c, '/manual'),
            ),
          ],
        ),
      ),
    );
    if (route != null && mounted) context.push(route);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: s,
    builder: (c, _) {
      if (!s.loaded) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      final b = s.budget;
      if (b == null) return TermForm(s, first: true);
      final expanded = MediaQuery.sizeOf(c).width >= 840;
      final compact = large(c) || MediaQuery.sizeOf(c).width < 350;
      final nav = [0, 1, if (!b.closed) 4, 2, 3];
      final plus = IconButton.filled(
        tooltip: 'Add expense',
        onPressed: add,
        icon: const Icon(Icons.add, color: Colors.white),
      );
      return Scaffold(
        bottomNavigationBar: expanded
            ? null
            : NavigationBar(
                selectedIndex: nav.indexOf(s.tab),
                labelBehavior: compact
                    ? NavigationDestinationLabelBehavior.onlyShowSelected
                    : NavigationDestinationLabelBehavior.alwaysShow,
                onDestinationSelected: (i) =>
                    nav[i] == 4 ? add() : s.change(nav[i]),
                destinations: [
                  for (final i in nav)
                    if (i == 4)
                      NavigationDestination(
                        icon: plus,
                        label: '',
                        tooltip: 'Add expense',
                      )
                    else
                      NavigationDestination(
                        icon: Icon(icons[i]),
                        label: labels[i],
                      ),
                ],
              ),
        body: SafeArea(
          child: Row(
            children: [
              if (expanded)
                NavigationRail(
                  selectedIndex: s.tab,
                  onDestinationSelected: s.change,
                  scrollable: true,
                  leading: b.closed ? null : plus,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (var i = 0; i < 4; i++)
                      NavigationRailDestination(
                        icon: Icon(icons[i]),
                        label: Text(labels[i]),
                      ),
                  ],
                ),
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.account_balance_wallet_rounded,
                                color: green,
                                size: 26,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextButton(
                                  onPressed: selectTerm,
                                  child: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          '${b.term['semester_name']} · ${b.closed ? 'Closed' : 'Week ${b.current}'}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const Icon(Icons.expand_more),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: IndexedStack(
                            key: ValueKey(b.id),
                            index: s.tab,
                            children: [
                              Home(s, b),
                              Expenses(s, b),
                              Funding(s, b),
                              Plan(s, b),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
