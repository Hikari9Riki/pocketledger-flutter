part of 'app.dart';

typedef Visual = (Color, Color, IconData);
Visual visual(String name) {
  final n = name.toLowerCase();
  if (n.contains(' + ')) return (green, mint, Icons.grid_view_outlined);
  if (RegExp('food|meal|dining').hasMatch(n)) {
    return (green, mint, Icons.restaurant_outlined);
  }
  if (RegExp('transport|ride|travel').hasMatch(n)) {
    return (
      const Color(0xff1d5fbf),
      const Color(0xffeaf1fc),
      Icons.directions_bus_outlined,
    );
  }
  if (RegExp('academic|book|study').hasMatch(n)) {
    return (
      const Color(0xff6b3fa0),
      const Color(0xfff2ecfa),
      Icons.menu_book_outlined,
    );
  }
  if (RegExp('mobile|data|phone').hasMatch(n)) {
    return (
      const Color(0xff0e7490),
      const Color(0xffe6f6f9),
      Icons.phone_android_outlined,
    );
  }
  if (RegExp('personal|shopping').hasMatch(n)) {
    return (
      const Color(0xffb45309),
      const Color(0xfffef3c7),
      Icons.shopping_bag_outlined,
    );
  }
  return (
    const Color(0xff526675),
    const Color(0xffedf1f4),
    Icons.grid_view_outlined,
  );
}

Widget badge(String name) {
  final (fg, bg, icon) = visual(name);
  return Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Icon(icon, size: 20, color: fg),
  );
}

Widget limit(BuildContext c, int spent, int plan) =>
    TweenAnimationBuilder<double>(
      duration: motion(c, 320),
      curve: standard,
      tween: Tween(
        begin: 0,
        end: plan == 0
            ? (spent > 0 ? 1.0 : 0.0)
            : (spent / plan).clamp(0.0, 1.0),
      ),
      builder: (_, value, _) => LinearProgressIndicator(
        value: value,
        minHeight: 9,
        borderRadius: BorderRadius.circular(8),
        color: spent > plan ? red : green,
        backgroundColor: const Color(0xffe3ecf0),
      ),
    );

Widget purchaseRow(BuildContext c, Session s, Json t) {
  final name = t['category_name'] as String;
  final purchase = t['purchase'] as Json? ?? t;
  return InkWell(
    onTap: () => detail(c, s, purchase),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          badge(name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  children: [
                    Text(t['merchant_name'], style: figures),
                    Text(rm(t['total_sen']), style: figures),
                  ],
                ),
                Text(
                  '${display(t['transaction_date'])} · $name · ${t['receipt_id'] == null ? 'Manual' : 'Receipt'}',
                  style: caption,
                ),
                if (t['purchase'] != null &&
                    (purchase['allocations'] as Rows).length > 1)
                  Text('Share of ${rm(purchase['total_sen'])}', style: caption),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Widget drafts(BuildContext c, Session s, Budget b) => panel([
  heading('Drafts'),
  for (final d in b.drafts)
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.pending_actions_outlined, color: amber),
      title: Text(
        jsonDecode(d['draft_json'])['header']['company_name'] ?? 'Receipt',
      ),
      subtitle: const Text('Awaiting review'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => c.push('/review/${d['receipt_id']}', extra: d),
    ),
]);

class Home extends StatelessWidget {
  final Session s;
  final Budget b;
  const Home(this.s, this.b, {super.key});
  @override
  Widget build(BuildContext context) {
    final hero = panel([
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text(
            'Available now',
            style: TextStyle(color: Colors.white, fontSize: 16),
          ),
          IconButton(
            tooltip: 'How it adds up',
            color: Colors.white,
            onPressed: () => sheet(
              context,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading('How it adds up'),
                  gap,
                  pair('Opening funds', rm(b.opening)),
                  pair('Received', rm(b.received)),
                  pair('Spent', rm(-b.spent)),
                  const Divider(),
                  pair('Available now', rm(b.available)),
                  pair('Pending · excluded', rm(b.pending)),
                  pair('Budget remaining', rm(b.planned - b.spent)),
                ],
              ),
            ),
            icon: const Icon(Icons.info_outline, size: 20),
          ),
        ],
      ),
      Text(
        '${rm(b.available.abs())}${b.available < 0 ? ' short' : ''}',
        style: figures.copyWith(
          color: Colors.white,
          fontSize: 32,
          height: 1.25,
        ),
      ),
      gap,
      InkWell(
        onTap: () => s.change(2),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
          decoration: BoxDecoration(
            color: sand,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Text(
            'Pending  ${rm(b.pending)}',
            style: figures.copyWith(color: amber, fontSize: 14),
          ),
        ),
      ),
      if (!b.closed) ...[
        space,
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: green,
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () => context.push('/scan'),
              icon: const Icon(Icons.document_scanner_outlined),
              label: const Text('Scan'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white70),
                minimumSize: const Size(48, 50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: () => context.push('/manual'),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Manual'),
            ),
          ],
        ),
      ],
    ], color: green);
    final weekly = panel([
      heading('Week ${b.current}', 'View budget', () => s.change(3)),
      Text(b.range(b.current), style: caption),
      gap,
      limit(
        context,
        b.filter(w: b.current).sum('total_sen'),
        b.planFor(b.current),
      ),
      pair('Spent this week', rm(b.filter(w: b.current).sum('total_sen'))),
      pair('Weekly plan', rm(b.planFor(b.current))),
      if (b.planned > b.received + b.opening)
        warning(
          'Plan exceeds received funds by ${rm(b.planned - b.received - b.opening)}.',
        ),
    ]);
    final left = Column(children: [hero, gap, weekly]);
    final donut = Donut(s, b);
    return scroll([
      if (wide(context))
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: left),
            const SizedBox(width: 16),
            Expanded(child: donut),
          ],
        )
      else ...[
        hero,
        gap,
        donut,
        gap,
        weekly,
      ],
      if (b.drafts.isNotEmpty && !b.closed) ...[space, drafts(context, s, b)],
      space,
      panel([
        heading('Recent', 'See all', () => s.expenses()),
        if (b.expenses.isEmpty) const Text('No purchases yet.', style: caption),
        for (final t in b.expenses.take(5)) purchaseRow(context, s, t),
      ]),
    ]);
  }
}

