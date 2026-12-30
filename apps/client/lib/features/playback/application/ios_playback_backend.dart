import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/async_tasks.dart';
import '../../../domain/media_source.dart';
import '../../../player/media_kit_video_engine.dart';
import '../../../player/playback_diagnostics.dart';
import '../../../player/video_engine.dart';
import '../../../platform/playback_audio_session.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/data/emby_cache_repository.dart';
import '../../sources/data/emby_connection_repository.dart';
import '../../sources/data/source_repository.dart';
import '../../home/application/ios_movie_work.dart';
import '../domain/playback_media_source.dart';
import '../domain/video_queue.dart';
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
abstract interface class IosPlaybackCoordinator {
  PlaybackSession? get session;
  ValueListenable<PlaybackSession?> get sessionListenable;
  Stream<MediaIdentity> get checkpointChanges;

  Future<PlaybackSession> open(
    MediaIdentity identity, {
    Future<void> Function()? waitForSurface,
    Duration? startAt,
    PlaybackMediaSourceSelection? source,
  });

  Future<PlaybackSession?> close({bool discardProgress = false});
}

class IosPlaybackBackend
    with WidgetsBindingObserver
    implements IosPlaybackCoordinator {
  IosPlaybackBackend({
    required this.sources,
    required this.records,
    required this.connections,
    required this.cache,
    required this.createEngine,
    this.createDiagnostics = PlaybackDiagnostics.new,
    this.checkpointInterval = const Duration(seconds: 5),
    this.remoteReportInterval = const Duration(seconds: 15),
    this.audioSession = const PlaybackAudioSession(),
  }) {
    _audioEventsSub = audioSession.events.listen(_handleAudioEvent);
  }

  final SourceRepository sources;
  final PlaybackRepository records;
  final EmbyConnectionRepository connections;
  final EmbyCacheRepository cache;
  final VideoEngine Function() createEngine;
  final PlaybackDiagnostics Function() createDiagnostics;
  final Duration checkpointInterval;
  final Duration remoteReportInterval;
  final PlaybackAudioSession audioSession;

  final _queue = SerialTaskQueue();
  final _session = ValueNotifier<PlaybackSession?>(null);
  final _checkpointChanges = StreamController<MediaIdentity>.broadcast();
  final _diagnostics = <PlaybackSession, PlaybackDiagnostics>{};
  bool _observing = false;
  bool _disposed = false;
  bool _audioActive = false;
  StreamSubscription<IosPlaybackAudioEvent>? _audioEventsSub;
  bool _interrupted = false;

  /// The active session, or null before the first play / after a clean close.
  @override
  PlaybackSession? get session => _session.value;

  /// Notifies when a session is created or retired. Observe playback state on
  /// the returned [PlaybackSession] itself (it is a [ChangeNotifier]).
  @override
  ValueListenable<PlaybackSession?> get sessionListenable => _session;

  /// Emits after local checkpoints are committed, so library/detail screens
  /// can refresh progress without desktop IPC. Payloads are identities only.
  @override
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
      queueResolver: _queueForSelected,
      diagnostics: diagnostics,
      persistPlaybackAdjustments: false,
      resumeWatchedFromStart: true,
    );
    _diagnostics[created] = diagnostics;
    created.addListener(_handleSessionChanged);
    created.timeline.addListener(_handleSessionChanged);
    _session.value = created;
    return created;
  }

  void _handleAudioEvent(IosPlaybackAudioEvent event) {
    final current = _session.value;
    if (current == null || current.isClosed) return;
    switch (event) {
      case IosPlaybackAudioEvent.interruptionBegan:
        if (current.clock.playing) {
          _interrupted = true;
          unawaited(current.pause());
        }
      case IosPlaybackAudioEvent.interruptionEndedResume:
        if (_interrupted) {
          _interrupted = false;
          if (!current.clock.playing) unawaited(current.toggle());
        }
      case IosPlaybackAudioEvent.interruptionEndedPause:
        _interrupted = false;
      case IosPlaybackAudioEvent.routeLost:
        if (current.clock.playing) unawaited(current.pause());
      case IosPlaybackAudioEvent.mediaServicesReset:
        _interrupted = false;
        if (current.clock.playing) unawaited(current.pause());
    }
  }

  void _handleSessionChanged() => _syncAudioSession();

  /// Keeps the native movie-playback audio session active only while the
  /// session has live audio playback (including cross-item loading). The iOS
  /// runner declares `UIBackgroundModes: audio`, so an active session lets
  /// audio continue after the app enters the background.
  void _syncAudioSession() {
    if (_disposed) return;
    final current = _session.value;
    final active =
        current != null &&
        !current.isClosed &&
        current.engine != null &&
        current.error == null &&
        (current.clock.playing || current.loading);
    if (active == _audioActive) return;
    _audioActive = active;
    unawaited(audioSession.setActive(active));
  }

  void _handleCheckpoint(MediaIdentity identity) {
    if (!_checkpointChanges.isClosed) _checkpointChanges.add(identity);
  }

  void _retireClosedSession(PlaybackSession session) {
    session.removeListener(_handleSessionChanged);
    session.timeline.removeListener(_handleSessionChanged);
    _session.value = null;
    _syncAudioSession();
    session.dispose();
    final diagnostics = _diagnostics.remove(session);
    if (diagnostics != null) unawaited(diagnostics.close());
  }

  Future<void> _retireSession(PlaybackSession session) async {
    session.removeListener(_handleSessionChanged);
    session.timeline.removeListener(_handleSessionChanged);
    if (identical(_session.value, session)) _session.value = null;
    _syncAudioSession();
    session.dispose();
    final diagnostics = _diagnostics.remove(session);
    if (diagnostics != null) await diagnostics.close();
  }

  /// Opens and plays an indexed remote video. Throws [SourceFailure] before
  /// creating an engine for unsupported iOS source kinds or vault media.
  /// Playback failures are reported on the returned session (`error`,
  /// `lastOpenSucceeded`) just like desktop.
  @override
  Future<PlaybackSession> open(
    MediaIdentity identity, {
    Future<void> Function()? waitForSurface,
    Duration? startAt,
    PlaybackMediaSourceSelection? source,
  }) => _queue.run(() async {
    if (_disposed) throw const SourceFailure('播放器已关闭，请重试。');
    final mediaSourceRecord = await sources.source(
      identity.sourceId,
      includeCounts: false,
    );
    if (!mediaSourceRecord.kind.isRemoteVideoSource) {
      throw const SourceFailure('iOS 版仅支持播放远程媒体服务器视频。');
    }
    if (await sources.isVaultMedia(identity)) {
      throw const SourceFailure('iOS 版不支持播放保险库媒体。');
    }
    if (_disposed) throw const SourceFailure('播放器已关闭，请重试。');
    final current = _ensureSession();
    current.waitForSurface = waitForSurface;
    var at = startAt;
    // A completed item stores position=duration. Reopening it must start over
    // instead of resuming five seconds before the end. Keep the existing
    // error-reopen position when retrying the same failed stream.
    if (at == null &&
        !(current.item?.identity == identity && current.error != null) &&
        (await records.read(identity)).watched) {
      at = Duration.zero;
    }
    await current.open(identity, at: at, source: source);
    return current;
  });

  /// iOS work queue: episodes use the shared library queue; split movies
  /// (CD1/CD2/Pt1/Pt2) use their ordered work parts so playback can continue
  /// into the next part automatically.
  Future<VideoQueue> _queueForSelected(IndexedMedia selected) async {
    if (selected.type == 'movie' &&
        parseIosMoviePartTitle(selected.title) != null) {
      try {
        final work = buildIosMovieWork(
          selected,
          await sources.topLevelMovies(selected.identity.sourceId),
        );
        if (work != null && work.pieces.length > 1) {
          final all = work.pieces.map((piece) => piece.item).toList();
          final index = all.indexWhere(
            (item) => item.identity == selected.identity,
          );
          return VideoQueue(
            sequence: List.unmodifiable(all),
            items: List.unmodifiable(
              index >= 0 ? all.sublist(index) : [selected],
            ),
          );
        }
      } catch (_) {
        // Fall back to the shared queue when grouping is unavailable.
      }
    }
    return VideoQueue.forItem(
      selected,
      await sources.playbackQueueCandidates(selected),
    );
  }

  /// Closes the active session, flushing local progress and the remote
  /// playback stop report. Returns null after a clean close. If saving fails,
  /// returns the still-open session so the UI can retry or discard, matching
  /// desktop close semantics; call again with `discardProgress: true` to force
  /// closing, or retry with `false`.
  @override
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

  /// Saves the current checkpoint immediately (e.g. on background entry or
  /// before a manual screen transition that keeps the session alive).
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
      // Background audio is supported: flush progress without pausing so the
      // active AVAudioSession keeps decoding audio while backgrounded.
      unawaited(save());
    } else if (state == AppLifecycleState.resumed) {
      _syncAudioSession();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _audioEventsSub?.cancel();
    _audioEventsSub = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    final current = _session.value;
    current?.removeListener(_handleSessionChanged);
    current?.timeline.removeListener(_handleSessionChanged);
    _session.value = null;
    if (_audioActive) {
      _audioActive = false;
      await audioSession.setActive(false);
    }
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

final iosPlaybackBackendProvider = Provider<IosPlaybackCoordinator>((ref) {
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
