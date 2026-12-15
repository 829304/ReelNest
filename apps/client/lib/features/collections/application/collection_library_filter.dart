import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../home/application/home_providers.dart';
import '../../home/domain/home_snapshot.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/video_library_filter_worker.dart';
import '../../../domain/video_library.dart';

/// Shared filtering pipeline for manual and smart video collections.
/// Collection membership stays in each provider, while cache filtering,
/// cancellation and the large-library worker follow one rule.
Future<List<VideoLibraryEntry>> filterCollectionLibrary(
  Ref ref, {
  required Future<List<HomeVideo>> Function() load,
  required VideoLibrarySettings settings,
  required bool preserveOrder,
}) async {
  final cancellation = ScanCancellation();
  ref.onDispose(cancellation.cancel);
  final videos = await load();
  cancellation.check();
  var entries = videos.map((video) => video.entry).toList(growable: false);
  if (settings.cachedOnly) {
    final cached = (await ref.watch(embyCachedVideosProvider.future))
        .map((entry) => entry.identity)
        .toSet();
    cancellation.check();
    entries = entries
        .where((entry) => cached.contains(entry.item.identity))
        .toList(growable: false);
  }
  final threshold = await ref.watch(homeThresholdProvider.future);
  cancellation.check();
  return filterLibraryEntries(
    entries,
    settings,
    threshold,
    cancellation,
    preserveOrder: preserveOrder,
  );
}
