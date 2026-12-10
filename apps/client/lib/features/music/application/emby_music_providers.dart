import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../data/emby_music_repository.dart';
import '../domain/music_library.dart';
import 'music_providers.dart';

final embyMusicRepositoryProvider = Provider<EmbyMusicRepository>((ref) {
  return EmbyMusicRepository(
    ref.watch(musicRepositoryProvider),
    ref.watch(embyBrowseRepositoryProvider),
  );
});

final embyMusicAvailableProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, sourceId) async {
      final sources = ref.watch(sourceRepositoryProvider);
      ref.watch(
        sourceChangesProvider.select((_) => sources.configurationRevision),
      );
      ref.watch(sourceScansProvider.select((scans) => scans[sourceId]?.busy));
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      return ref
          .watch(embyMusicRepositoryProvider)
          .available(sourceId, cancellation);
    });

final embyMusicLibraryProvider = FutureProvider.autoDispose
    .family<MusicLibrarySnapshot, String>((ref, sourceId) {
      final sources = ref.watch(sourceRepositoryProvider);
      ref.watch(
        sourceChangesProvider.select(
          (_) => sources.sourceContentRevision(sourceId),
        ),
      );
      return ref.watch(musicRepositoryProvider).loadRemote(sourceId);
    });

final embyMusicImportProvider = FutureProvider.autoDispose.family<void, String>(
  (ref, sourceId) {
    final sources = ref.watch(sourceRepositoryProvider);
    ref.watch(
      sourceChangesProvider.select((_) => sources.configurationRevision),
    );
    final cancellation = ScanCancellation();
    ref.onDispose(cancellation.cancel);
    return ref
        .watch(embyMusicRepositoryProvider)
        .importIfNeeded(sourceId, cancellation);
  },
);

final embyMusicScanActionProvider = Provider<Future<void> Function(String)>((
  ref,
) {
  return (sourceId) async {
    final source = await ref
        .read(sourceRepositoryProvider)
        .source(sourceId, includeCounts: false);
    if (!source.kind.isRemoteVideoSource) {
      throw const SourceFailure('此来源不支持远程音乐。');
    }
    if (!ref.mounted) return;
    await ref.read(sourceScansProvider.notifier).scan(sourceId);
    if (!ref.mounted) return;
    final scan = ref.read(sourceScansProvider)[sourceId];
    if (scan == null || scan.failed || scan.cancelled) {
      throw SourceFailure(scan?.message ?? '远程音乐同步未完成。');
    }
    ref.invalidate(embyMusicImportProvider(sourceId));
  };
});
