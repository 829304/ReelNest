import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../player/media_kit_video_engine.dart';
import '../../../player/video_engine.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/ftp_providers.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/data/url_video_repository.dart';
import '../../sources/data/emby_cache_repository.dart';
import '../../sources/data/emby_detail_repository.dart';
import '../../vault/application/vault_controller.dart';
import 'quick_preview_session.dart';
import 'transient_playback_resolver.dart';

export 'quick_preview_session.dart' show QuickPreviewSession;

final quickPreviewEngineProvider = Provider<VideoEngine Function()>(
  (_) => MediaKitVideoEngine.new,
);

final quickPreviewSessionsProvider = Provider<Set<QuickPreviewSession>>(
  (_) => <QuickPreviewSession>{},
);

final quickPreviewProvider = Provider.autoDispose
    .family<QuickPreviewSession, MediaIdentity>(
      (ref, identity) => _preview(ref, identity, null),
    );
final versionPreviewProvider = Provider.autoDispose
    .family<QuickPreviewSession, (MediaIdentity, String)>(
      (ref, key) => _preview(ref, key.$1, key.$2),
    );
QuickPreviewSession _preview(Ref ref, MediaIdentity identity, String? version) {
  final sources = ref.watch(sourceRepositoryProvider);
  final active = ref.watch(quickPreviewSessionsProvider);
  final ftp = ref.watch(ftpSourceRepositoryProvider);
  final session = QuickPreviewSession(
    identity: identity,
    authorize: ref.watch(vaultPlaybackAccessProvider),
    createEngine: ref.watch(quickPreviewEngineProvider),
    resolve: (identity, cancellation) async {
      final indexed = await sources.media(identity);
      final item = version == null
          ? indexed
          : await EmbyDetailRepository.selectVersion(sources, indexed, version);
      if (item.isSeries || item.type == 'music' || item.type == 'photo') {
        throw const SourceFailure('请选择一个视频预览。');
      }
      final source = await sources.source(
        identity.sourceId,
        includeCounts: false,
      );
      cancellation.check();
      final rawDuration = item.remote?.durationMs;
      final duration = rawDuration == null
          ? null
          : Duration(milliseconds: rawDuration);
      if (source.kind == MediaSourceKind.ftp) {
        final proxy = await ftp.openPlayback(source, item);
        return (
          location: proxy.uri.toString(),
          renew: null,
          release: proxy.close,
          duration: duration,
        );
      }
      if (source.kind.isFileSource) {
        return (
          location: await resolveIndexedVideoPath(sources, source, identity),
          renew: null,
          release: null,
          duration: duration,
        );
      }
      if (!source.kind.isRemoteVideoSource &&
          source.kind != MediaSourceKind.url) {
        throw const SourceFailure('此媒体源无法预览。');
      }
      EmbyCacheRepository? cache;
      ({String path, String lease})? cached;
      try {
        final repository = ref.read(embyCacheProvider);
        cache = repository;
        if (version == null) cached = await repository.acquire(identity);
      } catch (_) {
        // A disconnected cache does not prevent streaming.
      }
      if (cached case final resource?) {
        final repository = cache!;
        return (
          location: resource.path,
          renew: () => repository.renew(resource.lease),
          release: () => repository.release(resource.lease),
          duration: duration,
        );
      }
      cancellation.check();
      if (source.kind == MediaSourceKind.url) {
        return (
          location: await UrlVideoRepository(sources).location(identity),
          renew: null,
          release: null,
          duration: duration,
        );
      }
      final remoteCancellation = ScanCancellation();
      final detach = cancellation.listen(remoteCancellation.cancel);
      try {
        final resource = await ref
            .read(embyConnectionProvider)
            .preparePlayback(item, cancellation: remoteCancellation)
            .timeout(
              const Duration(seconds: 15),
              onTimeout: () {
                remoteCancellation.cancel();
                throw const SourceFailure('预览连接超时，请重试。');
              },
            );
        return (
          location: resource.uri.toString(),
          renew: null,
          release: null,
          duration: duration,
        );
      } finally {
        detach();
      }
    },
  );
  active.add(session);
  ref.listen(vaultProvider, (previous, next) {
    if (previous?.asData?.value.unlocked == true &&
        next.asData?.value.unlocked != true) {
      session.onVaultLocked();
    }
  });
  ref.onDispose(() {
    session.dispose();
    final closing = session.close();
    unawaited(closing.whenComplete(() => active.remove(session)));
  });
  return session;
}
