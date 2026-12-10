import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../domain/media_source.dart';
import '../../../player/video_engine.dart';
import '../../vault/application/vault_controller.dart';

typedef QuickPreviewResource = ({
  String location,
  Future<void> Function()? renew,
  Future<void> Function()? release,
  Duration? duration,
});

/// Owns a decoder with no history, preference, or remote reporting services.
class QuickPreviewSession extends ChangeNotifier {
  QuickPreviewSession({
    required this.identity,
    required this._authorize,
    required this._resolve,
    required this._createEngine,
  }) {
    ready = _open();
  }

  final MediaIdentity identity;
  final Future<bool> Function(MediaIdentity) _authorize;
  final Future<QuickPreviewResource> Function(MediaIdentity, ScanCancellation)
  _resolve;
  final VideoEngine Function() _createEngine;
  final _cancellation = ScanCancellation();
  late final Future<void> ready;
  Future<void>? _closing, _engineShutdown;
  VideoEngine? _engine;
  StreamSubscription<VideoClock>? _clocks;
  Timer? _heartbeat;
  Future<void> Function()? _releaseResource;
  bool _private = false, _vaultLocked = false;
  bool _loading = true, _revoked = false, _disposed = false;
  String? _error;

  bool get loading => _loading;
  bool get revoked => _revoked;
  String? get error => _error;
  Widget? surface() => _loading || _error != null ? null : _engine?.surface();

  Future<void> _open() async {
    try {
      await _checkAccess();
      final resource = await _resolve(identity, _cancellation);
      _releaseResource = resource.release;
      await _checkAccess();
      if (resource.renew case final renew?) {
        _heartbeat = Timer.periodic(const Duration(seconds: 30), (_) {
          unawaited(renew().catchError((Object _) {}));
        });
      }
      final engine = _engine = _createEngine();
      _clocks = engine.changes.listen((clock) {
        if (!_loading && !_cancellation.isCancelled && clock.error != null) {
          _error = '视频预览中断，请重试。';
          unawaited(close());
        }
      });
      await engine
          .open(resource.location, Duration.zero)
          .timeout(const Duration(seconds: 25));
      _cancellation.check();
      if (engine.clock.error != null) {
        throw const SourceFailure('无法打开视频预览。');
      }
      await engine.setVolume(0).timeout(const Duration(seconds: 3));
      _cancellation.check();
      final duration = engine.clock.duration > Duration.zero
          ? engine.clock.duration
          : resource.duration;
      if (duration != null && duration > Duration.zero) {
        try {
          await engine
              .seek(
                Duration(microseconds: (duration.inMicroseconds * .1).round()),
              )
              .timeout(const Duration(seconds: 3));
        } catch (_) {
          // Non-seekable streams can still play from the start.
        }
      }
      await _checkAccess();
      await engine.play().timeout(const Duration(seconds: 5));
    } catch (error) {
      if (identical(error, vaultLockedFailure)) {
        _revoked = true;
      }
      if (!_cancellation.isCancelled) {
        _error = error is SourceFailure ? error.message : '无法打开视频预览，请重试。';
      }
    } finally {
      if (_cancellation.isCancelled || _error != null) {
        await _release();
      }
      _loading = false;
      _publish();
    }
  }

  Future<void> _checkAccess() async {
    _cancellation.check();
    final private = await _authorize(identity);
    _private = _private || private;
    if (_private && _vaultLocked) {
      _revoked = true;
      _cancellation.cancel();
    }
    _cancellation.check();
  }

  void onVaultLocked() {
    _vaultLocked = true;
    if (_private) {
      _revoked = true;
      unawaited(close());
    }
  }

  Future<void> close() {
    if (_closing case final closing?) return closing;
    _cancellation.cancel();
    _loading = false;
    final stopping = _stopEngine();
    final closing = _closing = () async {
      await stopping;
      await ready;
      await _release();
    }();
    _publish();
    return closing;
  }

  Future<void> _stopEngine() {
    final engine = _engine;
    _engine = null;
    return _engineShutdown ??= () async {
      try {
        await _clocks?.cancel();
      } catch (_) {
        // Decoder teardown is also needed when its stream has failed.
      }
      try {
        await engine?.dispose();
      } catch (_) {
        // A decoder failure must not strand a cache lease.
      }
    }();
  }

  Future<void> _release() async {
    _heartbeat?.cancel();
    final release = _releaseResource;
    _releaseResource = null;
    try {
      await _stopEngine();
    } finally {
      try {
        await release?.call();
      } catch (_) {
        // The decoder has stopped even if resource cleanup fails.
      }
    }
  }

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(close());
    super.dispose();
  }
}
