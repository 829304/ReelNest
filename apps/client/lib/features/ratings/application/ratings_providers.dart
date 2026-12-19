import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/application/source_providers.dart';
import '../data/mdblist_client.dart';
import '../data/ratings_cache_repository.dart';
import '../data/ratings_service.dart';
import '../data/ratings_settings_repository.dart';
import '../domain/media_rating.dart';

final ratingsSettingsRepositoryProvider = Provider<RatingsSettingsRepository>(
  (_) => RatingsSettingsRepository(),
);

final ratingsCredentialProvider = FutureProvider<String>((ref) {
  return ref.watch(ratingsSettingsRepositoryProvider).credential();
}, retry: (_, _) => null);

final ratingsClientProvider = Provider<RatingsClient>(
  (_) => MdblistClient(),
);

final ratingsCacheRepositoryProvider = Provider<RatingsCacheRepository>(
  (ref) => RatingsCacheRepository(ref.watch(sourceRepositoryProvider)),
);

final ratingsServiceProvider = Provider<RatingsService>((ref) {
  return RatingsService(
    settings: ref.watch(ratingsSettingsRepositoryProvider),
    client: ref.watch(ratingsClientProvider),
    cache: ref.watch(ratingsCacheRepositoryProvider),
  );
});

/// External platform ratings for one movie/show. No key -> no request/result.
final mediaRatingsProvider = FutureProvider.autoDispose
    .family<MediaRatings?, MediaRatingsQuery>((ref, query) async {
      final hasId =
          (query.tmdbId?.trim().isNotEmpty ?? false) ||
          (query.imdbId?.trim().isNotEmpty ?? false);
      if (!hasId) return null;
      // Re-run when the user saves or clears the rating service key.
      await ref.watch(ratingsCredentialProvider.future);
      return ref.watch(ratingsServiceProvider).ratingsFor(query);
    }, retry: (_, _) => null);
