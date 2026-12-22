import 'dart:convert';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../scanner/audit.dart';
import 'rules.dart';

const sources = [
  'PTPTN',
  'Scholarship',
  'Zakat',
  'Family Allowance',
  'Part-Time Wages',
  'Other',
];
const expenseTable = 'expense_transaction',
    receiptTable = 'receipt_document',
    aidTable = 'funding_aid',
    categoryTable = 'budget_category';

class Budget {
  final Json term;
  final Rows categories, expenses, funding, drafts;
  final String asOf;
  Budget(
    this.term,
    this.categories,
    this.expenses,
    this.funding,
    this.drafts,
    this.asOf,
  );
  int get id => term['semester_id'];
  bool get closed => term['status'] == 'closed';
  String get start => term['start_date'];
  String get end => term['end_date'];
  int get current => asOf.compareTo(start) < 0
      ? 1
      : asOf.compareTo(end) > 0
      ? 14
      : week(start, asOf);
  int get planned => categories.sum('planned_sen');
  int get pending =>
      funding.where((f) => f['status'] == 'pending').sum('amount_sen');
  int get received => funding
      .where(
        (f) =>
            f['status'] == 'received' &&
            asOf.compareTo(f['received_date']) >= 0,
      )
      .sum('amount_sen');
  int get opening => term['rollover_sen'];
  int get available => opening + received - spent;
  int get spent => toDate().sum('total_sen');
  int get finalCash =>
      opening +
      funding.where((f) => f['status'] == 'received').sum('amount_sen') -
      expenses.sum('total_sen');
  Iterable<Json> toDate([int? category]) => expenses.where(
    (t) =>
        asOf.compareTo(t['transaction_date']) >= 0 &&
        (category == null || t['category_id'] == category),
  );
  Iterable<Json> filter({int? w, int? category}) => expenses.where(
    (t) =>
        (w == null || week(start, t['transaction_date']) == w) &&
        (category == null || t['category_id'] == category),
  );
  int planFor(int w) =>
      categories.fold(0, (sum, c) => sum + allocation(c['planned_sen'], w));
  String range(int w) =>
      '${display(plus(start, 7 * (w - 1)))} – ${display(plus(start, 7 * w - 1))}';
}

