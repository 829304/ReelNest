import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/shell/desktop_shell.dart';
import 'package:reelnest/shell/mobile_shell.dart';
import 'package:reelnest/shell/sidebar_components.dart';
import 'package:reelnest/shell/sidebar_status_card.dart';

import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/online_subtitle_providers.dart';
import 'package:reelnest/features/playback/application/transient_playback_providers.dart';
import 'package:reelnest/features/home/application/home_runtime_providers.dart';
import 'package:reelnest/features/home/domain/home_runtime.dart';
import 'package:reelnest/features/metadata/application/tmdb_providers.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/settings/presentation/settings_page.dart';
import 'package:reelnest/ui/theme/design_tokens.dart';

import 'support/fake_online_subtitle_settings.dart';
import 'support/fake_tmdb_settings.dart';
import 'support/memory_credential_store.dart';
import 'support/test_database.dart';

void main() {
  testWidgets('production router excludes archived server routes', (_) async {
    final router = createRouter();
    addTearDown(router.dispose);
    bool matches(String path) =>
        !router.configuration.findMatch(Uri.parse(path)).isError;
    expect(matches('/sources'), isTrue);
    expect(matches('/servers'), isFalse);
    expect(matches('/servers/library'), isFalse);
    expect(matches('/servers/library/category/movie'), isFalse);
    expect(matches('/servers/library/category/movie/item/42'), isFalse);
  });

  Finder settingsPageScroll() => find
      .descendant(
        of: find.byType(SettingsPage),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      )
      .first;

  Future<void> start(
    WidgetTester tester,
    Size size, {
    String? startupVideoPath,
    TransientPlaybackLauncher? launcher,
    bool enableOnboarding = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = memorySources();
    addTearDown(repository.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(repository),
          onlineSubtitleSettingsRepositoryProvider.overrideWithValue(
            FakeOnlineSubtitleSettingsRepository(
              PlayerPreferencesRepository(repository.database),
            ),
          ),
          tmdbSettingsRepositoryProvider.overrideWithValue(
            FakeTmdbSettingsRepository(repository.database),
          ),
          embyCredentialStoresProvider.overrideWithValue(
            (_) => MemoryCredentialStore(),
          ),
          sourcesProvider.overrideWith((ref) async => <MediaSource>[]),
          if (launcher != null)
            transientPlaybackLauncherProvider.overrideWithValue(launcher),
        ],
        child: ReelNestApp(
          startupVideoPath: startupVideoPath,
          enableOnboarding: enableOnboarding,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a startup video opens once even on first run and resize', (
    tester,
  ) async {
    const path = r'C:\测试视频\中文 文件.MP4';
    final launcher = _StartupVideoLauncher();
    await start(
      tester,
      const Size(1280, 800),
      launcher: launcher,
      startupVideoPath: path,
      enableOnboarding: true,
    );
    expect(find.text('你好，欢迎使用 ReelNest'), findsOneWidget);
    expect(launcher.paths, [path]);

    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpAndSettle();
    expect(launcher.paths, [path]);
  });

  testWidgets('startup file failures appear in the main window', (
    tester,
  ) async {
    final launcher = _StartupVideoLauncher(fail: true);
    await start(
      tester,
      const Size(1280, 800),
      launcher: launcher,
      startupVideoPath: 'missing.mp4',
    );
    expect(launcher.paths, ['missing.mp4']);
    expect(find.text('视频文件不存在，或所选项目不是文件。'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('only Windows releases the text input client on focus loss', (
    tester,
  ) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TextField(focusNode: focusNode)),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);

    releaseWindowsTextInputOnFocusLoss(AppLifecycleState.inactive);
    await tester.pump();

    expect(focusNode.hasFocus, Platform.isWindows ? isFalse : isTrue);
  });

  testWidgets(
    'desktop navigation retains route when resized',
    (tester) async {
      await start(tester, const Size(1280, 800));
      expect(find.byType(DesktopShell), findsOneWidget);
      expect(find.byType(AppSidebarSectionHeader), findsNWidgets(2));
      expect(
        tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,
        DesignTokens.sidebarIdealWidth,
      );
      await tester.drag(
        find.byKey(const ValueKey('desktop-sidebar-resizer')),
        const Offset(100, 0),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,
        DesignTokens.sidebarMaxWidth,
      );
      await tester.drag(
        find.byKey(const ValueKey('desktop-sidebar-resizer')),
        const Offset(-100, 0),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,
        DesignTokens.sidebarMinWidth,
      );
      await tester.tap(find.text('前往媒体源添加'));
      await tester.pumpAndSettle();
      expect(find.text('媒体源待添加'), findsOneWidget);

      tester.view.physicalSize = const Size(1088, 720);
      await tester.pumpAndSettle();
      expect(find.byType(DesktopShell), findsOneWidget);
      expect(find.byType(MobileShell), findsNothing);
      expect(find.text('媒体源待添加'), findsOneWidget);
      expect(
        tester.widget<DesktopShell>(find.byType(DesktopShell)).selectedIndex,
        1,
      );
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'desktop sidebar collapse preserves route and restores the original width',
    (tester) async {
      await start(tester, const Size(1088, 720));
      await tester.tap(find.text('前往媒体源添加'));
      await tester.pumpAndSettle();
      expect(find.text('媒体源待添加'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sidebar-toggle-hide')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('desktop-sidebar')), findsNothing);
      expect(find.byKey(const ValueKey('sidebar-toggle-show')), findsOneWidget);
      expect(find.text('媒体源待添加'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('sidebar-toggle-show')));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const ValueKey('desktop-sidebar'))).width,
        DesignTokens.sidebarIdealWidth,
      );
      expect(find.text('媒体源待添加'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets('sidebar rows support arrows activation and keyboard menu', (
    tester,
  ) async {
    var activated = '';
    Offset? menuPosition;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: DesignTokens.sidebarIdealWidth,
            child: AppSidebarHoverRegion(
              child: FocusTraversalGroup(
                policy: ReadingOrderTraversalPolicy(),
                child: Column(
                  children: [
                    AppSidebarRow(
                      key: const ValueKey('keyboard-row-a'),
                      label: '第一项',
                      leading: const Icon(Icons.home_outlined),
                      autofocus: true,
                      onTap: () => activated = 'a',
                    ),
                    AppSidebarRow(
                      key: const ValueKey('keyboard-row-b'),
                      label: '第二项',
                      leading: const Icon(Icons.video_library_outlined),
                      onTap: () => activated = 'b',
                      onContextMenu: (position) => menuPosition = position,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(activated, 'b');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(menuPosition, isNotNull);
    expect(menuPosition!.dx, greaterThan(0));
    expect(menuPosition!.dy, greaterThan(0));

    menuPosition = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    expect(menuPosition, isNotNull);
  });

  testWidgets('sidebar row transitions honor Reduce Motion', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Scaffold(
            body: SizedBox(
              width: DesignTokens.sidebarIdealWidth,
              child: AppSidebarHoverRegion(
                child: AppSidebarRow(
                  key: const ValueKey('reduced-motion-row'),
                  label: '无动画导航项',
                  leading: const Icon(Icons.home_outlined),
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      tester.getCenter(find.byKey(const ValueKey('reduced-motion-row'))),
    );
    await tester.pump();

    final surfaces = tester.widgetList<AnimatedContainer>(
      find.descendant(
        of: find.byKey(const ValueKey('reduced-motion-row')),
        matching: find.byType(AnimatedContainer),
      ),
    );
    expect(surfaces, isNotEmpty);
    expect(
      surfaces.every((surface) => surface.duration == Duration.zero),
      isTrue,
    );
  });

  testWidgets(
    'desktop sidebar stays stable at 200 percent text and high DPI',
    (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(2176, 1440);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = memorySources();
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(repository),
            onlineSubtitleSettingsRepositoryProvider.overrideWithValue(
              FakeOnlineSubtitleSettingsRepository(
                PlayerPreferencesRepository(repository.database),
              ),
            ),
            tmdbSettingsRepositoryProvider.overrideWithValue(
              FakeTmdbSettingsRepository(repository.database),
            ),
            embyCredentialStoresProvider.overrideWithValue(
              (_) => MemoryCredentialStore(),
            ),
            sourcesProvider.overrideWith((ref) async => <MediaSource>[]),
          ],
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: const ReelNestApp(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DesktopShell), findsOneWidget);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('sidebar-status-content-frame')))
            .height,
        80,
      );
      await tester.tap(find.byKey(const ValueKey('nav-设置')));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('settings-section-appearance')))
            .width,
        lessThanOrEqualTo(860),
      );
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'desktop sidebar keeps the original source status card at the bottom',
    (tester) async {
      await start(tester, const Size(1280, 800));

      expect(find.byType(SidebarStatusCard), findsOneWidget);
      expect(find.byKey(const ValueKey('sidebar-status-card')), findsOneWidget);
      expect(find.text('0 个媒体源'), findsOneWidget);
      expect(find.text('全部在线 · 刚刚'), findsOneWidget);

      final sidebar = tester.getRect(
        find.byKey(const ValueKey('desktop-sidebar')),
      );
      final card = tester.getRect(
        find.byKey(const ValueKey('sidebar-status-card')),
      );
      expect(card.left, greaterThan(sidebar.left));
      expect(card.right, lessThan(sidebar.right));
      expect(sidebar.bottom - card.bottom, closeTo(14, .1));

      await tester.tap(
        find.byKey(const ValueKey('sidebar-status-card-action')),
      );
      await tester.pumpAndSettle();
      expect(find.text('媒体源待添加'), findsOneWidget);
      expect(
        tester.widget<DesktopShell>(find.byType(DesktopShell)).selectedIndex,
        1,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets('sidebar status card reports the complete source count', (
    tester,
  ) async {
    final now = DateTime(2026, 10, 27);
    final sources = List.generate(
      6,
      (index) => MediaSource(
        id: 'source-$index',
        kind: MediaSourceKind.localFolder,
        name: '来源 $index',
        location: 'C:/media/$index',
        createdAt: now,
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sidebarSourcesProvider.overrideWith((ref) async => sources),
          homeRuntimeTasksProvider.overrideWithValue(const []),
          homeRuntimeHealthProvider.overrideWithValue(
            const HomeRuntimeHealth(),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomLeft,
              child: SizedBox(width: 252, child: SidebarStatusCard()),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('6 个媒体源'), findsOneWidget);
    expect(find.text('全部在线 · 刚刚'), findsOneWidget);
  });

  testWidgets(
    'settings reveals focused tab without activating it on resize',
    (tester) async {
      await start(tester, const Size(1280, 800));
      await tester.tap(find.byKey(const ValueKey('nav-设置')));
      await tester.pumpAndSettle();
      final last = find.byKey(const ValueKey('settings-tab-关于'));
      final focus = tester.widget<TextButton>(last).focusNode!;
      focus.requestFocus();
      await tester.pumpAndSettle();
      for (final width in [780.0, 660.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
        expect(focus.hasFocus, isTrue);
        expect(last.hitTestable(), findsOneWidget);
        expect(
          find.byKey(const ValueKey('settings-section-appearance')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'desktop settings switch categories and retain route state',
    (tester) async {
      await start(tester, const Size(1280, 800));
      await tester.tap(find.byKey(const ValueKey('nav-设置')));
      await tester.pumpAndSettle();

      final page = find.byType(SettingsPage);
      final header = find.descendant(of: page, matching: find.text('设置'));
      final appearance = find.byKey(
        const ValueKey('settings-section-appearance'),
      );
      expect(header, findsOneWidget);
      expect(appearance, findsOneWidget);
      expect(tester.getSize(appearance).width, lessThanOrEqualTo(860));
      await tester.tap(find.byKey(const ValueKey('settings-tab-字幕')));
      await tester.pumpAndSettle();
      expect(appearance, findsNothing);
      final headerTop = tester.getTopLeft(header).dy;
      final scrollable = find
          .descendant(
            of: find.byKey(const PageStorageKey("settings-字幕")),
            matching: find.byType(Scrollable),
          )
          .first;
      final subtitleLanguage = find.byKey(
        const ValueKey('online-subtitle-language'),
      );
      await tester.scrollUntilVisible(
        subtitleLanguage,
        420,
        scrollable: scrollable,
      );
      await tester.pumpAndSettle();
      await tester.tap(subtitleLanguage);
      // Focusing EditableText animates the caret into view. Measure the settled
      // position so route restoration is compared against what the user saw.
      await tester.pumpAndSettle();
      final settingFocus = tester.widget<TextField>(subtitleLanguage).focusNode;
      expect(settingFocus?.hasFocus, isTrue);

      final offset = tester.state<ScrollableState>(scrollable).position.pixels;

      expect(tester.getTopLeft(header).dy, closeTo(headerTop, .1));

      await tester.tap(find.byKey(const ValueKey('nav-首页')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-设置')));
      await tester.pumpAndSettle();

      expect(
        tester.state<ScrollableState>(scrollable).position.pixels,
        closeTo(offset, .1),
      );
      expect(settingFocus?.hasFocus, isTrue);
      Future<void> selectTab(String name) async {
        final tab = find.byKey(ValueKey('settings-tab-$name'));
        await tester.ensureVisible(tab);
        await tester.tap(tab);
        await tester.pumpAndSettle();
      }

      await selectTab('媒体库');
      final list = find
          .descendant(
            of: find.byKey(const PageStorageKey('settings-媒体库')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.drag(list, const Offset(0, -450));
      await tester.pumpAndSettle();
      final position = tester.state<ScrollableState>(list).position.pixels;
      expect(position, greaterThan(0));
      await selectTab('外观');
      await selectTab('媒体库');
      expect(
        tester.state<ScrollableState>(list).position.pixels,
        closeTo(position, .1),
      );

      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'wide mobile template does not select desktop navigation by width',
    (tester) async {
      await start(tester, const Size(1280, 800));
      expect(find.byType(MobileShell), findsOneWidget);
      expect(find.byType(DesktopShell), findsNothing);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'sidebar real mouse hover/click/exit has no stale fills $brightness',
      (tester) async {
        var taps = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            home: Scaffold(
              body: SizedBox(
                width: DesignTokens.sidebarIdealWidth,
                child: AppSidebarHoverRegion(
                  child: Column(
                    children: [
                      for (var index = 0; index < 3; index++)
                        AppSidebarRow(
                          key: ValueKey('row-$index'),
                          label: ['国产剧', '外语电影', '动画电影'][index],
                          leading: const Icon(Icons.video_library_outlined),
                          selected: index == 0,
                          onTap: () => taps++,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        BoxDecoration background(int index) =>
            tester
                    .widget<Container>(
                      find
                          .descendant(
                            of: find.byKey(ValueKey('row-$index')),
                            matching: find.byType(Container),
                          )
                          .first,
                    )
                    .decoration!
                as BoxDecoration;
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: const Offset(700, 550));
        addTearDown(mouse.removePointer);
        final first = tester.getCenter(find.byKey(const ValueKey('row-1')));
        final second = tester.getCenter(find.byKey(const ValueKey('row-2')));
        await mouse.moveTo(first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final enteringAlpha = background(1).color!.a;
        expect(enteringAlpha, greaterThan(0));
        await tester.pumpAndSettle();
        final settledAlpha = background(1).color!.a;
        expect(enteringAlpha, lessThan(settledAlpha));
        // Selection remains visible while another row is hovered (SwiftUI).
        expect(background(0).gradient, isNotNull);
        expect(background(1).color, isNot(Colors.transparent));
        expect(background(2).color, Colors.transparent);
        await mouse.down(first);
        await tester.pump();
        await mouse.up();
        await tester.pumpAndSettle();
        expect(taps, 1);
        // Click does not manufacture a pointer exit; hover must survive.
        expect(background(1).color, isNot(Colors.transparent));
        await mouse.moveTo(const Offset(700, 550));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        final exitingAlpha = background(1).color!.a;
        expect(exitingAlpha, greaterThan(0));
        expect(exitingAlpha, lessThan(settledAlpha));
        await tester.pumpAndSettle();
        expect(background(1).color, Colors.transparent);
        await mouse.moveTo(first);
        await tester.pumpAndSettle();
        for (var n = 0; n < 6; n++) {
          await mouse.moveTo(n.isEven ? second : first);
          await tester.pump(const Duration(milliseconds: 16));
          // Check the painted decoration during rapid movement, not only
          // the final state after every animation has settled.
          expect(background(n.isEven ? 1 : 2).color, Colors.transparent);
          expect(background(0).gradient, isNotNull);
        }
        await mouse.moveTo(second);
        await tester.pumpAndSettle();
        expect(background(1).color, Colors.transparent);
        expect(background(2).color, isNot(Colors.transparent));
        // Drag out while pressed, then release: no pressed/hover trail.
        await mouse.down(second);
        await tester.pump();
        await mouse.moveTo(const Offset(700, 550));
        await mouse.up();
        await tester.pumpAndSettle();
        expect(background(0).gradient, isNotNull);
        expect(background(1).color, Colors.transparent);
        expect(background(2).color, Colors.transparent);
        // Keyboard focus can outline a row, but never fill another gray pill.
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();
        expect(background(1).color, Colors.transparent);
        expect(background(2).color, Colors.transparent);
        expect(tester.takeException(), isNull);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }),
    );
  }

  testWidgets('mobile appearance changes survive navigation', (tester) async {
    Future<Finder> revealAppearance() async {
      final scrollable = settingsPageScroll();
      final selector = find.byKey(
        const ValueKey('settings-appearance-selector'),
      );
      for (var n = 0; n < 6 && selector.evaluate().isEmpty; n++) {
        await tester.drag(scrollable, const Offset(0, -420));
        await tester.pumpAndSettle();
      }
      expect(selector, findsOneWidget);
      await tester.ensureVisible(selector);
      await tester.pumpAndSettle();
      return selector;
    }

    await start(tester, const Size(390, 844));
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    var selector = await revealAppearance();
    await tester.tap(find.descendant(of: selector, matching: find.text('深色')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    selector = await revealAppearance();
    expect(tester.widget<SegmentedButton<ThemeMode>>(selector).selected, {
      ThemeMode.dark,
    });
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow screen supports enlarged text without overflow', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, const Size(320, 640));
    expect(find.text('媒体源待添加'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('跟随系统'),
      150,
      scrollable: settingsPageScroll(),
    );
    expect(find.text('跟随系统'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _StartupVideoLauncher implements TransientPlaybackLauncher {
  _StartupVideoLauncher({this.fail = false});

  final bool fail;
  final paths = <String>[];

  @override
  Future<void> openFile(String path, {Uint8List? securityBookmark}) async {
    paths.add(path);
    if (fail) throw const SourceFailure('视频文件不存在，或所选项目不是文件。');
  }

  @override
  Future<void> openStream(String value) async =>
      throw UnsupportedError('Unexpected stream');
}
