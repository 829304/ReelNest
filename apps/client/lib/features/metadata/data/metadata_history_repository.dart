import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import '../../sources/data/source_repository.dart';
import '../../vault/application/vault_controller.dart' show vaultLockedFailure;
import '../domain/metadata_history.dart';

const _videoFields = {
  'title': '标题',
  'original_title': '原始标题',
  'year': '年份',
  'overview': '简介',
  'poster_path': '封面',
  'backdrop_path': '背景图',
  'details': 'TMDB 资料',
};
const _episodeFields = {
  'title': '单集标题',
  'year': '单集年份',
  'overview': '单集简介',
  'details': 'TMDB 单集资料',
};
const _musicFields = {
  'title': '标题',
  'artist': '艺术家',
  'album': '专辑',
  'trackNumber': '曲目号',
  'year': '年份',
  'genre': '分类标签',
  'artworkRef': '封面',
  'lyrics': '歌词',
  'externalId': '外部 ID',
  'metadataProvider': '元数据来源',
};
const _urlFields = {'title': '标题', 'poster_path': '封面'};

enum MetadataHistoryTarget {
  movie(
    _videoFields,
    'local_movie_metadata',
    "m.type='movie' AND m.is_series=0",
  ),
  series(_videoFields, 'local_series_metadata', 'm.is_series=1'),
  episode(_episodeFields, 'local_episode_metadata', "m.type='episode'"),
  music(_musicFields, 'music_track_extras', "m.type='music'"),
  url(_urlFields, 'url_video_entries', 'a.local_id IS NOT NULL');

  const MetadataHistoryTarget(this.fields, this.table, this.filter);

  final Map<String, String> fields;
  final String table;
  final String filter;
}

class MetadataHistorySnapshot {
  const MetadataHistorySnapshot(
    this.identity,
    this.target,
    this.parentId,
    this.values,
  );

  final MediaIdentity identity;
  final MetadataHistoryTarget target;
  final String? parentId;
  final Map<String, Object?> values;
}

class MetadataHistoryRepository {
  MetadataHistoryRepository(this.sources, {this.vaultUnlocked = _locked});

  final SourceRepository sources;
  final bool Function() vaultUnlocked;
  LibraryDatabase get _db => sources.database;
  static bool _locked() => false;

  static const _summaryColumns = r'''
    SELECT c.id,c.source_id,c.local_id,c.origin,c.created_at,c.fields,
      COALESCE(CASE WHEN m.type='music' THEN json_extract(x.metadata,'$.title') END,m.title) AS title
  ''';
  static const _summaryFrom = '''
    FROM metadata_corrections c JOIN media m
      ON m.source_id=c.source_id AND m.local_id=c.local_id
    JOIN sources s ON s.id=m.source_id
    LEFT JOIN music_track_extras x ON x.source_id=m.source_id AND x.local_id=m.local_id
    WHERE c.undone_at IS NULL
  ''';

  Future<MetadataHistory> load() async {
    final unlocked = vaultUnlocked();
    final rows = await _db
        .customSelect(
          '''
      $_summaryColumns,SUM(json_array_length(c.fields)) OVER () AS record_count
      $_summaryFrom
        AND (? OR (
          s.media_type NOT IN ('private','privateCollection') AND NOT EXISTS (
            WITH RECURSIVE ancestry(type,parent_id) AS (
              SELECT m.type,m.parent_id
              UNION
              SELECT parent.type,parent.parent_id FROM media parent
              JOIN ancestry a ON parent.local_id=a.parent_id
              WHERE parent.source_id=m.source_id
            )
            SELECT 1 FROM ancestry WHERE type IN ('private','privateCollection')
          )
        ))
      ORDER BY c.id DESC LIMIT 120
      ''',
          variables: [Variable(unlocked ? 1 : 0)],
        )
        .get();
    if (unlocked && !vaultUnlocked()) return load();
    return MetadataHistory(
      recordCount: rows.firstOrNull?.read<int>('record_count') ?? 0,
      batches: List.unmodifiable(rows.map(_summaryOf)),
    );
  }

  Future<MetadataCorrectionBatch?> latest(MediaIdentity identity) async {
    final row = await _db
        .customSelect(
          '$_summaryColumns $_summaryFrom AND c.source_id=? AND c.local_id=? ORDER BY c.id DESC LIMIT 1',
          variables: _vars(identity),
        )
        .getSingleOrNull();
    if (row == null || !await _visible(identity)) return null;
    return _summaryOf(row);
  }

