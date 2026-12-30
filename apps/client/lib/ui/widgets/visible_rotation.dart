import 'dart:async';

import 'package:flutter/widgets.dart';

/// Stop periodic UI work when a retained branch is hidden. A freshly visible
/// page gets a full interval before advancing, without replaying missed ticks.
mixin VisibleRotation<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver {
  Timer? _rotation;
  bool _observing = false;
  bool _foreground = true;

  Duration get rotationInterval;
  void advanceRotation();

  void _observe(bool active) {
    if (_observing == active) return;
    _observing = active;
    final binding = WidgetsBinding.instance;
    if (active) {
      binding.addObserver(this);
      _foreground =
          binding.lifecycleState == null ||
          binding.lifecycleState == AppLifecycleState.resumed;
    } else {
      binding.removeObserver(this);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (!mounted || !_observing || active == _foreground) return;
    if (!active) _stopRotation();
    setState(() => _foreground = active);
  }

  // Read inherited values during build, never from a periodic callback.
  bool syncRotation({required bool enabled, bool respectReducedMotion = true}) {
    final visible =
        enabled &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false &&
        (!respectReducedMotion || !MediaQuery.disableAnimationsOf(context));
    _observe(visible);
    final run = visible && _foreground;
    if (run) {
      _rotation ??= Timer.periodic(rotationInterval, (_) => advanceRotation());
    } else {
      _stopRotation();
    }
    return run;
  }

  void _stopRotation() {
    _rotation?.cancel();
    _rotation = null;
  }

  @override
  void dispose() {
    _stopRotation();
    _observe(false);
    super.dispose();
  }
}
