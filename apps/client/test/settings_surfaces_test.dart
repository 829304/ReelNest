import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/widgets/settings_surfaces.dart';

void main() {
  testWidgets('settings section keeps original desktop card insets', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: SizedBox(
            width: 860,
            child: AppSettingsSection(
              key: ValueKey('section'),
              title: '设置分组',
              subtitle: '分组说明',
              icon: Icons.settings_outlined,
              child: Text('内容'),
            ),
          ),
        ),
      ),
    );

    final section = tester.getRect(find.byKey(const ValueKey('section')));
    final card = tester.getRect(find.byType(AppSettingsCard));
    expect(card.left - section.left, 78);
    expect(section.right - card.right, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings feedback states keep one height at enlarged text', (
    tester,
  ) async {
    Future<double> pumpSlot({String? message, String? busyLabel}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SizedBox(
                width: 420,
                child: AppSettingsFeedbackSlot(
                  key: const ValueKey('feedback'),
                  message: message,
                  busyLabel: busyLabel,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      return tester.getSize(find.byKey(const ValueKey('feedback'))).height;
    }

    final emptyHeight = await pumpSlot();
    final savingHeight = await pumpSlot(busyLabel: '正在保存…');
    final savedHeight = await pumpSlot(message: '设置已保存。');
    expect(emptyHeight, 92);
    expect(savingHeight, emptyHeight);
    expect(savedHeight, emptyHeight);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings feedback transition honors Reduce Motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Scaffold(body: AppSettingsFeedbackSlot(message: '设置已保存。')),
        ),
      ),
    );

    final switcher = tester.widget<AnimatedSwitcher>(
      find.byType(AnimatedSwitcher),
    );
    expect(switcher.duration, Duration.zero);
  });

  testWidgets(
    'long paths remain bounded at narrow width and 200 percent text',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: SizedBox(
                width: 280,
                child: AppSettingsPathText(
                  text: r'C:\Users\example\Applications\A very long application folder\player.exe',
                ),
              ),
            ),
          ),
        ),
      );

      expect(tester.getSize(find.byType(AppSettingsPathText)).width, 280);
      expect(tester.takeException(), isNull);
    },
  );
}
