import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import '../../../storage/preference_store.dart';
import '../domain/trakt_models.dart';

typedef TraktChange = ({
  MediaIdentity identity,
  String title,
  TraktField field,
  TraktMediaRef reference,
  bool value,
});

typedef TraktPendingChange = ({TraktChange change, String revision});

class TraktLibrary {
  const TraktLibrary(this.database);
  final LibraryDatabase database;
  static const _activeKey = 'trakt.active.session';
  static const _lastSyncKey = 'trakt.last.synced';

  Future<DateTime?> lastSynced() async =>
      DateTime.tryParse(await database.preferenceValue(_lastSyncKey) ?? '');

  Future<void> recordSynced(DateTime time) =>
      database.writePreference(_lastSyncKey, time.toUtc().toIso8601String());

  Future<String?> activeSession() => database.preferenceValue(_activeKey);

  Future<void> enable(String? session) =>
      database.writePreference(_activeKey, session);

  Future<void> reset() => database.transaction(() async {
    await enable(null);
    await database.writePreference(_lastSyncKey, null);
    await database.customStatement('DELETE FROM trakt_outbox');
    await database.customStatement('DELETE FROM trakt_conflicts');
  });

  static const _media = r'''
    SELECT m.source_id,m.local_id,m.title,m.type,m.season_number,m.episode_number,
      COALESCE(p.watched,json_extract(r.value,'$.watched'),0) AS watched,
      COALESCE(v.watchlist,0) AS watchlist,
      CASE WHEN m.type='episode' THEN COALESCE(
        json_extract(parentSeries.value,'$.candidate.id'),
        json_extract(parentRemote.value,'$.tmdbId'),
        json_extract(parentDetails.value,'$.tmdbId'))
      ELSE COALESCE(
        json_extract(movie.value,'$.candidate.id'),
        json_extract(series.value,'$.candidate.id'),
        json_extract(r.value,'$.tmdbId'),
        json_extract(detail.value,'$.tmdbId'))
      END AS tmdb_id
    FROM media m JOIN sources s ON s.id=m.source_id
    LEFT JOIN remote_media_metadata r USING(source_id,local_id)
    LEFT JOIN remote_media_details detail USING(source_id,local_id)
    LEFT JOIN local_movie_metadata movie USING(source_id,local_id)
    LEFT JOIN local_series_metadata series USING(source_id,local_id)
    LEFT JOIN playback_states p USING(source_id,local_id)
    LEFT JOIN media_library_preferences v USING(source_id,local_id)
    LEFT JOIN local_series_metadata parentSeries ON parentSeries.source_id=m.source_id
      AND parentSeries.local_id=m.parent_id
    LEFT JOIN remote_media_metadata parentRemote ON parentRemote.source_id=m.source_id
      AND parentRemote.local_id=m.parent_id
    LEFT JOIN remote_media_details parentDetails ON parentDetails.source_id=m.source_id
      AND parentDetails.local_id=m.parent_id
    WHERE m.type IN ('movie','tvShow','episode') AND m.missing=0
      AND s.media_type NOT IN ('private','privateCollection','photo','music','homeVideo')
      AND NOT EXISTS (
        WITH RECURSIVE ancestry(type,parent_id) AS (
          SELECT m.type,m.parent_id
          UNION
          SELECT pm.type,pm.parent_id FROM media pm
          JOIN ancestry a ON pm.local_id=a.parent_id
          WHERE pm.source_id=m.source_id
        )
        SELECT 1 FROM ancestry WHERE type IN ('private','privateCollection')
      )
  ''';

  Future<TraktChange?> current(MediaIdentity identity, TraktField field) async {
    final row = await database
        .customSelect(
          '$_media AND m.source_id=? AND m.local_id=?',
          variables: [Variable(identity.sourceId), Variable(identity.localId)],
        )
        .getSingleOrNull();
    return row == null ? null : _change(row, field);
  }

