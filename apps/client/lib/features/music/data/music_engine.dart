import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:media_kit/generated/libmpv/bindings.dart' as mpv;
import 'package:media_kit/media_kit.dart';

import '../../../player/playback_diagnostics.dart';
import '../../../player/mpv_node_property.dart';
import '../../../player/video_load_monitor.dart';
import '../../../player/video_equalizer_engine.dart';
import '../domain/music_output_settings.dart';
import 'music_gapless_events.dart';

typedef MusicClock = ({
  Duration position,
  Duration duration,
  bool playing,
  bool completed,
});

abstract interface class MusicEngine {
  Stream<MusicClock> get clockChanges;
  MusicClock get clock;
  Future<void> open(String path);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> stop();
  Future<void> close();
  void cancelOpen();
}

abstract interface class MusicOutputEngine {
  Future<void> prepareOutput(
    MusicOutputSettings settings, {
    required bool localFile,
    required bool allowEqualizer,
    required bool isTrackTransition,
  });
}

abstract interface class MusicGaplessEngine {
  Stream<Object> get gaplessTransitions;
  Future<bool> queueGapless(
    String path,
    Object token, {
    required MusicOutputSettings settings,
    required bool allowEqualizer,
  });
  Future<bool> discardGapless();
  Future<bool> advanceGapless(Object token);
}

class _MpvMusicSuccessor {
  _MpvMusicSuccessor(
    this.token,
    this.index,
    this.settings,
    this.allowEqualizer,
  );

  final Object token;
  final int index;
  final MusicOutputSettings settings;
  final bool allowEqualizer;
  int? entry;
}

