import 'dart:convert';
import 'dart:isolate';

import 'package:drift/drift.dart';

import '../../../api/emby/emby_detail.dart';
import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/remote_media_policy.dart';
import '../../collections/data/manual_video_collection_repository.dart';
import '../../../domain/playback_record.dart';
import '../../playback/data/playback_repository.dart';
import '../../sources/data/source_repository.dart';
import '../../../domain/video_library.dart';
import '../domain/home_snapshot.dart';
import '../domain/home_search.dart';
import 'home_search_worker.dart';

class HomeRepository {
  HomeRepository(this.sources);
  // Only decoded search documents are retained, never database/worker handles.
  final _searchIndexes = <String, _CachedSearchIndex>{};
  int _searchGeneration = 0;

  void releaseSearchIndexes() {
    _searchGeneration++;
    _searchIndexes.clear();
  }

  static const _maxSearchDocuments = 50000;
  static const _maxDocumentCharacters = 8 * 1024 * 1024;
  static const _maxSearchCharacters = 24 * 1024 * 1024;
  static const _maxFormCharacters = 64 * 1024 * 1024;

  Future<int> _searchRevision() => sources.database
      .customSelect('SELECT revision FROM home_search_revision WHERE id=1')
      .map((row) => row.read<int>('revision'))
      .getSingle();

  void _retainSearchIndex(String id, _CachedSearchIndex index) {
    _searchIndexes.remove(id);
    if (!index.cacheable) return;
    _searchIndexes[id] = index;
    while (_searchIndexes.length > 4 ||
        _searchIndexes.values.fold(0, (n, e) => n + e.documents.videos.length) >
            _maxSearchDocuments ||
        _searchIndexes.values.fold(0, (n, e) => n + e.characters) >
            _maxSearchCharacters) {
      _searchIndexes.remove(_searchIndexes.keys.first);
    }
    var remaining = _maxFormCharacters;
    for (final cached in _searchIndexes.values.toList().reversed) {
      final size = cached.forms?.characters ?? 0;
      if (size > remaining) {
        cached.forms = null;
      } else {
        remaining -= size;
      }
    }
  }

  final SourceRepository sources;

  // Share only overlapping reads. Transaction-local data and search scope
  // revalidation must always go directly to SQLite.
  final _boardReads = <(String, (int, int, int)), Future<MediaSource>>{};
  Future<MediaSource> _boardSource(String id) {
    Future<MediaSource> read() => sources.source(id, includeCounts: false);
    if (sources.database.inTransaction) return read();
    final key = (id, sources.sourceViewRevision(id));
    return _boardReads.putIfAbsent(
      key,
      () => read().whenComplete(() {
        _boardReads.remove(key);
      }),
    );
  }

  static bool accepts(MediaSource source) =>
      (source.kind.isDirectorySource ||
          source.kind.isRemoteVideoSource ||
          source.kind == MediaSourceKind.url) &&
      !{
        SourceMediaType.privateCollection,
        SourceMediaType.photo,
        SourceMediaType.music,
      }.contains(source.mediaType);

  // Do not join details or read a complete connector snapshot. This projection
  // stays in SQLite; only bounded card rows/grouped counts cross to Dart.
  static const _blocked = '''WITH RECURSIVE blocked(local_id) AS (
    SELECT local_id FROM media WHERE source_id = ? AND type IN ('private','privateCollection','photo')
    UNION SELECT child.local_id FROM media child INDEXED BY media_parent JOIN blocked parent
      ON child.parent_id = parent.local_id WHERE child.source_id = ?
  )''';

  // Reuse bindings across narrow projections of the same source.
  static const _visible = '''m.source_id = ?3 AND m.type NOT IN ('music','photo','private','privateCollection')
      AND m.local_id NOT IN (SELECT local_id FROM blocked)
      AND (?4 = '[]' OR json_extract(r.value,'\$.libraryId') IN (SELECT value FROM json_each(?5)))''';
  static const _remoteJoin =
      'LEFT JOIN remote_media_metadata r USING(source_id,local_id)';
  static const _scope =
      '''$_blocked, scope AS NOT MATERIALIZED (
    SELECT $_videoColumns FROM media m $_videoJoins WHERE $_visible
  )''';

