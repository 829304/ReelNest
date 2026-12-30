import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../platform/external_player_gateway.dart';
import '../../../platform/transient_file_access.dart';
import '../../../player/playback_diagnostics.dart';
import '../../../sources/ftp/ftp_playback_proxy.dart';
import '../../sources/data/ftp_source_repository.dart';
import '../../sources/data/emby_detail_repository.dart';
import '../../sources/data/source_repository.dart';
import '../../sources/data/url_video_repository.dart';
import '../data/external_player_settings_repository.dart';
import '../domain/transient_playback_target.dart';
import 'transient_playback_resolver.dart';

abstract interface class VersionPlaybackLauncher {
  Future<void> openVersion(MediaIdentity identity, String version);
}

Future<void> launchVersion(
  Object launcher,
  MediaIdentity identity,
  String version,
) async {
  if (launcher is! VersionPlaybackLauncher) {
    throw const SourceFailure('当前播放器不支持版本选择。');
  }
  await launcher.openVersion(identity, version);
}

abstract interface class ExternalPlaybackLauncher {
  Future<void> openLibrary(MediaIdentity identity);
  Future<void> openTransient(TransientPlaybackTarget target);
}

typedef ExternalCacheResource = ({String path, String lease});

/// Owned by the main engine. A launched process may hand playback to another
/// existing instance, so neither a PID nor an IPC acknowledgement proves EOF.
class ExternalPlaybackService
    implements ExternalPlaybackLauncher, VersionPlaybackLauncher {
  ExternalPlaybackService({
    required this.sources,
    required this.settings,
    required this.gateway,
    this.acquireCache,
    this.renewCache,
    this.releaseCache,
    this.remoteResource,
    this.openFtp = openIndexedFtpPlayback,
    this.diagnostics,
    this.renewInterval = const Duration(seconds: 30),
    this.launchTimeout = const Duration(seconds: 12),
  });
  final SourceRepository sources;
  final ExternalPlayerSettingsRepository settings;
  final ExternalPlayerGateway gateway;
  final Future<ExternalCacheResource?> Function(MediaIdentity)? acquireCache;
  final Future<void> Function(String)? renewCache, releaseCache;
  final Future<String> Function(IndexedMedia)? remoteResource;
  final Future<FtpPlaybackProxy> Function(MediaSource, IndexedMedia) openFtp;
  final PlaybackDiagnostics? diagnostics;
  final Duration renewInterval;
  final Duration launchTimeout;
  final _retained = <String, _ExternalRetention>{};
  Future<void> _pending = Future.value();
  Future<void> _renewing = Future.value();
  Timer? _heartbeat;
  bool _renewPending = false, _closed = false;
  Future<void>? _disposing;
  int get retainedResources => _retained.length;

  Future<void> _run(Future<void> Function() work) {
    final operation = _pending.then((_) async {
      if (_closed) throw const SourceFailure('应用正在关闭，无法启动外部播放器。');
      try {
        await work();
      } on SourceFailure {
        rethrow;
      } catch (_) {
        throw const SourceFailure('外部播放器不可用，请检查应用路径和媒体连接后重试。');
      }
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  @override
  Future<void> openLibrary(MediaIdentity identity) =>
      _openLibrary(identity, null);
  @override
  Future<void> openVersion(MediaIdentity identity, String version) =>
      _openLibrary(identity, version);

  Future<void> _openLibrary(MediaIdentity identity, String? version) => _run(
    () async {
      if (await sources.isVaultMedia(identity)) {
        throw const SourceFailure('保险库视频请使用内置播放器。');
      }
      final indexed = await sources.media(identity);
      final item = version == null
          ? indexed
          : await EmbyDetailRepository.selectVersion(sources, indexed, version);
      if (item.isSeries || item.type == 'music' || item.type == 'photo') {
        throw const SourceFailure('请选择一个视频文件。');
      }
      final source = await sources.source(
        identity.sourceId,
        includeCounts: false,
      );
      if (source.kind == MediaSourceKind.ftp) {
        final existing = _retained.values
            .where((resource) => resource.ftpIdentity == identity)
            .firstOrNull;
        final proxy = existing?.ftp ?? await openFtp(source, item);
        await _launch(proxy.uri.toString(), identity: identity, ftp: proxy);
        return;
      }
      ExternalCacheResource? cached;
      String location;
      if (source.kind.isFileSource) {
        location = p.normalize(
          p.joinAll([source.location, ...p.posix.split(identity.localId)]),
        );
        if (!p.isWithin(source.location, location) ||
            !await sources.isReachable(source)) {
          throw const SourceFailure('视频文件不存在或 NAS 未连接。');
        }
      } else if (source.kind == MediaSourceKind.url ||
          source.kind.isRemoteVideoSource) {
        try {
          if (version == null) cached = await acquireCache?.call(identity);
        } catch (_) {
          diagnostics?.begin().event(
            'external_cache_fallback',
            code: 'cache_unavailable',
          );
        }
        try {
          location =
              cached?.path ??
              (source.kind == MediaSourceKind.url
                  ? await UrlVideoRepository(sources).location(identity)
                  : await remoteResource?.call(item)) ??
              (throw const SourceFailure('无法获取服务器视频地址。'));
        } catch (_) {
          if (cached != null) await releaseCache?.call(cached.lease);
          rethrow;
        }
      } else {
        throw const SourceFailure('此媒体源尚不支持外部播放。');
      }
      await _launch(location, cached: cached, identity: identity);
    },
  );

  @override
  Future<void> openTransient(TransientPlaybackTarget target) => _run(() async {
    if (target.local &&
        await vaultFileIdentity(sources, target.location) != null) {
      throw const SourceFailure('保险库视频请使用内置播放器。');
    }
    final identity = target.local
        ? await indexedFileIdentity(sources, target.location)
        : null;
    await _launch(
      target.location,
      bookmark: target.securityBookmark,
      identity: identity,
    );
  });

  Future<void> _launch(
    String location, {
    ExternalCacheResource? cached,
    Uint8List? bookmark,
    MediaIdentity? identity,
    FtpPlaybackProxy? ftp,
  }) async {
    final trace = diagnostics?.begin();
    final uri = Uri.tryParse(location);
    final remote =
        uri != null && ['http', 'https'].contains(uri.scheme.toLowerCase());
    TransientFileAccess? mediaAccess, appAccess;
    var retained = ftp != null && _retained.containsKey(location);
    void retain() {
      if (_closed ||
          retained ||
          (cached == null && mediaAccess?.bookmark == null && ftp == null) ||
          _retained.containsKey(location)) {
        return;
      }
      _retained[location] = _ExternalRetention(
        cached?.lease,
        mediaAccess,
        ftp: ftp,
        ftpIdentity: ftp == null ? null : identity,
      );
      mediaAccess = null;
      retained = true;
      if (cached != null) _startHeartbeat();
    }

    try {
      trace?.event(
        'external_launch_begin',
        remote: remote,
        cached: cached != null,
      );
      if (!remote && !p.isAbsolute(location)) {
        throw const SourceFailure('外部播放器仅支持本地视频和 HTTP/HTTPS 地址。');
      }
      if (remote &&
          (uri.host.isEmpty || location.contains(RegExp(r'[\x00-\x20\x7f]')))) {
        throw const SourceFailure('媒体地址无效。');
      }
      final config = await settings.load();
      var application = config.applicationPath;
      if (application == null && ftp != null) {
        application = (await gateway.availablePlayers()).firstOrNull?.path;
        if (application == null) {
          throw const SourceFailure('请先在设置中选择支持网络串流的外部播放器。');
        }
      }
      if (application != null) {
        appAccess = await TransientFileAccess.acquire(
          application,
          bookmark: config.applicationBookmark,
        );
        await gateway.validateApplication(application);
      }
      if (!remote) {
        mediaAccess = await TransientFileAccess.acquire(
          location,
          bookmark: bookmark,
        );
        if (!await File(location).exists()) {
          throw const SourceFailure('视频文件不存在或 NAS 未连接。');
        }
      }
      if (identity != null && await sources.isVaultMedia(identity)) {
        throw const SourceFailure('保险库视频请使用内置播放器。');
      }
      if (_closed) throw const SourceFailure('应用正在关闭，已取消启动外部播放器。');
      await gateway
          .launch(location, applicationPath: application)
          .timeout(launchTimeout);
      retain();
      trace?.event(
        'external_launch_succeeded',
        remote: remote,
        cached: cached != null,
      );
    } catch (error, stack) {
      // A timed-out native request may still start the app. Do not release a
      // cache lease based on an acknowledgement deadline or guess playback EOF.
      if (error is TimeoutException) retain();
      trace?.failure('external_launch_failed', error, stack);
      if (error is TimeoutException) {
        throw const SourceFailure('未能确认外部播放器启动，请检查应用是否已打开。');
      }
      rethrow;
    } finally {
      try {
        await appAccess?.release();
      } catch (_) {
        trace?.event('external_scope_release_failed');
      }
      try {
        await mediaAccess?.release();
      } catch (_) {
        trace?.event('external_scope_release_failed');
      }
      if (!retained && ftp != null) {
        try {
          await ftp.close();
        } catch (_) {
          trace?.event('external_ftp_release_failed');
        }
      }
      if (!retained && cached != null) {
        try {
          await releaseCache?.call(cached.lease);
        } catch (_) {
          trace?.event('external_lease_release_failed');
        }
      }
    }
  }

  void _startHeartbeat() {
    _heartbeat ??= Timer.periodic(renewInterval, (_) {
      if (_closed || _renewPending) return;
      _renewPending = true;
      _renewing = Future<void>(() async {
        for (final value in _retained.values.toList()) {
          if (_closed) break;
          try {
            if (value.lease != null) await renewCache?.call(value.lease!);
          } catch (_) {
            diagnostics?.begin().event(
              'external_lease_renew_failed',
              code: 'cache_unavailable',
            );
          }
        }
      }).whenComplete(() => _renewPending = false);
    });
  }

  Future<void> dispose() => _disposing ??= _dispose();
  Future<void> _dispose() async {
    _closed = true;
    _heartbeat?.cancel();
    await _pending;
    await _renewing;
    for (final value in _retained.values) {
      try {
        if (value.lease != null) await releaseCache?.call(value.lease!);
      } catch (_) {
        /* A failed release expires naturally. */
      }
      try {
        await value.access?.release();
      } catch (_) {
        /* The engine also releases native scopes on exit. */
      }
      try {
        await value.ftp?.close();
      } catch (_) {
        /* The process also owns the loopback socket. */
      }
    }
    _retained.clear();
    await diagnostics?.close();
  }
}

class _ExternalRetention {
  _ExternalRetention(this.lease, this.access, {this.ftp, this.ftpIdentity});
  final String? lease;
  final TransientFileAccess? access;
  final FtpPlaybackProxy? ftp;
  final MediaIdentity? ftpIdentity;
}
