import 'dart:async';

import 'package:flutter/services.dart';

enum IosPlaybackAudioEvent {
  interruptionBegan,
  interruptionEndedResume,
  interruptionEndedPause,
  routeLost,
  mediaServicesReset,
}

final _audioEvents = StreamController<IosPlaybackAudioEvent>.broadcast();
var _audioEventHandlerInstalled = false;

void _ensureAudioEventHandler() {
  if (_audioEventHandlerInstalled) return;
  _audioEventHandlerInstalled = true;
  PlaybackAudioSession._channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'interruption':
        final arguments = call.arguments;
        final began = arguments is Map && arguments['began'] == true;
        final shouldResume =
            arguments is Map && arguments['shouldResume'] == true;
        _audioEvents.add(
          began
              ? IosPlaybackAudioEvent.interruptionBegan
              : shouldResume
              ? IosPlaybackAudioEvent.interruptionEndedResume
              : IosPlaybackAudioEvent.interruptionEndedPause,
        );
      case 'routeChange':
        final arguments = call.arguments;
        if (arguments is Map && arguments['reason'] == 'oldDeviceUnavailable') {
          _audioEvents.add(IosPlaybackAudioEvent.routeLost);
        }
      case 'mediaServicesReset':
        _audioEvents.add(IosPlaybackAudioEvent.mediaServicesReset);
    }
    return null;
  });
}

/// Controls the native AVAudioSession used for remote video playback.
///
/// The iOS runner configures the `.playback` / `.moviePlayback` category at
/// launch (and declares `UIBackgroundModes: audio`). This channel only
/// activates it while a session is actually playing so audio keeps going when
/// the app moves to the background, and deactivates it on pause/close so other
/// apps regain audio. Platform failures are tolerated: foreground playback
/// still works, only background audio is unavailable.
class PlaybackAudioSession {
  const PlaybackAudioSession();

  static const _channel = MethodChannel('reelnest/playback_audio');
  static Future<void> _pending = Future<void>.value();

  Stream<IosPlaybackAudioEvent> get events {
    _ensureAudioEventHandler();
    return _audioEvents.stream;
  }

  Future<void> setActive(bool active) {
    _pending = _pending.then((_) async {
      try {
        await _channel.invokeMethod<void>('setActive', active);
      } catch (_) {
        // Foreground playback does not depend on the audio session helper.
      }
    });
    return _pending;
  }
}