  static const _videoColumns =
      '''m.*, r.value AS remote_metadata, a.updated_at AS activity_updated_at,
      COALESCE(p.created_at,m.modified) AS created_at,
      COALESCE(json_extract(r.value,'\$.genres'),json_extract(lm.value,'\$.genres'),json_extract(lt.value,'\$.genres'),json_extract(lm.value,'\$.candidate.genres'),json_extract(lt.value,'\$.candidate.genres'),'[]') AS metadata_genres,
      p.user_rating, COALESCE(p.watchlist,0) AS watchlist,
      COALESCE(json_extract(r.value,'\$.favorite'), f.value = 'true',0) AS favorite,
      COALESCE(json_extract(r.value,'\$.rating'),json_extract(lm.value,'\$.candidate.rating'),json_extract(lt.value,'\$.candidate.rating')) AS metadata_rating,
      MAX(COALESCE(json_extract(r.value,'\$.rating'),json_extract(lm.value,'\$.candidate.rating'),json_extract(lt.value,'\$.candidate.rating'),0),COALESCE(p.user_rating * 2,0)) AS score,
      $_playbackColumns''';
  static const _playbackColumns = '''COALESCE(s.position_ms,json_extract(r.value,'\$.positionMs'),0) AS position_ms,
      COALESCE(s.duration_ms,json_extract(r.value,'\$.durationMs'),0) AS duration_ms,
      CASE WHEN t.key IS NULL THEN json_extract(r.value,'\$.playedPercentage') / 100.0 END AS reported_progress,
      COALESCE(s.watched,json_extract(r.value,'\$.watched'),0) AS watched,
      CASE WHEN s.last_played_at IS NOT NULL THEN NULLIF(s.last_played_at,0)
        ELSE CAST(ROUND((julianday(json_extract(r.value,'\$.lastPlayedAt')) - 2440587.5) * 86400000) AS INTEGER) END AS last_played_at''';

  static const _videoJoins =
      '''
    $_remoteJoin
    LEFT JOIN local_movie_metadata lm USING(source_id,local_id)
    LEFT JOIN local_series_metadata lt USING(source_id,local_id)
    LEFT JOIN media_activity a USING(source_id,local_id)
    LEFT JOIN media_library_preferences p USING(source_id,local_id)
    $_playbackJoins
    LEFT JOIN player_preferences f ON f.key = 'library.favorite.' || json_array(m.source_id,m.local_id)''';
  static const _playbackJoins =
      '''LEFT JOIN playback_states s USING(source_id,local_id)
    LEFT JOIN player_preferences t ON t.key = '${PlaybackRepository.localTracePrefix}' || json_array(m.source_id,m.local_id)
    ''';

  static const _publicVideoFrom = '''FROM sources src
    CROSS JOIN media m INDEXED BY media_parent ON m.source_id = src.id''';
  static const _publicVideoWhere = '''src.kind IN ('localFolder','removableDrive','mountedNas','networkDevice','ftp','url')
    AND src.media_type NOT IN ('music','photo','private','privateCollection')
    AND m.parent_id IS NULL
    AND m.type IN ('movie','tvShow','anime','documentary','variety','homeVideo','other')''';

  Future<Set<String>> publicTopLevelVideoTypes() async {
    final rows = await sources.database.customSelect('''
      SELECT DISTINCT m.type $_publicVideoFrom WHERE $_publicVideoWhere
    ''').get();
    return {for (final row in rows) row.read<String>('type')};
  }

  Future<List<VideoLibraryEntry>> publicCategoryEntries(
    SourceMediaType type,
  ) async {
    final rows = await sources.database
        .customSelect(
          '''
      SELECT $_videoColumns $_publicVideoFrom $_videoJoins
      WHERE $_publicVideoWhere AND m.type = ?
    ''',
          variables: [Variable(type.storageValue)],
        )
        .get();
    final data = rows.map((row) => row.data).toList();
    List<VideoLibraryEntry> decode() => data.map(_videoLibraryEntry).toList();
    return data.length > 180 ? Isolate.run(decode) : decode();
  }

  Future<void> ensurePublicCategoryMedia(
    SourceMediaType type,
    MediaIdentity identity,
  ) async {
    final row = await sources.database
        .customSelect(
          '''
      SELECT 1 FROM media m JOIN sources src ON src.id = m.source_id
      WHERE m.source_id = ? AND m.local_id = ? AND m.type = ? AND $_publicVideoWhere
    ''',
          variables: [
            Variable(identity.sourceId),
            Variable(identity.localId),
            Variable(type.storageValue),
          ],
        )
        .getSingleOrNull();
    if (row == null) throw const SourceFailure('此视频已移除或不属于当前分类。');
  }

  /// Reuse the standard card projection for ordered references, including
  /// playable episodes, without loading each source's entire index.
  Future<Map<String, List<HomeVideo>>> manualCollectionCards({
    String? collectionId,
    bool publishedOnly = false,
    int? limit,
  }) async {
    if (limit != null && limit <= 0) return {};
    final (sourceById, data) = await sources.database.transaction(() async {
      final sourceById = {
        for (final source in await sources.sources(includeCounts: false))
          source.id: source,
      };
      final rows = await sources.database
          .customSelect(
            '''
        WITH visible AS (
          SELECT i.collection_id,i.source_id,i.local_id,i.position
            ${limit == null ? '' : ',ROW_NUMBER() OVER (PARTITION BY i.collection_id ORDER BY i.position) AS rank'}
          FROM video_manual_collections c
          JOIN video_manual_collection_items i ON i.collection_id=c.id
          JOIN media m USING(source_id,local_id)
          JOIN sources src ON src.id=m.source_id
          WHERE $manualCollectionMediaScope
            ${collectionId == null ? '' : 'AND c.id=?'}
            ${publishedOnly ? 'AND c.show_on_home=1' : ''}
        )
        SELECT i.collection_id,$_videoColumns FROM visible i
        CROSS JOIN media m USING(source_id,local_id) $_videoJoins
        ${limit == null ? '' : 'WHERE i.rank <= ?'}
        ORDER BY i.collection_id,i.position
      ''',
            variables: [
              if (collectionId != null) Variable(collectionId),
              if (limit != null) Variable(limit),
            ],
          )
          .get();
      return (sourceById, rows.map((row) => row.data).toList());
    });
    return _decodeGroupedCards(sourceById, data);
  }