  static TraktChange? _change(QueryRow row, TraktField field) {
    final raw = row.data['tmdb_id'];
    final id = raw is int ? raw : int.tryParse(raw?.toString() ?? '');
    if (id == null || id <= 0) return null;
    final type = row.read<String>('type');
    final kind = switch (type) {
      'movie' => TraktKind.movie,
      'episode' when field == TraktField.watched => TraktKind.episode,
      'tvShow' when field == TraktField.watchlist => TraktKind.show,
      _ => null,
    };
    if (kind == null) return null;
    final season = row.readNullable<int>('season_number');
    final episode = row.readNullable<int>('episode_number');
    if (kind == TraktKind.episode &&
        ((season ?? -1) < 0 || (episode ?? 0) <= 0)) {
      return null;
    }
    return (
      identity: _identity(row),
      title: row.read<String>('title'),
      field: field,
      reference: (
        kind: kind,
        tmdbId: id,
        season: kind == TraktKind.episode ? season : null,
        episode: kind == TraktKind.episode ? episode : null,
      ),
      value: row.read<int>(field.name) == 1,
    );
  }

  /// Records local intent in the same transaction and before replacing its value.
  Future<void> enqueue(
    Iterable<MediaIdentity> identities,
    TraktField field,
    bool value, {
    bool clearMovieWatchlist = false,
  }) async {
    final session = await activeSession();
    if (session == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final identity in identities) {
      final currentValue = await current(identity, field);
      if (currentValue == null) continue;
      if (currentValue.value != value) {
        await _put(session, currentValue, value, now);
      }
      if (clearMovieWatchlist &&
          value &&
          currentValue.reference.kind == TraktKind.movie) {
        final watchlist = await current(identity, TraktField.watchlist);
        if (watchlist?.value == true) {
          await _put(session, watchlist!, false, now);
          await database.customStatement(
            'UPDATE media_library_preferences SET watchlist=0 WHERE source_id=? AND local_id=?',
            [identity.sourceId, identity.localId],
          );
        }
      }
    }
  }

  Future<void> _put(String session, TraktChange change, bool value, int now) =>
      database.customStatement(
        '''
        INSERT INTO trakt_outbox(session_id,source_id,local_id,field,reference,value,revision,created_at)
        VALUES(?,?,?,?,?,?,hex(randomblob(16)),?)
        ON CONFLICT(session_id,source_id,local_id,field) DO UPDATE SET
          reference=excluded.reference, value=excluded.value, revision=excluded.revision, created_at=excluded.created_at
        ''',
        [
          session,
          change.identity.sourceId,
          change.identity.localId,
          change.field.name,
          _encode(change.reference),
          value ? 1 : 0,
          now,
        ],
      );

  Future<List<TraktPendingChange>> pending(String session) async {
    final rows = await database
        .customSelect(
          '''
      SELECT source_id,local_id,field,reference,value,revision FROM trakt_outbox
      WHERE session_id=? ORDER BY created_at,rowid LIMIT 100
      ''',
          variables: [Variable(session)],
        )
        .get();
    final result = <TraktPendingChange>[];
    for (final row in rows) {
      final field = TraktField.values.byName(row.read<String>('field'));
      final identity = _identity(row);
      final revision = row.read<String>('revision');
      final item = await current(identity, field);
      if (item == null ||
          item.value != (row.read<int>('value') == 1) ||
          _encode(item.reference) != row.read<String>('reference')) {
        await removePending(session, revision);
      } else {
        result.add((change: item, revision: revision));
      }
    }
    return result;
  }

  Future<void> removePending(String session, String revision) =>
      database.customStatement(
        'DELETE FROM trakt_outbox WHERE session_id=? AND revision=?',
        [session, revision],
      );

  Future<void> clearPendingField(String session, TraktConflict conflict) =>
      database.customStatement(
        '''
        DELETE FROM trakt_outbox WHERE session_id=? AND source_id=? AND local_id=? AND field=?
        ''',
        [
          session,
          conflict.identity.sourceId,
          conflict.identity.localId,
          conflict.field.name,
        ],
      );

