import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/theme/app_palette.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/theme/design_tokens.dart';
import 'package:reelnest/ui/widgets/app_feedback.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';
import 'package:reelnest/ui/widgets/status_notice.dart';

void main() {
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

  test('ordinary controls resolve the original desktop interaction states', () {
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
        palette.iconGlyph,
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
      expect(outlined.side!.resolve({WidgetState.focused})!.width, 1.35);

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

  testWidgets(
    'legacy status notice uses shared feedback surface at narrow 200 percent text',
    (tester) async {
      var retries = 0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 240);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: StatusNotice(
                message: '媒体库连接失败，请检查服务器地址后重试。',
                onRetry: () => retries++,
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
      expect(
        retryButton.style!.backgroundColor!.resolve({}),
        Colors.transparent,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('重试'));
      expect(retries, 1);
    },
  );
}
