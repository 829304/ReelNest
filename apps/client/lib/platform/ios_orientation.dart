import 'dart:async';

import 'package:flutter/services.dart';

import 'app_platform.dart';

const _portrait = <DeviceOrientation>[DeviceOrientation.portraitUp];
const _playerOrientations = <DeviceOrientation>[
  DeviceOrientation.portraitUp,
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

/// Keeps non-player iOS screens portrait (the shell is designed for iPhone
/// portrait) while allowing the full-screen player to rotate.
Future<void> lockIosPortrait() => _setOrientations(_portrait);

/// Allows portrait and both landscape orientations for full-screen playback.
Future<void> allowIosPlayerRotation() => _setOrientations(_playerOrientations);

Future<void> _setOrientations(List<DeviceOrientation> orientations) async {
  if (!usesIosInterface) return;
  try {
    await SystemChrome.setPreferredOrientations(orientations);
  } catch (_) {
    // Orientation is a best-effort enhancement; playback stays usable.
  }
}
