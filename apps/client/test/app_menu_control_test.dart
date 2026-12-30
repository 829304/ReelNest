import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/theme/design_tokens.dart';
import 'package:reelnest/ui/theme/source_sheet_palette.dart';
import 'package:reelnest/ui/widgets/app_menu_control.dart';
import 'package:reelnest/ui/widgets/context_menu_shortcut.dart';

void main() {
  testWidgets('context menu uses distances to the nested navigator edges', (
    tester,
  ) async {
    late BuildContext target;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            height: 240,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) {
                  target = context;
                  return const SizedBox.expand();
                },
              ),
            ),
          ),
        ),
      ),
    );
    final overlay =
        Navigator.of(target).overlay!.context.findRenderObject()! as RenderBox;
    final position = contextMenuPosition(
      target,
      overlay.localToGlobal(const Offset(300, 210)),
    );
    expect(position, const RelativeRect.fromLTRB(300, 210, 20, 30));
    expect(
      contextMenuPosition(target, overlay.localToGlobal(const Offset(-3, 250))),
      const RelativeRect.fromLTRB(0, 240, 320, 0),
    );
  });

  testWidgets('desktop menu control exposes original geometry and selection', (
    tester,
  ) async {
    var selected = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => Padding(
              padding: const EdgeInsets.all(80),
              child: Align(
                alignment: Alignment.topLeft,
                child: AppMenuControl<int>(
                  key: const ValueKey('menu-control'),
                  value: selected,
                  label: '选项 $selected',
                  values: const [1, 2, 3],
                  itemLabel: (value) => '选项 $value',
                  onSelected: (value) => setState(() => selected = value),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(DesignTokens.fastMotion);

    final control = find.byKey(const ValueKey('menu-control'));
    expect(tester.getSize(control).height, DesignTokens.defaultButtonHeight);
    expect(tester.getSize(control).width, greaterThanOrEqualTo(76));
    final surface = tester.widget<AnimatedContainer>(
      find.descendant(of: control, matching: find.byType(AnimatedContainer)),
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect(
      decoration.borderRadius,
      BorderRadius.circular(DesignTokens.controlRadius),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer();
    await tester.pump();
    await mouse.moveTo(tester.getCenter(control));
    await tester.pump(DesignTokens.fastMotion);
    final hovered = tester.widget<AnimatedContainer>(
      find.descendant(of: control, matching: find.byType(AnimatedContainer)),
    );
    expect(
      (hovered.decoration! as BoxDecoration).color,
      SourceSheetPalette(false).hoverPill,
    );

    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(find.text('选项 2'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-menu-selected-1')), findsOneWidget);
    await tester.tap(find.text('选项 2'));
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(
      find.descendant(
        of: find.descendant(
          of: control,
          matching: find.byType(AnimatedContainer),
        ),
        matching: find.text('选项 2'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('menu control hover and disabled states use semantic colors', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
          body: AppMenuControl<int>(
            key: ValueKey('menu-control'),
            value: 1,
            label: '读取中',
            values: [1],
            itemLabel: _label,
            onSelected: _ignore,
            busy: true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(DesignTokens.fastMotion);
    final control = find.byKey(const ValueKey('menu-control'));
    final context = tester.element(control);
    final palette = SourceSheetPalette(
      Theme.of(context).brightness == Brightness.dark,
    );
    final surface = tester.widget<AnimatedContainer>(
      find.descendant(of: control, matching: find.byType(AnimatedContainer)),
    );
    final decoration = surface.decoration! as BoxDecoration;
    expect(decoration.color, palette.card);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.tap(control);
    await tester.pump();
    expect(find.byType(PopupMenuItem<int>), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('menu control supports Menu Shift F10 arrows and Escape', (
    tester,
  ) async {
    var selected = 1;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: AppMenuControl<int>(
            value: selected,
            label: '选项 $selected',
            values: const [1, 2, 3],
            itemLabel: _label,
            autofocus: true,
            onSelected: (value) => selected = value,
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<int>), findsNWidgets(3));

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<int>), findsNothing);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<int>), findsNWidgets(3));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(tester.takeException(), isNull);
  });
}

String _label(int value) => '$value';
void _ignore(int value) {}