  Future<int> importState(String session, TraktRemoteState remote) =>
      database.transaction(() async {
        if (await activeSession() != session) {
          throw const SourceFailure('Trakt 同步已关闭或账号已更改。');
        }
        final rows = await database
            .customSelect('SELECT * FROM ($_media) WHERE tmdb_id IS NOT NULL')
            .get();
        final previous = await database
            .customSelect(
              'SELECT * FROM trakt_conflicts WHERE session_id=? AND ignored=1',
              variables: [Variable(session)],
            )
            .get();
        final ignored = {
          for (final row in previous)
            (
              _identity(row),
              row.read<String>('field'),
              row.read<String>('reference'),
              row.read<int>('local_value'),
              row.read<int>('remote_value'),
            ),
        };
        await database.customStatement(
          'DELETE FROM trakt_conflicts WHERE session_id=?',
          [session],
        );
        var count = 0;
        await database.batch((batch) {
          for (final row in rows) {
            for (final field in TraktField.values) {
              final item = _change(row, field);
              if (item == null) continue;
              final remoteValue = remote[field]!.contains(item.reference);
              if (item.value == remoteValue) continue;
              final reference = _encode(item.reference);
              final localValue = item.value ? 1 : 0,
                  remoteBit = remoteValue ? 1 : 0;
              final isIgnored = ignored.contains((
                item.identity,
                field.name,
                reference,
                localValue,
                remoteBit,
              ));
              if (!isIgnored) count++;
              batch.customStatement(
                '''
            INSERT INTO trakt_conflicts(session_id,source_id,local_id,field,reference,local_value,remote_value,revision,ignored)
            VALUES(?,?,?,?,?,?,?,hex(randomblob(16)),?)
            ''',
                [
                  session,
                  item.identity.sourceId,
                  item.identity.localId,
                  field.name,
                  reference,
                  localValue,
                  remoteBit,
                  isIgnored ? 1 : 0,
                ],
              );
            }
          }
        });
        return count;
      });

  Future<List<TraktConflict>> conflicts(String session) async {
    final rows = await database
        .customSelect(
          '''
      SELECT c.*,m.title FROM trakt_conflicts c JOIN ($_media) m USING(source_id,local_id)
      WHERE c.session_id=? AND c.ignored=0 AND m.tmdb_id IS NOT NULL
      ORDER BY m.title COLLATE NOCASE,c.source_id,c.local_id,c.field
      ''',
          variables: [Variable(session)],
        )
        .get();
    return [
      for (final row in rows)
        TraktConflict(
          identity: _identity(row),
          title: row.read<String>('title'),
          field: TraktField.values.byName(row.read<String>('field')),
          localValue: row.read<int>('local_value') == 1,
          remoteValue: row.read<int>('remote_value') == 1,
          revision: row.read<String>('revision'),
        ),
    ];
  }

  Future<TraktChange> validate(String session, TraktConflict conflict) async {
    if (await activeSession() != session) {
      throw const SourceFailure('请先连接 Trakt 并开启同步。');
    }
    final row = await database
        .customSelect(
          '''
      SELECT reference,local_value,remote_value FROM trakt_conflicts
      WHERE session_id=? AND source_id=? AND local_id=? AND field=? AND revision=? AND ignored=0
      ''',
          variables: [
            Variable(session),
            Variable(conflict.identity.sourceId),
            Variable(conflict.identity.localId),
            Variable(conflict.field.name),
            Variable(conflict.revision),
          ],
        )
        .getSingleOrNull();
    final item = await current(conflict.identity, conflict.field);
    if (row == null ||
        item == null ||
        row.read<String>('reference') != _encode(item.reference) ||
        row.read<int>('local_value') != (item.value ? 1 : 0) ||
        row.read<int>('remote_value') != (conflict.remoteValue ? 1 : 0)) {
      throw const SourceFailure('媒体匹配或状态已改变，请重新导入 Trakt 状态。');
    }
    return item;
  }

  Future<void> finish(
    String session,
    TraktConflict conflict, {
    required bool ignore,
  }) => database.customStatement(
    ignore
        ? 'UPDATE trakt_conflicts SET ignored=1 WHERE session_id=? AND revision=?'
        : 'DELETE FROM trakt_conflicts WHERE session_id=? AND revision=?',
    [session, conflict.revision],
  );

  static MediaIdentity _identity(QueryRow row) => (
    sourceId: row.read<String>('source_id'),
    localId: row.read<String>('local_id'),
  );

  static String _encode(TraktMediaRef ref) =>
      jsonEncode([ref.kind.name, ref.tmdbId, ref.season, ref.episode]);
}
