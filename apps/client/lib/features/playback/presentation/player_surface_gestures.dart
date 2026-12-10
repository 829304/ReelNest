import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../application/playback_session.dart';

/// Receives input over the picture layer, underneath the window and playback
/// controls. Precise trackpad pan/zoom and discrete wheel signals stay separate.
class PlayerSurfaceGestures extends StatefulWidget {
  const PlayerSurfaceGestures({
    required this.session,
    required this.active,
    required this.onActivity,
    required this.onVolume,
    required this.onFullscreen,
    required this.child,
    super.key,
  });

  final PlaybackSession session;
  final bool active;
  final VoidCallback onActivity;
  final ValueChanged<double> onVolume;
  final Future<void> Function() onFullscreen;
  final Widget child;

  @override
  State<PlayerSurfaceGestures> createState() => _PlayerSurfaceGesturesState();
}

class _PlayerSurfaceGesturesState extends State<PlayerSurfaceGestures> {
  int? _trackpadPointer;
  double _seekSeconds = 0;
  bool _pinching = false;
  bool _pinchConsumed = false;
  Duration? _lastPinch;

  PlaybackSession get _session => widget.session;
  bool get _ready =>
      widget.active &&
      !_session.loading &&
      _session.error == null &&
      _session.engine != null;

  void _resetTrackpad() {
    _trackpadPointer = null;
    _seekSeconds = 0;
    _pinching = false;
    _pinchConsumed = false;
  }

  @override
  void didUpdateWidget(PlayerSurfaceGestures oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active || oldWidget.session != widget.session) {
      _resetTrackpad();
    }
  }

  void _onSignal(PointerSignalEvent event) {
    final settings = _session.options.gestures;
    if (!_ready ||
        !settings.mouseWheelVolumeEnabled ||
        event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        event.scrollDelta.dy == 0) {
      return;
    }
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      // Flutter's Windows embedder maps one wheel notch to 100 physical
      // pixels at the default three lines per scroll. The framework divides
      // that by DPR. Other desktop embedders already scale their wheel deltas.
      final pixelsPerStep = switch (defaultTargetPlatform) {
        TargetPlatform.windows => 100.0 / View.of(context).devicePixelRatio,
        TargetPlatform.macOS => 40.0,
        TargetPlatform.linux => 53.0,
        _ => 100.0,
      };
      widget.onActivity();
      unawaited(_changeVolume(-event.scrollDelta.dy / pixelsPerStep * 1.2));
    });
  }

  void _onTrackpadStart(PointerPanZoomStartEvent event) {
    if (!_ready || !_session.options.gestures.trackpadGesturesEnabled) return;
    _resetTrackpad();
    _trackpadPointer = event.pointer;
  }

  void _onTrackpadUpdate(PointerPanZoomUpdateEvent event) {
    if (event.pointer != _trackpadPointer) return;
    final settings = _session.options.gestures;
    if (!_ready || !settings.trackpadGesturesEnabled) {
      _resetTrackpad();
      return;
    }
    // macOS encodes NSEvent magnification exponentially in Flutter's scale.
    final magnification = defaultTargetPlatform == TargetPlatform.macOS
        ? math.log(event.scale) / math.ln2
        : event.scale - 1;
    if (magnification.abs() > .01 || event.rotation.abs() > .01) {
      _pinching = true;
      _seekSeconds = 0;
    }
    if (_pinching) {
      if (!settings.trackpadPinchFullscreenEnabled ||
          _pinchConsumed ||
          magnification.abs() < .12) {
        return;
      }
      _pinchConsumed = true;
      final last = _lastPinch;
      if (last != null &&
          event.timeStamp - last <= const Duration(milliseconds: 850)) {
        return;
      }
      _lastPinch = event.timeStamp;
      unawaited(widget.onFullscreen());
      return;
    }

    final delta = event.localPanDelta;
    if (delta.dx.abs() > delta.dy.abs() * 1.18 && delta.dx.abs() > .35) {
      if (!settings.trackpadHorizontalSeekEnabled) return;
      widget.onActivity();
      _seekSeconds -= delta.dx * settings.sensitivity.seekSecondsPerPoint;
      if (_seekSeconds.abs() < .65) return;
      final milliseconds = (_seekSeconds.clamp(-8.0, 8.0) * 1000).round();
      _seekSeconds = 0;
      unawaited(_session.seekByGesture(Duration(milliseconds: milliseconds)));
    } else if (delta.dy.abs() > .35 && settings.trackpadVerticalVolumeEnabled) {
      widget.onActivity();
      unawaited(
        _changeVolume(delta.dy * settings.sensitivity.volumePerPoint * 100),
      );
    }
  }

  Future<void> _changeVolume(double delta) async {
    final session = _session;
    final engine = session.engine;
    await session.adjustGestureVolume(delta);
    if (mounted && _ready && session == _session && engine == session.engine) {
      widget.onVolume(session.clock.volume);
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerSignal: _onSignal,
    onPointerPanZoomStart: _onTrackpadStart,
    onPointerPanZoomUpdate: _onTrackpadUpdate,
    onPointerPanZoomEnd: (event) {
      if (_trackpadPointer == event.pointer) _resetTrackpad();
    },
    child: widget.child,
  );
}