class MediaKitMusicEngine
    implements MusicEngine, MusicOutputEngine, MusicGaplessEngine {
  MediaKitMusicEngine({Player? player}) {
    MediaKit.ensureInitialized();
    _player =
        player ??
        Player(
          configuration: const PlayerConfiguration(
            title: 'ReelNest',
            vo: 'null',
            logLevel: MPVLogLevel.warn,
          ),
        );
    final streams = _player.stream;
    _subscriptions = [
      streams.playing.listen((_) => _publish()),
      streams.position.listen((_) => _publish()),
      streams.duration.listen((_) => _publish()),
      streams.completed.listen((_) => _publish()),
      streams.error.listen(
        (_) => _backendIssue = const PlaybackIssue('decoder'),
      ),
    ];
  }

  late final Player _player;
  late final List<StreamSubscription<Object?>> _subscriptions;
  final _clockChanges = StreamController<MusicClock>.broadcast();
  final _gaplessTransitions = StreamController<Object>.broadcast(sync: true);
  MusicGaplessEvents? _gaplessEvents;
  _MpvMusicSuccessor? _successor;
  VideoLoadMonitor? _monitor;
  PlaybackIssue? _backendIssue;
  bool _configured = false;
  static const _equalizerLabel = 'reelnest-music-equalizer';
  late final _equalizer = MpvEqualizerCommands(
    command: (args) => _native.command(args),
    read: (name) async => jsonEncode(readMpvNodeProperty(_native, name)),
    filterLabel: _equalizerLabel,
  );

  bool _hasEqualizer = false;
  double _baseVolume = .8, _gain = 1, _fadeScale = 1;
  Duration? _pendingFade;
  Future<void>? _fadeWork;
  int _fadeGeneration = 0;

  NativePlayer get _native => _player.platform! as NativePlayer;

  @override
  Stream<MusicClock> get clockChanges => _clockChanges.stream;

  @override
  MusicClock get clock {
    final state = _player.state;
    return (
      position: state.position,
      duration: state.duration,
      playing: state.playing,
      completed: state.completed,
    );
  }

  void _publish() {
    if (_clockChanges.isClosed) return;
    final current = clock;
    final next = _successor;
    if (next?.entry != null || (next != null && current.completed)) return;
    _clockChanges.add(current);
  }

  @override
  Stream<Object> get gaplessTransitions => _gaplessTransitions.stream;

  @override
  Future<bool> queueGapless(
    String path,
    Object token, {
    required MusicOutputSettings settings,
    required bool allowEqualizer,
  }) async {
    if (_successor != null ||
        clock.completed ||
        settings.transition != MusicTransitionMode.immediate) {
      return false;
    }
    if (_gaplessEvents == null) {
      await _native.setProperty('prefetch-playlist', 'yes');
      await _native.setProperty('gapless-audio', 'weak');
      _gaplessEvents = MusicGaplessEvents(
        _native,
        onStarted: _onNativeStart,
        onPreloaded: _configureNativeSuccessor,
        onFileLoaded: _onNativeLoaded,
        onEnded: _onNativeEnd,
      );
    }
    // After promotion only the current item and one successor are retained.
    final playlist = _player.state.playlist;
    final nativeIndex = readMpvNodeProperty(_native, 'playlist-playing-pos');
    if (playlist.index != nativeIndex ||
        ![1, 2].contains(playlist.medias.length)) {
      return false;
    }
    if (playlist.medias.length == 2 && playlist.index == 1) {
      await _player.remove(0);
    }
    if (clock.completed || _player.state.playlist.medias.length != 1) {
      return false;
    }
    final next = _MpvMusicSuccessor(token, 1, settings, allowEqualizer);
    _successor = next;
    try {
      await _player.add(Media(path));
      if (_successor != next ||
          readMpvNodeProperty(_native, 'playlist-count') == 2) {
        return true;
      }
      await discardGapless();
      return false;
    } catch (_) {
      await discardGapless();
      rethrow;
    }
  }

  @override
  Future<bool> discardGapless() async {
    final next = _successor;
    if (next == null) return true;
    if (next.entry != null ||
        readMpvNodeProperty(_native, 'playlist-playing-pos') == next.index) {
      return false;
    }
    _successor = null;
    if (next.index < _player.state.playlist.medias.length) {
      await _player.remove(next.index);
    }
    return true;
  }

  @override
  Future<bool> advanceGapless(Object token) async {
    final next = _successor;
    if (next == null || !identical(next.token, token)) return false;
    if (next.entry == null &&
        readMpvNodeProperty(_native, 'playlist-playing-pos') != next.index) {
      await _player.next();
    }
    return true;
  }

  void _onNativeStart(int entry) {
    final next = _successor;
    if (next != null &&
        readMpvNodeProperty(_native, 'playlist/${next.index}/id') == entry) {
      next.entry = entry;
    }
  }

  void _configureNativeSuccessor() {
    final next = _successor;
    if (next == null || next.entry == null) return;
    final events = _gaplessEvents!;
    try {
      final tags = _audioProperty('metadata');
      _gain = MusicLoudnessTags.fromMetadata(tags)
          .linearGain(next.settings.normalization);
      _cancelFade();
      events.setProperty('volume', _outputVolume().toString());

      if (_hasEqualizer &&
          events.command(['af', 'remove', '@$_equalizerLabel'])) {
        _hasEqualizer = false;
      }
      final tracks = readMpvNodeProperty(_native, 'track-list');
      if (!next.allowEqualizer ||
          !next.settings.equalizerEnabled ||
          tracks is! List) {
        return;
      }
      final audioTracks = tracks.whereType<Map>().where(
        (track) => track['type'] == 'audio' && track['external'] != true,
      );
      final track =
          audioTracks.where((track) => track['default'] == true).firstOrNull ??
          audioTracks.firstOrNull;
      final rate = track?['demux-samplerate'];
      final graph = rate is int
          ? next.settings.equalizerPreset.filterGraph(rate)
          : null;
      if (graph != null) {
        _hasEqualizer = events.command([
          'af',
          'add',
          '@$_equalizerLabel:lavfi=graph=%${utf8.encode(graph).length}%$graph',
        ]);
      }
    } catch (_) {
      // The load hook must resume even if opportune DSP setup fails.
    }
  }

  void _onNativeLoaded() {
    final next = _successor;
    if (next == null || next.entry == null) return;
    _successor = null;
    _gaplessTransitions.add(next.token);
  }

  void _onNativeEnd(int entry, int reason) {
    final next = _successor;
    if (next == null ||
        next.entry != entry ||
        reason == mpv.mpv_end_file_reason.MPV_END_FILE_REASON_EOF) {
      return;
    }
    // An unreadable speculative entry falls back to the normal advance path.
    _successor = null;
    final ended = clock;
    if (!_clockChanges.isClosed) {
      _clockChanges.add((
        position: ended.position,
        duration: ended.duration,
        playing: false,
        completed: true,
      ));
    }
  }

  @override
  Future<void> open(String path) async {
    _successor = null;
    _cancelFade();
    final monitor = VideoLoadMonitor(timeout: const Duration(seconds: 10));
    _monitor = monitor;
    _backendIssue = null;
    try {
      if (!_configured) {
        await _native.setProperty('vid', 'no');
        await _native.setProperty('replaygain', 'no');
        _configured = true;
      }
      if (_hasEqualizer) {
        await _equalizer.applyGraph(null);
        _hasEqualizer = false;
      }
      if (monitor.cancelled) throw const PlaybackIssue('cancelled');
      await _player.open(Media(path), play: false);
      await monitor.wait(
        read: () async {
          final idle = await _native.getProperty('idle-active');
          if (idle == 'yes') return const VideoLoadSnapshot(idle: true);
          final raw = await _native.getProperty('audio-params');
          final value = raw.isEmpty ? null : jsonDecode(raw);
          return VideoLoadSnapshot(
            idle: false,
            hasAudio:
                value is Map &&
                value['samplerate'] is num &&
                (value['samplerate'] as num) > 0,
          );
        },
        backendIssue: () => _backendIssue,
      );
    } finally {
      monitor.cancel();
      _monitor = null;
    }
  }

  @override
  Future<void> prepareOutput(
    MusicOutputSettings settings, {
    required bool localFile,
    required bool allowEqualizer,
    required bool isTrackTransition,
  }) async {
    _gain = 1;
    if (localFile && settings.normalization != MusicLoudnessNormalization.off) {
      final tags = _audioProperty('metadata');
      _gain = MusicLoudnessTags.fromMetadata(tags)
          .linearGain(settings.normalization);
    }
    if (allowEqualizer &&
        settings.equalizerEnabled &&
        settings.equalizerPreset != MusicEqualizerPreset.flat) {
      final sampleRate = _audioProperty('audio-params')['samplerate'];
      final graph = sampleRate is num
          ? settings.equalizerPreset.filterGraph(sampleRate.toInt())
          : null;
      if (graph != null) {
        try {
          await _equalizer.applyGraph(graph);
          _hasEqualizer = true;
          // Discard audio buffered with the old graph while opening paused.
          await _native.command(['seek', '0', 'absolute+exact']);
        } on VideoEqualizerRollbackFailure {
          rethrow;
        } catch (_) {
          // The original falls back to unprocessed audio if the EQ cannot attach.
          if (_hasEqualizer) {
            await _equalizer.applyGraph(null);
            _hasEqualizer = false;
          }
        }
      }
    }
    if (isTrackTransition &&
        settings.transition == MusicTransitionMode.softFade) {
      _fadeScale = 0;
      final seconds = MusicOutputSettings.clampedFade(settings.fadeDuration);
      _pendingFade = Duration(microseconds: (seconds * 1000000).round());
    }
  }

  Map<String, Object?> _audioProperty(String name) {
    try {
      final decoded = readMpvNodeProperty(_native, name);
      return decoded is Map<String, Object?> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }

  void _cancelFade() {
    _fadeGeneration++;
    _pendingFade = null;
    _fadeScale = 1;
  }

  double _outputVolume() {
    final linear = (_baseVolume * _gain * _fadeScale).clamp(0.0, 1.0);
    // mpv applies its volume percentage cubically. Convert back to the
    // percentage that yields the original player's linear amplitude.
    return math.pow(linear, 1 / 3).toDouble() * 100;
  }

  Future<void> _writeVolume() => _player.setVolume(_outputVolume());

  Future<void> _fade(Duration duration, int generation) async {
    final elapsed = Stopwatch()..start();
    try {
      while (_fadeGeneration == generation && _fadeScale < 1) {
        await Future<void>.delayed(const Duration(microseconds: 16667));
        if (_fadeGeneration != generation) return;
        _fadeScale = musicFadeScale(
          elapsed.elapsedMicroseconds / duration.inMicroseconds,
        );
        await _writeVolume();
      }
    } catch (_) {
      if (_fadeGeneration == generation) {
        _fadeScale = 1;
        await _writeVolume().catchError((Object _) {});
      }
    }
  }

  @override
  Future<void> play() async {
    final generation = _fadeGeneration;
    await _player.play();
    final pending = _pendingFade;
    if (pending != null && _fadeGeneration == generation) {
      _pendingFade = null;
      _fadeWork = _fade(pending, generation);
    }
  }

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> seek(Duration position) => _player.seek(position);
  @override
  Future<void> setVolume(double volume) {
    _baseVolume = volume.clamp(0.0, 1.0);
    return _writeVolume();
  }

  @override
  Future<void> stop() {
    _successor = null;
    _cancelFade();
    return _player.stop();
  }

  @override
  void cancelOpen() {
    _cancelFade();
    _monitor?.cancel();
  }

  @override
  Future<void> close() async {
    cancelOpen();
    await _fadeWork;
    await Future.wait(_subscriptions.map((s) => s.cancel()));
    _gaplessEvents?.close();
    await _gaplessTransitions.close();
    await _clockChanges.close();
    await _player.dispose();
  }
}
