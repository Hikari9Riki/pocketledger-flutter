part of 'app.dart';

Widget field(
  String label,
  String initial,
  ValueChanged<String> change, {
  bool money = false,
  bool signed = false,
  String? hint,
  Key? key,
  String? error,
  FocusNode? focus,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: TextFormField(
    key: key,
    initialValue: initial,
    focusNode: focus,
    onChanged: change,
    keyboardType: money
        ? TextInputType.numberWithOptions(decimal: true, signed: signed)
        : TextInputType.text,
    decoration: InputDecoration(
      labelText: label,
      prefixText: money ? 'RM ' : null,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      hintText: money ? '0.00' : null,
      helperText: hint,
      helperMaxLines: 3,
      errorText: error,
    ),
  ),
);
Widget dateField(
  BuildContext c,
  String label,
  String? day,
  ValueChanged<String> change, {
  String? hint,
}) {
  DateTime? value;
  try {
    value = date(day ?? '');
  } on Problem {
    value = null;
  }
  return Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: InkWell(
      onTap: () async {
        final chosen = await showDatePicker(
          context: c,
          firstDate: DateTime(1900),
          lastDate: DateTime(2200),
          initialDate: value ?? date(today()),
          helpText: label,
        );
        if (chosen != null && c.mounted) change(iso(chosen));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: const Icon(Icons.calendar_today_outlined),
          helperText: hint,
          helperMaxLines: 3,
        ),
        child: Text(value == null ? 'Choose date' : display(day)),
      ),
    ),
  );
}