class Ledger {
  final Database db;
  Ledger(this.db);
  static Future<Ledger> open({DatabaseFactory? factory, String? path}) async {
    final sql = await rootBundle.loadString('assets/db/001_initial.sql');
    final database = await (factory ?? databaseFactory).openDatabase(
      path ?? p.join(await getDatabasesPath(), 'ledger.db'),
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          for (final query
              in sql
                  .split(';')
                  .map((s) => s.trim())
                  .where((s) => s.isNotEmpty)) {
            await db.execute(query);
          }
        },
      ),
    );
    return Ledger(database);
  }

  Future<Rows> terms() => db.query('semester', orderBy: 'start_date DESC');
  Future<Json> _one(
    DatabaseExecutor tx,
    String table,
    String key,
    int id,
  ) async {
    final result = await tx.query(table, where: '$key=?', whereArgs: [id]);
    if (result.isEmpty) {
      throw const Problem('This record is no longer available.');
    }
    return result.single;
  }

  Future<Json> _open(DatabaseExecutor tx, int id) async {
    final term = await _one(tx, 'semester', 'semester_id', id);
    if (term['status'] != 'open') {
      throw const Problem('Closed semesters are read-only.');
    }
    return term;
  }

  Future<Budget> budget(int id, {String? asOf}) =>
      db.transaction((tx) => _budget(tx, id, asOf));
  Future<Budget> _budget(DatabaseExecutor tx, int id, [String? asOf]) async {
    final term = await _one(tx, 'semester', 'semester_id', id);
    String ref = today();
    if (ref.compareTo(term['end_date']) > 0 || term['status'] == 'closed') {
      ref = term['end_date'];
    } else if (ref.compareTo(term['start_date']) < 0) {
      ref = term['start_date'];
    }
    if (asOf != null) {
      date(asOf);
      ref = asOf;
    }
    final cats = await tx.query(
      categoryTable,
      where: 'semester_id=?',
      whereArgs: [id],
      orderBy: 'category_id',
    );
    final expenses = await tx.rawQuery(
      'SELECT t.*,c.category_name FROM expense_transaction t JOIN budget_category c USING(category_id) WHERE t.semester_id=? ORDER BY transaction_date DESC, transaction_id DESC',
      [id],
    );
    final aid = await tx.query(
      aidTable,
      where: 'semester_id=?',
      whereArgs: [id],
      orderBy: 'status, funding_id DESC',
    );
    final drafts = await tx.query(
      receiptTable,
      where: "status='draft'",
      orderBy: 'receipt_id DESC',
    );
    return Budget(
      term,
      cats,
      expenses,
      aid,
      drafts
          .where(
            (d) =>
                (jsonDecode(d['draft_json'] as String)['semester_id'] ?? id) ==
                id,
          )
          .toList(),
      ref,
    );
  }

  // Store the result in the same write transaction as the mutation.
  Future<int> _once(
    String scope,
    String key,
    Json payload,
    Future<int> Function(Transaction) write,
  ) async {
    requiredText(key, 'request');
    final hash = digest(payload);
    return db.transaction((tx) async {
      final previous = await tx.query(
        'operation_log',
        where: 'operation_scope=? AND request_id=?',
        whereArgs: [scope, key],
      );
      if (previous.isNotEmpty) {
        if (previous.single['payload_hash'] != hash) {
          throw const Problem(
            'Already saved with different details. Reopen it to edit.',
          );
        }
        return jsonDecode(previous.single['result_json'] as String) as int;
      }
      final id = await write(tx);
      await tx.insert('operation_log', {
        'operation_scope': scope,
        'request_id': key,
        'payload_hash': hash,
        'result_json': jsonEncode(id),
      });
      return id;
    });
  }

  Future<int> create(
    String name,
    String start,
    int rollover,
    Rows categories, {
    int? previous,
    required String key,
  }) => _once(
    previous == null ? 'semester_create' : 'semester_close',
    key,
    {
      'name': name,
      'start': start,
      'opening': rollover,
      'categories': categories,
      'previous': previous,
    },
    (tx) async {
      final end = plus(start, 97);
      if (rollover < 0) {
        throw const Problem('Opening funds cannot be negative.');
      }
      var funds = rollover;
      var plans = categories;
      if (previous != null) {
        await _open(tx, previous);
        final b = await _budget(tx, previous);
        if (start.compareTo(b.end) <= 0) {
          throw Problem('Start after ${display(b.end)}.', 'Date');
        }
        funds = max(0, b.finalCash);
        plans = [
          for (final c in b.categories)
            {
              'category_name': c['category_name'],
              'planned_sen': c['planned_sen'],
            },
        ];
        await tx.update(
          'semester',
          {'status': 'closed'},
          where: 'semester_id=?',
          whereArgs: [previous],
        );
      }
      if ((await tx.query(
        'semester',
        where: 'start_date<=? AND end_date>=?',
        whereArgs: [end, start],
      )).isNotEmpty) {
        throw const Problem('These dates overlap another semester.', 'Date');
      }
      final id = await tx.insert('semester', {
        'semester_name': requiredText(name, 'semester name'),
        'start_date': start,
        'end_date': end,
        'rollover_sen': funds,
        'previous_semester_id': previous,
      });
      await _categories(tx, id, plans);
      return id;
    },
  );
  Future<void> categories(int id, Rows plans) => db.transaction((tx) async {
    await _open(tx, id);
    await _categories(tx, id, plans);
  });
  Future<void> _categories(Transaction tx, int id, Rows plans) async {
    if (plans.isEmpty) throw const Problem('Keep at least one category.');
    final names = <String>{};
    final old = await tx.query(
      categoryTable,
      where: 'semester_id=?',
      whereArgs: [id],
    );
    final ids = old.map((e) => e['category_id']).toSet();
    // Temporary names allow a swap without a transient uniqueness violation.
    for (final cid in ids) {
      await tx.update(
        categoryTable,
        {'category_name': requestId()},
        where: 'category_id=?',
        whereArgs: [cid],
      );
    }
    for (final plan in plans) {
      final name = requiredText(plan['category_name'], 'category name', 80);
      if (!names.add(normalized(name))) {
        throw const Problem('Choose a different name for each category.');
      }
      if (plan['planned_sen'] is! int || plan['planned_sen'] < 0) {
        throw const Problem('Check the category amount.');
      }
      final values = {
        'semester_id': id,
        'category_name': name,
        'planned_sen': plan['planned_sen'],
      };
      final cid = plan['category_id'];
      if (cid == null) {
        await tx.insert(categoryTable, values);
      } else {
        if (!ids.remove(cid)) {
          throw const Problem('Choose a category from this semester.');
        }
        await tx.update(
          categoryTable,
          values,
          where: 'category_id=?',
          whereArgs: [cid],
        );
      }
    }
    for (final cid in ids) {
      if ((await tx.query(
        expenseTable,
        where: 'category_id=?',
        whereArgs: [cid],
        limit: 1,
      )).isNotEmpty) {
        throw const Problem('Keep categories with saved expenses.');
      }
      await tx.delete(categoryTable, where: 'category_id=?', whereArgs: [cid]);
    }
  }

  Future<int> fund(
    int id,
    String type,
    String name,
    int value, {
    String? expected,
    String? received,
    String? memo,
    required String key,
  }) => _once(
    'funding_create',
    key,
    {
      'id': id,
      'type': type,
      'name': name,
      'amount': value,
      'expected': expected,
      'received': received,
      'memo': memo,
    },
    (tx) async {
      await _open(tx, id);
      if (!sources.contains(type) || value <= 0) {
        throw const Problem('Check funding type and amount.');
      }
      if (expected != null) date(expected);
      if (received != null) date(received);
      return tx.insert(aidTable, {
        'semester_id': id,
        'source_type': type,
        'source_name': requiredText(name, 'funding source'),
        'amount_sen': value,
        'status': received == null ? 'pending' : 'received',
        'expected_date': expected,
        'received_date': received,
        'request_id': key,
        'memo': optional(memo),
      });
    },
  );
  Future<int> receive(
    int fundingId,
    int value,
    String day, {
    String? memo,
    required String key,
  }) => _once(
    'funding_receive',
    key,
    {'id': fundingId, 'value': value, 'date': day, 'memo': memo},
    (tx) async {
      date(day);
      final row = await _one(tx, aidTable, 'funding_id', fundingId);
      await _open(tx, row['semester_id']);
      final int pending = row['status'] == 'pending' ? row['amount_sen'] : 0;
      if (value <= 0 || value > pending) {
        throw Problem('Only ${rm(pending)} remains pending.', 'Amount');
      }
      final fields = {
        'received_date': day,
        'status': 'received',
        'memo': optional(memo) ?? row['memo'],
      };
      if (value == pending) {
        await tx.update(
          aidTable,
          fields,
          where: 'funding_id=?',
          whereArgs: [fundingId],
        );
        return fundingId;
      }
      await tx.update(
        aidTable,
        {'amount_sen': pending - value},
        where: 'funding_id=?',
        whereArgs: [fundingId],
      );
      return tx.insert(
        aidTable,
        {
            ...row,
            ...fields,
            'parent_funding_id': fundingId,
            'amount_sen': value,
            'request_id': key,
          }
          ..remove('funding_id')
          ..remove('created_at'),
      );
    },
  );

  Future<Json?> byHash(String hash) async => (await db.query(
    receiptTable,
    where: 'file_hash=?',
    whereArgs: [hash],
  )).firstOrNull;
  Future<Json> receipt(int id) => _one(db, receiptTable, 'receipt_id', id);
  Future<Json> register(
    int term,
    String hash,
    String folder,
    String name,
    String type,
    Json draft,
    Json raw,
  ) => db.transaction((tx) async {
    final existing = await tx.query(
      receiptTable,
      where: 'file_hash=?',
      whereArgs: [hash],
    );
    if (existing.isNotEmpty) return existing.single;
    await _open(tx, term);
    final id = await tx.insert(receiptTable, {
      'public_id': folder,
      'file_hash': hash,
      'file_path': folder,
      'original_filename': name,
      'media_type': type,
      'page_count': draft['page_count'] ?? 1,
      'draft_json': jsonEncode({...draft, 'semester_id': term}),
      'raw_ocr_json': jsonEncode(raw),
      'confidence_flag': draft['audit']?['low_confidence_flag'] ?? 1,
    });
    return _one(tx, receiptTable, 'receipt_id', id);
  });
  Future<void> draftChange(int id, int revision, Json? draft) =>
      db.transaction((tx) async {
        final row = await _one(tx, receiptTable, 'receipt_id', id);
        final original = jsonDecode(row['draft_json']);
        await _open(tx, original['semester_id']);
        if (row['status'] != 'draft' || row['draft_revision'] != revision) {
          throw const Problem('This draft changed. Reopen it first.');
        }
        if (draft == null) {
          await tx.delete(receiptTable, where: 'receipt_id=?', whereArgs: [id]);
        } else {
          await tx.update(
            receiptTable,
            {
              'draft_json': jsonEncode({
                ...draft,
                'semester_id': original['semester_id'],
              }),
              'draft_revision': revision + 1,
            },
            where: 'receipt_id=?',
            whereArgs: [id],
          );
        }
      });

  Future<int> purchase(
    int term,
    int category,
    String merchant,
    String day,
    int value, {
    required String key,
    String? reference,
    String? time,
    String? note,
    String? reason,
    int? edit,
    int? receiptId,
    int? revision,
    Json? review,
  }) => _once(
    edit != null
        ? 'edit'
        : receiptId == null
        ? 'manual'
        : 'confirm',
    key,
    {
      'term': term,
      'category': category,
      'merchant': merchant,
      'day': day,
      'value': value,
      'reference': reference,
      'time': time,
      'note': note,
      'reason': reason,
      'edit': edit,
      'receipt': receiptId,
      'revision': revision,
      'review': review,
    },
    (tx) async {
      final sem = await _open(tx, term);
      week(sem['start_date'], day);
      if ((await _one(
            tx,
            categoryTable,
            'category_id',
            category,
          ))['semester_id'] !=
          term) {
        throw const Problem('Choose a category in this semester.');
      }
      if (value <= 0) throw const Problem('Enter more than RM0.00.', 'Amount');
      final name = requiredText(merchant, 'merchant', 160),
          ref = optional(reference, 80),
          clock = timeOf(time);
      final hash = fingerprint(name, day, value), inv = invoiceKey(name, ref);
      final old = edit == null
          ? null
          : await _one(tx, expenseTable, 'transaction_id', edit);
      if (old != null &&
          (old['semester_id'] != term ||
              old['revision'] != revision ||
              receiptId != null && receiptId != old['receipt_id'])) {
        throw const Problem('This purchase changed. Reopen it first.');
      }
      final int? rid = old == null ? receiptId : old['receipt_id'];
      final matches = await tx.query(
        expenseTable,
        where: '(duplicate_hash=? OR invoice_key=?) AND transaction_id!=?',
        whereArgs: [hash, inv ?? '', edit ?? -1],
      );
      final why = matches.isEmpty ? null : optional(reason);
      final unique = identity(matches, hash, inv, ref, clock, why);
      if (rid != null) {
        final r = await _one(tx, receiptTable, 'receipt_id', rid);
        if (old == null &&
            (r['status'] != 'draft' ||
                r['draft_revision'] != revision ||
                jsonDecode(r['draft_json'])['semester_id'] != term)) {
          throw const Problem('This receipt changed. Reopen it first.');
        }
        final Json checked = jsonDecode(
          jsonEncode(
            review ??
                (old == null ? null : jsonDecode(r['confirmed_json'])) ??
                {},
          ),
        );
        checked['header'] = {
          ...?checked['header'] as Json?,
          'company_name': name,
          'date': day,
          'invoice_id': ref,
          'time': clock,
        };
        checked['summary'] = {
          ...?checked['summary'] as Json?,
          'total_sen': value,
        };
        checked['items'] ??= [];
        final check = audit(checked);
        if (!check['math_passed'] &&
            checked['total_only_confirmed'] != true &&
            (check['difference_sen'] == null ||
                optional(checked['discrepancy_reason']) == null)) {
          throw const Problem(
            'Confirm the printed total or correct the items.',
            'Items',
          );
        }
        checked.addAll({
          'audit': check,
          'status': 'confirmed',
          'category_id': category,
          'memo': optional(note),
        });
        await tx.update(
          receiptTable,
          {
            'confirmed_json': jsonEncode(checked),
            'status': 'confirmed',
            'confidence_flag': check['low_confidence_flag'],
          },
          where: 'receipt_id=?',
          whereArgs: [rid],
        );
      }
      final fields = {
        'semester_id': term,
        'category_id': category,
        'merchant_name': name,
        'transaction_date': day,
        'transaction_time': clock,
        'invoice_id': ref,
        'invoice_key': inv,
        'total_sen': value,
        'entry_source': rid == null ? 'manual' : 'scan',
        'receipt_id': rid,
        'duplicate_hash': hash,
        'confirmed_identity': unique,
        'duplicate_resolution_reason': why,
        'memo': optional(note),
      };
      if (edit == null) {
        return tx.insert(expenseTable, {...fields, 'request_id': key});
      }
      await tx.update(
        expenseTable,
        {
          ...fields,
          'revision': revision! + 1,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'transaction_id=?',
        whereArgs: [edit],
      );
      return edit;
    },
  );
}