typedef Slice = ({String name, int? id, int value});

class Donut extends StatefulWidget {
  final Session s;
  final Budget b;
  const Donut(this.s, this.b, {super.key});
  @override
  State<Donut> createState() => _DonutState();
}

class _DonutState extends State<Donut> {
  int? selected;
  @override
  Widget build(BuildContext c) {
    final b = widget.b;
    final all =
        <Slice>[
            for (final cat in b.categories)
              (
                name: cat['category_name'],
                id: cat['category_id'],
                value: b.toDate(cat['category_id']).sum('total_sen'),
              ),
          ]
          ..removeWhere((x) => x.value == 0)
          ..sort((a, b) => b.value.compareTo(a.value));
    final slices = all.take(5).toList();
    if (all.length > 5) {
      slices.add((
        name: 'Other',
        id: null,
        value: all.skip(5).fold(0, (a, b) => a + b.value),
      ));
    }
    final active = selected == null || selected! >= slices.length
        ? null
        : slices[selected!];
    void choose(int i) => setState(() => selected = i);
    String percent(Slice x) => '${(100 * x.value / b.spent).round()}%';
    return panel([
      heading('Spending'),
      gap,
      Center(
        child: GestureDetector(
          onTapDown: (d) {
            final pos = d.localPosition - const Offset(96, 96);
            if (pos.distance < 58 || pos.distance > 96) return;
            var angle = (atan2(pos.dy, pos.dx) + pi / 2) % (2 * pi);
            for (final (i, x) in slices.indexed) {
              angle -= 2 * pi * x.value / b.spent;
              if (angle <= 0) {
                choose(i);
                break;
              }
            }
          },
          child: TweenAnimationBuilder<double>(
            duration: motion(c, 420),
            curve: const Cubic(.05, .7, .1, 1),
            tween: Tween(begin: 0, end: 1),
            builder: (_, sweep, child) => CustomPaint(
              painter: SpendingPainter(slices, b.spent, selected, sweep),
              child: child,
            ),
            child: SizedBox.square(
              dimension: 192,
              child: Center(
                child: AnimatedSwitcher(
                  duration: motion(c, 140),
                  child: SizedBox(
                    key: ValueKey(active),
                    width: 120,
                    height: 108,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(active?.name ?? 'Spent', style: caption),
                          Text(
                            rm(active?.value ?? b.spent),
                            style: figures.copyWith(fontSize: 22),
                          ),
                          if (active != null)
                            Text(percent(active), style: caption),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      gap,
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (i, x) in slices.indexed)
            OutlinedButton(
              onFocusChange: (focused) {
                if (focused) choose(i);
              },
              onPressed: () => choose(i),
              style: OutlinedButton.styleFrom(
                backgroundColor: selected == i ? mint : Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(48, 48),
              ),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [badge(x.name), Text('${x.name} ${percent(x)}')],
              ),
            ),
        ],
      ),
      if (active != null)
        TextButton(
          onPressed: () {
            if (active.id != null) {
              widget.s.expenses(category: active.id);
            } else {
              sheet(
                c,
                Builder(
                  builder: (ctx) => Column(
                    children: [
                      for (final x in all.skip(5))
                        ListTile(
                          title: Text(x.name),
                          subtitle: Text(rm(x.value)),
                          onTap: () {
                            Navigator.pop(ctx);
                            widget.s.expenses(category: x.id);
                          },
                        ),
                    ],
                  ),
                ),
              );
            }
          },
          child: Text('View ${active.name}'),
        ),
      gap,
      limit(c, b.spent, b.planned),
      pair(
        'Budget remaining',
        b.spent > b.planned
            ? remaining(b.planned - b.spent)
            : rm(b.planned - b.spent),
        color: b.planned < b.spent ? red : ink,
      ),
    ]);
  }
}

class SpendingPainter extends CustomPainter {
  final List<Slice> slices;
  final int total;
  final int? selected;
  final double sweep;
  SpendingPainter(this.slices, this.total, this.selected, this.sweep);
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero),
        radius = size.shortestSide / 2 - 20;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 26
      ..color = const Color(0xffcbd7de);
    if (total == 0) {
      canvas.drawCircle(center, radius, paint);
      return;
    }
    double start = -pi / 2;
    for (final (i, s) in slices.indexed) {
      final arc = 2 * pi * s.value / total * sweep, mid = start + arc / 2;
      final offset = selected == i ? Offset.fromDirection(mid, 4) : Offset.zero;
      final gap = slices.length > 1 ? min(arc / 2, 2 / radius) : 0.0;
      canvas.drawArc(
        Rect.fromCircle(center: center + offset, radius: radius),
        start + gap / 2,
        arc - gap,
        false,
        paint..color = visual(s.name).$1,
      );
      start += arc;
    }
  }

  @override
  bool shouldRepaint(SpendingPainter old) =>
      old.selected != selected || old.sweep != sweep || old.slices != slices;
}

class Strip extends StatefulWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> select;
  const Strip(this.labels, this.index, this.select, {super.key});
  @override
  State<Strip> createState() => _StripState();
}

