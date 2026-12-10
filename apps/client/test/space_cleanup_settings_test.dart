import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/health/application/maintenance_task_providers.dart';
import 'package:reelnest/features/health/application/space_cleanup_providers.dart';
import 'package:reelnest/features/health/presentation/space_cleanup_settings.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

void main() {
  testWidgets('one-click cleanup runs directly and presents its summary', (
    tester,
  ) async {
    final completion = Completer<String>();
    var calls = 0;
    Future<String> cleanup({String? retryTaskId}) {
      calls += 1;
      expect(retryTaskId, isNull);
      return completion.future;
    }

    await _pump(
      tester,
      action: cleanup,
      state: const LibraryMaintenanceState(),
    );
    expect(find.text('空间整理'), findsOneWidget);
    expect(find.text('一键清理'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);

    await tester.tap(find.byKey(const ValueKey('space-cleanup-action')));
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('正在整理缓存和任务历史…'), findsOneWidget);
    expect(
      tester
          .widget<SourceSheetButton>(
            find.byKey(const ValueKey('space-cleanup-action')),
          )
          .onPressed,
      isNull,
    );

    completion.complete('清理 3 条缓存记录，整理 5 条任务历史。');
    await tester.pumpAndSettle();
    expect(find.text('清理 3 条缓存记录，整理 5 条任务历史。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an active cleanup disables the setting action at large text', (
    tester,
  ) async {
    var calls = 0;
    await _pump(
      tester,
      width: 300,
      textScaler: const TextScaler.linear(2),
      action: ({String? retryTaskId}) async {
        calls += 1;
        return '不应运行';
      },
      state: LibraryMaintenanceState(
        tasks: [
          LibraryMaintenanceTask(
            id: 'cleanup-running',
            kind: LibraryMaintenanceKind.spaceCleanup,
            startedAt: DateTime.utc(2026, 11, 16),
            detail: '正在整理缓存和任务历史',
          ),
        ],
      ),
    );

    expect(find.text('正在整理缓存和任务历史…'), findsOneWidget);
    final action = tester.widget<SourceSheetButton>(
      find.byKey(const ValueKey('space-cleanup-action')),
    );
    expect(action.onPressed, isNull);
    expect(calls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('cleanup surfaces the shared source failure message', (
    tester,
  ) async {
    await _pump(
      tester,
      action: ({String? retryTaskId}) async {
        throw const SourceFailure('缓存目录不可写，请检查权限。');
      },
      state: const LibraryMaintenanceState(),
    );

    await tester.tap(find.byKey(const ValueKey('space-cleanup-action')));
    await tester.pumpAndSettle();
    expect(find.text('缓存目录不可写，请检查权限。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pump(
  WidgetTester tester, {
  required Future<String> Function({String? retryTaskId}) action,
  required LibraryMaintenanceState state,
  double width = 640,
  TextScaler textScaler = TextScaler.noScaling,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        spaceCleanupActionProvider.overrideWithValue(action),
        libraryMaintenanceStateProvider.overrideWith(
          (_) => Stream.value(state),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: MediaQuery(
          data: MediaQueryData(textScaler: textScaler),
          child: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: width,
                child: const SpaceCleanupSettings(),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}
