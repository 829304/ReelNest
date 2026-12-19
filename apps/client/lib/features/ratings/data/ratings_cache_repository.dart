import 'dart:convert';

import '../../../storage/preference_store.dart';
import '../../sources/data/source_repository.dart';
import '../domain/media_rating.dart';

class RatingsCacheRepository {
  RatingsCacheRepository(this.sources);
  final SourceRepository sources;
  static const prefix = 'ratings.mdblist.v1.';

  String keyFor(MediaRatingsQuery query) {
    final tmdb = query.tmdbId?.trim();
    final imdb = query.imdbId?.trim();
    final provider = tmdb != null && tmdb.isNotEmpty
        ? 'tmdb:$tmdb'
        : imdb != null && imdb.isNotEmpty
        ? 'imdb:$imdb'
        : '';
    return '$prefix${query.mediaType}.$provider';
  }

  Future<MediaRatings?> read(String key) async {
    final raw = await sources.database.preferenceValue(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      return MediaRatings.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> write(String key, MediaRatings value) =>
      sources.database.writePreference(key, jsonEncode(value.toJson()));
}
