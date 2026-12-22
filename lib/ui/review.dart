part of 'app.dart';

class Scan extends StatefulWidget {
  final Session s;
  final String? initial;
  final Future<String?> Function()? camera;
  final Future<String?> Function()? gallery;
  final Future<Json> Function(
    Ledger,
    int,
    String,
    void Function(String), {
    BlurPrompt? onBlur,
  })
  scan;
  const Scan(
    this.s, {
    super.key,
    this.initial,
    this.camera,
    this.gallery,
    this.scan = scanFile,
  });
  @override
  State<Scan> createState() => _ScanState();
}

class _ScanState extends State<Scan> {
  bool busy = false;
  String stage = '', error = '';
  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) pick(null);
      });
    }
  }

  Future<PhotoChoice> checkPhoto() async {
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
      return PhotoChoice.cancel;
    }
    return await sheet<PhotoChoice>(
          context,
          Builder(
            builder: (c) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading('Photo looks blurry'),
                gap,
                const Text(
                  'We may miss items or read prices incorrectly. Take another photo in good light. Hold your phone steady and tap the receipt to focus.',
                ),
                space,
                action(
                  'Retake photo',
                  () => Navigator.pop(c, PhotoChoice.retake),
                  icon: Icons.camera_alt_outlined,
                ),
                gap,
                OutlinedButton(
                  onPressed: () => Navigator.pop(c, PhotoChoice.gallery),
                  child: const Text('Choose another photo'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c, PhotoChoice.review),
                  child: const Text('Use this photo'),
                ),
              ],
            ),
          ),
        ) ??
        PhotoChoice.cancel;
  }

  Future<void> pick(String? kind) async {
    if (busy) return;
    setState(() {
      busy = true;
      stage = 'Choose receipt';
      error = '';
    });
    String? source, retry;
    try {
      if (kind == null) {
        source = widget.initial;
      } else if (kind == 'camera' && widget.camera != null) {
        source = await widget.camera!();
      } else if (kind == 'gallery' && widget.gallery != null) {
        source = await widget.gallery!();
      } else if (kind == 'file') {
        final files = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf'],
        );
        source = files?.files.single.path;
      } else {
        source = (await ImagePicker().pickImage(
          source: kind == 'camera' ? ImageSource.camera : ImageSource.gallery,
          requestFullMetadata: false,
        ))?.path;
      }
      if (source == null || !mounted) return;
      final s = widget.s;
      final record = await widget.scan(s.ledger, s.budget!.id, source, (v) {
        if (mounted) setState(() => stage = v);
      }, onBlur: checkPhoto);
      if (!mounted) return;
      if (record['status'] == 'confirmed') {
        final t = (await s.ledger.db.query(
          expenseTable,
          where: 'receipt_id=?',
          whereArgs: [record['receipt_id']],
        )).single;
        if (mounted) await detail(context, s, t, existing: true);
      } else {
        final term = jsonDecode(record['draft_json'])['semester_id'];
        await s.load(term);
        if (mounted) {
          context.pushReplacement(
            '/review/${record['receipt_id']}',
            extra: record,
          );
        }
      }
    } on ScanInterrupted catch (stop) {
      retry = switch (stop.choice) {
        PhotoChoice.retake => 'camera',
        PhotoChoice.gallery => 'gallery',
        _ => null,
      };
    } on PlatformException {
      if (mounted) {
        setState(
          () => error = source != null
              ? 'Could not open this receipt. Try again or enter the details manually.'
              : kind == 'camera'
              ? 'Camera unavailable. Choose a photo or enter manually.'
              : 'Choose another file or enter manually.',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is Problem
              ? e.message
              : 'Could not read this receipt. Try another photo or enter manually.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (mounted && retry != null) await pick(retry);
  }

  @override
  Widget build(BuildContext c) => screen(
    'Scan receipt',
    scroll([
      panel([
        const Icon(Icons.document_scanner_outlined, color: green, size: 52),
        space,
        if (busy) ...[
          gap,
          Text(stage, style: titleStyle),
          gap,
          if (!MediaQuery.disableAnimationsOf(c))
            const LinearProgressIndicator(),
        ] else ...[
          if (error.isNotEmpty) warning(error),
          gap,
          action(
            error.isEmpty ? 'Take photo' : 'Retake',
            () => pick('camera'),
            icon: Icons.camera_alt_outlined,
          ),
          gap,
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose photo'),
            onTap: () => pick('gallery'),
          ),
          ListTile(
            leading: const Icon(Icons.upload_file_outlined),
            title: const Text('Choose file'),
            subtitle: const Text('JPG, PNG or PDF'),
            onTap: () => pick('file'),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Enter manually'),
            onTap: () => c.pushReplacement('/manual'),
          ),
        ],
      ]),
    ]),
  );
}

