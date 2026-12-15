import '../../../domain/media_source.dart';
import '../../../domain/remote_media_policy.dart';

/// Statements shared by the per-file scanner and the batched remote writer.
abstract final class MediaIndexSql {
  static const clearChangedPlayback = '''
    DELETE FROM playback_states WHERE source_id = ? AND local_id = ?
      AND EXISTS (SELECT 1 FROM media WHERE source_id = ? AND local_id = ?
        AND identity_kind != ?)
  ''';
  static const stage =
      'INSERT OR IGNORE INTO scan_stage(run_id, local_id) VALUES (?, ?)';
  static const initializePreferences = '''
    INSERT OR IGNORE INTO media_library_preferences(source_id, local_id, user_rating, created_at)
      VALUES (?, ?, ?, ?)
  ''';
  static const touch = '''
    INSERT INTO media_activity(source_id, local_id, updated_at) VALUES (?, ?, ?)
      ON CONFLICT(source_id, local_id) DO UPDATE SET updated_at = excluded.updated_at
  ''';

  static String upsert({
    String title = 'excluded.title',
    String year = 'excluded.year',
    String originalTitle = 'excluded.original_title',
    String overview = 'excluded.overview',
    String poster = 'excluded.poster_path',
    String backdrop = 'excluded.backdrop_path',
  }) =>
      '''
    INSERT INTO media(source_id, local_id, title, type, bytes, modified, missing,
      year, season_number, episode_number, series_directory, is_series, parent_id,
      original_title, overview, poster_path, backdrop_path, identity_kind)
    VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(source_id, local_id) DO UPDATE SET
      title = $title, type = excluded.type, bytes = excluded.bytes,
      modified = excluded.modified, missing = 0, year = $year,
      season_number = excluded.season_number, episode_number = excluded.episode_number,
      series_directory = excluded.series_directory, is_series = excluded.is_series,
      parent_id = excluded.parent_id, original_title = $originalTitle,
      overview = $overview, poster_path = $poster,
      backdrop_path = $backdrop, identity_kind = excluded.identity_kind
  ''';

  static List<Object?> mediaValues(
    String sourceId,
    IndexedMedia item,
    String kind, {
    String? fallbackPoster,
  }) => [
    sourceId,
    item.identity.localId,
    item.title,
    item.type,
    item.bytes,
    item.modified.millisecondsSinceEpoch,
    item.year,
    item.seasonNumber,
    item.episodeNumber,
    item.seriesDirectory,
    item.isSeries ? 1 : 0,
    item.parentId,
    item.originalTitle,
    item.overview,
    item.posterPath ?? fallbackPoster,
    item.backdropPath,
    kind,
  ];

  static List<Object?> preferenceValues(
    String sourceId,
    IndexedMedia item,
    int timestamp,
  ) => [
    sourceId,
    item.identity.localId,
    RemoteRatingPolicy.initialUserRating(item.remote),
    timestamp,
  ];
}