class _StripState extends State<Strip> {
  final controller = ScrollController();
  List<double> offsets = [];
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void align(bool initial) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      final p = controller.position;
      final left = offsets[widget.index], right = offsets[widget.index + 1];
      if (left >= p.pixels && right <= p.pixels + p.viewportDimension) return;
      final target = (left < p.pixels ? left : right - p.viewportDimension)
          .clamp(0.0, p.maxScrollExtent);
      if (initial || MediaQuery.disableAnimationsOf(context)) {
        controller.jumpTo(target);
      } else {
        controller.animateTo(
          target,
          duration: const Duration(milliseconds: 160),
          curve: standard,
        );
      }
    });
  }

  @override
  void didUpdateWidget(Strip old) {
    super.didUpdateWidget(old);
    if (widget.index != old.index) align(false);
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final next = <double>[0];
    for (final label in widget.labels) {
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      next.add(next.last + (painter.width + 46).clamp(68.0, 280.0));
      painter.dispose();
    }
    if (offsets.length != next.length ||
        next.indexed.any((entry) => entry.$2 != offsets[entry.$1])) {
      offsets = next;
      align(true);
    }
    return SizedBox(
      height: 40 + 16 * scale,
      child: ListView.builder(
        primary: false,
        controller: controller,
        scrollDirection: Axis.horizontal,
        itemExtentBuilder: (i, _) =>
            i + 1 >= offsets.length ? null : offsets[i + 1] - offsets[i],
        itemCount: widget.labels.length,
        itemBuilder: (c, i) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Center(
            child: ChoiceChip(
              tooltip: widget.labels[i],
              labelPadding: const EdgeInsets.symmetric(horizontal: 6),
              showCheckmark: false,
              selectedColor: mint,
              selected: i == widget.index,
              label: Text(widget.labels[i], overflow: TextOverflow.ellipsis),
              onSelected: (_) => widget.select(i),
            ),
          ),
        ),
      ),
    );
  }
}

final weeks = List.generate(14, (i) => 'W${i + 1}');

