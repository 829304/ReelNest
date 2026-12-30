import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' show Database;
// Local background connections wrap initialization errors in this public type.
// Drift marks its wire protocol experimental; both peers use our locked version.
// ignore: experimental_member_use
import 'package:drift/remote.dart';

import '../domain/media_order.dart';
import 'runtime_storage_paths.dart';

class LibrarySchemaMismatch implements Exception {
  const LibrarySchemaMismatch();
  static const message = '本地开发数据库结构与当前版本不一致，请备份后重新初始化。媒体文件未受影响。';
  static bool isCause(Object error) =>
      error is LibrarySchemaMismatch ||
      (error is DriftRemoteException &&
          error.remoteCause.toString() == message);
  @override
  String toString() => message;
}

class _TransactionLifetime {
  bool active = true;
}

/// Explicit SQL schema, owned solely by ReelNest. No old MediaLib DB is opened.
class LibraryDatabase extends GeneratedDatabase {
  LibraryDatabase(super.executor);

  // A second desktop window can open while the main window commits its
  // startup transaction. Keep SQLite waiting through that short exclusive
  // window instead of surfacing a transient `database is locked` error.
  static const _busyTimeout = 'PRAGMA busy_timeout = 15000';

  // SQLite collations are connection-local, including in the background isolate.
  static void setup(Database database) {
    // Drift reads user_version before beforeOpen. A main-window commit can
    // briefly hold an exclusive lock even on an already initialized library.
    database.execute(_busyTimeout);
    // The first connection enables WAL for future windows. A later window may
    // open while another process holds an exclusive startup lock, in which
    // case SQLite rejects the idempotent journal-mode write. The existing WAL
    // mode remains usable, so leave it unchanged and continue to schema reads.
    try {
      database.execute('PRAGMA journal_mode = WAL');
    } catch (error) {
      if (!error.toString().toLowerCase().contains('database is locked')) {
        rethrow;
      }
    }
    database.createCollation(
      name: 'library_title',
      function: (a, b) => libraryTitleCompare(a ?? '', b ?? ''),
    );
  }

  static const currentSchemaVersion = 1;

  final _transactionZone = Object();
  final _transactions = <Future<void>>{};
  Future<void>? _closing;

  bool get inTransaction =>
      (Zone.current[_transactionZone] as _TransactionLifetime?)?.active == true;

  @override
  Future<T> transaction<T>(
    Future<T> Function() action, {
    bool requireNew = false,
  }) {
    if (inTransaction) {
      return super.transaction(action, requireNew: requireNew);
    }
    if (_closing != null) {
      return Future.error(StateError('Database is closing'));
    }
    final lifetime = _TransactionLifetime();
    final work = runZoned(
      () => super.transaction(action, requireNew: requireNew),
      zoneValues: {_transactionZone: lifetime},
    );
    // Keep the caller's result/error intact, while shutdown only waits for the
    // transaction's commit or rollback to finish, including nested savepoints.
    final settled = work.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    _transactions.add(settled);
    unawaited(
      settled.then((_) {
        lifetime.active = false;
        _transactions.remove(settled);
      }),
    );
    return work;
  }

  @override
  Future<void> close() {
    if (inTransaction) {
      return Future.error(StateError('Cannot close inside a transaction'));
    }
    return _closing ??= _closeAfterTransactions();
  }

  Future<void> _closeAfterTransactions() async {
    await Future.wait(_transactions.toList());
    await super.close();
  }

  factory LibraryDatabase.open() {
    final paths = RuntimeStoragePaths.current;
    return LibraryDatabase(
      LazyDatabase(() async {
        final file = await paths.databaseFile();
        return NativeDatabase.createInBackground(file, setup: setup);
      }),
    );
  }

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => const [];

