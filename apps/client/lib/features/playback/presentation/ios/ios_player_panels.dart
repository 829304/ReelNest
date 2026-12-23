/// Shared tokens and playback-rate helpers for the iOS player UI.
library;

import 'dart:ui' show Color;

/// Warm accent shared with the app's iOS theme (progress, active controls).
const iosPlayerAccent = Color(0xFFE3A84B);

/// Playback speed presets shared with the desktop control (0.5x–3.0x).
const iosPlayerPlaybackRatePresets = <double>[
  .5,
  .75,
  1,
  1.25,
  1.5,
  1.75,
  2,
  2.5,
  3,
];

/// Formats a playback rate as `0.5x` / `0.75x` / `1.25x` / `1.0x`.
String formatIosPlaybackRate(double rate) {
  final value = rate.isFinite ? rate.clamp(.5, 3.0).toDouble() : 1.0;
  final hundredths = (value * 100).round();
  final text = hundredths % 10 == 0
      ? (hundredths / 100).toStringAsFixed(1)
      : (hundredths / 100).toStringAsFixed(2);
  return '${text}x';
}