  Future<MetadataHistorySnapshot> snapshot(
    MediaIdentity identity,
    MetadataHistoryTarget target,
  ) async {
    final fields = target.fields.keys;
    final music = target == MetadataHistoryTarget.music;
    final columns = switch (target) {
      MetadataHistoryTarget.music => 'a.metadata AS details',
      MetadataHistoryTarget.url => 'm.title,m.poster_path',
      _ => [
        for (final field in fields)
          if (field != 'details') 'm.$field',
        'a.value AS details',
      ].join(','),
    };
    final row = await _db.customSelect('''
      SELECT $columns,m.parent_id FROM media m LEFT JOIN ${target.table} a
        ON a.source_id=m.source_id AND a.local_id=m.local_id
      WHERE m.source_id=? AND m.local_id=? AND ${target.filter}
      ''', variables: _vars(identity)).getSingleOrNull();
    if (row == null) throw const SourceFailure('此条目已移除或类型已改变。');
    final values = music ? _map(row.readNullable<String>('details')) : row.data;
    return MetadataHistorySnapshot(
      identity,
      target,
      row.readNullable<String>('parent_id'),
      {for (final field in fields) field: values[field]},
    );
  }

  /// Call inside the same transaction that updates the indexed metadata.
  Future<void> record(
    MediaIdentity identity,
    MetadataCorrectionOrigin origin,
    Iterable<MetadataHistorySnapshot> snapshots,
  ) async {
    final changes = <_Change>[];
    final fields = <String>{};
    for (final before in snapshots) {
      final after = await snapshot(before.identity, before.target);
      final keys = before.target.fields.keys
          .where((field) => before.values[field] != after.values[field])
          .toList(growable: false);
      if (keys.isEmpty) continue;
      fields.addAll(keys.map((field) => before.target.fields[field]!));
      changes.add(
        _Change(
          before.identity.localId,
          before.target,
          before.parentId,
          {for (final field in keys) field: before.values[field]},
          {for (final field in keys) field: after.values[field]},
        ),
      );
    }
    if (changes.isEmpty) return;
    await _db.customStatement(
      '''
      INSERT INTO metadata_corrections(source_id,local_id,origin,created_at,fields,changes)
      VALUES(?,?,?,?,?,?)
      ''',
      [
        identity.sourceId,
        identity.localId,
        origin.name,
        DateTime.now().millisecondsSinceEpoch,
        jsonEncode(fields.toList()),
        jsonEncode(changes.map((change) => change.toJson()).toList()),
      ],
    );
  }

  // Opening a detail page must not immediately repeat a reverted enrichment.
  Future<bool> detailsWereRestored(
    MediaIdentity identity,
    MetadataHistoryTarget target,
    String? details,
  ) async {
    final row = await _db.customSelect('''
      SELECT changes FROM metadata_corrections
      WHERE source_id=? AND local_id=? AND undone_at IS NOT NULL
      ORDER BY undone_at DESC,id ASC LIMIT 1
      ''', variables: _vars(identity)).getSingleOrNull();
    return row != null &&
        _decode(row).any(
          (change) =>
              change.localId == identity.localId &&
              change.target == target &&
              change.before.containsKey('details') &&
              change.before['details'] == details,
        );
  }

  Future<void> undo(MetadataCorrectionBatch batch) async {
    final identity = batch.identity;
    await _db.transaction(() async {
      sources.requireMutationAllowed(identity.sourceId);
      if (!await _visible(identity)) throw vaultLockedFailure;
      final row = await _db
          .customSelect(
            '''
        SELECT changes FROM metadata_corrections
        WHERE id=? AND source_id=? AND local_id=? AND undone_at IS NULL
        ''',
            variables: [Variable(batch.id), ..._vars(identity)],
          )
          .getSingleOrNull();
      if (row == null) throw const SourceFailure('这条元数据记录已撤销或已移除。');
      final changes = _decode(row);
      final later = await _db
          .customSelect(
            '''
        SELECT changes FROM metadata_corrections
        WHERE id>? AND source_id=? AND local_id=? AND undone_at IS NULL
        ''',
            variables: [Variable(batch.id), ..._vars(identity)],
          )
          .get();
      if (later.expand(_decode).any((newer) => changes.any(newer.overlaps))) {
        throw const SourceFailure('同一字段还有较新的订正，请先撤销较新的记录。');
      }
      final deferred = <_Change>[];
      for (final change in changes) {
        final item = (sourceId: identity.sourceId, localId: change.localId);
        if (item != identity && !await _visible(item)) throw vaultLockedFailure;
        final live = await snapshot(item, change.target);
        if (live.parentId != change.parentId ||
            change.after.entries.any(
              (entry) => live.values[entry.key] != entry.value,
            )) {
          throw const SourceFailure('这些元数据已发生变化，无法用旧记录覆盖。');
        }
        if (change.target == MetadataHistoryTarget.series &&
            change.before.containsKey('details') &&
            change.before['details'] == null) {
          // Deleting the parent payload cascades to episode payloads.
          deferred.add(change);
        } else {
          await _restore(item, change);
        }
      }
      for (final change in deferred) {
        await _restore((
          sourceId: identity.sourceId,
          localId: change.localId,
        ), change);
      }
      if (!await _visible(identity)) throw vaultLockedFailure;
      sources.requireMutationAllowed(identity.sourceId);
      await _db.customStatement(
        'UPDATE metadata_corrections SET undone_at=? WHERE id=?',
        [DateTime.now().millisecondsSinceEpoch, batch.id],
      );
    });
    sources.traceChanged(sourceIds: [identity.sourceId]);
  }

