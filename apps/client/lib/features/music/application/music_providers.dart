import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/emby/emby_playback.dart';
import '../../../domain/media_source.dart';
import '../../sources/application/emby_providers.dart';
import '../../../domain/source_media_type.dart';
import '../../../storage/preference_store.dart';
import '../../sources/application/source_providers.dart';
import '../data/music_engine.dart';
import '../../../sources/ftp/ftp_playback_proxy.dart';
import 'music_output_settings_provider.dart';
import '../data/music_output_preferences.dart';
import '../domain/music_output_settings.dart';
import '../domain/music_radio.dart';
import '../data/music_repository.dart';
import '../domain/music_library.dart';

final musicRepositoryProvider = Provider<MusicRepository>((ref) {
  final repository = MusicRepository(
    ref.watch(sourceRepositoryProvider),
    connections: () => ref.read(embyConnectionProvider),
  );
  ref.onDispose(() => unawaited(repository.close()));
  return repository;
});

final _musicChangesProvider = StreamProvider<int>(
  (ref) => ref.watch(musicRepositoryProvider).changes,
);

final musicLibraryProvider = FutureProvider<MusicLibrarySnapshot>((ref) {
  final source = ref.watch(sourceRepositoryProvider);
  final revision = ref.watch(
    sourceChangesProvider.select((_) => source.contentRevision),
  );
  ref.watch(_musicChangesProvider);
  final repository = ref.watch(musicRepositoryProvider);
  unawaited(repository.refreshTags(revision).catchError((Object _) {}));
  return repository.load();
});

final musicScanActionProvider =
    Provider<Future<void> Function({String? sourceId})>((ref) {
      return ({sourceId}) async {
        final sources = await ref
            .read(sourceRepositoryProvider)
            .sources(includeCounts: false);
        if (!ref.mounted) return;
        final eligible = sources
            .where(
              (source) =>
                  (sourceId == null || source.id == sourceId) &&
                  source.kind.isDirectorySource &&
                  (source.mediaType == SourceMediaType.music ||
                      source.mediaType == SourceMediaType.auto),
            )
            .toList();
        if (eligible.isEmpty) throw const SourceFailure('没有可扫描的音乐来源。');

        await ref.read(sourceScansProvider.notifier).scanAll(eligible);
        if (!ref.mounted) return;
        final scans = ref.read(sourceScansProvider);
        final unsuccessful = eligible.where((source) {
          final scan = scans[source.id];
          return scan == null || scan.failed || scan.cancelled;
        }).length;
        if (unsuccessful != 0) {
          throw SourceFailure('$unsuccessful 个音乐来源未完成扫描，请查看媒体源。');
        }
      };
    });

final musicEngineFactoryProvider = Provider<MusicEngine Function()>(
  (ref) => MediaKitMusicEngine.new,
);

/// The desktop host releases its video player before opening music.
final musicBeforePlayProvider = Provider<Future<bool> Function()>(
  (ref) =>
      () async => true,
);

enum MusicRepeatMode { off, all, one }

class MusicPlaybackState {
  const MusicPlaybackState({
    this.current,
    this.queue = const [],
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.playing = false,
    this.loading = false,
    this.error,
    this.volume = .8,
    this.repeatMode = MusicRepeatMode.off,
    this.shuffle = false,
    this.canShuffleNext = false,
    this.canShufflePrevious = false,
  });

  final MusicTrack? current;
  final List<MusicTrack> queue;
  final Duration position, duration;
  final bool playing, loading, shuffle, canShuffleNext, canShufflePrevious;
  final String? error;
  final double volume;
  final MusicRepeatMode repeatMode;

  int get _index =>
      queue.indexWhere((track) => track.identity == current?.identity);
  bool get hasNext =>
      !loading &&
      (shuffle
          ? canShuffleNext
          : _index < queue.length - 1 ||
                (queue.isNotEmpty && repeatMode == MusicRepeatMode.all));
  bool get hasPrevious =>
      !loading &&
      (shuffle
          ? canShufflePrevious
          : _index > 0 ||
                (queue.isNotEmpty && repeatMode == MusicRepeatMode.all));

