part of 'music_providers.dart';

/// Navigation and shuffle history are independent of decoder transitions.
class _MusicQueue {
  _MusicQueue(this._random);

  final Random _random;
  final _played = <MediaIdentity>{};
  final _back = <MediaIdentity>[];

  static MusicTrack? nextInOrder(MusicPlaybackState state) {
    final index = state._index + 1;
    final queue = state.queue;
    if (index < queue.length) return queue[index];
    return queue.isNotEmpty && state.repeatMode == MusicRepeatMode.all
        ? queue.first
        : null;
  }

  MusicTrack? previous(MusicPlaybackState state) {
    final queue = state.queue;
    if (queue.isEmpty) return null;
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
    return target;
  }

  MusicTrack? next(MusicPlaybackState state, {required bool automatic}) {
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
    } else {
      next = nextInOrder(state);
    }
    return next;
  }

  bool canShuffleNext(MusicPlaybackState state) =>
      state.queue.any((item) => !_played.contains(item.identity)) ||
      (state.queue.isNotEmpty && state.repeatMode == MusicRepeatMode.all);

  bool canShufflePrevious(MusicPlaybackState state) =>
      _back.any((id) => state.queue.any((item) => item.identity == id));

  void markPlayed(MediaIdentity id) => _played.add(id);
  void markUnplayed(MediaIdentity id) => _played.remove(id);

  void reset() {
    _played.clear();
    _back.clear();
  }
}
