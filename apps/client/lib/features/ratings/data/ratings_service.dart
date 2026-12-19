import '../domain/media_rating.dart';
import 'mdblist_client.dart';
import 'ratings_cache_repository.dart';
import 'ratings_settings_repository.dart';

class RatingsService {
  RatingsService({
    required this.settings,
    required this.client,
    required this.cache,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final RatingsSettingsRepository settings;
  final RatingsClient client;
  final RatingsCacheRepository cache;
  final DateTime Function() now;

  static const ttl = Duration(hours: 24);

  Future<MediaRatings?> ratingsFor(MediaRatingsQuery query) async {
    final tmdb = query.tmdbId?.trim();
    final imdb = query.imdbId?.trim();
    final hasId =
        (tmdb != null && tmdb.isNotEmpty) || (imdb != null && imdb.isNotEmpty);
    if (!hasId) return null;
    final credential = await settings.credential();
    if (credential.isEmpty) return null;
    final cacheKey = cache.keyFor(query);
    final cached = await cache.read(cacheKey);
    final fetchedAt = now().toUtc();
    final age = fetchedAt.difference(cached?.fetchedAt ?? fetchedAt);
    if (cached != null &&
        !age.isNegative &&
        age < ttl) {
      return cached;
    }
    try {
      final items = await client.fetchRatings(
        mediaType: query.mediaType,
        tmdbId: tmdb,
        imdbId: imdb,
        apiKey: credential,
      );
      final result = MediaRatings(
        items: List.unmodifiable(items),
        fetchedAt: fetchedAt,
      );
      await cache.write(cacheKey, result);
      return result;
    } catch (_) {
      return cached;
    }
  }

  Future<void> validateKey(String key) => client.validateKey(key);
}
