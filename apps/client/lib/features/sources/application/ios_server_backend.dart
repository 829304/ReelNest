import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import 'source_providers.dart';

/// Remote sources visible on iOS. Local/URL/FTP sources are never created by
/// this platform, but filtering here keeps UI state platform-safe.
final iosRemoteSourcesProvider = FutureProvider<List<MediaSource>>((ref) async {
  final sources = await ref.watch(sourcesProvider.future);
  return [
    for (final source in sources)
      if (source.kind.isRemoteVideoSource) source,
  ];
});