  MusicPlaybackState _copy({
    MusicTrack? current,
    bool clearCurrent = false,
    List<MusicTrack>? queue,
    Duration? position,
    Duration? duration,
    bool? playing,
    bool? loading,
    String? error,
    bool clearError = false,
    double? volume,
    MusicRepeatMode? repeatMode,
    bool? shuffle,
    bool? canShuffleNext,
    bool? canShufflePrevious,
  }) => MusicPlaybackState(
    current: clearCurrent ? null : (current ?? this.current),
    queue: queue == null ? this.queue : List.unmodifiable(queue),
    position: position ?? this.position,
    duration: duration ?? this.duration,
    playing: playing ?? this.playing,
    loading: loading ?? this.loading,
    error: clearError ? null : (error ?? this.error),
    volume: volume ?? this.volume,
    repeatMode: repeatMode ?? this.repeatMode,
    shuffle: shuffle ?? this.shuffle,
    canShuffleNext: canShuffleNext ?? this.canShuffleNext,
    canShufflePrevious: canShufflePrevious ?? this.canShufflePrevious,
  );
}

final musicPlaybackProvider =
    NotifierProvider<MusicPlayback, MusicPlaybackState>(MusicPlayback.new);

class MusicPlayback extends Notifier<MusicPlaybackState> {
  static const _preferencesKey = 'music.queue';
  late MusicRepository _repository;
  late MusicEngine Function() _factory;
  late Future<bool> Function() _beforePlay;
  MusicEngine? _engine;
  StreamSubscription<MusicClock>? _clockSubscription;
  StreamSubscription<Object>? _gaplessSubscription;
  StreamSubscription<void>? _gaplessSourceChanges;
  _MusicSuccessor? _successor;
  Future<void> _tail = Future.value();
  Future<void>? _shutdown;
  final _random = Random();
  final _played = <MediaIdentity>{};
  final _back = <MediaIdentity>[];
  bool _closing = false;
  bool _ended = false;
  bool _ownsPlayback = false;
  bool _completed = false;
  bool _dirty = false;
  bool _preferencesAvailable = true;
  Timer? _saveTimer;
  int _generation = 0;
  ScanCancellation? _openingSource;
  MusicRemotePlayback? _remote;
  FtpPlaybackProxy? _ftpPlayback;
  final _sinceReport = Stopwatch();

  bool get _active => !_closing && ref.mounted;

  @override
  MusicPlaybackState build() {
    _repository = ref.read(musicRepositoryProvider);
    _factory = ref.read(musicEngineFactoryProvider);
    _beforePlay = ref.read(musicBeforePlayProvider);
    _tail = Future<void>.microtask(_restore).catchError((Object _) {
      _preferencesAvailable = false;
      if (_active) state = state._copy(error: '无法读取音乐队列设置。');
    });
    ref.listen(musicOutputSettingsProvider, (previous, next) {
      final old = previous?.value;
      final settings = next.value;
      if (old != null && settings != null && old != settings) {
        unawaited(_run(() => _refreshGapless(force: true)));
      }
    }, weak: true);
    ref.onDispose(() => unawaited(close().catchError((Object _) {})));
    return const MusicPlaybackState();
  }

  Future<void> _restore() async {
    final value = await _repository.database.preferenceValue(_preferencesKey);
    if (value == null || !_active) return;
    final json = jsonDecode(value);
    if (json is! Map<String, dynamic>) return;
    final ids = <MediaIdentity>{};
    final queue = json['queue'];
    if (queue is List) {
      for (final pair in queue) {
        if (pair is List &&
            pair.length == 2 &&
            pair[0] is String &&
            pair[1] is String) {
          ids.add((sourceId: pair[0] as String, localId: pair[1] as String));
        }
      }
    }
    final restored = await _repository.restoreQueue(ids.toList());
    if (!_active) return;
    final volume = json['volume'];
    state = state._copy(
      queue: restored,
      shuffle: json['shuffle'] == true,
      repeatMode: MusicRepeatMode.values
          .where((mode) => mode.name == json['repeat'])
          .firstOrNull,
      volume: volume is num && volume.isFinite
          ? volume.clamp(0, 1).toDouble()
          : null,
    );
    _updateNavigation();
  }

