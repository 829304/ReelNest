import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/async_tasks.dart';
import '../../../domain/media_source.dart';
import '../../../player/media_kit_video_engine.dart';
import '../../../player/playback_diagnostics.dart';
import '../../../player/video_engine.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/data/emby_cache_repository.dart';
import '../../sources/data/emby_connection_repository.dart';
import '../../sources/data/source_repository.dart';
import '../data/playback_repository.dart';
import 'playback_session.dart';

/// UI-free iOS playback backend around the shared [PlaybackSession].
///
/// iOS uses one in-app player session instead of the desktop multi-window /
/// IPC host. It reuses the shared session, progress/report queue, Emby stream
/// preparation, tracks, subtitles and quality handling; it only adds iOS
/// lifecycle handling and scope guards (remote video servers only, no vault or
/// transient local playback). Shared app repositories and cache are never
/// disposed when a session ends.
class IosPlaybackBackend with WidgetsBindingObserver {
  IosPlaybackBackend({
    required this.sources,
    required this.records,
    required this.connections,
    required this.cache,
    required this.createEngine,
    this.createDiagnostics = PlaybackDiagnostics.new,
    this.checkpointInterval = const Duration(seconds: 5),
    this.remoteReportInterval = const Duration(seconds: 15),
  });

  final SourceRepository sources;
  final PlaybackRepository records;
  final EmbyConnectionRepository connections;
  final EmbyCacheRepository cache;
  final VideoEngine Function() createEngine;
  final PlaybackDiagnostics Function() createDiagnostics;
  final Duration checkpointInterval;
  final Duration remoteReportInterval;

  final _queue = SerialTaskQueue();
  final _session = ValueNotifier<PlaybackSession?>(null);
  final _checkpointChanges = StreamController<MediaIdentity>.broadcast();
  final _diagnostics = <PlaybackSession, PlaybackDiagnostics>{};
  bool _observing = false;
  bool _disposed = false;

  /// The active session, or null before the first play / after a clean close.
  PlaybackSession? get session => _session.value;

  /// Notifies when a session is created or retired. Observe playback state on
  /// the returned [PlaybackSession] itself (it is a [ChangeNotifier]).
  ValueListenable<PlaybackSession?> get sessionListenable => _session;

  /// Emits after local checkpoints are committed, so library/detail screens
  /// can refresh progress without desktop IPC. Payloads are identities only.
  Stream<MediaIdentity> get checkpointChanges => _checkpointChanges.stream;

  bool get isDisposed => _disposed;

  void _attachLifecycle() {
    if (_observing) return;
    WidgetsBinding.instance.addObserver(this);
    _observing = true;
  }

  PlaybackSession _ensureSession() {
    final existing = _session.value;
    if (existing != null) {
      if (!existing.isClosed) return existing;
      _retireClosedSession(existing);
    }
    _attachLifecycle();
    final diagnostics = createDiagnostics();
    late final PlaybackSession created;
    created = PlaybackSession(
      sources: sources,
      records: records,
      createEngine: createEngine,
      checkpointInterval: checkpointInterval,
      onCheckpoint: _handleCheckpoint,
      emby: connections,
      cache: cache,
      remoteReportInterval: remoteReportInterval,
      diagnostics: diagnostics,
    );
    _diagnostics[created] = diagnostics;
    _session.value = created;
    return created;
  }

  void _handleCheckpoint(MediaIdentity identity) {
    if (!_checkpointChanges.isClosed) _checkpointChanges.add(identity);
  }

  void _retireClosedSession(PlaybackSession session) {
    session.dispose();
    if (identical(_session.value, session)) _session.value = null;
    final diagnostics = _diagnostics.remove(session);
    if (diagnostics != null) unawaited(diagnostics.close());
  }

  Future<void> _retireSession(PlaybackSession session) async {
    session.dispose();
    if (identical(_session.value, session)) _session.value = null;
    final diagnostics = _diagnostics.remove(session);
    if (diagnostics != null) await diagnostics.close();
  }

  /// Opens and plays an indexed remote video. Throws [SourceFailure] before
  /// creating an engine for unsupported iOS source kinds or vault media.
  /// Playback failures are reported on the returned session (`error`,
  /// `lastOpenSucceeded`) just like desktop.
  Future<PlaybackSession> open(MediaIdentity identity) => _queue.run(() async {
    if (_disposed) throw const SourceFailure('播放器已关闭，请重试。');
    final source = await sources.source(
      identity.sourceId,
      includeCounts: false,
    );
    if (!source.kind.isRemoteVideoSource) {
      throw const SourceFailure('iOS 版仅支持播放远程媒体服务器视频。');
    }
    if (await sources.isVaultMedia(identity)) {
      throw const SourceFailure('iOS 版不支持播放保险库媒体。');
    }
    if (_disposed) throw const SourceFailure('播放器已关闭，请重试。');
    final current = _ensureSession();
    await current.open(identity);
    return current;
  });

  /// Pauses playback and commits a checkpoint. Used on iOS background entry so
  /// progress is on disk before the process is suspended.
  Future<void> pauseAndSave() => _queue.run(() async {
    final current = _session.value;
    if (current == null || current.isClosed || _disposed) return;
    if (current.engine == null) return;
    if (current.clock.playing) {
      await current.pause();
    } else {
      await current.save(completed: current.clock.completed);
    }
  });

  /// Closes the active session, flushing local progress and the remote
  /// playback stop report. Returns null after a clean close. If saving fails,
  /// returns the still-open session so the UI can retry or discard, matching
  /// desktop close semantics; call again with `discardProgress: true` to force
  /// closing, or retry with `false`.
  Future<PlaybackSession?> close({bool discardProgress = false}) =>
      _queue.run(() async {
        final current = _session.value;
        if (current == null) return null;
        await current.close(discardProgress: discardProgress);
        if (!discardProgress && current.saveError != null) {
          return current;
        }
        await _retireSession(current);
        return null;
      });

  /// Saves the current checkpoint immediately (e.g. before a manual screen
  /// transition that keeps the session alive).
  Future<void> save({bool completed = false}) => _queue.run(() async {
    final current = _session.value;
    if (current == null || current.isClosed) return;
    await current.save(completed: completed);
  });

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(pauseAndSave());
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    final current = _session.value;
    _session.value = null;
    if (current != null) {
      try {
        await current.close();
        if (current.saveError != null) {
          await current.close(discardProgress: true);
        }
      } catch (_) {
        // Shutdown still releases the decoder and diagnostics below.
      }
      current.dispose();
      final diagnostics = _diagnostics.remove(current);
      if (diagnostics != null) await diagnostics.close();
    }
    for (final diagnostics in _diagnostics.values.toList()) {
      await diagnostics.close();
    }
    _diagnostics.clear();
    await _checkpointChanges.close();
  }
}

final iosPlaybackBackendProvider = Provider<IosPlaybackBackend>((ref) {
  final sources = ref.watch(sourceRepositoryProvider);
  final backend = IosPlaybackBackend(
    sources: sources,
    records: PlaybackRepository(sources.database),
    connections: ref.watch(embyConnectionProvider),
    cache: ref.watch(embyCacheProvider),
    createEngine: MediaKitVideoEngine.new,
  );
  ref.onDispose(() => unawaited(backend.dispose()));
  return backend;
});
