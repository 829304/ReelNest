import 'package:flutter/material.dart';

/// Desktop U0-3 metrics. Shell-specific geometry is migrated in U2.
abstract final class DesignTokens {
  static const space = 8.0;
  static const pageHorizontal = space * 4;
  static const readingWidth = 1440.0;

  // Use the pane's logical width after the sidebar, including fractional DPI.
  static double contentInset(double width, {double normal = pageHorizontal}) {
    if (width < 360) return 12;
    if (width < 500) return 20;
    return ((width - readingWidth) / 2).clamp(normal, double.infinity);
  }

  static double searchHeight(TextScaler scaler) => (scaler.scale(13) * 1.5 + 14)
      .ceilToDouble()
      .clamp(searchFieldHeight, double.infinity);

  static const pageVertical = 28.0;
  static const pageHeaderHorizontal = 4.0;
  static const pageHeaderVertical = 6.0;
  static const headerToControls = space * 2;
  static const cardSpacing = space * 2;

  static const posterRadius = 12.0;
  static const focusWidth = 2.0;
  // A constant one-pixel inset avoids moving content on focus changes.
  static Border focusBorder({
    required bool focused,
    required Color accent,
    Color idle = Colors.transparent,
  }) => Border.all(
    color: focused ? accent : idle,
    width: focused ? focusWidth : 1,
    strokeAlign: focused
        ? BorderSide.strokeAlignCenter
        : BorderSide.strokeAlignInside,
  );

  static const controlRadius = 12.0;
  static const controlGroupRadius = 16.0;
  static const cardRadius = 16.0;
  static const panelRadius = 22.0;
  static const heroRadius = 24.0;
  static const sheetRadius = 26.0;

  static const heroTitle = 56.0;
  static const largeTitle = 32.0;
  static const sectionTitle = 22.0;
  static const body = 14.0;
  static const callout = 13.0;
  static const caption = 12.0;

  static const sidebarRail = 70.0;
  static const sidebarBreakpoint = 1050.0;
  static const toolbarHeight = 72.0;
  static const sidebarMinWidth = 210.0;
  static const sidebarIdealWidth = 218.0;
  static const sidebarMaxWidth = 230.0;
  static const sidebarChildIndent = 22.0;
  static const sidebarRowGap = 11.0;
  static const sidebarRowHorizontal = 10.0;
  static const sidebarRowVertical = 9.0;
  static const sidebarSectionLeading = 10.0;
  static const sidebarItemFont = 13.5;
  static const sidebarPillRadius = 12.0;

  // DesignSystemTokens.swift / AppControlMetrics.
  static const minimumControlHeight = 30.0;
  static const defaultButtonHeight = 38.0;
  static const prominentButtonHeight = 40.0;
  static const plainIconButtonSize = 30.0;
  static const searchFieldHeight = 41.0;
  static const disabledControlOpacity = 0.5;

  // AppMotion.swift. Flutter cannot reproduce SwiftUI's response-based spring
  // exactly; these durations retain the original interaction hierarchy.
  static const skeletonMotion = Duration(milliseconds: 1100);
  static const fastMotion = Duration(milliseconds: 180);
  static const sidebarMotion = Duration(milliseconds: 240);
  static const sidebarSelectionMotion = Duration(milliseconds: 100);
  static const hoverMotion = Duration(milliseconds: 140);
  static const sidebarHoverEnterMotion = hoverMotion;
  static const sidebarHoverExitMotion = Duration(milliseconds: 110);
  static const contentCrossfadeMotion = Duration(milliseconds: 180);

  static const blue = Color(0xFF2E90FA);
  static const pink = Color(0xFFFF5C8A);
  static const orange = Color(0xFFFF9F45);
}