class Expenses extends StatelessWidget {
  final Session s;
  final Budget b;
  const Expenses(this.s, this.b, {super.key});
  @override
  Widget build(BuildContext c) {
    final list = b.filter(w: s.w, category: s.cat);
    final cats = b.categories;
    return scroll([
      heading('Expenses'),
      if (!b.closed)
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => c.push('/scan'),
              icon: const Icon(Icons.document_scanner_outlined),
              label: const Text('Scan receipt'),
            ),
            TextButton.icon(
              onPressed: () => c.push('/manual'),
              icon: const Icon(Icons.add),
              label: const Text('Add manually'),
            ),
          ],
        ),
      Strip(
        ['All weeks', ...weeks],
        s.w ?? 0,
        (i) => s.expenses(week: i == 0 ? null : i, category: s.cat),
        key: const Key('weeks'),
      ),
      Strip(
        ['All categories', for (final cat in cats) cat['category_name']],
        cats.indexWhere((cat) => cat['category_id'] == s.cat) + 1,
        (i) => s.expenses(
          week: s.w,
          category: i == 0 ? null : cats[i - 1]['category_id'],
        ),
        key: const Key('categories'),
      ),
      if (s.w != null) Text('Week ${s.w} · ${b.range(s.w!)}', style: caption),
      pair(
        list.length == 1 ? '1 purchase' : '${list.length} purchases',
        rm(list.sum('total_sen')),
      ),
      gap,
      AnimatedSwitcher(
        duration: motion(c, 150),
        switchInCurve: standard,
        switchOutCurve: standard,
        child: KeyedSubtree(
          key: ValueKey((s.w, s.cat)),
          child: panel([
            if (list.isEmpty) ...[
              const Text('No matching purchases.'),
              TextButton(
                onPressed: () => s.expenses(),
                child: const Text('Clear filters'),
              ),
            ],
            for (final t in list) purchaseRow(c, s, t),
          ]),
        ),
      ),
      if (!b.closed && b.drafts.isNotEmpty) ...[space, drafts(c, s, b)],
    ]);
  }
}

class Plan extends StatefulWidget {
  final Session s;
  final Budget b;
  const Plan(this.s, this.b, {super.key});
  @override
  State<Plan> createState() => _PlanState();
}

class _PlanState extends State<Plan> {
  late int w = widget.b.current;
  @override
  Widget build(BuildContext c) {
    final b = widget.b, s = widget.s;
    final spent = b.filter(w: w).sum('total_sen'), planned = b.planFor(w);
    final maxBar = [
      1,
      for (var j = 1; j <= 14; j++)
        max(b.planFor(j), b.filter(w: j).sum('total_sen')),
    ].reduce(max);
    return scroll([
      heading('Semester budget'),
      gap,
      panel([
        pair('Available now', rm(b.available)),
        pair('Planned', rm(b.planned)),
        pair('Spent', rm(b.spent)),
        gap,
        limit(c, b.spent, b.planned),
        pair(
          'Budget remaining',
          b.spent > b.planned
              ? remaining(b.planned - b.spent)
              : rm(b.planned - b.spent),
          color: b.spent > b.planned ? red : green,
        ),
      ]),
      space,
      if (MediaQuery.sizeOf(c).width >= 840)
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 1; i <= 14; i++)
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => w = i),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Container(
                            height: 100 * b.planFor(i) / maxBar,
                            width: 10,
                            decoration: BoxDecoration(
                              border: Border.all(color: green),
                            ),
                          ),
                          Container(
                            height:
                                100 * b.filter(w: i).sum('total_sen') / maxBar,
                            width: 10,
                            color: green,
                          ),
                        ],
                      ),
                      Text('$i'),
                    ],
                  ),
                ),
              ),
          ],
        ),
      Strip(weeks, w - 1, (i) => setState(() => w = i + 1)),
      panel([
        heading('Week $w', 'Expenses', () => s.expenses(week: w)),
        Text(b.range(w), style: caption),
        pair('Spent', rm(spent)),
        pair('Planned', rm(planned)),
        limit(c, spent, planned),
        pair(
          'Week $w',
          remaining(planned - spent),
          color: spent > planned ? red : green,
        ),
      ]),
      space,
      heading(
        'Category limits',
        b.closed ? null : 'Edit plan',
        () => c.push('/semesters/${b.id}/categories'),
      ),
      gap,
      LayoutBuilder(
        builder: (_, box) => Wrap(
          runSpacing: 12,
          spacing: 12,
          children: [
            for (final cat in b.categories)
              SizedBox(
                width: wide(c) ? (box.maxWidth - 12) / 2 : box.maxWidth,
                child: Builder(
                  builder: (_) {
                    final int id = cat['category_id'],
                        plan = cat['planned_sen'],
                        used = b.toDate(id).sum('total_sen');
                    return InkWell(
                      onTap: () => s.expenses(category: id),
                      child: panel([
                        Row(
                          children: [
                            badge(cat['category_name']),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                cat['category_name'],
                                style: titleStyle,
                              ),
                            ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                        gap,
                        Text('${rm(used)} of ${rm(plan)}', style: caption),
                        gap,
                        limit(c, used, plan),
                        gap,
                        Text(
                          remaining(plan - used),
                          style: figures.copyWith(
                            color: used > plan ? red : green,
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      space,
      if (!b.closed)
        OutlinedButton(
          onPressed: () => c.push('/semesters/${b.id}/close'),
          child: const Text('Close term'),
        ),
    ]);
  }
}
