import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/domain/home_snapshot.dart';

/// Browsing history for the current app session, most recent first.
///
/// Items are recorded whenever an iOS detail/preview page is opened. Playback
/// history remains in the shared database (`HomeCollection.recentlyPlayed`);
/// this provider only tracks what the user has opened to look at.
final iosRecentBrowsingProvider =
    NotifierProvider<IosRecentBrowsing, List<HomeVideo>>(IosRecentBrowsing.new);

class IosRecentBrowsing extends Notifier<List<HomeVideo>> {
  static const maxEntries = 30;

  @override
  List<HomeVideo> build() => const [];

  void record(HomeVideo video) {
    final identity = video.item.identity;
    final next = [
      video,
      ...state.where((item) => item.item.identity != identity),
    ];
    state = List.unmodifiable(next.take(maxEntries));
  }

  void clear() => state = const [];
}
