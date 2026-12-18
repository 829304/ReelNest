import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Runtime platform checks used to keep desktop-only plugins off iOS.
///
/// Interface selection uses [defaultTargetPlatform] so widget tests can
/// exercise the iOS shell and routing on a desktop host.
bool get isDesktopRuntime =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux;

bool get usesDesktopInterface => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.macOS ||
  TargetPlatform.linux => true,
  _ => false,
};

bool get usesIosInterface => defaultTargetPlatform == TargetPlatform.iOS;