  List<Variable> _variables(MediaSource source) {
    final selected = source.kind.isRemoteVideoSource
        ? jsonEncode(source.options.selectedEmbyLibraryIDs)
        : '[]';
    return [
      Variable(source.id),
      Variable(source.id),
      Variable(source.id),
      Variable(selected),
      Variable(selected),
    ];
  }

  static const _progress =
      'CASE WHEN duration_ms > 0 THEN 1.0 * position_ms / duration_ms ELSE COALESCE(reported_progress,0) END';
  static const _recency =
      'COALESCE(last_played_at,activity_updated_at,created_at)';

  /// Recommendation scoring needs all public top-level candidates, never all
  /// episodes/details. Transfer and decode this projection off the UI isolate.
  Future<List<HomeVideo>> recommendationCandidates(String sourceId) async {
    final source = await _boardSource(sourceId);
    if (!accepts(source)) return [];
    final rows = await sources.database.customSelect('''$_scope
      SELECT * FROM scope WHERE parent_id IS NULL AND type != 'episode'
      ORDER BY local_id
    ''', variables: _variables(source)).get();
    final data = rows.map((r) => r.data).toList();
    return data.length > 180
        ? Isolate.run(() => _recommendationCandidates(data, source))
        : _recommendationCandidates(data, source);
  }

  /// One coherent SQLite snapshot, including cached details and public child
  /// titles. No connector/HTTP calls, per-card queries or complete scan.
  Future<List<HomeVideo>> search(
    String sourceId,
    String query, {
    required String scope,
    required ScanCancellation cancellation,
  }) async {
    cancellation.check();
    if (query.trim().isEmpty) return [];
    final generation = _searchGeneration;
    // Retry a changed database snapshot; a version mismatch is not an empty
    // search result. Bound retries so continuous writes cannot starve the UI.
    for (var attempt = 0; attempt < 3; attempt++) {
      cancellation.check();
      final source = await sources.source(sourceId, includeCounts: false);
      cancellation.check();
      if (!accepts(source) || homeSearchScope(source) != scope) return [];
      // Rolled-back revisions can be reused by a later commit. Keep
      // uncommitted snapshots out of the shared cache in both directions.
      final cacheable = !sources.database.inTransaction;
      final revision = await _searchRevision();
      if (cacheable) {
        _searchIndexes.removeWhere((_, value) => value.revision != revision);
      }
      var index = cacheable ? _searchIndexes[sourceId] : null;
      if (index == null || index.scope != scope) {
        // Keep public episodes in the same SQLite snapshot as their parent.
        // Only transfer searchable fields, not a full card per episode.
        final rows = await sources.database.customSelect('''$_scope,
        episodes AS (
          SELECT m.parent_id, COUNT(*) AS episode_count, json_group_array(json_array(
            m.season_number,m.episode_number,m.title,m.original_title,m.overview,m.year,
            json_extract(r.value,'\$.artist'),json_extract(r.value,'\$.album'),
            json_extract(r.value,'\$.externalId'),json_extract(r.value,'\$.videoCodec'),
            json_extract(r.value,'\$.audioCodec'),json_extract(r.value,'\$.resolution'),
            json_extract(r.value,'\$.genres')
          )) AS fields
          FROM media m $_remoteJoin
          WHERE m.type='episode' AND m.parent_id IS NOT NULL AND $_visible
          GROUP BY m.parent_id
        )
        SELECT scope.*, d.value AS details, episodes.fields AS episode_fields, episodes.episode_count FROM scope
        LEFT JOIN remote_media_details d USING(source_id,local_id)
        LEFT JOIN episodes ON episodes.parent_id=scope.local_id
        WHERE scope.type!='episode' ORDER BY scope.local_id
      ''', variables: _variables(source)).get();
        cancellation.check();
        final data = rows.map((r) => r.data).toList();
        final useWorker =
            data.length > 180 ||
            data.fold<int>(
                  data.length,
                  (n, row) => n + (row['episode_count'] as int? ?? 0),
                ) >
                180;
        final documents = useWorker
            ? await runHomeSearchWorker(_indexWork(data, source), cancellation)
            : _buildSearchIndex(data, source);
        index = _CachedSearchIndex(scope, revision, documents, useWorker);
      }
      cancellation.check();
      final result = await index.filter(
        query.trim().toLowerCase(),
        cancellation,
      );
      cancellation.check();
      final current = await sources.source(sourceId, includeCounts: false);
      final latest = await _searchRevision();
      cancellation.check();
      if (!accepts(current) || homeSearchScope(current) != scope) return [];
      if (latest != revision) continue;
      if (result.builtForms) {
        index.forms = result.forms;
        index.formsTooLarge = result.forms == null;
      }
      if (cacheable && generation == _searchGeneration) {
        _retainSearchIndex(sourceId, index);
      }
      return result.videos;
    }
    throw const SourceFailure('媒体索引正在更新，请稍后重试搜索。');
  }

