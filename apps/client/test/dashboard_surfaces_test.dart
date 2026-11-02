import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/widgets/app_feedback.dart';
import 'package:reelnest/ui/widgets/dashboard_surfaces.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

void main() {
  testWidgets('dashboard header and notice fit at 200 percent text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(640, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(640, 720),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  DashboardPageHeader(
                    title: '任务中心',
                    subtitle: '查看扫描、文件更新和服务同步进度。',
                    icon: const Icon(Icons.checklist_rounded, size: 42),
                    actions: [
                      SourceSheetButton(
                        label: '取消扫描',
                        danger: true,
                        outlined: true,
                        onPressed: () {},
                      ),
                      SourceSheetButton(
                        label: '清除记录',
                        danger: true,
                        outlined: true,
                        onPressed: () {},
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: AppInlineNotice(
                      message: '连接失败。原有任务和已加载内容会继续保留。',
                      kind: AppFeedbackKind.error,
                      actionLabel: '重新连接',
                      onAction: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('任务中心'), findsOneWidget);
    expect(find.text('重新连接'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'dashboard state surfaces keep original stable height: $brightness',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(20),
                child: DashboardStatePanel(
                  title: '媒体库状态读取失败',
                  message: '请检查媒体库后重新检测。',
                  icon: Icons.error_outline_rounded,
                  kind: AppFeedbackKind.error,
                  actionLabel: '重新检测',
                ),
              ),
            ),
          ),
        );

        expect(
          tester.getSize(find.byType(DashboardStatePanel)).height,
          greaterThanOrEqualTo(396),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