  // Persistent triggers observe direct SQL and other windows. The counter
  // commits or rolls back with the rows used by the home search projection.
  Future<void> _installSearchRevision() async {
    await customStatement('''
      CREATE TABLE IF NOT EXISTS home_search_revision (
        id INTEGER PRIMARY KEY CHECK (id=1), revision INTEGER NOT NULL
      )
    ''');
    // Even INSERT OR IGNORE needs the writer lock. A player opening an
    // initialized library should be able to read while the main window writes.
    final existing = await customSelect(
      'SELECT 1 FROM home_search_revision WHERE id=1',
    ).getSingleOrNull();
    if (existing == null) {
      await customStatement(
        'INSERT OR IGNORE INTO home_search_revision VALUES(1,0)',
      );
    }
    for (final table in const [
      'sources',
      'media',
      'remote_media_metadata',
      'remote_media_details',
      'local_movie_metadata',
      'local_series_metadata',
      'media_activity',
      'media_library_preferences',
      'playback_states',
      'player_preferences',
    ]) {
      for (final event in const ['INSERT', 'UPDATE', 'DELETE']) {
        await customStatement('''
          CREATE TRIGGER IF NOT EXISTS search_${table}_$event
          AFTER $event ON $table BEGIN
            UPDATE home_search_revision SET revision=revision+1 WHERE id=1;
          END
        ''');
      }
    }
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (_, _, _) async => throw const LibrarySchemaMismatch(),
    onCreate: (m) async {
      await customStatement('''
        CREATE TABLE ignored_health_issues (
          category TEXT NOT NULL, source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          PRIMARY KEY (category, source_id, local_id)
        )
      ''');
      await customStatement('''
        CREATE TABLE sources (
          id TEXT PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL,
          location TEXT NOT NULL, location_key TEXT NOT NULL UNIQUE,
          recursive INTEGER NOT NULL, ignore_hidden INTEGER NOT NULL,
          last_scan INTEGER,
          access_identity TEXT,
          media_type TEXT NOT NULL DEFAULT 'auto',
          minimum_file_size INTEGER NOT NULL DEFAULT 52428800,
          options TEXT NOT NULL DEFAULT '{}',
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE media (
          source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
          local_id TEXT NOT NULL, title TEXT NOT NULL, type TEXT NOT NULL,
          bytes INTEGER NOT NULL, modified INTEGER NOT NULL,
          missing INTEGER NOT NULL DEFAULT 0,
          year INTEGER, season_number INTEGER, episode_number INTEGER,
          series_directory TEXT,
          is_series INTEGER NOT NULL DEFAULT 0,
          identity_kind TEXT NOT NULL,
          parent_id TEXT, original_title TEXT, overview TEXT,
          poster_path TEXT, backdrop_path TEXT,
          PRIMARY KEY (source_id, local_id),
          FOREIGN KEY (source_id, parent_id) REFERENCES media(source_id, local_id)
            DEFERRABLE INITIALLY DEFERRED
        )
      ''');
      await customStatement(
        'CREATE INDEX media_title ON media(source_id, title COLLATE NOCASE, local_id)',
      );
      await customStatement(
        'CREATE INDEX media_parent ON media(source_id, parent_id, season_number, episode_number)',
      );
    },
    beforeOpen: (_) async {
      // Direct executors can be supplied without the native setup callback.
      await customStatement(_busyTimeout);
      final columns = await customSelect('PRAGMA table_info(sources)').get();
      final names = columns.map((row) => row.read<String>('name')).toSet();
      if (!names.containsAll({
        'access_identity',
        'options',
        'updated_at',
        'created_at',
      })) {
        throw const LibrarySchemaMismatch();
      }
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS media_blocked_roots ON media(source_id, local_id)
        WHERE type IN ('private','privateCollection','photo')
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS video_smart_collections (
          id TEXT PRIMARY KEY, name TEXT NOT NULL, media_scope TEXT NOT NULL,
          state_filter TEXT NOT NULL, recency_days INTEGER NOT NULL,
          rules_json TEXT NOT NULL, show_on_home INTEGER NOT NULL DEFAULT 0,
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
        )
      ''');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS index_video_smart_collections_updated_at
        ON video_smart_collections(updated_at)
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS video_manual_collections (
          id TEXT PRIMARY KEY, name TEXT NOT NULL, show_on_home INTEGER NOT NULL,
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS video_manual_collection_items (
          collection_id TEXT NOT NULL REFERENCES video_manual_collections(id) ON DELETE CASCADE,
          source_id TEXT NOT NULL, local_id TEXT NOT NULL, position INTEGER NOT NULL,
          PRIMARY KEY(collection_id,source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id) ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS manual_collection_items_media
        ON video_manual_collection_items(source_id,local_id)
      ''');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS manual_collection_items_position
        ON video_manual_collection_items(collection_id,position)
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS url_video_entries (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL, url TEXT NOT NULL UNIQUE,
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
          PRIMARY KEY(source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS url_video_artwork_operations (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          owner TEXT NOT NULL, manual INTEGER NOT NULL,
          PRIMARY KEY(source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS media_activity (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          updated_at INTEGER NOT NULL,
          PRIMARY KEY(source_id, local_id),
          FOREIGN KEY(source_id, local_id) REFERENCES media(source_id, local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS player_preferences (
          key TEXT PRIMARY KEY, value TEXT NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS metadata_corrections (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          origin TEXT NOT NULL, created_at INTEGER NOT NULL,
          fields TEXT NOT NULL, changes TEXT NOT NULL,
          undone_at INTEGER,
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS metadata_correction_media
          ON metadata_corrections(source_id,local_id,id DESC)
          WHERE undone_at IS NULL
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS trakt_conflicts (
          session_id TEXT NOT NULL, source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          field TEXT NOT NULL, reference TEXT NOT NULL,
          local_value INTEGER NOT NULL, remote_value INTEGER NOT NULL,
          revision TEXT NOT NULL, ignored INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY(session_id,source_id,local_id,field),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS trakt_outbox (
          session_id TEXT NOT NULL, source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          field TEXT NOT NULL, reference TEXT NOT NULL, value INTEGER NOT NULL,
          revision TEXT NOT NULL, created_at INTEGER NOT NULL,
          PRIMARY KEY(session_id,source_id,local_id,field),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      // Current local-movie matching module, independent of server metadata.
      await customStatement('''
        CREATE TABLE IF NOT EXISTS local_movie_metadata (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL, value TEXT NOT NULL,
          PRIMARY KEY(source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS local_series_metadata (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL, value TEXT NOT NULL,
          PRIMARY KEY(source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS local_episode_metadata (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          series_local_id TEXT NOT NULL, value TEXT NOT NULL,
          PRIMARY KEY(source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE,
          FOREIGN KEY(source_id,series_local_id)
            REFERENCES local_series_metadata(source_id,local_id) ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS local_episode_series
          ON local_episode_metadata(source_id,series_local_id)
      ''');
      // This module owns one current table. Idempotent provisioning does not
      // modify existing media/source columns or add a historical upgrade chain.
      await customStatement('''
        CREATE TABLE IF NOT EXISTS playback_states (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          position_ms INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
          watched INTEGER NOT NULL DEFAULT 0, last_played_at INTEGER NOT NULL,
          PRIMARY KEY(source_id, local_id),
          FOREIGN KEY(source_id, local_id) REFERENCES media(source_id, local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE INDEX IF NOT EXISTS media_music_lookup ON media(source_id, local_id)
        WHERE type='music' AND is_series=0 AND missing=0
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS music_track_extras (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          added_at INTEGER, favorite INTEGER NOT NULL DEFAULT 0,
          cleared_remote_at INTEGER, metadata TEXT,
          PRIMARY KEY(source_id, local_id),
          FOREIGN KEY(source_id, local_id) REFERENCES media(source_id, local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TRIGGER IF NOT EXISTS music_first_indexed
        AFTER INSERT ON media WHEN NEW.type='music'
        BEGIN
          INSERT OR IGNORE INTO music_track_extras(source_id,local_id,added_at)
          VALUES (NEW.source_id,NEW.local_id,unixepoch()*1000);
        END
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS music_track_tags (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          modified INTEGER NOT NULL, bytes INTEGER NOT NULL,
          title TEXT, artist TEXT, album TEXT, genre TEXT, track_number INTEGER,
          year INTEGER, duration_ms INTEGER, artwork_ref TEXT,
          PRIMARY KEY(source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS music_play_history (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          last_played_at INTEGER NOT NULL, play_count INTEGER NOT NULL,
          PRIMARY KEY(source_id,local_id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      // Current module-owned marker table; no historical schema branches.
      await customStatement('''
        CREATE TABLE IF NOT EXISTS playback_markers (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL, id TEXT NOT NULL,
          kind TEXT NOT NULL, title TEXT NOT NULL, start_us INTEGER NOT NULL,
          end_us INTEGER, origin TEXT NOT NULL, review_status TEXT NOT NULL,
          detector_identifier TEXT, confidence REAL,
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
          PRIMARY KEY(source_id,local_id,id),
          FOREIGN KEY(source_id,local_id) REFERENCES media(source_id,local_id)
            ON DELETE CASCADE
        )
      ''');
      // Current connector-owned metadata table; no historical schema branches.
      await customStatement('''
        CREATE TABLE IF NOT EXISTS remote_media_metadata (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL, value TEXT NOT NULL,
          PRIMARY KEY(source_id, local_id),
          FOREIGN KEY(source_id, local_id) REFERENCES media(source_id, local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS remote_media_details (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          value TEXT NOT NULL, fetched_at INTEGER NOT NULL,
          PRIMARY KEY(source_id, local_id),
          FOREIGN KEY(source_id, local_id) REFERENCES media(source_id, local_id)
            ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS remote_library_views (
          source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
          library_id TEXT NOT NULL, name TEXT NOT NULL, collection_type TEXT,
          PRIMARY KEY(source_id, library_id)
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS media_library_preferences (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL,
          watchlist INTEGER NOT NULL DEFAULT 0, user_rating REAL,
          created_at INTEGER NOT NULL,
          PRIMARY KEY(source_id, local_id),
          FOREIGN KEY(source_id, local_id) REFERENCES media(source_id, local_id)
            ON DELETE CASCADE
        )
      ''');

      // Track this run's imported identities for successful-scan pruning.
      await customStatement('''
        CREATE TABLE IF NOT EXISTS artwork_disk_cache (
          cache_key TEXT PRIMARY KEY, source_id TEXT NOT NULL REFERENCES sources(id) ON DELETE CASCADE,
          filename TEXT NOT NULL, bytes INTEGER NOT NULL, accessed_at INTEGER NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS video_disk_cache (
          source_id TEXT NOT NULL, local_id TEXT NOT NULL, bundle TEXT NOT NULL, root TEXT NOT NULL,
          filename TEXT NOT NULL, bytes INTEGER NOT NULL, quality_id TEXT NOT NULL,
          quality_label TEXT NOT NULL, created_at INTEGER NOT NULL, accessed_at INTEGER NOT NULL,
          PRIMARY KEY(source_id, local_id),
          FOREIGN KEY(source_id, local_id) REFERENCES media(source_id, local_id) ON DELETE CASCADE
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS video_cache_leases (
          owner TEXT PRIMARY KEY, bundle TEXT NOT NULL, expires_at INTEGER NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS video_cache_staging (
          token TEXT PRIMARY KEY, root TEXT NOT NULL, touched_at INTEGER NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS video_offline_subscriptions (
          id TEXT NOT NULL UNIQUE, source_id TEXT NOT NULL, series_id TEXT NOT NULL,
          title TEXT NOT NULL, mode TEXT NOT NULL, episode_limit INTEGER NOT NULL,
          season INTEGER, quality_id TEXT, enabled INTEGER NOT NULL,
          paused_until INTEGER, expires_at INTEGER, network TEXT NOT NULL,
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL,
          PRIMARY KEY(source_id,series_id),
          FOREIGN KEY(source_id,series_id) REFERENCES media(source_id,local_id) ON DELETE CASCADE
        )
      ''');
      await _installSearchRevision();
      // Imported media are committed per file, as in the original scanner.
      await customStatement('''
        CREATE TEMP TABLE scan_stage (
          run_id TEXT NOT NULL, local_id TEXT NOT NULL,
          PRIMARY KEY (run_id, local_id)
        )
      ''');
    },
  );
}
