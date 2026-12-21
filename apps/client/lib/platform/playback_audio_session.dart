import 'dart:async';

import 'package:flutter/services.dart';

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