  /// Original includesCachedVideo: a series is offline-ready if at least one
  /// child has a valid cached file. Call only with file-validated identities.
  Future<Set<MediaIdentity>> offlineParents(Set<MediaIdentity> valid) async {
    final result = <MediaIdentity>{...valid};
    for (final id in valid.map((v) => v.sourceId).toSet()) {
      final source = await sources.source(id, includeCounts: false);
      if (!accepts(source)) continue;
      final children = jsonEncode(
        valid.where((v) => v.sourceId == id).map((v) => v.localId).toList(),
      );
      final rows = await sources.database
          .customSelect(
            '''$_scope
        SELECT DISTINCT parent_id FROM scope WHERE parent_id IS NOT NULL
        AND local_id IN (SELECT value FROM json_each(?))
      ''',
            variables: [..._variables(source), Variable(children)],
          )
          .get();
      for (final row in rows) {
        result.add((sourceId: id, localId: row.read<String>('parent_id')));
      }
    }
    return result;
  }

  Future<HomeStats> stats(String sourceId, double threshold) async {
    final source = await _boardSource(sourceId);
    if (!accepts(source)) return const HomeStats();
    final rows = await sources.database
        .customSelect(
          '''$_scope
      SELECT type, 0 AS child,
        json_extract(remote_metadata,'\$.libraryName') AS library_name,
        json_extract(remote_metadata,'\$.collectionType') AS collection_type,
        json_extract(remote_metadata,'\$.genres') AS genres,
        watched = 1 OR $_progress >= ? AS finished, COUNT(*) AS count
      FROM scope WHERE parent_id IS NULL GROUP BY type,library_name,collection_type,genres,finished
      UNION ALL
      SELECT NULL,1,NULL,NULL,NULL,NULL,COUNT(*) FROM media m $_remoteJoin
      WHERE m.parent_id IS NOT NULL AND $_visible
    ''',
          variables: [..._variables(source), Variable(threshold)],
        )
        .get();
    final data = rows.map((r) => r.data).toList();
    return data.length > 180 ? Isolate.run(() => _stats(data)) : _stats(data);
  }

  static const _titleOrder = 'title COLLATE library_title,local_id';
  static const _episodeOrder =
      'COALESCE(season_number,0),COALESCE(episode_number,0),$_titleOrder';

  /// Rank narrow IDs once, then hydrate at most twelve cards per library.
  /// The same public/source predicates apply before ranking as on the board.
  Future<Map<String, List<HomeVideo>>> libraryPreviews(String sourceId) async {
    final source = await _boardSource(sourceId);
    if (!accepts(source) || !source.kind.isRemoteVideoSource) return {};
    final rows = await sources.database.customSelect("""
      $_blocked, ranked AS (
        SELECT m.source_id, m.local_id, json_extract(r.value,'\$.libraryId') AS collection_id,
          ROW_NUMBER() OVER (
            PARTITION BY json_extract(r.value,'\$.libraryId')
            ORDER BY COALESCE(p.created_at,m.modified) DESC, m.title, m.local_id
          ) AS slot
        FROM media m $_remoteJoin
        LEFT JOIN media_library_preferences p USING(source_id,local_id)
        WHERE m.parent_id IS NULL AND $_visible
          AND json_extract(r.value,'\$.libraryId') IS NOT NULL
          AND lower(coalesce(json_extract(r.value,'\$.collectionType'),'')) NOT IN ('music','photos','photo')
      )
      SELECT ranked.collection_id, $_videoColumns
      FROM ranked JOIN media m USING(source_id,local_id) $_videoJoins
      WHERE ranked.slot <= 12 ORDER BY ranked.collection_id, ranked.slot
    """, variables: _variables(source)).get();
    return _decodeGroupedCards({
      source.id: source,
    }, rows.map((r) => r.data).toList());
  }

