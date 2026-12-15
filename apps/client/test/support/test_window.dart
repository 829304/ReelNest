import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';

/// Configure only the current test view. Always restore both overrides.
void setTestWindow(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}
