import 'dart:async';

import '../../../api/emby/emby_playback.dart';
import '../../../domain/media_source.dart';
import '../../../player/playback_diagnostics.dart';
import '../../../player/video_engine.dart';
import '../../sources/data/emby_connection_repository.dart';
import '../data/playback_repository.dart';
import '../data/player_preferences_repository.dart';
import '../domain/transient_playback_target.dart';

/// Serializes checkpoints independently of remote reports. The session owns
/// the engine, calls [attach] only after [stop], and drives all clocks.
class PlaybackProgress {
  PlaybackProgress(
    this.records,
    this.preferences,
    this.emby, {
    required this.remoteReportInterval,
    required this.onChange,
    this.onCheckpoint,
  });

  final PlaybackRepository records;
  final PlayerPreferencesRepository preferences;
  final EmbyConnectionRepository? emby;
  final Duration remoteReportInterval;
  final void Function() onChange;
  final void Function(MediaIdentity)? onCheckpoint;
  (Duration, Duration)? _lastCheckpoint;
  IndexedMedia? _item;
  PlaybackTrace? _trace;
  bool _transcoding = false;
  Future<void> _reports = Future.value();
  String? _playSessionId;
  String _historyEpoch = '';
  bool _reportedStart = false;
  bool _progressPending = false;
  VideoClock? _pendingForcedProgress;
  DateTime? _lastReport;
  String? syncError;
  Future<void> _writes = Future.value();
  String? saveError;

  void attach(
    IndexedMedia item, {
    required String historyEpoch,
    required String? playSessionId,
    required bool transcoding,
    PlaybackTrace? trace,
  }) {
    _item = item;
    _lastCheckpoint = null;
    _trace = trace;
    _historyEpoch = historyEpoch;
    _playSessionId = playSessionId;
    _transcoding = transcoding;
    _reportedStart = false;
    _lastReport = null;
    syncError = null;
    saveError = null;
  }

  void observe(VideoClock value) {
    unawaited(
      _report(
        _reportedStart ? EmbyPlaybackPhase.progress : EmbyPlaybackPhase.started,
        value: value,
      ),
    );
  }

  void reportCommand(VideoClock value) =>
      unawaited(_report(EmbyPlaybackPhase.progress, value: value, force: true));

  Future<void> stop(VideoClock value) async {
    if (_playSessionId == null) return;
    await _report(EmbyPlaybackPhase.stopped, value: value);
    await _reports;
    _playSessionId = null;
  }

  Future<void> get pendingWrites => _writes;

  Future<void> _report(
    EmbyPlaybackPhase phase, {
    required VideoClock value,
    bool force = false,
  }) {
    final selected = _item;
    final sessionId = _playSessionId;
    if (selected == null ||
        selected.remote == null ||
        sessionId == null ||
        emby == null) {
      return Future.value();
    }
    if (phase != EmbyPlaybackPhase.started && !_reportedStart) {
      return Future.value();
    }
    if (phase == EmbyPlaybackPhase.started) {
      if (_reportedStart) return Future.value();
      _reportedStart = true;
    }
    final now = DateTime.now();
    if (phase == EmbyPlaybackPhase.progress) {
      if (_progressPending) {
        // Keep the latest user pause/seek while an upload is in flight; ordinary
        // clock ticks remain throttled and never create an unbounded backlog.
        if (force) _pendingForcedProgress = value;
        return Future.value();
      }
      if (!force &&
          _lastReport != null &&
          now.difference(_lastReport!) < remoteReportInterval) {
        return Future.value();
      }
      _progressPending = true;
    }
    _lastReport = now;
    if (phase == EmbyPlaybackPhase.stopped) {
      _reportedStart = false;
      _pendingForcedProgress = null;
    }
    final epoch = _historyEpoch;
    final trace = _trace;
    final transcoding = _transcoding;
    final next = _reports.then((_) async {
      try {
        final cleared = epoch != await records.historyEpoch(selected.identity);
        if (cleared && phase != EmbyPlaybackPhase.stopped) return;
        await emby!.reportPlayback(
          selected,
          playSessionId: sessionId,
          transcoding: transcoding,
          phase: phase,
          position: cleared
              ? Duration.zero
              : value.completed
              ? value.duration
              : value.position,
          duration: value.duration,
          paused: !value.playing,
        );
        if (_item?.identity == selected.identity) syncError = null;
      } catch (error, stack) {
        trace?.failure('remote_report_failed', error, stack);
        if (_item?.identity == selected.identity) {
          syncError = '远程媒体库播放状态同步失败，本机播放进度仍会保存。';
        }
      } finally {
        if (phase == EmbyPlaybackPhase.progress) {
          _progressPending = false;
          final pending = _pendingForcedProgress;
          _pendingForcedProgress = null;
          if (pending != null &&
              _reportedStart &&
              _playSessionId == sessionId) {
            unawaited(
              _report(EmbyPlaybackPhase.progress, force: true, value: pending),
            );
          }
        }
        onChange();
      }
    });
    _reports = next;
    return next;
  }

  Future<void> save(
    VideoClock value, {
    required bool completed,
    required bool autoMarkWatched,
  }) {
    final trace = _trace;
    final identity = _item?.identity;
    final epoch = _historyEpoch;
    if (identity == null ||
        isTransientPlayback(identity) ||
        value.duration <= Duration.zero) {
      return Future.value();
    }
    final next = _writes.then((_) async {
      final position = completed || value.completed
          ? value.duration
          : value.position;
      try {
        final committed = await records.save(
          identity,
          position: position,
          duration: value.duration,
          historyEpoch: epoch,
          autoMarkWatched: autoMarkWatched,
          watchedThreshold: await preferences.watchedThreshold,
        );
        saveError = null;
        if (!committed) return;
      } catch (error, stack) {
        trace?.failure('checkpoint_failed', error, stack);
        saveError = '播放进度保存失败，请检查本地索引。';
        onChange();
        return;
      }
      final checkpoint = (position, value.duration);
      if (checkpoint != _lastCheckpoint) {
        _lastCheckpoint = checkpoint;
        onCheckpoint?.call(identity);
      }
    });
    _writes = next;
    return next;
  }
}
