import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/onboarding/application/onboarding_controller.dart';
import 'package:reelnest/features/onboarding/presentation/onboarding_gate.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/ui/theme/app_theme.dart';

import 'support/test_database.dart';

void main() {
  void expectUndecoratedText(WidgetTester tester, String label) {
    final paragraph = tester.widget<RichText>(
      find.descendant(of: find.text(label), matching: find.byType(RichText)),
    );
    expect(
      paragraph.text.style?.decoration ?? TextDecoration.none,
      TextDecoration.none,
      reason: label,
    );
  }

  testWidgets('first run supports keyboard steps and persists completion', (
    tester,
  ) async {
    final database = memoryLibraryDatabase();
    final repository = SourceRepository(database: database, adapters: const {});
    final container = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });
    var addSource = 0;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: OnboardingGate(
            onAddSource: () => addSource++,
            child: const Scaffold(
              body: Center(
                child: Text('应用内容', key: ValueKey('application-content')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('onboarding-surface')), findsOneWidget);
    expect(find.text('你好，欢迎使用 ReelNest'), findsOneWidget);
    expectUndecoratedText(tester, '你好，欢迎使用 ReelNest');
    expectUndecoratedText(tester, '你的电影、剧集和动漫，从此有一个家。');
    expectUndecoratedText(tester, '本地来源只读取文件，不移动或改写视频');
    expect(find.text('应用内容'), findsOneWidget);
    expect(
      tester
          .widget<ExcludeFocus>(
            find.ancestor(
              of: find.byKey(const ValueKey('application-content')),
              matching: find.byType(ExcludeFocus),
            ),
          )
          .excluding,
      isTrue,
    );

    for (var step = 0; step < 4; step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(find.text('可以开始了'), findsOneWidget);
    expectUndecoratedText(tester, '可以开始了');
    expectUndecoratedText(tester, '现在添加媒体源');
    final writeHeld = Completer<void>();
    final releaseWrite = Completer<void>();
    final transaction = database.transaction(() async {
      writeHeld.complete();
      await releaseWrite.future;
    });
    await writeHeld.future;
    try {
      await tester.tap(find.byKey(const ValueKey('onboarding-add-source')));
      await tester.pump();
      expect(find.byKey(const ValueKey('onboarding-surface')), findsOneWidget);
      expect(addSource, 0);
    } finally {
      releaseWrite.complete();
      await transaction;
    }
    await tester.pumpAndSettle();

    expect(addSource, 1);
    expect(find.byKey(const ValueKey('onboarding-surface')), findsNothing);
    expect(container.read(onboardingProvider).requireValue, isTrue);
    container.invalidate(onboardingProvider);
    await container.read(onboardingProvider.future);
    expect(container.read(onboardingProvider).requireValue, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('onboarding fits dark minimum window at 200 percent text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(2176, 1440);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final database = memoryLibraryDatabase();
    final repository = SourceRepository(database: database, adapters: const {});
    final container = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(() async {
      container.dispose();
      await repository.close();
    });

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: OnboardingGate(
            onAddSource: () {},
            child: const Scaffold(body: SizedBox.expand()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final surface = tester.getRect(
      find.byKey(const ValueKey('onboarding-surface')),
    );
    expectUndecoratedText(tester, '你好，欢迎使用 ReelNest');
    expect(surface.left, greaterThanOrEqualTo(24));
    expect(surface.right, lessThanOrEqualTo(1064));
    expect(surface.top, greaterThanOrEqualTo(24));
    final scrollable = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -180),
    );
    await tester.pump();
    expect(
      tester.getRect(find.byKey(const ValueKey('onboarding-surface'))).bottom,
      lessThan(surface.bottom),
    );
    expect(tester.takeException(), isNull);
  });
}
