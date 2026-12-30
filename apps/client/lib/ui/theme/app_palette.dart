import 'package:flutter/material.dart';

/// Desktop color roles shared by normal pages, menus and source sheets.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.page,
    required this.sidebarTop,
    required this.sidebarBottom,
    required this.surface,
    required this.control,
    required this.border,
    required this.rowDivider,
    required this.title,
    required this.body,
    required this.secondary,
    required this.subtle,
    required this.iconChip,
    required this.iconGlyph,
    required this.hoverFill,
    required this.searchFill,
    required this.searchPlaceholder,
    required this.shadow,
    required this.onAccent,
    required this.success,
    required this.warning,
    required this.prominentEnd,
  });

  const AppPalette.light()
    : page = const Color(0xFFF6F1E8),
      sidebarTop = const Color(0xFFFBF7F0),
      sidebarBottom = const Color(0xFFFBF7F0),
      surface = const Color(0xFFFFFDF9),
      control = const Color(0xFFEEE6D9),
      border = const Color(0xFFDFD4C3),
      rowDivider = const Color(0xFFDFD4C3),
      title = const Color(0xFF211A12),
      body = const Color(0xFF211A12),
      secondary = const Color(0xFF756A5C),
      subtle = const Color(0xFF756A5C),
      iconChip = const Color(0xFFF6E5C7),
      iconGlyph = const Color(0xFF966013),
      hoverFill = const Color(0xFFE9DECC),
      searchFill = const Color(0xFFEEE6D9),
      searchPlaceholder = const Color(0xFF6B6052),
      shadow = const Color(0xFF1E1207),
      onAccent = const Color(0xFFFFFFFF),
      success = const Color(0xFF2C7A4B),
      warning = const Color(0xFF925C0B),
      prominentEnd = const Color(0xFF81500C);

  const AppPalette.dark()
    : page = const Color(0xFF0D0A07),
      sidebarTop = const Color(0xFF120F0B),
      sidebarBottom = const Color(0xFF120F0B),
      surface = const Color(0xFF1A1510),
      control = const Color(0xFF272019),
      border = const Color(0xFF342A20),
      rowDivider = const Color(0xFF342A20),
      title = const Color(0xFFF7EFE2),
      body = const Color(0xFFF7EFE2),
      secondary = const Color(0xFFB5A693),
      subtle = const Color(0xFFB5A693),
      iconChip = const Color(0xFF3A2B16),
      iconGlyph = const Color(0xFFE3A84B),
      hoverFill = const Color(0xFF342A20),
      searchFill = const Color(0xFF272019),
      searchPlaceholder = const Color(0xFFB5A693),
      shadow = const Color(0xFF000000),
      onAccent = const Color(0xFF1D1408),
      success = const Color(0xFF4CC38A),
      warning = const Color(0xFFF2B24C),
      prominentEnd = const Color(0xFFF1BF71);

  final Color page;
  final Color sidebarTop;
  final Color sidebarBottom;
  final Color surface;
  final Color control;
  final Color border;
  final Color rowDivider;
  final Color title;
  final Color body;
  final Color secondary;
  final Color subtle;
  final Color iconChip;
  final Color iconGlyph;
  final Color hoverFill;
  final Color searchFill;
  final Color searchPlaceholder;
  final Color shadow;
  final Color onAccent;
  final Color success;
  final Color warning;

  Color get accent => iconGlyph;
  Color get selected => iconChip;
  Color get prominentStart => accent;
  final Color prominentEnd;

  LinearGradient get prominentGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [prominentStart, prominentEnd],
  );

  @override
  AppPalette copyWith({
    Color? page,
    Color? sidebarTop,
    Color? sidebarBottom,
    Color? surface,
    Color? control,
    Color? border,
    Color? rowDivider,
    Color? title,
    Color? body,
    Color? secondary,
    Color? subtle,
    Color? iconChip,
    Color? iconGlyph,
    Color? hoverFill,
    Color? searchFill,
    Color? searchPlaceholder,
    Color? shadow,
    Color? onAccent,
    Color? success,
    Color? warning,
    Color? prominentEnd,
  }) => AppPalette(
    page: page ?? this.page,
    sidebarTop: sidebarTop ?? this.sidebarTop,
    sidebarBottom: sidebarBottom ?? this.sidebarBottom,
    surface: surface ?? this.surface,
    control: control ?? this.control,
    border: border ?? this.border,
    rowDivider: rowDivider ?? this.rowDivider,
    title: title ?? this.title,
    body: body ?? this.body,
    secondary: secondary ?? this.secondary,
    subtle: subtle ?? this.subtle,
    iconChip: iconChip ?? this.iconChip,
    iconGlyph: iconGlyph ?? this.iconGlyph,
    hoverFill: hoverFill ?? this.hoverFill,
    searchFill: searchFill ?? this.searchFill,
    searchPlaceholder: searchPlaceholder ?? this.searchPlaceholder,
    shadow: shadow ?? this.shadow,
    onAccent: onAccent ?? this.onAccent,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    prominentEnd: prominentEnd ?? this.prominentEnd,
  );

  @override
  AppPalette lerp(covariant AppPalette? other, double t) {
    if (other == null) return this;
    return AppPalette(
      page: Color.lerp(page, other.page, t)!,
      sidebarTop: Color.lerp(sidebarTop, other.sidebarTop, t)!,
      sidebarBottom: Color.lerp(sidebarBottom, other.sidebarBottom, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      control: Color.lerp(control, other.control, t)!,
      border: Color.lerp(border, other.border, t)!,
      rowDivider: Color.lerp(rowDivider, other.rowDivider, t)!,
      title: Color.lerp(title, other.title, t)!,
      body: Color.lerp(body, other.body, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      subtle: Color.lerp(subtle, other.subtle, t)!,
      iconChip: Color.lerp(iconChip, other.iconChip, t)!,
      iconGlyph: Color.lerp(iconGlyph, other.iconGlyph, t)!,
      hoverFill: Color.lerp(hoverFill, other.hoverFill, t)!,
      searchFill: Color.lerp(searchFill, other.searchFill, t)!,
      searchPlaceholder: Color.lerp(
        searchPlaceholder,
        other.searchPlaceholder,
        t,
      )!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      prominentEnd: Color.lerp(prominentEnd, other.prominentEnd, t)!,
    );
  }
}

extension AppPaletteContext on BuildContext {
  AppPalette get appPalette =>
      Theme.of(this).extension<AppPalette>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? const AppPalette.dark()
          : const AppPalette.light());
}
