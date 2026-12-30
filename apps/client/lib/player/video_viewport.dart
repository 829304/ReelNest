import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

typedef VideoPixelSize = (int, int);

/// A refresh-rate change alone never changes the texture's pixel dimensions.
class VideoViewport {
  VideoViewport(this._resize, this._onError, {required this.fastStart});

  final Future<void> Function({int? width, int? height}) _resize;
  final void Function(Object, StackTrace) _onError;
  final bool fastStart;
  Timer? _timer;
  Future<void> _pending = Future.value();
  VideoPixelSize? _target, _submitted, _source;
  bool _reset = false, _closed = false;

  // Subscribe to DPI independently of constraints. Moving a window can
  // change backing pixels without changing its logical dimensions.
  void layoutForView(BuildContext context, Size logical) => layout(
    logical,
    MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.of(context).devicePixelRatio,
  );

  static VideoPixelSize? pixels(Size logical, double ratio) {
    if (logical.isEmpty || !logical.isFinite || ratio <= 0 || !ratio.isFinite) {
      return null;
    }
    final scale = math.min(ratio, 8192 / logical.longestSide);
    return (
      math.max(1, (logical.width * scale).round()),
      math.max(1, (logical.height * scale).round()),
    );
  }

  void layout(Size logical, double ratio) {
    if (_closed) return;
    final size = pixels(logical, ratio);
    if (size == null || _target == size) return;
    final first = _target == null;
    _target = size;
    _schedule(immediate: first && fastStart);
  }

  // media_kit_video 2.0.1 resets its native output only when the rotated
  // dimensions change. Other parameter events still reach the video clock.
  void source(int? width, int? height, int? rotation) {
    if (_closed ||
        width == null ||
        height == null ||
        width <= 0 ||
        height <= 0) {
      return;
    }
    final size = rotation == 0 || rotation == 180
        ? (width, height)
        : (height, width);
    if (_source == size) return;
    _source = size;
    _reset = true;
    _schedule();
  }

  void _schedule({bool immediate = false}) {
    _timer?.cancel();
    if (_target == null || (!_reset && _target == _submitted)) return;
    _timer = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 80),
      () {
        _pending = _pending.then((_) => _submit());
      },
    );
  }

  Future<void> _submit() async {
    final target = _target;
    if (_closed || target == null || (!_reset && target == _submitted)) return;
    final reset = _reset;
    _reset = false;
    try {
      // Invalidate the plugin's cached request only if it could suppress
      // this size. A different target can be sent directly.
      if (reset && (_submitted == null || _submitted == target)) {
        _submitted = null;
        await _resize();
        if (_closed || target != _target || _reset) return;
      }
      // Mark the request before awaiting it: the layout can change back to
      // the previous size while the platform channel is still busy.
      _submitted = target;
      await _resize(width: target.$1, height: target.$2);
    } catch (error, stack) {
      if (!_closed) {
        _submitted = null;
        if (_target == target) _target = null;
        _reset = true;
        _onError(error, stack);
      }
    }
  }

  Future<void> close() {
    _closed = true;
    _timer?.cancel();
    _target = null;
    return _pending;
  }
}