  Future<void> _restore(MediaIdentity identity, _Change change) async {
    final values = change.before;
    final params = [identity.sourceId, identity.localId];
    if (change.target == MetadataHistoryTarget.music) {
      await _db.customStatement(
        '''
        UPDATE music_track_extras SET metadata=json_patch(COALESCE(metadata,'{}'),?)
        WHERE source_id=? AND local_id=?
        ''',
        [jsonEncode(values), ...params],
      );
      return;
    }
    final media = values.entries
        .where((entry) => entry.key != 'details')
        .toList();
    if (media.isNotEmpty) {
      final columns = media.map((entry) => '${entry.key}=?').join(',');
      await _db.customStatement(
        'UPDATE media SET $columns WHERE source_id=? AND local_id=?',
        [...media.map((entry) => entry.value), ...params],
      );
    }
    if (!values.containsKey('details')) return;
    final table = change.target.table;
    final previous = values['details'];
    if (previous == null) {
      await _db.customStatement(
        'DELETE FROM $table WHERE source_id=? AND local_id=?',
        params,
      );
    } else if (change.target == MetadataHistoryTarget.episode) {
      await _db.customStatement(
        '''
        INSERT INTO local_episode_metadata(source_id,local_id,series_local_id,value)
        SELECT source_id,local_id,parent_id,? FROM media WHERE source_id=? AND local_id=?
        ON CONFLICT(source_id,local_id) DO UPDATE SET value=excluded.value
        ''',
        [previous, ...params],
      );
    } else {
      await _db.customStatement(
        '''
        INSERT INTO $table(source_id,local_id,value) VALUES(?,?,?)
        ON CONFLICT(source_id,local_id) DO UPDATE SET value=excluded.value
        ''',
        [...params, previous],
      );
    }
  }

  Future<bool> _visible(MediaIdentity identity) async =>
      !await sources.isVaultMedia(identity) || vaultUnlocked();

  static List<Variable<String>> _vars(MediaIdentity identity) => [
    Variable(identity.sourceId),
    Variable(identity.localId),
  ];

  static MediaIdentity _identity(QueryRow row) => (
    sourceId: row.read<String>('source_id'),
    localId: row.read<String>('local_id'),
  );

  static MetadataCorrectionBatch _summaryOf(QueryRow row) =>
      MetadataCorrectionBatch(
        id: row.read<int>('id'),
        identity: _identity(row),
        title: row.read<String>('title'),
        sourceLabel: MetadataCorrectionOrigin.values
            .byName(row.read<String>('origin'))
            .label,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          row.read<int>('created_at'),
        ),
        fields: List.unmodifiable(
          (jsonDecode(row.read<String>('fields')) as List).cast<String>(),
        ),
        canUndo: true,
      );

  static List<_Change> _decode(QueryRow row) =>
      (jsonDecode(row.read<String>('changes')) as List)
          .map(
            (value) =>
                _Change.fromJson(Map<String, Object?>.from(value as Map)),
          )
          .toList(growable: false);

  static Map<String, Object?> _map(String? value) =>
      value == null ? {} : Map<String, Object?>.from(jsonDecode(value) as Map);
}

class _Change {
  const _Change(
    this.localId,
    this.target,
    this.parentId,
    this.before,
    this.after,
  );

  factory _Change.fromJson(Map<String, Object?> json) {
    final target = MetadataHistoryTarget.values.byName(
      json['target'] as String,
    );
    final before = Map<String, Object?>.from(json['before'] as Map);
    final after = Map<String, Object?>.from(json['after'] as Map);
    if (before.isEmpty ||
        before.length != after.length ||
        before.keys.any(
          (key) => !target.fields.containsKey(key) || !after.containsKey(key),
        )) {
      throw const SourceFailure('元数据历史记录无效。');
    }
    return _Change(
      json['localId'] as String,
      target,
      json['parentId'] as String?,
      before,
      after,
    );
  }

  final String localId;
  final MetadataHistoryTarget target;
  final String? parentId;
  final Map<String, Object?> before;
  final Map<String, Object?> after;

  bool overlaps(_Change older) =>
      localId == older.localId &&
      target == older.target &&
      before.keys.any(older.after.containsKey);

  Map<String, Object?> toJson() => {
    'localId': localId,
    'target': target.name,
    'parentId': parentId,
    'before': before,
    'after': after,
  };
}
