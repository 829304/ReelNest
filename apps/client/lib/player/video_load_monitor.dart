import 'dart:async';
import 'dart:convert';

import 'playback_diagnostics.dart';

class VideoLoadSnapshot {
  const VideoLoadSnapshot({
    required this.idle,
    this.duration = Duration.zero,
    this.hasVideo = false,
    this.hasAudio = false,
  });
  final bool idle;
  final Duration duration;
  final bool hasVideo, hasAudio;
  bool get ready => !idle && (duration > Duration.zero || hasVideo || hasAudio);
}

/// Uses decoder parameters when total duration is unavailable. Property reads
/// are guarded between awaits so a cancelled engine cannot start more commands.
Future<VideoLoadSnapshot> readVideoLoadSnapshot({
  required Future<String> Function(String) property,
  required Duration Function() duration,
  required void Function() checkAlive,
}) async {
  checkAlive();
  final idle = await property('idle-active');
  checkAlive();
  final length = duration();
  if (idle == 'yes' || length > Duration.zero) {
    return VideoLoadSnapshot(idle: idle == 'yes', duration: length);
  }
  final video = await property('video-params');
  checkAlive();

  Map? decode(String raw) {
    if (raw.isEmpty) return null;
    final value = jsonDecode(raw);
    return value is Map ? value : null;
  }

  final v = decode(video);
  // Video alone satisfies readiness. Don't block on a missing audio track.
  if (v?['w'] is num && v?['h'] is num && v!['w'] > 0 && v['h'] > 0) {
    return VideoLoadSnapshot(idle: false, duration: length, hasVideo: true);
  }
  final audio = await property('audio-params');
  checkAlive();
  final a = decode(audio);
  return VideoLoadSnapshot(
    idle: false,
    duration: length,
    hasAudio: a?['samplerate'] is num && a!['samplerate'] > 0,
  );
}

enum VideoLoadWait { propertyRead, idle, mediaParameters }

/// A single opening budget and explicit cancellation, including property reads.
/// Does not assume every valid stream advertises a total duration.
class VideoLoadMonitor {
  VideoLoadMonitor({this.timeout = const Duration(seconds: 20)});
  final Duration timeout;
  VideoLoadWait? timedOutAt;
  void Function()? _wake;

  // Parameter events may arrive just after an unsuccessful readiness probe.
  // Interrupt only the pending delay, never start a concurrent property read.
  void parametersAvailable() => _wake?.call();
  final _cancelled = Completer<void>();
  bool get cancelled => _cancelled.isCompleted;
  void cancel() {
    if (!cancelled) _cancelled.complete();
  }

  Future<void> wait({
    required Future<VideoLoadSnapshot> Function() read,
    required PlaybackIssue? Function() backendIssue,
    Duration interval = const Duration(milliseconds: 100),
  }) async {
    var phase = VideoLoadWait.propertyRead;
    final done = Completer<void>();
    Timer? nextRead;
    void fail(Object error, [StackTrace? stack]) {
      if (!done.isCompleted) done.completeError(error, stack);
    }

    // One cancellation listener per opening, not one per probe and delay.
    if (cancelled) throw const PlaybackIssue('cancelled');
    unawaited(
      _cancelled.future.then((_) => fail(const PlaybackIssue('cancelled'))),
    );
    final deadline = Timer(timeout, () {
      if (done.isCompleted) return;
      timedOutAt = phase;
      fail(const PlaybackIssue('timeout'));
    });
    Future<void> probe() async {
      if (done.isCompleted || cancelled) return;
      phase = VideoLoadWait.propertyRead;
      try {
        final snapshot = await read();
        if (done.isCompleted || cancelled) return;
        if (snapshot.ready) {
          done.complete();
          return;
        }
        final issue = backendIssue();
        if (snapshot.idle && issue != null) throw issue;
        phase = snapshot.idle
            ? VideoLoadWait.idle
            : VideoLoadWait.mediaParameters;
        void resume() {
          _wake = null;
          nextRead?.cancel();
          unawaited(probe());
        }

        _wake = resume;
        nextRead = Timer(interval, resume);
      } catch (error, stack) {
        fail(error, stack);
      }
    }

    try {
      unawaited(probe());
      await done.future;
    } finally {
      _wake = null;
      deadline.cancel();
      nextRead?.cancel();
    }
  }
}