Widget options<T>(
  String label,
  Map<T, String> values,
  T? current,
  ValueChanged<T> change,
) => Padding(
  padding: const EdgeInsets.only(bottom: 14),
  child: DropdownButtonFormField<T>(
    initialValue: current,
    decoration: InputDecoration(labelText: label),
    isExpanded: true,
    items: [
      for (final v in values.entries)
        DropdownMenuItem(
          value: v.key,
          child: Text(v.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) change(v);
    },
  ),
);
int? amountOrNull(String? value, {bool signed = false}) {
  try {
    return sen(value, signed: signed, zero: true);
  } on Problem {
    return null;
  }
}

class TermForm extends StatefulWidget {
  final Session s;
  final bool first, edit, closing;
  const TermForm(
    this.s, {
    this.first = false,
    this.edit = false,
    this.closing = false,
    super.key,
  });
  @override
  State<TermForm> createState() => _TermState();
}

class _TermState extends State<TermForm> {
  final op = requestId();
  late final b = widget.s.budget;
  late String start = widget.closing ? plus(b!.end, 1) : today();
  String name = '', opening = '0.00', error = '';
  bool busy = false;
  late final Rows plans = widget.edit
      ? [
          for (final cat in b!.categories)
            {...cat, 'amount': amount(cat['planned_sen'])},
        ]
      : [
          for (final name in [
            'Food',
            'Transport',
            'Academic',
            'Mobile & Data',
            'Personal',
          ])
            {'category_name': name, 'amount': '0.00'},
        ];
  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
    });
    try {
      final s = widget.s;
      final list = <Json>[
        if (!widget.closing)
          for (final cat in plans)
            {
              'category_id': cat['category_id'],
              'category_name': cat['category_name'],
              'planned_sen': sen(cat['amount'], zero: true),
            },
      ];
      int? id;
      if (widget.edit) {
        await s.ledger.categories(b!.id, list);
      } else {
        if (widget.closing) {
          final ok = await sheet<bool>(
            context,
            Builder(
              builder: (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading('Close this term?'),
                  gap,
                  const Text(
                    'Saved purchases and funding will become read-only. Pending aid stays here.',
                  ),
                  pair('Carry forward', rm(max(0, b!.finalCash))),
                  gap,
                  action('Close term', () => Navigator.pop(c, true)),
                  TextButton(
                    onPressed: () => Navigator.pop(c),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            ),
          );
          if (ok != true) return;
        }
        id = await s.ledger.create(
          name,
          start,
          sen(opening, zero: true),
          list,
          previous: widget.closing ? b?.id : null,
          key: op,
        );
      }
      await s.load(id);
      if (mounted && !widget.first) context.pop();
    } catch (e) {
      if (mounted) setState(() => error = message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final planned = plans.fold<int>(
      0,
      (a, e) => a + (amountOrNull(e['amount']) ?? 0),
    );
    return screen(
      widget.closing
          ? 'Close term'
          : widget.edit
          ? 'Edit plan'
          : widget.first
          ? 'PocketLedger'
          : 'New semester',
      scroll([
        if (widget.first) ...[
          const Icon(
            Icons.account_balance_wallet_outlined,
            size: 44,
            color: green,
          ),
          gap,
          const Text(
            'Set up your semester',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          space,
        ],
        if (widget.closing) ...[
          panel([
            heading('Final balance'),
            pair('Available', rm(b!.finalCash)),
            pair('Pending', rm(b!.pending)),
            pair('Carry forward', rm(max(0, b!.finalCash))),
            if (b!.finalCash < 0)
              warning('${rm(-b!.finalCash)} short. No debt carries forward.'),
            const Text('Your category limits carry over.', style: caption),
          ]),
          space,
        ],
        if (!widget.edit) ...[
          field(
            widget.closing ? 'Next semester name' : 'Semester name',
            name,
            (x) => name = x,
          ),
          dateField(c, 'Start date', start, (v) => setState(() => start = v)),
          Text(
            '14 weeks through ${display(plus(start, 97))}, including holidays.',
            style: caption,
          ),
          space,
          if (!widget.closing)
            field(
              'Opening funds',
              opening,
              (x) => setState(() => opening = x),
              money: true,
            ),
        ],
        if (!widget.closing) ...[
          heading('Category limits'),
          gap,
          for (final cat in plans)
            Padding(
              key: ObjectKey(cat),
              padding: const EdgeInsets.only(bottom: 12),
              child: panel([
                Row(
                  children: [
                    Expanded(
                      child: field(
                        'Category',
                        cat['category_name'],
                        (x) => cat['category_name'] = x,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove category',
                      onPressed: () => setState(() => plans.remove(cat)),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                  ],
                ),
                field(
                  'Limit',
                  cat['amount'],
                  (x) => setState(() => cat['amount'] = x),
                  money: true,
                ),
              ]),
            ),
          TextButton.icon(
            onPressed: () => setState(
              () => plans.add({'category_name': '', 'amount': '0.00'}),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Add category'),
          ),
          pair('Total plan', rm(planned)),
          if (planned >
              (widget.edit
                  ? b!.opening + b!.received
                  : amountOrNull(opening) ?? 0))
            warning(
              'Your plan is above received funds. You can add funding later.',
            ),
        ],
        if (error.isNotEmpty) warning(error),
        gap,
        action(
          widget.closing
              ? 'Review rollover'
              : widget.edit
              ? 'Save changes'
              : 'Start semester',
          busy ? null : save,
        ),
      ]),
    );
  }
}

class Funding extends StatelessWidget {
  final Session s;
  final Budget b;
  const Funding(this.s, this.b, {super.key});
  @override
  Widget build(BuildContext c) => scroll([
    heading(
      'Funding',
      b.closed ? null : 'Add funding',
      () => sheet(c, FundingForm(s)),
    ),
    gap,
    panel([
      pair('Available now', rm(b.available)),
      pair('Pending', rm(b.pending), color: amber),
      pair('Received to date', rm(b.received), color: green),
    ]),
    for (final status in ['pending', 'received']) ...[
      space,
      heading(status == 'pending' ? 'Pending' : 'Received'),
      gap,
      if (!b.funding.any((f) => f['status'] == status))
        const Text('No entries yet.', style: caption),
      for (final f in b.funding.where((f) => f['status'] == status)) ...[
        panel([
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              Icon(
                status == 'pending'
                    ? Icons.schedule
                    : Icons.check_circle_outline,
                color: status == 'pending' ? amber : green,
              ),
              Text(f['source_name'], style: titleStyle),
            ],
          ),
          pair(
            f['source_type'] == f['source_name'] ? 'Amount' : f['source_type'],
            rm(f['amount_sen']),
          ),
          if (f['received_date'] != null)
            Text('Received ${display(f['received_date'])}', style: caption)
          else if (f['expected_date'] != null)
            Text('Expected ${display(f['expected_date'])}', style: caption),
          if (f['memo'] != null) Text(f['memo']),
          if (status == 'pending' && !b.closed) ...[
            gap,
            action('Mark received', () => sheet(c, FundingForm(s, payment: f))),
          ],
        ]),
        gap,
      ],
    ],
  ]);
}

class FundingForm extends StatefulWidget {
  final Session s;
  final Json? payment;
  const FundingForm(this.s, {super.key, this.payment});
  @override
  State<FundingForm> createState() => _FundingState();
}

class _FundingState extends State<FundingForm> {
  late final f = widget.payment;
  final key = requestId();
  String type = sources.first, name = '', day = today(), error = '', memo = '';
  String? expected;
  late bool received = f != null;
  late String value = amount(f?['amount_sen']);
  bool busy = false;
  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final n = sen(value), s = widget.s;
      if (f != null) {
        await s.ledger.receive(f!['funding_id'], n, day, key: key, memo: memo);
      } else {
        await s.ledger.fund(
          s.budget!.id,
          type,
          clean(name).isEmpty ? type : name,
          n,
          expected: expected,
          received: received ? day : null,
          key: key,
          memo: memo,
        );
      }
      await s.load();
      if (mounted) {
        notify(context, '${rm(n)} saved');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) setState(() => error = message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      heading(f == null ? 'Add funding' : 'Mark received'),
      space,
      if (f == null) ...[
        options<String>(
          'Source',
          {for (final v in sources) v: v},
          type,
          (v) => setState(() => type = v),
        ),
        field('Name (optional)', name, (x) => name = x),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(received ? 'Received' : 'Pending'),
          value: received,
          onChanged: (v) => setState(() => received = v),
        ),
        gap,
        if (!received)
          dateField(
            c,
            'Expected date (optional)',
            expected,
            (x) => setState(() => expected = x),
          ),
      ] else
        pair(f!['source_name'], rm(f!['amount_sen'])),
      field('Amount', value, (x) => setState(() => value = x), money: true),
      if (received)
        dateField(c, 'Received date', day, (x) => setState(() => day = x)),
      field('Note (optional)', memo, (v) => memo = v),
      if (f != null)
        pair(
          'Still pending',
          rm((f!['amount_sen'] as int) - (amountOrNull(value) ?? 0)),
        ),
      if (error.isNotEmpty) warning(error),
      gap,
      action('Save', busy ? null : save),
    ],
  );
}
