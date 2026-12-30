import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:reelnest/ui/theme/source_sheet_palette.dart';
import 'package:reelnest/ui/widgets/library_state_panel.dart';
import 'package:reelnest/ui/widgets/source_policy_switch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/theme/app_palette.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/theme/design_tokens.dart';
import 'package:reelnest/ui/widgets/app_feedback.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

import 'support/test_window.dart';

void main() {
  test('pane margins use logical width and cap ultrawide reading area', () {
    expect(DesignTokens.contentInset(320), 12);
    expect(DesignTokens.contentInset(479.5), 20);
    expect(DesignTokens.contentInset(960, normal: 36), 36);
    for (final width in [1600.25, 2560.0, 3840.0]) {
      expect(width - 2 * DesignTokens.contentInset(width), 1440);
    }
    expect(DesignTokens.searchHeight(TextScaler.noScaling), 41);
    expect(
      DesignTokens.searchHeight(const TextScaler.linear(2)),
      greaterThan(41),
    );
  });

  test('desktop scrollbar and route motion are consistent in both themes', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final palette = theme.extension<AppPalette>()!;
      final scrollbar = AppTheme.desktopScrollbar(palette);
      final thickness = scrollbar.thickness!;
      expect(thickness.resolve({}), 5);
      expect(thickness.resolve({WidgetState.hovered}), 7);
      const dragging = {WidgetState.hovered, WidgetState.dragged};
      expect(thickness.resolve(dragging), 9);
      expect(scrollbar.thumbColor!.resolve(dragging), palette.accent);
      for (final target in [
        TargetPlatform.linux,
        TargetPlatform.windows,
        TargetPlatform.macOS,
      ]) {
        final builder = theme.pageTransitionsTheme.builders[target]!;
        expect(builder.transitionDuration, DesignTokens.contentCrossfadeMotion);
        expect(
          builder.reverseTransitionDuration,
          DesignTokens.contentCrossfadeMotion,
        );
      }
    }
  });

  testWidgets('reduced motion skeleton exposes one label and no sweep', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: LibraryLoadingPanel(
              palette: SourceSheetPalette(false),
              title: '正在读取',
              subtitle: '请稍候',
              rows: 2,
            ),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel('正在读取，请稍候'), findsOneWidget);
    expect(
      tester
          .widgetList<AppSkeletonBlock>(find.byType(AppSkeletonBlock))
          .map((b) => b.shimmer),
      orderedEquals(List.filled(6, 1.0)),
    );
    expect(tester.takeException(), isNull);
  });

  test('v1.5 warm colors and readable action pairs in both themes', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final dark = theme.brightness == Brightness.dark;
      final p = theme.extension<AppPalette>()!;
      final sheet = SourceSheetPalette(dark);
      expect(
        theme.scaffoldBackgroundColor,
        Color(dark ? 0xff0d0a07 : 0xfff6f1e8),
      );
      expect(p.accent, Color(dark ? 0xffe3a84b : 0xff966013));
      expect(sheet.card, theme.cardTheme.color);
      expect(sheet.activePill, theme.listTileTheme.selectedTileColor);
      expect(
        theme.checkboxTheme.checkColor!.resolve({WidgetState.selected}),
        p.onAccent,
      );
      final colors = theme.colorScheme;
      for (final (foreground, background) in [
        (p.onAccent, p.accent),
        (p.onAccent, p.prominentEnd),
        (p.title, p.page),
        (p.secondary, p.surface),
        (colors.onError, colors.error),
        (p.searchPlaceholder, p.searchFill),
      ]) {
        final a = foreground.computeLuminance() + .05;
        final b = background.computeLuminance() + .05;
        expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('source controls follow live theme and keyboard focus', (
    tester,
  ) async {
    var enabled = false;
    for (final theme in [AppTheme.dark, AppTheme.light]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Column(
              children: [
                SourcePolicySwitch(
                  label: '自动扫描',
                  value: enabled,
                  onChanged: (v) => enabled = v,
                ),
                SourceSheetButton(
                  label: '删除',
                  prominent: true,
                  danger: true,
                  onPressed: () {},
                ),
                SourceSheetButton(
                  label: '添加',
                  prominent: true,
                  onPressed: () {},
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final buttons = tester
          .widgetList<TextButton>(find.byType(TextButton))
          .toList();
      expect(
        buttons[1].style!.foregroundColor!.resolve({}),
        theme.colorScheme.onError,
      );
      expect(
        buttons[2].style!.foregroundColor!.resolve({}),
        theme.colorScheme.onPrimary,
      );
      expect(
        buttons.first.style!.side!.resolve({WidgetState.focused})!.color,
        theme.colorScheme.primary,
      );
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
  });

  testWidgets('reduced motion status and poster retain label and retry', (
    tester,
  ) async {
    var retries = 0;
    setTestWindow(tester, const Size(320, 560));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MediaQuery(
          data: const MediaQueryData(
            disableAnimations: true,
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const LibraryPosterPlaceholder(),
                  LibraryStatusPanel(
                    palette: SourceSheetPalette(true),
                    icon: Icons.cloud_off,
                    title: '暂时离线',
                    message: '请检查连接后重试',
                    actionLabel: '重试',
                    onAction: () => retries++,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.bySemanticsLabel('正在加载海报'), findsOneWidget);
    await tester.tap(find.text('重试'));
    expect(retries, 1);
    expect(tester.takeException(), isNull);
  });

  test('ordinary page menus share the compact desktop surface', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final palette = theme.extension<AppPalette>()!;
      final popup = theme.popupMenuTheme;
      expect(popup.color, palette.surface);
      expect(popup.surfaceTintColor, Colors.transparent);
      expect(popup.elevation, 7);
      expect(popup.menuPadding, const EdgeInsets.symmetric(vertical: 6));
      expect(popup.position, PopupMenuPosition.under);
      expect(popup.iconSize, 17);
      final popupShape = popup.shape! as RoundedRectangleBorder;
      expect(
        popupShape.borderRadius,
        BorderRadius.circular(DesignTokens.controlRadius),
      );
      expect(popupShape.side.color, palette.border);

      final menu = theme.menuTheme.style!;
      expect(menu.backgroundColor!.resolve({}), palette.surface);
      expect(menu.surfaceTintColor!.resolve({}), Colors.transparent);
      expect(menu.elevation!.resolve({}), 7);
      expect(
        menu.padding!.resolve({}),
        const EdgeInsets.symmetric(vertical: 6),
      );
      final menuShape = menu.shape!.resolve({})! as RoundedRectangleBorder;
      expect(
        menuShape.borderRadius,
        BorderRadius.circular(DesignTokens.controlRadius),
      );
      expect(menuShape.side.color, palette.border);

      final button = theme.menuButtonTheme.style!;
      expect(button.minimumSize!.resolve({}), const Size(0, 36));
      expect(button.foregroundColor!.resolve({}), palette.body);
      expect(
        button.foregroundColor!.resolve({WidgetState.disabled}),
        palette.subtle,
      );
      expect(
        button.overlayColor!.resolve({WidgetState.hovered}),
        palette.hoverFill,
      );
      expect(button.overlayColor!.resolve({}), Colors.transparent);
    }
  });

  test('desktop controls distinguish selection, focus and disabled states', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final palette = theme.extension<AppPalette>()!;
      final filled = theme.filledButtonTheme.style!;
      final outlined = theme.outlinedButtonTheme.style!;
      final standard = theme.textButtonTheme.style!;
      final icon = theme.iconButtonTheme.style!;

      expect(
        filled.minimumSize!.resolve({}),
        const Size(0, DesignTokens.prominentButtonHeight),
      );
      expect(filled.tapTargetSize, MaterialTapTargetSize.shrinkWrap);
      expect(filled.backgroundColor!.resolve({}), palette.prominentStart);
      expect(
        filled.backgroundColor!.resolve({WidgetState.hovered}),
        isNot(palette.prominentStart),
      );
      expect(
        filled.backgroundColor!.resolve({WidgetState.disabled})!.a,
        closeTo(DesignTokens.disabledControlOpacity, .01),
      );
      expect(
        filled.side!.resolve({WidgetState.focused})!.color,
        palette.onAccent,
      );

      expect(
        outlined.minimumSize!.resolve({}),
        const Size(0, DesignTokens.defaultButtonHeight),
      );
      expect(outlined.backgroundColor!.resolve({}), palette.surface);
      expect(
        outlined.backgroundColor!.resolve({WidgetState.hovered}),
        isNot(palette.surface),
      );
      expect(
        outlined.side!.resolve({WidgetState.focused})!.width,
        DesignTokens.focusWidth,
      );

      expect(standard.backgroundColor!.resolve({}), palette.control);
      expect(
        standard.foregroundColor!.resolve({WidgetState.disabled})!.a,
        closeTo(DesignTokens.disabledControlOpacity, .01),
      );
      expect(standard.tapTargetSize, MaterialTapTargetSize.shrinkWrap);

      expect(
        icon.fixedSize!.resolve({}),
        const Size.square(DesignTokens.plainIconButtonSize),
      );
      expect(icon.backgroundColor!.resolve({}), Colors.transparent);
      expect(
        icon.backgroundColor!.resolve({WidgetState.hovered}),
        isNot(Colors.transparent),
      );
      expect(
        icon.side!.resolve({WidgetState.focused})!.color,
        palette.iconGlyph,
      );

      expect(
        theme.checkboxTheme.fillColor!.resolve({WidgetState.selected}),
        palette.iconGlyph,
      );
      expect(
        theme.switchTheme.trackColor!.resolve({WidgetState.selected}),
        palette.iconGlyph,
      );
      expect(theme.sliderTheme.activeTrackColor, palette.iconGlyph);
      expect(theme.progressIndicatorTheme.color, palette.iconGlyph);
      expect(theme.textSelectionTheme.cursorColor, palette.iconGlyph);
      expect(theme.chipTheme.backgroundColor, palette.control);
      expect(theme.chipTheme.selectedColor, palette.iconChip);
      expect(theme.listTileTheme.tileColor, palette.surface);
      expect(theme.listTileTheme.selectedTileColor, palette.iconChip);
      final segmented = theme.segmentedButtonTheme.style!;
      expect(
        segmented.backgroundColor!.resolve({WidgetState.selected}),
        palette.iconChip,
      );
      expect(
        segmented.side!.resolve({WidgetState.focused})!.color,
        palette.iconGlyph,
      );
    }
  });

  testWidgets('inline error notice supports retry at narrow 200 percent text', (
    tester,
  ) async {
    var retries = 0;
    setTestWindow(tester, const Size(320, 240));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: AppInlineNotice(
              kind: AppFeedbackKind.error,
              actionLabel: '重试',
              message: '媒体库连接失败，请检查服务器地址后重试。',
              onAction: () => retries++,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Card), findsNothing);
    expect(find.byType(AppInlineNotice), findsOneWidget);
    expect(find.byType(SourceSheetButton), findsOneWidget);
    final retryButton = tester.widget<TextButton>(
      find.descendant(
        of: find.byType(SourceSheetButton),
        matching: find.byType(TextButton),
      ),
    );
    expect(retryButton.style!.backgroundColor!.resolve({}), Colors.transparent);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('重试'));
    expect(retries, 1);
  });
}