Future<void> detail(
  BuildContext c,
  Session s,
  Json t, {
  bool existing = false,
}) async {
  if (t['allocations'] == null) {
    t = await s.ledger.purchaseDetails(t['transaction_id']);
  }
  final parts = t['allocations'] as Rows;
  final names = {
    for (final part in parts) part['category_id']: part['category_name'],
  };
  final Json? doc = t['receipt_id'] == null
      ? null
      : await s.ledger.receipt(t['receipt_id']);
  if (!c.mounted) return;
  final editable = s.budget?.id == t['semester_id'] && !s.budget!.closed;
  final edit = await sheet<bool>(
    c,
    Builder(
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading(existing ? 'Already saved' : 'Purchase'),
          gap,
          ...summary(t),
          if (parts.length == 1)
            pair('Category', t['category_name'])
          else ...[
            gap,
            const Text('Category totals', style: titleStyle),
            for (final part in parts)
              pair(part['category_name'], rm(part['amount_sen'])),
            const Divider(),
          ],
          pair('Entry', doc == null ? 'Manual' : 'Receipt'),
          if (t['memo'] != null) Text(t['memo']),
          if (t['duplicate_resolution_reason'] != null)
            pair('Separate purchase', t['duplicate_resolution_reason']),
          if (doc != null) ...[
            for (final item in jsonDecode(doc['confirmed_json'])['items'])
              pair(
                "${item['quantity'] ?? 1} × ${item['description'] ?? 'Item'} · ${names[item['category_id'] ?? t['category_id']]}",
                item['line_total_sen'] == null
                    ? '—'
                    : rm(item['line_total_sen']),
              ),
            gap,
            OutlinedButton(
              onPressed: () => sheet(ctx, Original(document: doc)),
              child: const Text('View original'),
            ),
          ],
          gap,
          if (editable) action('Edit', () => Navigator.pop(ctx, true)),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    ),
  );
  if (edit == true && c.mounted) {
    c.push(
      '/expenses/${t['transaction_id']}/edit',
      extra: <String, dynamic>{'expense': t, 'document': doc},
    );
  }
}

List<Widget> summary(Json t) => [
  Text(t['merchant_name'], style: titleStyle),
  pair(display(t['transaction_date']), rm(t['total_sen'])),
  pair('Reference', t['invoice_id'] ?? '—', color: green),
  pair('Time', t['transaction_time'] ?? '—', color: green),
];

class Evidence {
  int page = 1;
  bool enhanced = false;
  final zoom = TransformationController();
}

class Original extends StatefulWidget {
  final Json document;
  final Evidence? evidence;
  const Original({super.key, required this.document, this.evidence});
  @override
  State<Original> createState() => _OriginalState();
}

