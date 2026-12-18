import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/ios_server_backend.dart';
import '../data/home_repository.dart';
import '../domain/home_recommendation.dart';
import '../domain/home_snapshot.dart';
import 'home_providers.dart';

/// iOS recommendation board restricted to connected remote video sources.
///
/// The scoring, day seed, de-duplication and ordering stay in the shared
/// [homeRecommendationProvider]; this only applies the iOS source scope.
final iosHomeVisibleRecommendationProvider =
    Provider.autoDispose<HomeRecommendation?>((ref) {
      final board = ref.watch(homeRecommendationProvider).value;
      if (board == null) return null;
      final sources = {
        for (final source
            in ref.watch(iosRemoteSourcesProvider).value ??
                const <MediaSource>[])
          if (HomeRepository.accepts(source)) source.id: source,
      };
      List<HomeVideo> visible(List<HomeVideo> items) => items
          .where((video) {
            final source = sources[video.source.id];
            return source != null && video.belongsTo(source);
          })
          .toList(growable: false);
      return HomeRecommendation(
        hero: visible(board.hero),
        series: visible(board.series),
        highRated: visible(board.highRated),
        recentSeries: visible(board.recentSeries),
        theme: visible(board.theme),
        offline: visible(board.offline),
        genre: board.genre,
      );
    });
