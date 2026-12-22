import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:path/path.dart' as p;
import 'rules.dart';

/// Maintenance utility. Call only after closing all database connections.
/// Keep backups in private storage because they include original receipts.
class LocalBackup {
  static final _allowed = RegExp(
    r'^(ledger\.db|receipts/[a-zA-Z0-9_-]{24}/(original|[1-5]-(original|enhanced)\.png))$',
  );
  static Future<void> save(
    File database,
    Directory receipts,
    File destination,
  ) async {
    if (await destination.exists()) {
      throw const Problem('Choose a new backup name.');
    }
    final wal = File('${database.path}-wal');
    if (await wal.exists() && await wal.length() > 0) {
      throw const Problem('Close the ledger before making a backup.');
    }
    final zip = ZipFileEncoder()..create(destination.path);
    try {
      await zip.addFile(database, 'ledger.db');
      if (await receipts.exists()) {
        await for (final entry in receipts.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entry is! File) continue;
          final name =
              'receipts/${p.split(p.relative(entry.path, from: receipts.path)).join('/')}';
          if (_allowed.hasMatch(name)) await zip.addFile(entry, name);
        }
      }
    } finally {
      await zip.close();
    }
  }

  /// Restore to a new private directory. Never overwrite a running ledger.
  static Future<void> restore(File archive, Directory target) async {
    if (await FileSystemEntity.type(target.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const Problem('Choose a new folder.');
    }
    final input = InputFileStream(archive.path);
    final temp = await target.parent.createTemp('restore-');
    try {
      final files = ZipDecoder().decodeStream(input, verify: true);
      final seen = <String>{};
      for (final entry in files) {
        if (!entry.isFile ||
            entry.isSymbolicLink ||
            !_allowed.hasMatch(entry.name) ||
            !seen.add(entry.name.toLowerCase())) {
          throw const Problem('This backup is incomplete.');
        }
        final out = File(p.joinAll([temp.path, ...entry.name.split('/')]));
        await out.parent.create(recursive: true);
        final stream = OutputFileStream(out.path);
        try {
          entry.writeContent(stream);
        } finally {
          await stream.close();
        }
      }
      if (!seen.contains('ledger.db')) throw const Problem('Missing ledger.');
      await temp.rename(target.path);
    } finally {
      await input.close();
      if (await temp.exists()) await temp.delete(recursive: true);
    }
  }
}
