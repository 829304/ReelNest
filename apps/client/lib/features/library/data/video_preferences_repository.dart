import 'dart:convert';

import 'package:drift/drift.dart';

import '../../../domain/media_source.dart';
import '../../../domain/remote_media_policy.dart';
import '../../../storage/preference_store.dart';
import '../../sources/data/source_repository.dart';
import '../../trakt/data/trakt_library.dart';
import '../../trakt/domain/trakt_models.dart';

typedef VideoPreferences = ({bool watchlist, bool favorite, double? rating});

/// Public video state uses existing preference storage for file sources too.
class VideoPreferencesRepository {
  const VideoPreferencesRepository(this.sources);
  final SourceRepository sources;
  static String favoriteKey(MediaIdentity id) =>
      'library.favorite.${jsonEncode([id.sourceId, id.localId])}';
  Future<VideoPreferences> read(MediaIdentity id) async {
    final row = await sources.database
        .customSelect(
          '''
      SELECT p.watchlist, p.user_rating,
        CASE WHEN r.value IS NOT NULL THEN json_extract(r.value, '\$.favorite')
          ELSE f.value = 'true' END AS favorite
      FROM media m
      LEFT JOIN media_library_preferences p USING(source_id,local_id)
      LEFT JOIN remote_media_metadata r USING(source_id,local_id)
      LEFT JOIN player_preferences f ON f.key = ?
      WHERE m.source_id = ? AND m.local_id = ?
    ''',
          variables: [
            Variable(favoriteKey(id)),
            Variable(id.sourceId),
            Variable(id.localId),
          ],
        )
        .getSingleOrNull();
    return (
      watchlist: row?.readNullable<int>('watchlist') == 1,
      favorite: row?.readNullable<int>('favorite') == 1,
      rating: row?.readNullable<double>('user_rating'),
    );
  }

  Future<void> setWatchlist(MediaIdentity id, bool value) async {
    await setWatchlistMany([id], value);
  }

  Future<void> setWatchlistMany(
    Iterable<MediaIdentity> identities,
    bool value, {
    bool publishTrakt = true,
  }) async {
    final ids = identities.toSet();
    if (ids.isEmpty) return;
    await sources.database.transaction(() async {
      if (publishTrakt) {
        await TraktLibrary(sources.database)
            .enqueue(ids, TraktField.watchlist, value);
      }
      for (final id in ids) {
        final item = await sources.media(id);
        await sources.database.customStatement(
          '''
        INSERT INTO media_library_preferences(source_id,local_id,watchlist,user_rating,created_at)
        VALUES (?,?,?,?,?) ON CONFLICT(source_id,local_id) DO UPDATE SET watchlist=excluded.watchlist
      ''',
          [
            id.sourceId,
            id.localId,
            value ? 1 : 0,
            RemoteRatingPolicy.initialUserRating(item.remote),
            item.modified.millisecondsSinceEpoch,
          ],
        );
      }
    });
    sources.libraryPreferencesChanged(ids.map((id) => id.sourceId));
  }

  Future<void> setRatingMany(
    Iterable<MediaIdentity> identities,
    double? rating,
  ) async {
    final ids = identities.toSet();
    if (ids.isEmpty) return;
    if (rating != null && (rating < 1 || rating > 5)) {
      throw const SourceFailure('评级必须在 1 到 5 星之间。');
    }
    await sources.database.transaction(() async {
      for (final id in ids) {
        final item = await sources.media(id);
        await sources.database.customStatement(
          '''
          INSERT INTO media_library_preferences(source_id,local_id,user_rating,created_at)
          VALUES (?,?,?,?) ON CONFLICT(source_id,local_id)
          DO UPDATE SET user_rating=excluded.user_rating
        ''',
          [
            id.sourceId,
            id.localId,
            rating,
            item.modified.millisecondsSinceEpoch,
          ],
        );
      }
    });
    sources.libraryPreferencesChanged(ids.map((id) => id.sourceId));
  }

  Future<void> setLocalFavorite(MediaIdentity id, bool value) async {
    await sources.database.transaction(() async {
      if (!(await sources.source(
        id.sourceId,
        includeCounts: false,
      )).kind.isFileSource) {
        throw const SourceFailure('远程收藏必须通过对应服务器保存。');
      }
      await sources.media(id);
      await sources.database.writePreference(favoriteKey(id), '$value');
    });
    sources.traceChanged(sourceIds: [id.sourceId]);
  }
}
