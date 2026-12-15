import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/storage/library_backup_store.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/storage/runtime_storage_paths.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/test_directories.dart';

void main() {
  late Directory root;
  late RuntimeStoragePaths paths;
  late File live;
  late LibraryBackupStore store;

  setUp(() async {
    root = await testTempRoot.createTemp('reelnest-library-backup-');
    paths = RuntimeStoragePaths(root: root, portable: true);
    live = await paths.databaseFile();
    store = LibraryBackupStore(paths);
    final library = LibraryDatabase(NativeDatabase(live));
    try {
      await library.transaction(() async {
        await library.customStatement('''
          INSERT INTO sources (
            id, kind, name, location, location_key, recursive,
            ignore_hidden, created_at, updated_at
          ) VALUES ('source', 'localFolder', 'Films', '/media', '/media', 1, 1, 0, 0)
        ''');
        await library.customStatement('''
          INSERT INTO media (source_id, local_id, title, type, bytes, modified, identity_kind)
          VALUES ('source', 'movie', 'Film', 'movie', 0, 0, 'file')
        ''');
        await library.customStatement('''
          INSERT INTO playback_states VALUES ('source', 'movie', 1500, 9000, 0, 0)
        ''');
        await library.customStatement('''
          INSERT INTO video_manual_collections VALUES ('list', 'Saved', 1, 0, 0)
        ''');
        await library.customStatement('''
          INSERT INTO video_manual_collection_items VALUES ('list', 'source', 'movie', 0)
        ''');
      });
    } finally {
      await library.close();
    }
  });

  tearDown(() async {
    expect(p.isWithin(testTempRoot.path, root.path), isTrue);
    await root.delete(recursive: true);
  });

  test(
    'online snapshot includes committed WAL and excludes uncommitted writes',
    () async {
      final writer = sqlite3.open(live.path);
      addTearDown(writer.close);
      expect(
        writer.select('PRAGMA journal_mode = WAL').single.values.single,
        'wal',
      );
      writer.execute('PRAGMA wal_autocheckpoint = 0');
      writer.execute('UPDATE playback_states SET position_ms = 2000');
      expect(File('${live.path}-wal').lengthSync(), greaterThan(0));
      writer.execute('BEGIN IMMEDIATE');
      writer.execute('UPDATE playback_states SET position_ms = 3000');

      final backup = await store.create();
      expect(backup.parent.path, (await paths.databaseBackups()).path);
      expect(p.isWithin(root.path, backup.path), isTrue);
      expect(await _position(backup), 2000);
      expect(File('${backup.path}-wal').existsSync(), isFalse);
      expect(File('${backup.path}-journal').existsSync(), isFalse);
      writer.execute('ROLLBACK');
      await store.validate(backup);
      expect((await backup.parent.list().toList()).map((entry) => entry.path), [
        backup.path,
      ]);
    },
  );

  test('restore reloads progress and collection membership, without replaying Trakt writes', () async {
    final seed = sqlite3.open(live.path);
    try {
      seed.execute("""
        INSERT INTO trakt_outbox VALUES ('session','source','movie','watched','[]',0,'pending',0)
      """);
    } finally {
      seed.close();
    }
    final backup = await store.create();
    final writer = sqlite3.open(live.path);
    try {
      writer.execute('PRAGMA journal_mode = WAL');
      writer.execute('UPDATE playback_states SET position_ms = 4200');
      writer.execute('DELETE FROM video_manual_collection_items');
    } finally {
      writer.close();
    }

    final safety = await store.restore(backup);
    expect(p.basename(safety.path), startsWith('ReelNest-pre-restore-'));
    expect(await _position(safety), 4200);
    expect(await _position(live), 1500);
    final reopened = LibraryDatabase(NativeDatabase(live));
    try {
      expect(
        await reopened.customSelect('SELECT 1 FROM trakt_outbox').get(),
        isEmpty,
      );
      final rows = await reopened
          .customSelect(
            'SELECT collection_id, local_id FROM video_manual_collection_items',
          )
          .get();
      expect(rows.single.read<String>('collection_id'), 'list');
      expect(rows.single.read<String>('local_id'), 'movie');
    } finally {
      await reopened.close();
    }
  });

  test('rejects the live file, corrupt data, and unrelated databases of the same version', () async {
    final corrupt = await File(p.join(root.path, 'broken.sqlite'))
        .writeAsString('not sqlite');
    final foreign = File(p.join(root.path, 'other.sqlite'));
    final other = sqlite3.open(foreign.path);
    other.execute('CREATE TABLE something (value TEXT)');
    other.execute('PRAGMA user_version = 1');
    other.close();
    for (final rejected in [live, corrupt, foreign]) {
      await expectLater(
        store.validate(rejected),
        throwsA(isA<LibraryBackupFailure>()),
      );
      await expectLater(
        store.restore(rejected),
        throwsA(isA<LibraryBackupFailure>()),
      );
      expect(await _position(live), 1500);
    }
    expect(await (await paths.databaseBackups()).list().isEmpty, isTrue);
  });

  test(
    'restore refuses to overwrite a database held by another writer',
    () async {
      final backup = await store.create();
      final writer = sqlite3.open(live.path);
      try {
        writer.execute('UPDATE playback_states SET position_ms = 5400');
        writer.execute('BEGIN IMMEDIATE');
        writer.execute('UPDATE playback_states SET position_ms = 6200');
        await expectLater(
          store.restore(backup),
          throwsA(
            isA<LibraryBackupFailure>().having(
              (error) => error.message,
              'message',
              contains('其他进程'),
            ),
          ),
        );
        writer.execute('ROLLBACK');
      } finally {
        writer.close();
      }
      expect(await _position(live), 5400);
      expect((await backup.parent.list().toList()).map((entry) => entry.path), [
        backup.path,
      ]);
    },
  );
  test('SQLite copy failure preserves the current library and safety copy', () async {
    final backup = await store.create();
    final snapshot = sqlite3.open(backup.path);
    try {
      final pageSize = snapshot.select('PRAGMA page_size').single.values.single;
      snapshot.execute('PRAGMA page_size = ${pageSize == 8192 ? 4096 : 8192}');
      snapshot.execute('VACUUM');
    } finally {
      snapshot.close();
    }
    await store.validate(backup);

    final writer = sqlite3.open(live.path);
    try {
      writer.execute('PRAGMA journal_mode = WAL');
      writer.execute('UPDATE playback_states SET position_ms = 7600');
    } finally {
      writer.close();
    }

    // SQLite cannot change the page size of a WAL-mode destination. The
    // copy must fail after creating the safety snapshot, without replacing it.
    await expectLater(
      store.restore(backup),
      throwsA(
        isA<SqliteException>().having(
          (error) => error.resultCode,
          'SQLite result',
          SqlError.SQLITE_READONLY,
        ),
      ),
    );
    final safety = (await backup.parent.list().toList())
        .whereType<File>()
        .singleWhere(
          (file) => p.basename(file.path).startsWith('ReelNest-pre-restore-'),
        );
    expect(await _position(live), 7600);
    expect(await _position(safety), 7600);
    expect(await _position(backup), 1500);
  });
}

Future<int> _position(File file) async {
  final database = sqlite3.open(file.path, mode: OpenMode.readOnly);
  try {
    return database
            .select('SELECT position_ms FROM playback_states')
            .single['position_ms']
        as int;
  } finally {
    database.close();
  }
}
