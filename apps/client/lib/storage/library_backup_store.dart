import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'library_database.dart';
import 'runtime_storage_paths.dart';

class LibraryBackupFailure implements Exception {
  const LibraryBackupFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Copies databases through SQLite, including committed pages still in the WAL.
class LibraryBackupStore {
  const LibraryBackupStore(this.paths);

  final RuntimeStoragePaths paths;

  Future<File> create() async {
    final live = await paths.databaseFile();
    final folder = await paths.databaseBackups();
    return Isolate.run(() async {
      final schema = await _currentSchema();
      final source = _readSnapshot(live);
      try {
        schema.check(source);
        return await _publish(source, folder, schema);
      } finally {
        source.close();
      }
    });
  }

  Future<void> validate(File selection) async {
    final live = await paths.databaseFile();
    await Isolate.run(() async {
      final schema = await _currentSchema();
      final source = _openSelection(selection, live);
      try {
        schema.check(source);
        _checkIntegrity(source);
      } finally {
        source.close();
      }
    });
  }

  /// The caller has closed the live repository and all local player windows.
  /// SQLite keeps the target file locked from the safety snapshot through the
  /// restore, and rolls back a failed copy in the destination transaction.
  Future<File> restore(File selection) async {
    final live = await paths.databaseFile();
    final folder = await paths.databaseBackups();
    return Isolate.run(() async {
      final schema = await _currentSchema();
      final source = _openSelection(selection, live);
      try {
        // Hold the same SQLite read snapshot from validation to copying.
        schema.check(source);
        _checkIntegrity(source);
        final target = sqlite3.open(live.path, mode: OpenMode.readWrite);
        try {
          target.execute('PRAGMA busy_timeout = 5000');
          target.execute('PRAGMA locking_mode = EXCLUSIVE');
          target.execute('BEGIN EXCLUSIVE');
          target.execute('COMMIT');
          schema.check(target);
          final safety = await _publish(target, folder, schema, safety: true);
          await source.backup(target, nPage: -1).drain<void>();
          // Restoring library state is not a new intent to update Trakt.
          target.execute('DELETE FROM trakt_outbox');
          return safety;
        } on SqliteException catch (error) {
          if (error.resultCode == SqlError.SQLITE_BUSY ||
              error.resultCode == SqlError.SQLITE_LOCKED) {
            throw const LibraryBackupFailure('当前数据库正在被其他进程使用，请关闭后重试。');
          }
          rethrow;
        } finally {
          target.close();
        }
      } finally {
        source.close();
      }
    });
  }
}

Database _openSelection(File selection, File live) {
  try {
    final selected = File(selection.resolveSymbolicLinksSync());
    if (!selected.existsSync()) {
      throw const LibraryBackupFailure('找不到所选的备份文件。');
    }
    if (FileSystemEntity.identicalSync(selected.path, live.path)) {
      throw const LibraryBackupFailure('请选择备份文件，当前数据库不能用于恢复。');
    }
    return _readSnapshot(selected);
  } on FileSystemException {
    throw const LibraryBackupFailure('无法读取所选备份，请检查文件是否存在及访问权限。');
  } on SqliteException {
    throw const LibraryBackupFailure('无法打开所选备份，请检查文件是否有效。');
  }
}

Database _readSnapshot(File file) {
  final database = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    database.execute('PRAGMA busy_timeout = 5000');
    database.execute('PRAGMA trusted_schema = OFF');
    database.execute('BEGIN');
    // Establish the read lock before invoking the online backup API.
    database.select('PRAGMA user_version');
    return database;
  } catch (_) {
    database.close();
    rethrow;
  }
}

const _schemaQuery = '''
  SELECT type, name, sql FROM sqlite_schema
  WHERE sql IS NOT NULL AND substr(name, 1, 7) <> 'sqlite_'
  ORDER BY type, name
''';

Future<_BackupSchema> _currentSchema() async {
  final database = LibraryDatabase(NativeDatabase.memory());
  try {
    final rows = await database.customSelect(_schemaQuery).get();
    return _BackupSchema(database.schemaVersion, [
      for (final row in rows) _schemaEntry(row.data),
    ]);
  } finally {
    await database.close();
  }
}

String _schemaEntry(Map<String, Object?> row) =>
    '${row['type']}:${row['name']}:${row['sql']}';

class _BackupSchema {
  const _BackupSchema(this.version, this.entries);

  final int version;
  final List<String> entries;

  void check(Database database) {
    final actualVersion = database
        .select('PRAGMA user_version')
        .single
        .values
        .single;
    final actual = database.select(_schemaQuery).map(_schemaEntry).toList();
    if (actualVersion != version ||
        actual.length != entries.length ||
        Iterable<int>.generate(entries.length)
            .any((i) => entries[i] != actual[i])) {
      throw const LibraryBackupFailure('数据库结构与当前 ReelNest 版本不一致。');
    }
  }
}

void _checkIntegrity(Database database) {
  final rows = database.select('PRAGMA integrity_check');
  if (rows.length != 1 ||
      rows.single.values.single != 'ok' ||
      database
          .select('SELECT 1 FROM pragma_foreign_key_check LIMIT 1')
          .isNotEmpty) {
    throw const LibraryBackupFailure('数据库完整性校验失败。');
  }
}

Future<File> _publish(
  Database source,
  Directory folder,
  _BackupSchema schema, {
  bool safety = false,
}) async {
  final staging = folder.createTempSync('.snapshot-');
  final pending = File(p.join(staging.path, 'snapshot.sqlite'));
  try {
    final output = sqlite3.open(pending.path);
    try {
      output.execute('PRAGMA synchronous = FULL');
      await source.backup(output, nPage: -1).drain<void>();
      // Release the live reader before verifying the snapshot on disk.
      if (!safety) source.execute('COMMIT');
      // SQLite can inherit the source's WAL header. Publish a single file
      // that can be moved and opened without any sidecars.
      final mode = output.select('PRAGMA journal_mode = DELETE');
      if (mode.single.values.single != 'delete') {
        throw const LibraryBackupFailure('无法生成独立的数据库备份文件。');
      }
      schema.check(output);
      _checkIntegrity(output);
    } finally {
      output.close();
    }
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(
      RegExp(r'[-:.]'),
      '',
    );
    final kind = safety ? 'pre-restore' : 'backup';
    final suffix = p.basename(staging.path).substring('.snapshot-'.length);
    return pending.renameSync(
      p.join(folder.path, 'ReelNest-$kind-$stamp-$suffix.sqlite'),
    );
  } finally {
    // The staging directory is owned by this operation. A failed cleanup
    // must not turn an already published snapshot into a reported failure.
    try {
      staging.deleteSync(recursive: true);
    } on FileSystemException {
      // A staged file is never offered as a completed backup.
    }
  }
}