class _OriginalState extends State<Original> {
  late final e = widget.evidence ?? Evidence();
  late final dir = receiptDir(widget.document['file_path']);
  @override
  void dispose() {
    if (widget.evidence == null) e.zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final int pages = widget.document['page_count'];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 4,
          children: [
            for (final v in [false, true])
              ChoiceChip(
                label: Text(v ? 'Enhanced' : 'Original'),
                selected: v == e.enhanced,
                onSelected: (_) => setState(() => e.enhanced = v),
              ),
            IconButton(
              tooltip: 'Reset zoom',
              onPressed: () => e.zoom.value = Matrix4.identity(),
              icon: const Icon(Icons.zoom_out_map),
            ),
          ],
        ),
        if (pages > 1)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                tooltip: 'Previous page',
                onPressed: e.page <= 1 ? null : () => setState(() => e.page--),
                icon: const Icon(Icons.chevron_left),
              ),
              Text('${e.page} / $pages'),
              IconButton(
                tooltip: 'Next page',
                onPressed: e.page >= pages
                    ? null
                    : () => setState(() => e.page++),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        SizedBox(
          height: MediaQuery.sizeOf(c).height * .57,
          width: double.infinity,
          child: FutureBuilder<Directory>(
            future: dir,
            builder: (c, snapshot) {
              if (snapshot.hasError) return const Text('Original unavailable.');
              if (!snapshot.hasData) return const SizedBox.shrink();
              final image = File(
                path.join(
                  snapshot.data!.path,
                  '${e.page}-${e.enhanced ? 'enhanced' : 'original'}.png',
                ),
              );
              return InteractiveViewer(
                transformationController: e.zoom,
                maxScale: 8,
                child: Image.file(
                  image,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) =>
                      const Center(child: Text('Original unavailable.')),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class Review extends StatefulWidget {
  final Session s;
  final Json? document, expense;
  const Review(this.s, {super.key, this.document, this.expense});
  @override
  State<Review> createState() => _ReviewState();
}

class _ReviewState extends State<Review> with WidgetsBindingObserver {
  final op = requestId(),
      evidence = Evidence(),
      controller = ScrollController();
  final merchantFocus = FocusNode(),
      totalFocus = FocusNode(),
      timeFocus = FocusNode();
  final dateKey = GlobalKey(),
      catKey = GlobalKey(),
      itemKey = GlobalKey(),
      bodyKey = GlobalKey();
  late final b = widget.s.budget!, doc = widget.document, old = widget.expense;
  late final Json base = doc == null
      ? {}
      : jsonDecode(doc![old == null ? 'draft_json' : 'confirmed_json']);
  late final Json header = base['header'] ?? {}, totals = base['summary'] ?? {};
  late final Json inputs = base['inputs'] ?? {};
  late String
  name = old?['merchant_name'] ?? header['company_name'] ?? '',
  day =
      old?['transaction_date'] ?? header['date'] ?? (doc == null ? b.asOf : ''),
  total = inputs['total'] ?? amount(old?['total_sen'] ?? totals['total_sen']),
  reference = old?['invoice_id'] ?? header['invoice_id'] ?? '',
  clock = old?['transaction_time'] ?? header['time'] ?? '',
  note = old?['memo'] ?? base['memo'] ?? '',
  reason = base['discrepancy_reason'] ?? '';
  late int? category = old?['category_id'] ?? base['category_id'];
  late final Map<int, String> categoryNames = {
    for (final cat in b.categories) cat['category_id']: cat['category_name'],
  };
  late int revision = old?['revision'] ?? doc?['draft_revision'] ?? 1;
  late bool only = base['total_only_confirmed'] == true,
      inclusive = totals['tax_inclusive'] == true;
  static const adjustments = {
    'subtotal': 'Subtotal',
    'discount': 'Discount',
    'service': 'Service charge',
    'tax': 'Tax',
    'rounding': 'Rounding',
    'cash_paid': 'Cash paid',
    'change': 'Change',
  };
  late final Map<String, String> adj = {
    for (final key in adjustments.keys)
      key: inputs[key] ?? amount(totals['${key}_sen']),
  };
  late final Rows items = [
    for (final item in base['items'] ?? [])
      <String, dynamic>{
        'description': item['description'],
        'category_id': item.containsKey('category_id')
            ? item['category_id']
            : category,
        'suggested': item['suggested'] == true,
        'quantity': item['quantity'],
        'unit': item['unit'] ?? amount(item['unit_price_sen']),
        'line': item['line'] ?? amount(item['line_total_sen']),
      },
  ];
  String error = '', bad = '';
  bool busy = false, dirty = false;
  Timer? debounce;
  Future<void> writing = Future.value();
  bool get draft => doc != null && old == null && !b.closed;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!categoryNames.containsKey(category)) category = null;
    for (final item in items) {
      if (!categoryNames.containsKey(item['category_id'])) suggest(item);
    }
    evidence.page = base['page'] ?? 1;
    evidence.enhanced = base['enhanced'] == true;
    if (base['zoom'] != null) {
      evidence.zoom.value = Matrix4.fromList(
        (base['zoom'] as List).cast<double>(),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && draft && !busy) {
      dirty = true;
      persist();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    debounce?.cancel();
    controller.dispose();
    evidence.zoom.dispose();
    merchantFocus.dispose();
    totalFocus.dispose();
    timeFocus.dispose();
    super.dispose();
  }

  void update(VoidCallback change) {
    setState(() {
      change();
      dirty = true;
    });
    if (draft) {
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 350), persist);
    }
  }

  void suggest(Json item) {
    final id = suggestCategory(item['description'] ?? '', categoryNames);
    item['category_id'] = id;
    item['suggested'] = id != null;
  }

  Widget categoryTotals(Json review) {
    final lines = (review['items'] as List).cast<Json>();
    final int? value = review['summary']['total_sen'];
    final missing = lines.where((i) => i['category_id'] == null).length;
    if (missing > 0) {
      return warning(
        missing == 1
            ? 'Choose a category for 1 item.'
            : 'Choose categories for $missing items.',
      );
    }
    if (value == null || value <= 0) return const SizedBox.shrink();
    try {
      final parts = allocateReceipt(lines, value, lines.first['category_id']);
      return panel([
        const Text('Category totals', style: titleStyle),
        for (final part in parts.entries)
          pair(categoryNames[part.key]!, rm(part.value)),
        if (parts.length > 1 && lines.sum('line_total_sen') != value)
          const Text(
            'Tax, discounts, rounding and any other difference are shared in proportion to item prices.',
            style: caption,
          ),
      ], color: mint);
    } on Problem catch (e) {
      return warning(e.message);
    }
  }

  Json reviewed({bool strict = false}) {
    int? parse(String value, {bool signed = false}) {
      if (value.isEmpty) return null;
      return strict
          ? sen(value, zero: true, signed: signed)
          : amountOrNull(value, signed: signed);
    }

    final summary = <String, dynamic>{
      ...totals,
      'total_sen': parse(total),
      'tax_inclusive': inclusive,
    };
    for (final k in adjustments.keys) {
      var v = parse(adj[k]!, signed: k == 'discount' || k == 'rounding');
      if (k == 'discount' && v != null) v = -v.abs();
      summary['${k}_sen'] = v;
    }
    final result = <String, dynamic>{
      ...base,
      'header': {
        ...header,
        'company_name': name,
        'date': day,
        'time': clock,
        'invoice_id': reference,
      },
      'category_id': category,
      'memo': note,
      'summary': summary,
      'items': [
        for (final i in items)
          if (!strict ||
              clean(i['description']).isNotEmpty ||
              clean(i['line']).isNotEmpty)
            {
              ...i,
              'line_total_sen': parse(i['line'], signed: true),
              'unit_price_sen': parse(i['unit'], signed: true),
            },
      ],
      'total_only_confirmed': only,
      'discrepancy_reason': reason,
      'page': evidence.page,
      'zoom': evidence.zoom.value.storage.toList(),
      'enhanced': evidence.enhanced,
      'inputs': {...adj, 'total': total},
    };
    result['audit'] = audit(result);
    return result;
  }

  Future<void> persist() {
    if (!draft || !dirty) return writing;
    final snapshot = reviewed(),
        ledger = widget.s.ledger,
        id = doc!['receipt_id'];

    dirty = false;
    writing = writing.then((_) async {
      try {
        await ledger.draftChange(id, revision, snapshot);
        revision++;
      } catch (e) {
        dirty = true;
        if (mounted) setState(() => error = message(e));
      }
    });
    return writing;
  }

  Future<void> finish({bool discard = false}) async {
    if (busy) return;
    if (discard) {
      final ok = await sheet<bool>(
        context,
        Builder(
          builder: (c) => Column(
            children: [
              heading('Discard draft?'),
              gap,
              const Text('The receipt and your edits will be removed.'),
              gap,
              action('Discard', () => Navigator.pop(c, true)),
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Keep draft'),
              ),
            ],
          ),
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() => busy = true);
    debounce?.cancel();
    try {
      if (discard) {
        await writing;
        await widget.s.ledger.draftChange(doc!['receipt_id'], revision, null);
        final dir = await receiptDir(doc!['file_path']);
        if (await dir.exists()) await dir.delete(recursive: true);
      } else {
        dirty = true;
        await persist();
        if (dirty && draft) return;
      }
      await widget.s.load();
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) setState(() => error = message(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> compare(Duplicate conflict, int value) async {
    var why = '';
    final answer = await sheet<Object>(
      context,
      StatefulBuilder(
        builder: (ctx, change) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading('Already saved?'),
            gap,
            panel([
              const Text('This purchase', style: caption),
              ...summary({
                'merchant_name': name,
                'transaction_date': day,
                'total_sen': value,
                'transaction_time': optional(clock),
                'invoice_id': optional(reference),
              }),
            ], color: page),
            for (final t in conflict.matches) ...[
              gap,
              panel([
                const Text('Saved purchase', style: caption),
                ...summary(t),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, t),
                  child: const Text('Open saved expense'),
                ),
              ], color: mint),
            ],
            warning(conflict.message),
            if (!conflict.sameInvoice) ...[
              field('Why is it separate?', why, (x) => change(() => why = x)),
              action(
                'Save as separate',
                why.trim().isEmpty ? null : () => Navigator.pop(ctx, why),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Back to editing'),
            ),
          ],
        ),
      ),
    );
    if (answer is Json && mounted) await detail(context, widget.s, answer);
    return answer is String ? answer : null;
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = '';
      bad = '';
    });
    debounce?.cancel();
    try {
      await persist();
      if (!mounted || dirty && draft) return;
      requiredText(name, 'merchant', 160);
      week(b.start, day);
      if (items.isEmpty && category == null) {
        throw const Problem('Choose a category.', 'Category');
      }
      if (items.any(
        (i) => clean(i['description']).isEmpty && clean(i['line']).isEmpty,
      )) {
        throw const Problem('Fill in or remove the empty item.', 'Items');
      }
      if (items.any((i) => i['category_id'] == null)) {
        throw const Problem('Choose a category for each item.', 'Items');
      }
      final int postingCategory = items.isEmpty
          ? category!
          : items.first['category_id'];
      final value = sen(total);
      final checked = doc == null ? null : reviewed(strict: true);
      final s = widget.s;
      Future<int> commit([String? why]) => s.ledger.purchase(
        b.id,
        postingCategory,
        name,
        day,
        value,
        key: op,
        reference: reference,
        time: clock,
        note: note,
        reason: why,
        edit: old?['transaction_id'],
        receiptId: doc?['receipt_id'],
        revision: revision,
        review: checked,
      );
      try {
        await commit();
      } on Duplicate catch (conflict) {
        if (!mounted) return;
        final why = await compare(conflict, value);
        if (why == null) return;
        await commit(why);
      }
      await s.load();
      if (mounted) {
        notify(context, '${rm(value)} saved');
        context.pop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = message(e);
        bad = e is Problem ? e.field ?? '' : '';
      });
      final focus = {
        'merchant': merchantFocus,
        'Amount': totalFocus,
        'Time': timeFocus,
      }[bad];
      focus?.requestFocus();
      final target = {
        'Date': dateKey,
        'Category': catKey,
        'Items': itemKey,
      }[bad]?.currentContext;
      if (target != null && target.mounted) Scrollable.ensureVisible(target);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) {
    final isWide = MediaQuery.sizeOf(c).width >= 840 && !large(c);
    final snapshot = doc == null ? null : reviewed();
    final Json warnings = snapshot?['audit']['field_warnings'] ?? {};
    final Json scanHints = base['audit']?['field_warnings'] ?? {};
    String? hint(String key) {
      if (warnings[key] != null) return warnings[key];
      if (key == 'total_rm' && total != amount(totals['total_sen']) ||
          key == 'merchant_name' && name != header['company_name'] ||
          key == 'transaction_date' && day != header['date']) {
        return null;
      }
      return scanHints[key];
    }

    final original = doc == null
        ? null
        : Original(document: doc!, evidence: evidence);
    final form = scroll(
      [
        if (warnings['general'] != null) warning(warnings['general']),
        if (base['multiple_totals'] == true)
          warning('Several pages show totals. Save one purchase at a time.'),
        if (doc != null && (base['raw_rows'] as List? ?? []).isEmpty)
          warning('No text found. Enter the details or retake.'),
        if (doc != null && !isWide && wide(c))
          ExpansionTile(
            title: const Text('Receipt preview'),
            children: [original!],
          ),
        field(
          'Merchant',
          name,
          (x) => update(() => name = x),
          focus: merchantFocus,
          hint: hint('merchant_name'),
          error: bad == 'merchant' ? error : null,
        ),
        KeyedSubtree(
          key: dateKey,
          child: dateField(
            c,
            'Date',
            day,
            (x) => update(() => day = x),
            hint: bad == 'Date' ? error : hint('transaction_date'),
          ),
        ),
        if (items.isEmpty)
          KeyedSubtree(
            key: catKey,
            child: options<int>(
              'Category',
              categoryNames,
              category,
              (x) => update(() => category = x),
            ),
          ),
        if (bad == 'Category') warning(error),
        field(
          'Total',
          total,
          (x) => update(() {
            total = x;
            only = false;
          }),
          focus: totalFocus,
          money: true,
          hint: hint('total_rm'),
          error: bad == 'Amount' ? error : null,
        ),
        if (original != null && !isWide)
          OutlinedButton.icon(
            onPressed: () =>
                sheet(c, Original(document: doc!, evidence: evidence)),
            icon: const Icon(Icons.zoom_in),
            label: const Text('View original'),
          ),
        if (old != null) pair('Previously saved', rm(old!['total_sen'])),
        gap,
        field(
          'Reference (optional)',
          reference,
          (x) => update(() => reference = x),
        ),
        field(
          'Time (optional)',
          clock,
          (x) => update(() => clock = x),
          focus: timeFocus,
          hint: '24-hour time, like 18:40',
          error: bad == 'Time' ? error : null,
        ),
        field('Note (optional)', note, (x) => update(() => note = x)),
        if (doc != null) ...[
          KeyedSubtree(key: itemKey, child: heading('Items (${items.length})')),
          for (final k in ['items', 'subtotal', 'cash'])
            if (warnings[k] != null) warning(warnings[k]),
          if (bad == 'Items') warning(error),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('I checked the printed total'),
            subtitle: const Text('Use the total if items are incomplete.'),
            value: only,
            onChanged: (v) => update(() => only = v!),
          ),
          if (warnings['items'] != null && items.isNotEmpty)
            field(
              'Reason for difference',
              reason,
              (v) => update(() => reason = v),
            ),
          for (final item in items)
            Padding(
              key: ObjectKey(item),
              padding: const EdgeInsets.only(bottom: 12),
              child: panel([
                field(
                  'Item',
                  item['description'] ?? '',
                  (x) => update(() {
                    item['description'] = x;
                    if (item['category_id'] == null ||
                        item['suggested'] == true) {
                      suggest(item);
                    }
                  }),
                ),
                KeyedSubtree(
                  key: ValueKey(item['category_id']),
                  child: options<int>(
                    item['suggested'] == true
                        ? 'Item category · Suggested'
                        : 'Item category',
                    categoryNames,
                    item['category_id'],
                    (x) => update(() {
                      item['category_id'] = x;
                      item['suggested'] = false;
                    }),
                  ),
                ),
                field(
                  'Quantity',
                  item['quantity'] ?? '1',
                  (x) => update(() => item['quantity'] = x),
                ),
                field(
                  'Unit price',
                  item['unit'],
                  (x) => update(() => item['unit'] = x),
                  money: true,
                  signed: true,
                ),
                field(
                  'Line total',
                  item['line'],
                  (x) => update(() => item['line'] = x),
                  money: true,
                  signed: true,
                ),
                TextButton(
                  onPressed: () => update(() => items.remove(item)),
                  child: const Text('Remove item'),
                ),
              ]),
            ),
          TextButton.icon(
            onPressed: () => update(
              () => items.add({
                'description': '',
                'category_id': null,
                'quantity': '1',
                'unit': '',
                'line': '',
              }),
            ),
            icon: const Icon(Icons.add),
            label: const Text('Add item'),
          ),
          ExpansionTile(
            title: const Text('Adjustments'),
            children: [
              for (final entry in adjustments.entries)
                field(
                  entry.value,
                  adj[entry.key]!,
                  (x) => update(() => adj[entry.key] = x),
                  money: true,
                  signed: entry.key == 'rounding' || entry.key == 'discount',
                ),
              CheckboxListTile(
                title: const Text('Tax included'),
                value: inclusive,
                onChanged: (v) => update(() => inclusive = v!),
              ),
            ],
          ),
          ExpansionTile(
            title: const Text('Receipt text'),
            children: [
              SelectableText((base['raw_rows'] as List? ?? []).join('\n')),
            ],
          ),
          if (items.isNotEmpty) categoryTotals(snapshot!),
          gap,
        ],
        if (error.isNotEmpty) warning(error),
        if (!b.closed)
          action(
            old == null ? 'Save expense' : 'Save changes',
            busy ? null : save,
          ),
        if (draft) ...[
          TextButton(
            onPressed: busy ? null : () => finish(),
            child: const Text('Finish later'),
          ),
          TextButton(
            onPressed: busy ? null : () => finish(discard: true),
            child: const Text('Discard draft'),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: busy ? null : () => c.push('/scan'),
                child: const Text('Retake'),
              ),
              TextButton(
                onPressed: busy ? null : () => c.push('/manual'),
                child: const Text('Enter manually'),
              ),
            ],
          ),
        ],
      ],
      controller: controller,
      key: bodyKey,
    );
    return PopScope(
      canPop: !draft,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) finish();
      },
      child: screen(
        old != null
            ? 'Edit purchase'
            : doc == null
            ? 'Add manually'
            : 'Review',
        Row(
          children: [
            if (isWide && original != null)
              Expanded(child: SingleChildScrollView(child: original)),
            Expanded(
              child: AbsorbPointer(absorbing: busy || b.closed, child: form),
            ),
          ],
        ),
      ),
    );
  }
}