  Future<void> _run(FutureOr<void> Function() action) {
    if (!_active) return Future.value();
    return _tail = _tail.then((_) async {
      if (!_active) return;
      try {
        await action();
      } catch (_) {
        if (_active) state = state._copy(loading: false, error: '音乐操作失败，请重试。');
      }
    });
  }

  void _saveLater() {
    if (!_preferencesAvailable) return;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_run(_save)),
    );
  }

  Future<void> _save() async {
    if (!_dirty || !ref.mounted) return;
    final snapshot = state;
    await _repository.database.writePreference(
      _preferencesKey,
      jsonEncode({
        'queue': [
          for (final track in snapshot.queue)
            [track.identity.sourceId, track.identity.localId],
        ],
        'volume': snapshot.volume,
        'shuffle': snapshot.shuffle,
        'repeat': snapshot.repeatMode.name,
      }),
    );
    _dirty = false;
  }

  MusicEngine _activeEngine() {
    final engine = _engine;
    if (engine != null) return engine;
    final created = _factory();
    _engine = created;
    _clockSubscription = created.clockChanges.listen(_onClock);
    if (created is MusicGaplessEngine) {
      _gaplessSubscription = (created as MusicGaplessEngine).gaplessTransitions
          .listen(_onGaplessTransition);
      _gaplessSourceChanges = _repository.sources.changes.listen((_) {
        final next = _successor;
        if (next != null &&
            next.sourceRevision != _sourceRevision(next.track)) {
          unawaited(_run(() => _refreshGapless(force: true)));
        }
      });
    }
    return created;
  }

  MusicTrack? _gaplessTrack() {
    final current = state.current;
    final index = state._index;
    final queue = state.queue;
    if (current == null ||
        current.remote ||
        current.networkFile ||
        index < 0 ||
        state.shuffle ||
        state.repeatMode == MusicRepeatMode.one ||
        state.loading ||
        state.error != null ||
        _ended ||
        _completed) {
      return null;
    }
    final next = index + 1 < queue.length
        ? queue[index + 1]
        : state.repeatMode == MusicRepeatMode.all
        ? queue.first
        : null;
    return next == null ||
            next.remote ||
            next.networkFile ||
            next.identity == current.identity
        ? null
        : next;
  }

  (int, int) _sourceRevision(MusicTrack track) =>
      _repository.sources.sourceContentRevision(track.identity.sourceId);

  Future<void> _refreshGapless({bool force = false}) async {
    final engine = _engine;
    if (!_active || engine is! MusicGaplessEngine) return;
    final gapless = engine as MusicGaplessEngine;
    final target = _gaplessTrack();
    final previous = _successor;
    if (!force &&
        previous != null &&
        target != null &&
        previous.track.identity == target.identity &&
        previous.sourceRevision == _sourceRevision(target)) {
      return;
    }
    if (previous != null) {
      previous.cancellation.cancel();
      if (!await gapless.discardGapless() ||
          !_active ||
          _successor != previous) {
        return;
      }
      _successor = null;
    }
    if (target == null || _gaplessTrack()?.identity != target.identity) return;
    final request = _MusicSuccessor(
      target,
      _generation,
      _sourceRevision(target),
    );
    _successor = request;
    unawaited(_prepareGapless(request, gapless));
  }

  Future<void> _prepareGapless(
    _MusicSuccessor request,
    MusicGaplessEngine engine,
  ) async {
    try {
      final settings = await readMusicOutputSettings(_repository.database);
      if (settings.transition != MusicTransitionMode.immediate ||
          request.cancellation.isCancelled) {
        return;
      }
      final asset = await _repository
          .playableTrack(
            request.track.identity,
            cancellation: request.cancellation,
          )
          .timeout(
            const Duration(seconds: 3),
            onTimeout: () {
              request.cancellation.cancel();
              return null;
            },
          );
      if (asset == null ||
          asset.track.remote ||
          request.cancellation.isCancelled) {
        return;
      }
      await _run(() async {
        if (_successor != request ||
            _generation != request.generation ||
            request.sourceRevision != _sourceRevision(request.track) ||
            _gaplessTrack()?.identity != request.track.identity) {
          return;
        }
        try {
          request.asset = asset;
          if (!await engine.queueGapless(
            asset.path,
            request,
            settings: settings,
            allowEqualizer: asset.allowEqualizer,
          )) {
            request.asset = null;
          }
        } catch (_) {
          request.asset = null;
        }
      });
    } catch (_) {
      // Speculative preparation leaves the currently playing track usable.
    } finally {
      if (_successor == request && request.asset == null) _successor = null;
    }
  }

  void _onGaplessTransition(Object token) {
    if (!_active ||
        token is! _MusicSuccessor ||
        _successor != token ||
        _generation != token.generation) {
      return;
    }
    final asset = token.asset;
    if (asset == null) return;
    _successor = null;
    _generation++;
    _completed = false;
    _ended = false;
    state = state._copy(
      current: asset.track,
      position: Duration.zero,
      duration: asset.track.duration ?? Duration.zero,
    );
    _updateNavigation();
    unawaited(
      _run(() async {
        await _refreshGapless();
        await _recordStarted(asset.track);
      }),
    );
  }

  void _cancelGaplessRequest() {
    _successor?.cancellation.cancel();
    _successor = null;
  }

  void _onClock(MusicClock clock) {
    if (!_active ||
        state.loading ||
        state.current == null ||
        _ended ||
        state.error != null) {
      return;
    }
    final wasCompleted = _completed;
    _completed = clock.completed;
    final duration = clock.duration > Duration.zero
        ? clock.duration
        : state.duration;
    final playing = clock.playing && !clock.completed;
    if (state.position != clock.position ||
        state.duration != duration ||
        state.playing != playing) {
      state = state._copy(
        position: clock.position,
        duration: duration,
        playing: playing,
      );
    }
    final remote = _remote;
    if (remote != null &&
        !clock.completed &&
        _sinceReport.elapsed.inSeconds >= 10) {
      _report(EmbyPlaybackPhase.progress, clock);
    }
    if (!wasCompleted && clock.completed) {
      final generation = _generation;
      unawaited(
        _run(() async {
          if (generation == _generation && _completed) {
            await _advance(automatic: true);
          }
        }),
      );
    }
  }

  Future<void> play(MusicTrack track, {List<MusicTrack>? queue}) =>
      _run(() async {
        if (queue != null ||
            !state.queue.any((item) => item.identity == track.identity)) {
          final unique = {
            for (final item in queue ?? [track]) item.identity: item,
          };
          unique[track.identity] = track;
          final entries = unique.values.toList();
          final start = entries.indexWhere(
            (item) => item.identity == track.identity,
          );
          state = state._copy(
            queue: [...entries.skip(start), ...entries.take(start)],
          );
          _saveLater();
        }
        _resetShuffle();
        await _open(track);
      });

  Future<void> startRadio(MusicTrack seed) async {
    final library = await _repository.load();
    if (!_active) return;
    await _playRadio(seed, library.tracks);
  }

  Future<void> startArtistRadio(String artist) async {
    final name = musicRadioKey(artist);
    final library = await _repository.load();
    if (!_active) return;
    final tracks = library.tracks
        .where(
          (track) => name.isNotEmpty && musicRadioKey(track.artist) == name,
        )
        .toList();
    if (tracks.isEmpty) throw const SourceFailure('本地曲库没有该艺术家的可播放歌曲。');
    await _playRadio(tracks[_random.nextInt(tracks.length)], library.tracks);
  }

  Future<void> _playRadio(MusicTrack seed, List<MusicTrack> pool) async {
    final currentSeed = pool
        .where((track) => track.identity == seed.identity)
        .firstOrNull;
    if (currentSeed == null || seed.remote) {
      throw const SourceFailure('可播放的本地歌曲不足，无法生成电台。');
    }
    final queue = buildMusicRadio(currentSeed, pool, _random);
    if (queue.length < 2) throw const SourceFailure('可播放的本地歌曲不足，无法生成电台。');
    await play(currentSeed, queue: queue);
  }

  Future<void> _open(MusicTrack track) async {
    if (!_active) return;
    final isTrackTransition =
        _ownsPlayback &&
        state.current != null &&
        state.current?.identity != track.identity;
    _cancelGaplessRequest();
    _stopRemote();
    final cancellation = ScanCancellation();
    _openingSource = cancellation;
    final opening = ++_generation;
    bool stillOpening() => _active && opening == _generation;
    _ended = false;
    _completed = false;
    if (state.shuffle) _played.add(track.identity);
    state = state._copy(
      current: track,
      playing: false,
      loading: true,
      clearError: true,
      position: Duration.zero,
      duration: track.duration ?? Duration.zero,
    );
    _updateNavigation();
    FtpPlaybackProxy? pendingFtp;
    try {
      await _engine?.pause();
      final asset = await _repository
          .playableTrack(track.identity, cancellation: cancellation)
          .timeout(
            Duration(seconds: track.remote || track.networkFile ? 12 : 3),
            onTimeout: () {
              cancellation.cancel();
              return null;
            },
          );
      pendingFtp = asset?.ftp;
      if (!stillOpening()) return;
      if (asset == null) {
        throw _MusicOpenFailure(
          track.remote ? 'Emby 歌曲不可用，请检查服务器连接和选库范围。' : '歌曲文件不可用，请检查媒体源。',
        );
      }
      if (!_ownsPlayback && !await _beforePlay()) {
        throw const _MusicOpenFailure('请先关闭视频播放窗口。');
      }
      if (!stillOpening()) return;
      _ownsPlayback = true;
      final engine = _activeEngine();
      await engine.open(asset.path);
      if (!stillOpening()) return;
      await _releaseFtpPlayback();
      _ftpPlayback = pendingFtp;
      pendingFtp = null;
      if (engine is MusicOutputEngine) {
        MusicOutputSettings output;
        try {
          output = await readMusicOutputSettings(_repository.database);
        } catch (_) {
          output = const MusicOutputSettings();
        }
        if (!stillOpening()) return;
        await (engine as MusicOutputEngine).prepareOutput(
          output,
          localFile: !asset.track.remote,
          allowEqualizer: asset.allowEqualizer,
          isTrackTransition: isTrackTransition,
        );
      }
      if (!stillOpening()) return;
      await engine.setVolume(state.volume);
      if (!stillOpening()) return;
      await engine.play();
      if (!stillOpening()) return;
      state = state._copy(loading: false, current: asset.track);
      _remote = asset.remote;
      _report(EmbyPlaybackPhase.started, engine.clock);
      _onClock(engine.clock);
    } catch (error) {
      if (!stillOpening()) return;
      await _engine?.stop().catchError((Object _) {});
      await _releaseFtpPlayback();
      if (!stillOpening()) return;
      state = state._copy(
        loading: false,
        playing: false,
        error: error is _MusicOpenFailure
            ? error.message
            : track.remote
            ? '无法播放 Emby 歌曲，请检查连接后重试。'
            : '无法播放这首歌曲，请重试。',
      );
      return;
    } finally {
      await pendingFtp?.close().catchError((Object _) {});
      if (identical(_openingSource, cancellation)) _openingSource = null;
    }
    await _refreshGapless();
    await _recordStarted(track);
  }

  Future<void> _recordStarted(MusicTrack track) async {
    try {
      await _repository.recordStarted(track.identity, remote: track.remote);
    } catch (_) {
      // A listening-history write cannot interrupt a playing song.
    }
  }

  void _report(EmbyPlaybackPhase phase, MusicClock clock) {
    final remote = _remote;
    if (remote == null) return;
    _sinceReport
      ..reset()
      ..start();
    unawaited(
      _repository
          .reportRemote(
            remote,
            phase,
            position: clock.position,
            duration: clock.duration,
            paused: !clock.playing,
          )
          .catchError((Object _) {}),
    );
  }

  void _stopRemote() {
    final engine = _engine;
    if (_remote != null && engine != null) {
      _report(EmbyPlaybackPhase.stopped, engine.clock);
    }
    _remote = null;
    _sinceReport.stop();
  }

  Future<void> togglePlayback() => _run(() async {
    final track = state.current;
    if (track == null) {
      if (state.queue.isNotEmpty) await _open(state.queue.first);
      return;
    }
    if (_ended || state.error != null) {
      await _open(track);
    } else if (_engine case final engine?) {
      if (state.playing) {
        await engine.pause();
      } else {
        await engine.play();
      }
      if (_active) _report(EmbyPlaybackPhase.progress, engine.clock);
    }
  });

  Future<void> next() => _run(() => _advance(automatic: false));

  Future<void> previous() => _run(() async {
    final queue = state.queue;
    if (queue.isEmpty) return;
    MusicTrack? target;
    if (state.shuffle) {
      while (_back.isNotEmpty && target == null) {
        final id = _back.removeLast();
        target = queue.where((track) => track.identity == id).firstOrNull;
      }
      if (target != null) _played.remove(state.current?.identity);
    } else if (state._index > 0) {
      target = queue[state._index - 1];
    } else if (state.repeatMode == MusicRepeatMode.all) {
      target = queue.last;
    }
    if (target != null) await _open(target);
  });

  Future<void> _advance({required bool automatic}) async {
    final current = state.current;
    final queue = state.queue;
    MusicTrack? next;
    if (automatic && state.repeatMode == MusicRepeatMode.one) {
      next = current;
    } else if (state.shuffle) {
      var candidates = queue
          .where((track) => !_played.contains(track.identity))
          .toList();
      if (candidates.isEmpty && state.repeatMode == MusicRepeatMode.all) {
        _played.clear();
        if (current != null && queue.length > 1) _played.add(current.identity);
        candidates = queue
            .where((track) => !_played.contains(track.identity))
            .toList();
      }
      if (candidates.isNotEmpty) {
        next = candidates[_random.nextInt(candidates.length)];
        if (current != null && current.identity != next.identity) {
          _back.add(current.identity);
        }
      }
    } else if (state._index + 1 < queue.length) {
      next = queue[state._index + 1];
    } else if (queue.isNotEmpty && state.repeatMode == MusicRepeatMode.all) {
      next = queue.first;
    }
    if (next != null) {
      final prepared = _successor;
      final engine = _engine;
      if (!automatic &&
          prepared?.asset?.track.identity == next.identity &&
          engine is MusicGaplessEngine &&
          await (engine as MusicGaplessEngine).advanceGapless(prepared!)) {
        return;
      }
      await _open(next);
    } else if (automatic && current != null) {
      _ended = true;
      _stopRemote();
      state = state._copy(playing: false, position: state.duration);
    }
  }

  Future<void> seek(Duration value) {
    final identity = state.current?.identity;
    return _run(() async {
      if (identity == null ||
          state.current?.identity != identity ||
          state.duration <= Duration.zero ||
          state.error != null) {
        return;
      }
      final position = value < Duration.zero
          ? Duration.zero
          : (value > state.duration ? state.duration : value);
      if (_ended) await _open(state.current!);
      final engine = _engine;
      if (_active && state.error == null && engine != null) {
        await engine.seek(position);
        if (_active) _report(EmbyPlaybackPhase.progress, engine.clock);
      }
    });
  }

  Future<void> setVolume(double volume) => _run(() async {
    if (!volume.isFinite) return;
    final normalized = volume.clamp(0, 1).toDouble();
    await _engine?.setVolume(normalized);
    if (!_active) return;
    state = state._copy(volume: normalized);
    _saveLater();
  });

  Future<void> addToQueue(MusicTrack track) => _run(() async {
    if (state.queue.any((item) => item.identity == track.identity)) return;
    await _updateQueue([...state.queue, track]);
  });

  Future<void> playNext(MusicTrack track) => _run(() async {
    if (track.identity == state.current?.identity) return;
    final queue = state.queue
        .where((item) => item.identity != track.identity)
        .toList();
    final current = queue.indexWhere(
      (item) => item.identity == state.current?.identity,
    );
    queue.insert(current + 1, track);
    _played.remove(track.identity);
    await _updateQueue(queue);
  });

  Future<void> removeFromQueue(MusicTrack track) => _run(() async {
    final queue = state.queue
        .where((item) => item.identity != track.identity)
        .toList();
    if (queue.length != state.queue.length) await _updateQueue(queue);
  });

  Future<void> _updateQueue(List<MusicTrack> queue) async {
    state = state._copy(queue: queue);
    _updateNavigation();
    _saveLater();
    await _refreshGapless();
  }

  Future<void> cycleRepeat() => _run(() async {
    final modes = MusicRepeatMode.values;
    state = state._copy(
      repeatMode: modes[(state.repeatMode.index + 1) % modes.length],
    );
    _updateNavigation();
    _saveLater();
    await _refreshGapless();
  });

  Future<void> toggleShuffle() => _run(() async {
    _resetShuffle();
    state = state._copy(shuffle: !state.shuffle);
    final current = state.current;
    if (state.shuffle && current != null) _played.add(current.identity);
    _updateNavigation();
    _saveLater();
    await _refreshGapless();
  });

  void _updateNavigation() {
    if (!state.shuffle) return;
    final queue = state.queue;
    state = state._copy(
      canShuffleNext:
          queue.any((item) => !_played.contains(item.identity)) ||
          (queue.isNotEmpty && state.repeatMode == MusicRepeatMode.all),
      canShufflePrevious: _back.any(
        (id) => queue.any((item) => item.identity == id),
      ),
    );
  }

  void _resetShuffle() {
    _played.clear();
    _back.clear();
  }

  Future<void> _releaseFtpPlayback() async {
    final proxy = _ftpPlayback;
    _ftpPlayback = null;
    await proxy?.close().catchError((Object _) {});
  }

  Future<void> stop() {
    _generation++;
    _openingSource?.cancel();
    _cancelGaplessRequest();
    _engine?.cancelOpen();
    return _run(() async {
      _stopRemote();
      try {
        await _engine?.stop();
      } finally {
        await _releaseFtpPlayback();
      }
      if (!_active) return;
      _resetShuffle();
      _ownsPlayback = false;
      _ended = false;
      _completed = false;
      state = state._copy(
        clearCurrent: true,
        clearError: true,
        playing: false,
        loading: false,
        position: Duration.zero,
        duration: Duration.zero,
      );
      _updateNavigation();
    });
  }

  Future<void> close() {
    _closing = true;
    _saveTimer?.cancel();
    _openingSource?.cancel();
    _cancelGaplessRequest();
    _engine?.cancelOpen();
    return _shutdown ??= _close();
  }

  Future<void> _close() async {
    await _tail;
    _stopRemote();
    try {
      await _save();
    } finally {
      await _clockSubscription?.cancel();
      await _gaplessSubscription?.cancel();
      await _gaplessSourceChanges?.cancel();
      try {
        await _engine?.close();
      } finally {
        await _releaseFtpPlayback();
      }
    }
  }
}

class _MusicSuccessor {
  _MusicSuccessor(this.track, this.generation, this.sourceRevision);

  final MusicTrack track;
  final int generation;
  final (int, int) sourceRevision;
  final cancellation = ScanCancellation();
  MusicPlaybackAsset? asset;
}

class _MusicOpenFailure implements Exception {
  const _MusicOpenFailure(this.message);
  final String message;
}
