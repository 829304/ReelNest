import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/theme/design_tokens.dart';
import 'package:reelnest/ui/widgets/app_form_dialog.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

void main() {
  testWidgets('form dialog stays bounded in dark mode at 200 percent scale', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(2176, 1440);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const ValueKey('open-dialog'),
                autofocus: true,
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => AppFormDialog(
                    title: '编辑一段很长的服务器名称以验证高缩放布局',
                    subtitle: '状态反馈出现和消失时，输入框与操作按钮不应跳动。',
                    leading: const Icon(Icons.dns_outlined),
                    primaryLabel: '保存',
                    primaryEnabled: false,
                    onPrimary: () {},
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppDialogTextField(
                          key: const ValueKey('dialog-field'),
                          label: '服务器名称',
                          controller: controller,
                          autofocus: true,
                        ),
                        const AppDialogFeedbackSlot(
                          message: '名称不能为空，请输入后重试。',
                          error: true,
                        ),
                      ],
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-dialog')));
    await tester.pumpAndSettle();

    final rect = tester.getRect(find.byKey(const ValueKey('app-form-dialog')));
    expect(rect.width, lessThanOrEqualTo(430));
    expect(rect.height, lessThanOrEqualTo(620));
    expect(rect.top, greaterThanOrEqualTo(16));
    expect(rect.bottom, lessThanOrEqualTo(704));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(SourceSheetButton), findsNWidgets(2));
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    final input = tester.widget<TextField>(find.byType(TextField));
    expect(
      input.decoration!.focusedBorder!.borderSide.width,
      DesignTokens.focusWidth,
    );
    await tester.enterText(find.byType(TextField), '保留未保存的文字');
    tester.view.physicalSize = const Size(900, 540);
    await tester.pumpAndSettle();
    expect(controller.text, '保留未保存的文字');
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isTrue,
    );
    expect(tester.takeException(), isNull);
    final switcher = tester.widget<AnimatedSwitcher>(
      find.descendant(
        of: find.byType(AppDialogFeedbackSlot),
        matching: find.byType(AnimatedSwitcher),
      ),
    );
    expect(switcher.duration, Duration.zero);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Escape closes the form and restores opener focus', (
    tester,
  ) async {
    final controller = TextEditingController(text: '保险库');
    final openerFocus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(openerFocus.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const ValueKey('open-dialog'),
                focusNode: openerFocus,
                autofocus: true,
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => AppFormDialog(
                    title: '保险库名称',
                    primaryLabel: '保存',
                    onPrimary: () {},
                    content: AppDialogTextField(
                      key: const ValueKey('dialog-field'),
                      label: '名称',
                      controller: controller,
                      autofocus: true,
                    ),
                  ),
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(openerFocus.hasFocus, isTrue);
    await tester.tap(find.byKey(const ValueKey('open-dialog')));
    await tester.pumpAndSettle();
    expect(find.byType(AppFormDialog), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(AppFormDialog), findsNothing);
    expect(openerFocus.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });
}