  /// View-more uses the same query/order, never a truncated cached snapshot.
  /// Offsets advance through classified exclusions as well as visible cards.
  Future<HomeVideoPage> page(
    String sourceId,
    HomeCollection collection, {
    int offset = 0,
    int limit = 36,
    double threshold = .9,
  }) async {
    final source = await _boardSource(sourceId);
    if (limit <= 0 || !accepts(source)) {
      return HomeVideoPage(const [], nextOffset: offset, hasMore: false);
    }
    final seriesKeys =
        collection == HomeCollection.recentSeries ||
            collection == HomeCollection.continueWatching
        ? await _seriesKeys(source)
        : null;
    final items = <HomeVideo>[];
    var position = offset;
    // Look ahead to the next visible card, keeping its offset for the next page.
    final take = (limit + 1).clamp(1, 64);
    while (true) {
      final predicate = switch (collection) {
        HomeCollection.seriesRecommendations || HomeCollection.highRated =>
          throw ArgumentError('Recommendations use the daily board projection'),
        HomeCollection.continueWatching =>
          'parent_id IS NULL AND is_series = 0 AND $_progress > 0 AND $_progress < 0.95',
        HomeCollection.recentlyPlayed =>
          "(parent_id IS NULL OR type='episode') AND (position_ms > 0 OR $_progress > 0 OR watched = 1 OR last_played_at IS NOT NULL)",
        HomeCollection.recentlyAdded => 'parent_id IS NULL',
        HomeCollection.watchlist => 'parent_id IS NULL AND watchlist = 1',
        HomeCollection.favorites => 'parent_id IS NULL AND favorite = 1',
        HomeCollection.recentSeries => "parent_id IS NULL AND json_array(type,json_extract(remote_metadata,'\$.libraryName'),json_extract(remote_metadata,'\$.collectionType'),json_extract(remote_metadata,'\$.genres')) IN (SELECT value FROM json_each(?))",
      };
      final order = switch (collection) {
        HomeCollection.seriesRecommendations ||
        HomeCollection.highRated => 'score DESC',
        HomeCollection.continueWatching => 'COALESCE(last_played_at,0) DESC',
        HomeCollection.recentlyPlayed => '$_recency DESC',
        HomeCollection.recentlyAdded => 'created_at DESC',
        HomeCollection.watchlist =>
          'score DESC, COALESCE(activity_updated_at,created_at) DESC',
        HomeCollection.favorites => '$_recency DESC, score DESC',
        HomeCollection.recentSeries =>
          'COALESCE(activity_updated_at,created_at) DESC',
      };
      // Window rank follows MediaHierarchyPolicy, including special/missing
      // seasons. Next up is after the *last* finished episode, never episode+1.
      final next = collection == HomeCollection.continueWatching
          ? ''', episode_state AS NOT MATERIALIZED (
        SELECT m.local_id,m.parent_id,m.season_number,m.episode_number,m.title,$_playbackColumns
        FROM media m $_remoteJoin $_playbackJoins
        WHERE m.parent_id IS NOT NULL AND m.type='episode' AND $_visible
      ), ordered AS (
        SELECT local_id, parent_id,
          ROW_NUMBER() OVER (PARTITION BY parent_id ORDER BY $_episodeOrder) AS n,
          watched = 1 OR $_progress >= ? AS finished
        FROM episode_state
      ), last_finished AS (SELECT parent_id, MAX(n) AS n FROM ordered WHERE finished GROUP BY parent_id),
      next_ids AS (SELECT o.local_id FROM ordered o JOIN last_finished l ON o.parent_id=l.parent_id AND o.n=l.n+1 WHERE NOT o.finished)
      '''
          : '';
      // Apply the original preference for series/next-up before LIMIT: a long
      // movie history must not hide next-up cards on a later page.
      final from = next.isEmpty ? 'scope' : 'candidates';
      final candidates = next.isEmpty
          ? ''
          : ''', candidates AS (
        SELECT * FROM scope WHERE $predicate
        UNION ALL SELECT * FROM scope WHERE local_id IN (SELECT local_id FROM next_ids)
      ), preferred AS (
        SELECT local_id FROM candidates WHERE type = 'episode' OR
          json_array(type,json_extract(remote_metadata,'\$.libraryName'),json_extract(remote_metadata,'\$.collectionType'),json_extract(remote_metadata,'\$.genres')) IN (SELECT value FROM json_each(?))
      )''';
      final filter = next.isEmpty
          ? predicate
          : 'NOT EXISTS(SELECT 1 FROM preferred) OR local_id IN(SELECT local_id FROM preferred)';
      final rows = await sources.database
          .customSelect(
            '''$_scope $next $candidates
        SELECT * FROM $from WHERE ($filter)
        ORDER BY $order, $_titleOrder LIMIT ? OFFSET ?
      ''',
            variables: [
              ..._variables(source),
              if (next.isNotEmpty) Variable(threshold),
              if (seriesKeys != null) Variable(seriesKeys),
              Variable(take),
              Variable(position),
            ],
          )
          .get();
      for (final row in rows) {
        position++;
        final video = _homeVideo(row.data, source);
        if (video.item.displayType == 'music') continue;
        if (collection == HomeCollection.recentSeries &&
            !HomeVideoPolicy.seriesTypes.contains(video.item.displayType)) {
          continue;
        }
        if (items.length == limit) {
          return HomeVideoPage(
            List.unmodifiable(items),
            nextOffset: position - 1,
            hasMore: true,
          );
        }
        items.add(video);
      }
      if (rows.length < take) break;
    }
    return HomeVideoPage(
      List.unmodifiable(items),
      nextOffset: position,
      hasMore: false,
    );
  }

