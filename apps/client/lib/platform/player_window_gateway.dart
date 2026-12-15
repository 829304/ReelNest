import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

bool get hasNativePlayerWindowButtons => Platform.isMacOS;

abstract interface class PlayerWindowGateway {
  Future<Rect> getBounds();
  Future<Rect> getVisibleScreenBounds(Rect windowBounds);
  Future<bool> isFullScreen();
  Future<bool> isMaximized();
  Future<void> unmaximize();
  Future<void> maximize();
  Future<void> setBounds(Rect bounds);
  Future<void> setMinimumSize(Size size);
  Future<void> setAspectRatio(double aspectRatio);
  Future<void> setAlwaysOnTop(bool enabled);
  Future<void> setVisibleOnAllWorkspaces(bool enabled);
  Future<void> focus();
}

class DesktopPlayerWindowGateway implements PlayerWindowGateway {
  const DesktopPlayerWindowGateway();

  @override
  Future<Rect> getBounds() => windowManager.getBounds();

  @override
  Future<Rect> getVisibleScreenBounds(Rect windowBounds) async {
    final displays = await screenRetriever.getAllDisplays();
    if (displays.isEmpty) {
      final primary = await screenRetriever.getPrimaryDisplay();
      return _visibleBounds(primary);
    }
    final center = windowBounds.center;
    final bounds = displays.map(_visibleBounds).toList(growable: false);
    return bounds.reduce((nearest, candidate) {
      if (candidate.contains(center)) return candidate;
      if (nearest.contains(center)) return nearest;
      return _distanceSquared(candidate, center) <
              _distanceSquared(nearest, center)
          ? candidate
          : nearest;
    });
  }

  static Rect _visibleBounds(Display display) =>
      (display.visiblePosition ?? Offset.zero) &
      (display.visibleSize ?? display.size);

  static double _distanceSquared(Rect bounds, Offset point) {
    final dx = point.dx < bounds.left
        ? bounds.left - point.dx
        : point.dx > bounds.right
        ? point.dx - bounds.right
        : 0.0;
    final dy = point.dy < bounds.top
        ? bounds.top - point.dy
        : point.dy > bounds.bottom
        ? point.dy - bounds.bottom
        : 0.0;
    return dx * dx + dy * dy;
  }

  @override
  Future<bool> isFullScreen() => windowManager.isFullScreen();

  @override
  Future<bool> isMaximized() => windowManager.isMaximized();

  @override
  Future<void> unmaximize() => windowManager.unmaximize();

  @override
  Future<void> maximize() => windowManager.maximize();

  @override
  Future<void> setBounds(Rect bounds) =>
      windowManager.setBounds(bounds, animate: false);

  @override
  Future<void> setMinimumSize(Size size) => windowManager.setMinimumSize(size);

  @override
  Future<void> setAspectRatio(double aspectRatio) =>
      windowManager.setAspectRatio(aspectRatio);

  @override
  Future<void> setAlwaysOnTop(bool enabled) =>
      windowManager.setAlwaysOnTop(enabled);

  @override
  Future<void> setVisibleOnAllWorkspaces(bool enabled) => Platform.isMacOS
      ? windowManager.setVisibleOnAllWorkspaces(
          enabled,
          visibleOnFullScreen: enabled,
        )
      : Future.value();

  @override
  Future<void> focus() => windowManager.focus();
}
