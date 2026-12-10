import 'dart:async';

import 'package:flutter/material.dart';

import '../../../domain/media_source.dart';

typedef MusicSeekLayout = Widget Function(Widget slider, Duration position);

/// One seek per gesture, retaining the preview until the playback clock
/// catches up. A drag can never carry over to a different song.
class MusicSeekBar extends StatefulWidget {
  const MusicSeekBar({
    required this.identity,
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
    required this.layout,
    this.sliderKey,
    super.key,
  });

  final MediaIdentity identity;
  final Duration position, duration;
  final bool enabled;
  final Future<void> Function(Duration) onSeek;
  final MusicSeekLayout layout;
  final Key? sliderKey;

  @override
  State<MusicSeekBar> createState() => _MusicSeekBarState();
}

class _MusicSeekBarState extends State<MusicSeekBar> {
  final _focus = FocusNode(debugLabel: 'music-seek');
  double? _preview;
  double? _pending;
  Timer? _clockTimeout;
  int _revision = 0;

  bool get _enabled => widget.enabled && widget.duration > Duration.zero;

  @override
  void didUpdateWidget(covariant MusicSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.identity != oldWidget.identity || !_enabled) {
      _reset();
      return;
    }
    final target = _pending;
    if (target != null && widget.position != oldWidget.position) {
      final delta = (widget.position.inMilliseconds - target).abs();
      if (delta <= 250) {
        _clockTimeout?.cancel();
        _pending = null;
      }
    }
  }

  void _reset() {
    _revision++;
    _clockTimeout?.cancel();
    _preview = null;
    _pending = null;
  }

  @override
  void dispose() {
    _reset();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _commit(double value) async {
    if (!_enabled || _preview == null) return;
    final revision = ++_revision;
    _clockTimeout?.cancel();
    setState(() {
      _preview = null;
      _pending = value;
    });
    _clockTimeout = Timer(const Duration(seconds: 2), () {
      if (mounted && revision == _revision) setState(() => _pending = null);
    });
    try {
      await widget.onSeek(Duration(milliseconds: value.round()));
    } catch (_) {
      if (mounted && revision == _revision) setState(_reset);
    }
  }

  @override
  Widget build(BuildContext context) {
    final max = widget.duration.inMilliseconds.clamp(0, 1 << 53).toDouble();
    final value = (_preview ?? _pending ?? widget.position.inMilliseconds)
        .clamp(0.0, max)
        .toDouble();
    return widget.layout(
      KeyedSubtree(
        key: ValueKey(widget.identity),
        child: Slider(
          key: widget.sliderKey,
          focusNode: _focus,
          value: value,
          max: max > 0 ? max : 1,
          semanticFormatterCallback: (value) =>
              musicTime(Duration(milliseconds: value.round())),
          onChangeStart: _enabled
              ? (value) {
                  _focus.requestFocus();
                  setState(() => _preview = value);
                }
              : null,
          onChanged: _enabled
              ? (value) => setState(() => _preview = value)
              : null,
          onChangeEnd: _enabled ? _commit : null,
        ),
      ),
      Duration(milliseconds: value.round()),
    );
  }
}

String musicTime(Duration value) =>
    '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