  // Continue watching and recent series share a classification scan only
  // while it is running. Never reuse results across scopes or revisions.
  final _classifications =
      <(String, (int, int, int), String), Future<String>>{};

  Future<String> _seriesKeys(MediaSource source) {
    if (sources.database.inTransaction) return _readSeriesKeys(source);
    final key = (
      source.id,
      sources.sourceViewRevision(source.id),
      jsonEncode(source.options.selectedEmbyLibraryIDs),
    );
    return _classifications.putIfAbsent(
      key,
      () => _readSeriesKeys(source).whenComplete(() {
        _classifications.remove(key);
      }),
    );
  }

  Future<String> _readSeriesKeys(MediaSource source) async {
    final groups = await sources.database.customSelect('''$_scope
      SELECT DISTINCT type, json_extract(remote_metadata,'\$.libraryName') AS name,
        json_extract(remote_metadata,'\$.collectionType') AS collection,
        json_extract(remote_metadata,'\$.genres') AS genres,
        json_array(type,json_extract(remote_metadata,'\$.libraryName'),json_extract(remote_metadata,'\$.collectionType'),json_extract(remote_metadata,'\$.genres')) AS classification_key
      FROM scope WHERE parent_id IS NULL
    ''', variables: _variables(source)).get();
    return jsonEncode(
      groups
          .where(
            (row) => HomeVideoPolicy.seriesTypes.contains(
              RemoteLibraryClassificationPolicy.inferredMediaType(
                type: row.read<String>('type'),
                libraryName: row.readNullable<String>('name'),
                collectionType: row.readNullable<String>('collection'),
                genres: (jsonDecode(
                  row.readNullable<String>('genres') ?? '[]',
                ) as List).cast<String>(),
              ),
            ),
          )
          // Keep SQLite's JSON subtype/escaping exactly as the page predicate.
          .map((row) => row.read<String>('classification_key'))
          .toList(),
    );
  }

  Future<MediaIdentity> playbackTarget(
    MediaIdentity series,
    double threshold,
  ) async {
    final source = await sources.source(series.sourceId, includeCounts: false);
    final rows = await sources.database
        .customSelect(
          '''$_scope
      SELECT local_id,watched,position_ms,duration_ms,last_played_at,$_progress AS progress FROM scope
      WHERE parent_id = ? AND type = 'episode'
      ORDER BY $_episodeOrder
    ''',
          variables: [..._variables(source), Variable(series.localId)],
        )
        .get();
    if (rows.isEmpty) throw const SourceFailure('此媒体没有可播放文件。');
    var lastFinished = -1;
    QueryRow? resume;
    for (var n = 0; n < rows.length; n++) {
      final row = rows[n];
      final progress = row.read<double>('progress');
      if (row.read<int>('watched') == 1 || progress >= threshold) {
        lastFinished = n;
      } else if (progress > 0 &&
          progress < .95 &&
          (resume == null ||
              (row.readNullable<int>('last_played_at') ?? 0) >
                  (resume.readNullable<int>('last_played_at') ?? 0))) {
        resume = row;
      }
    }
    final target =
        resume ??
        (lastFinished + 1 < rows.length ? rows[lastFinished + 1] : rows.first);
    return (
      sourceId: series.sourceId,
      localId: target.read<String>('local_id'),
    );
  }

  Future<HomeVideo> smartCollectionCandidate(MediaIdentity id) async {
    final source = await sources.source(id.sourceId, includeCounts: false);
    if (!accepts(source)) throw const SourceFailure('此视频不在公开智能集合范围内。');
    final row = await sources.database
        .customSelect(
          '''$_scope
      SELECT * FROM scope WHERE local_id=? AND parent_id IS NULL AND type!='episode' LIMIT 1
    ''',
          variables: [..._variables(source), Variable(id.localId)],
        )
        .getSingleOrNull();
    if (row == null) throw const SourceFailure('此视频已移除或不在公开智能集合范围内。');
    final video = _homeVideo(row.data, source);
    if (video.item.displayType == 'music') {
      throw const SourceFailure('此视频不在公开智能集合范围内。');
    }
    return video;
  }

  Future<void> ensurePublic(MediaIdentity id) async {
    final source = await sources.source(id.sourceId, includeCounts: false);
    final row = !accepts(source)
        ? null
        : await sources.database
              .customSelect(
                '''$_scope
      SELECT * FROM scope WHERE local_id = ? LIMIT 1
    ''',
                variables: [..._variables(source), Variable(id.localId)],
              )
              .getSingleOrNull();
    if (row == null ||
        SourceRepository.decodeIndexedRow(row.data).displayType == 'music') {
      throw const SourceFailure('此媒体已移除或不在公开首页范围内。');
    }
  }

  Future<bool> needsSeed(MediaSource source) async =>
      source.kind.isRemoteVideoSource &&
      source.lastScan == null &&
      (await sources.database.customSelect('''$_scope
        SELECT 1 FROM scope WHERE parent_id IS NULL LIMIT 1
      ''', variables: _variables(source)).getSingleOrNull()) ==
          null;
}

List<HomeVideo> _recommendationCandidates(
  List<Map<String, dynamic>> rows,
  MediaSource source,
) {
  final result = <HomeVideo>[];
  for (final row in rows) {
    final video = _homeVideo(row, source);
    if (video.item.displayType != 'music') result.add(video);
  }
  return result;
}

Future<Map<String, List<HomeVideo>>> _decodeGroupedCards(
  Map<String, MediaSource> sourceById,
  List<Map<String, dynamic>> data,
) async {
  // This closure only captures decoded rows and source models. Creating it
  // in the repository's query method could also capture its SQLite handle.
  Map<String, List<HomeVideo>> decode() {
    final result = <String, List<HomeVideo>>{};
    for (final row in data) {
      final source = sourceById[row['source_id']]!;
      result
          .putIfAbsent(row['collection_id'] as String, () => [])
          .add(_homeVideo(row, source));
    }
    return result;
  }

  return data.length > 180 ? Isolate.run(decode) : decode();
}

HomeVideo _homeVideo(Map<String, dynamic> row, MediaSource source) {
  final entry = _videoLibraryEntry(row);
  return HomeVideo(
    source: source,
    favorite: entry.localFavorite,
    metadataRating: entry.providerRating,
    genres: entry.genres,
    entry: entry,
  );
}

VideoLibraryEntry _videoLibraryEntry(Map<String, dynamic> row) {
  final item = SourceRepository.decodeIndexedRow(row);
  final favorite = row['favorite'] == 1;
  final metadataRating = (row['metadata_rating'] as num?)?.toDouble();
  DateTime? date(String key) => row[key] == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(row[key] as int, isUtc: true);
  return VideoLibraryEntry(
    item: item,
    reportedProgress: (row['reported_progress'] as num?)?.toDouble(),
    record: PlaybackRecord(
      identity: item.identity,
      position: Duration(milliseconds: row['position_ms'] as int),
      duration: Duration(milliseconds: row['duration_ms'] as int),
      watched: row['watched'] == 1,
      lastPlayedAt: date('last_played_at'),
    ),
    createdAt: date('created_at')!,
    watchlist: row['watchlist'] == 1,
    userRating: (row['user_rating'] as num?)?.toDouble(),
    localFavorite: favorite,
    providerRating: metadataRating,
    metadataGenres: List.unmodifiable(
      (jsonDecode(row['metadata_genres'] as String? ?? '[]') as List)
          .cast<String>(),
    ),
    searchTerms: [
      item.title,
      item.originalTitle,
      item.overview,
      item.year?.toString(),
      item.remote?.artist,
      item.remote?.album,
      item.remote?.externalId,
      ...?item.remote?.genres,
      item.remote?.videoCodec,
      item.remote?.audioCodec,
      item.remote?.resolution,
    ],
  );
}

HomeStats _stats(List<Map<String, dynamic>> rows) {
  var movies = 0, series = 0, episodes = 0, unwatched = 0;
  for (final row in rows) {
    final count = row['count'] as int;
    if (row['child'] == 1) {
      episodes += count;
      continue;
    }
    final type = RemoteLibraryClassificationPolicy.inferredMediaType(
      type: row['type'] as String,
      libraryName: row['library_name'] as String?,
      collectionType: row['collection_type'] as String?,
      genres: (jsonDecode(row['genres'] as String? ?? '[]') as List)
          .cast<String>(),
    );
    if (type == 'music') continue;
    if (type == 'movie') {
      movies += count;
    } else {
      series += count;
    }
    if (row['finished'] != 1) unwatched += count;
  }
  return HomeStats(
    movies: movies,
    series: series,
    episodes: episodes,
    unwatched: unwatched,
  );
}

_SearchDocuments _buildSearchIndex(
  List<Map<String, dynamic>> rows,
  MediaSource source,
) {
  List<String?> terms(IndexedMedia item) => [
    item.title,
    item.originalTitle,
    item.overview,
    item.year?.toString(),
    item.remote?.artist,
    item.remote?.album,
    item.remote?.externalId,
    if (source.kind.isRemoteVideoSource) source.kind.label,
    ...?item.remote?.genres,
    item.remote?.videoCodec,
    item.remote?.audioCodec,
    item.remote?.resolution,
  ];
  final videos = <HomeVideo>[];
  final documents = <List<String>>[];
  for (final row in rows) {
    final video = _homeVideo(row, source);
    final item = video.item;
    if (item.displayType == 'music') continue;
    final fields = [...terms(item), if (item.remote == null) ...video.genres];
    if (row['episode_fields'] case final String raw) {
      final children = <String>{};
      for (final episode in (jsonDecode(raw) as List).cast<List>()) {
        final season = episode[0] as int?, number = episode[1] as int?;
        children.add(IndexedMedia.formatEpisodeLabel(season, number));
        if (season != null) children.add('第 $season 季');
        if (number != null) children.add('第 $number 集');
        for (final field in episode.skip(2)) {
          if (field is List) {
            children.addAll(field.cast<String>());
          } else if (field != null) {
            children.add(field.toString());
          }
        }
      }
      fields.addAll(children);
    }
    final raw = row['details'] as String?;
    if (raw != null) {
      final extra = EmbyDetail.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
      fields.addAll([
        extra.overview,
        extra.status,
        extra.contentRating,
        extra.firstAirDate,
        extra.endDate,
        extra.originalLanguage,
        extra.tmdbId,
        extra.imdbId,
        if (extra.tmdbId != null) 'tmdb',
        if (extra.imdbId != null) 'imdb',
        ...extra.genres,
        ...extra.countries,
        ...extra.companies,
        ...extra.networks,
        for (final p in extra.people) ...[p.name, p.role, p.department],
        extra.technical.videoCodec,
        extra.technical.audioCodec,
        extra.technical.resolution,
      ]);
    }
    videos.add(video);
    documents.add(
      List.unmodifiable(
        fields.whereType<String>().where((field) => field.isNotEmpty),
      ),
    );
  }
  return (
    videos: List.unmodifiable(videos),
    fields: List.unmodifiable(documents),
  );
}

typedef _SearchDocuments = ({
  List<HomeVideo> videos,
  List<List<String>> fields,
});
typedef _SearchFormsIndex = ({List<String> values, int characters});

class _CachedSearchIndex {
  _CachedSearchIndex(
    this.scope,
    this.revision,
    this.documents,
    this.useWorker,
  ) {
    for (final fields in documents.fields) {
      final length = fields.fold<int>(0, (n, field) => n + field.length);
      characters += length;
      if (length > largestDocument) largestDocument = length;
    }
  }
  final String scope;
  final int revision;
  final _SearchDocuments documents;
  final bool useWorker;
  int characters = 0, largestDocument = 0;
  _SearchFormsIndex? forms;
  bool formsTooLarge = false;
  bool get cacheable =>
      largestDocument <= HomeRepository._maxDocumentCharacters &&
      characters <= HomeRepository._maxSearchCharacters &&
      documents.videos.length <= HomeRepository._maxSearchDocuments;

  Future<({List<HomeVideo> videos, bool builtForms, _SearchFormsIndex? forms})>
  filter(String query, ScanCancellation cancellation) async {
    // Keep HomeVideo objects in the owning isolate. A worker only needs the
    // searchable strings and returns offsets into this immutable snapshot.
    final useForms =
        useWorker &&
        cacheable &&
        !formsTooLarge &&
        LibrarySearchMatcher.usesSearchForms(query);
    final values = forms?.values;
    final List<int> matches;
    _SearchFormsIndex? built;
    if (!useForms) {
      final work = _filterWork(documents.fields, query);
      matches = useWorker
          ? await runHomeSearchWorker(work, cancellation)
          : work();
    } else if (values == null) {
      final result = await runHomeSearchWorker(
        _buildFormsWork(documents.fields, query),
        cancellation,
      );
      built = result.forms;
      matches = result.matches;
    } else {
      matches = await runHomeSearchWorker(
        _matchFormsWork(values, query),
        cancellation,
      );
    }
    return (
      videos: List<HomeVideo>.unmodifiable(
        matches.map((i) => documents.videos[i]),
      ),
      builtForms: useForms && values == null,
      forms: built,
    );
  }
}

// Factories keep repository, cancellation tokens and cache maps out of workers.
({_SearchFormsIndex? forms, List<int> matches}) Function() _buildFormsWork(
  List<List<String>> documents,
  String query,
) => () {
  final values = <String>[];
  final matches = <int>[];
  var characters = 0;
  for (var i = 0; i < documents.length; i++) {
    final fields = documents[i];
    if (characters > HomeRepository._maxFormCharacters) {
      if (LibrarySearchMatcher.matches(query, fields)) matches.add(i);
      continue;
    }
    final text = LibrarySearchMatcher.searchForms(fields);
    if (text.contains(query)) matches.add(i);
    characters += text.length;
    if (characters <= HomeRepository._maxFormCharacters) {
      values.add(text);
    } else {
      values.clear();
    }
  }
  return (
    matches: matches,
    forms: values.length == documents.length
        ? (values: values, characters: characters)
        : null,
  );
};

List<int> Function() _matchFormsWork(List<String> values, String query) =>
    () => [
      for (var i = 0; i < values.length; i++)
        if (values[i].contains(query)) i,
    ];

_SearchDocuments Function() _indexWork(
  List<Map<String, dynamic>> rows,
  MediaSource source,
) =>
    () => _buildSearchIndex(rows, source);
List<int> Function() _filterWork(List<List<String>> documents, String query) =>
    () => [
      for (var i = 0; i < documents.length; i++)
        if (LibrarySearchMatcher.matches(query, documents[i])) i,
    ];
