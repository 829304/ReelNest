import 'dart:async';
import 'dart:convert';

import 'package:go_router/go_router.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/api/emby/emby_client.dart';

import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/ui/theme/design_tokens.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/application/home_layout_provider.dart';
import 'package:reelnest/features/home/data/home_layout_repository.dart';
import 'package:reelnest/features/home/domain/home_layout.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/home/presentation/home_page.dart';
import 'package:reelnest/features/home/presentation/home_collection_page.dart';
import 'package:reelnest/features/home/presentation/widgets/home_video_card.dart';
import 'package:reelnest/features/home/presentation/widgets/home_hero.dart';
import 'package:reelnest/features/home/presentation/widgets/home_search_results.dart';
import 'package:reelnest/features/home/presentation/widgets/home_layout_editor.dart';
import 'package:reelnest/features/library/data/video_preferences_repository.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/application/emby_library_providers.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/sources/presentation/local_media_detail_page.dart';

import 'support/test_database.dart';

class _Launcher implements PlaybackLauncher {
  final opened = <MediaIdentity>[];
  @override
  Future<void> open(MediaIdentity id) async {
    opened.add(id);
  }
}

class _SlowSource extends HomeRepository {
  _SlowSource(super.sources, this.slow);
  final String slow;
  @override
  Future<HomeStats> stats(String id, double threshold) =>
      id == slow ? Completer<HomeStats>().future : super.stats(id, threshold);
  @override
  Future<HomeVideoPage> page(
    String id,
    HomeCollection collection, {
    int offset = 0,
    int limit = 36,
    double threshold = .9,
  }) => id == slow
      ? Completer<HomeVideoPage>().future
      : super.page(
          id,
          collection,
          offset: offset,
          limit: limit,
          threshold: threshold,
        );
}

class _CountingHome extends HomeRepository {
  _CountingHome(super.sources);
  int queries = 0;
  String? failingSource;
  bool failNextPage = false;
  final statsReads = <String, int>{};
  final laterPages = <HomeQuery>[];
  @override
  Future<HomeStats> stats(String sourceId, double threshold) {
    queries++;
    statsReads.update(sourceId, (count) => count + 1, ifAbsent: () => 1);
    if (sourceId == failingSource) {
      return Future.error(const SourceFailure('暂时离线'));
    }
    return super.stats(sourceId, threshold);
  }

  @override
  Future<HomeVideoPage> page(
    String sourceId,
    HomeCollection collection, {
    int offset = 0,
    int limit = 36,
    double threshold = .9,
  }) {
    queries++;
    if (offset > 0) {
      laterPages.add((
        sourceId: sourceId,
        collection: collection,
        offset: offset,
      ));
      if (failNextPage) return Future.error(const SourceFailure('分页失败'));
    }
    return super.page(
      sourceId,
      collection,
      offset: offset,
      limit: limit,
      threshold: threshold,
    );
  }

  @override
  Future<List<HomeVideo>> recommendationCandidates(String sourceId) {
    queries++;
    return super.recommendationCandidates(sourceId);
  }
}

class _FailingLayout extends HomeLayoutRepository {
  _FailingLayout(super.database);
  bool fail = true;
  @override
  Future<void> save(HomeLayout layout) async {
    if (fail) throw StateError('test disk full');
    await super.save(layout);
  }
}

void main() {
  late SourceRepository sources;
  late MediaSource local;
  setUp(() async {
    sources = memorySources();
    local = await sources.add(
      kind: MediaSourceKind.emby,
      name: '本地电影',
      location: 'emby://fixture/local',
    );
    await sources.database.customStatement(
      "UPDATE sources SET kind='localFolder',last_scan=1 WHERE id=?",
      [local.id],
    );
    local = await sources.source(local.id, includeCounts: false);
  });
  tearDown(() => sources.close());
  Future<void> seed(
    String id, {
    bool series = false,
    bool played = false,
    bool favorite = false,
  }) async {
    await sources.database.customStatement(
      '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,is_series)
      VALUES (?,?,?,?,0,1000,'video',?)''',
      [local.id, id, id, series ? 'tvShow' : 'movie', series ? 1 : 0],
    );
    await sources.database.customStatement(
      'INSERT INTO media_library_preferences VALUES (?,?,1,4,1000)',
      [local.id, id],
    );
    if (played) {
      await sources.database.customStatement(
        'INSERT INTO playback_states VALUES (?,?,20000,100000,0,2000)',
        [local.id, id],
      );
    }
    if (favorite) {
      await VideoPreferencesRepository(sources)
          .setLocalFavorite((sourceId: local.id, localId: id), true);
    }
  }

  Future<void> settle(WidgetTester tester) async {
    // Local file status uses actual asynchronous filesystem I/O.
    for (var n = 0; n < 4; n++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pumpAndSettle();
  }

  Future<void> pump(
    WidgetTester tester, {
    HomeRepository? home,
    _Launcher? launcher,
    GlobalKey? preview,
    HomeLayoutRepository? layoutRepository,
    Size size = const Size(1280, 900),
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = createRouter();
    addTearDown(router.dispose);
    if (preview != null && Platform.isWindows) {
      await tester.runAsync(() async {
        final fonts = {
          'HomePreview': 'C:/Windows/Fonts/msyh.ttc',
          'MaterialIcons': 'C:/Users/hzx/development/fvm/versions/3.47.6/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
        };
        for (final entry in fonts.entries) {
          if (!await File(entry.value).exists()) continue;
          final loader = FontLoader(entry.key);
          loader.addFont(
            File(entry.value)
                .readAsBytes()
                .then((bytes) => ByteData.sublistView(bytes)),
          );
          await loader.load();
        }
      });
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          if (home != null) homeRepositoryProvider.overrideWithValue(home),
          if (layoutRepository != null)
            homeLayoutRepositoryProvider.overrideWithValue(layoutRepository),
          if (launcher != null)
            playbackLauncherProvider.overrideWithValue(launcher),
          embyVideoSnapshotProvider.overrideWith(
            (ref, id) =>
                throw StateError('home must not subscribe to full snapshots'),
          ),
        ],
        child: RepaintBoundary(
          key: preview,
          child: MaterialApp.router(
            routerConfig: router,
            theme: ThemeData(
              brightness: brightness,
              fontFamily: preview == null ? null : 'HomePreview',
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('hero respects keyboard focus and horizontal scroll direction', (
    tester,
  ) async {
    for (var i = 0; i < 4; i++) {
      await seed('推荐影片$i');
    }
    await pump(tester);
    final hero = find.byType(HomeHero);
    final slides = tester.widget<HomeHero>(hero).board.hero;
    Finder title(int index) =>
        find.byKey(ValueKey('home-hero-title-${slides[index].item.identity}'));
    Focus.of(tester.element(find.text('立即播放'))).requestFocus();
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(title(0), findsOneWidget);
    expect(find.byTooltip('下一项推荐'), findsOneWidget);
    Future<void> scroll(Offset delta) async {
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(hero),
          scrollDelta: delta,
        ),
      );
      await tester.pumpAndSettle();
    }

    await scroll(const Offset(25, 2));
    expect(title(0), findsOneWidget);
    await tester.sendEventToBinding(
      PointerScrollInertiaCancelEvent(position: tester.getCenter(hero)),
    );
    await scroll(const Offset(20, 1));
    expect(title(0), findsOneWidget);
    await scroll(const Offset(25, 2));
    expect(title(1), findsOneWidget);
    final dot = find.byKey(const ValueKey('home-hero-dot-1'));
    expect(
      tester.getSemantics(dot),
      isSemantics(label: '推荐 2', isSelected: true, isButton: true),
    );
    await scroll(const Offset(0, 100));
    expect(title(1), findsOneWidget);
    final overview = tester.widget<CustomScrollView>(
      find.byKey(const PageStorageKey('home-overview')),
    );
    expect(overview.controller!.offset, greaterThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('trackpad pans the carousel without moving the page', (
    tester,
  ) async {
    await seed('第一部');
    await seed('第二部');
    await pump(tester);
    final hero = find.byType(HomeHero);
    final next = tester.widget<HomeHero>(hero).board.hero[1];
    final center = tester.getCenter(hero);
    final trackpad = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    await trackpad.panZoomStart(center);
    await trackpad.panZoomUpdate(center, pan: const Offset(-28, 1));
    await trackpad.panZoomUpdate(center, pan: const Offset(-96, 2));
    await trackpad.panZoomEnd();
    await tester.pumpAndSettle();
    expect(
      find.byKey(ValueKey('home-hero-title-${next.item.identity}')),
      findsOneWidget,
    );
    final overview = tester.widget<CustomScrollView>(
      find.byKey(const PageStorageKey('home-overview')),
    );
    expect(overview.controller!.offset, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'desktop search keeps focus and composition across fractional DPI and stacked layout',
    (tester) async {
      await seed('电影');
      await pump(tester);
      final finder = find.byKey(const ValueKey('home-search-field'));
      await tester.tap(finder);
      await tester.pump();
      final field = tester.widget<TextField>(finder);
      const edit = TextEditingValue(
        text: 'xing',
        selection: TextSelection.collapsed(offset: 4),
        composing: TextRange(start: 0, end: 4),
      );
      field.controller!.value = edit;
      tester.view.devicePixelRatio = 1.25;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final width in [750.0, 3200.0, 750.0]) {
        tester.view.physicalSize = Size(width, 1125);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final resized = tester.widget<TextField>(finder);
        expect(resized.focusNode!.hasFocus, isTrue);
        expect(resized.controller!.value, edit);
        final rect = tester.getRect(finder);
        expect(rect.width, greaterThan(100));
        final menu = tester.getRect(
          find.byKey(const ValueKey('home-source-menu')),
        );
        if (width == 750) expect(rect.top, greaterThanOrEqualTo(menu.bottom));
        expect(find.byTooltip('清空全局搜索').hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets('home fits 200 percent text after desktop resize', (
    tester,
  ) async {
    await seed('宽屏电影', favorite: true);
    await pump(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(1088, 720);
    await settle(tester);
    await tester.ensureVisible(find.text('立即播放', skipOffstage: false));
    await settle(tester);
    expect(find.text('立即播放').hitTestable(), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('home-runtime-score'), skipOffstage: false),
    );
    await settle(tester);
    expect(find.text('运行状态'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'reduced motion uses an immediate page jump on the favorites strip',
    (tester) async {
      for (var i = 0; i < 12; i++) {
        await seed('收藏影片 $i', favorite: true);
      }
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pump(tester);
      final favorites = find.byKey(
        const ValueKey(HomeCollection.favorites),
        skipOffstage: false,
      );
      await tester.ensureVisible(favorites);
      await settle(tester);
      final strip = find.descendant(
        of: favorites,
        matching: find.byType(Scrollable),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer();
      await mouse.moveTo(tester.getCenter(strip));
      await tester.pump();
      await tester.tap(
        find.descendant(of: favorites, matching: find.byTooltip('下一页')),
      );
      await tester.pump();
      expect(
        tester.state<ScrollableState>(strip).position.pixels,
        greaterThan(0),
      );
      expect(tester.takeException(), isNull);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'homepage editing reorders by mouse without requerying or disposing strips',
    (tester) async {
      for (var i = 0; i < 20; i++) {
        await seed('收藏影片 $i', favorite: true);
      }
      final counting = _CountingHome(sources);
      final launcher = _Launcher();
      await pump(tester, home: counting, launcher: launcher);
      final favorites = find.byKey(
        const ValueKey(HomeCollection.favorites),
        skipOffstage: false,
      );
      await tester.ensureVisible(favorites);
      await settle(tester);
      final rowState = tester.state(favorites);
      bool canFocusMore() => Focus.of(
        tester.element(
          find.descendant(of: favorites, matching: find.text('查看全部 ›')),
        ),
      ).canRequestFocus;
      expect(canFocusMore(), isTrue);
      final horizontal = find.descendant(
        of: favorites,
        matching: find.byType(Scrollable),
      );
      await tester.drag(horizontal, const Offset(-300, 0));
      await settle(tester);
      final horizontalState = tester.state<ScrollableState>(horizontal);
      final offset = horizontalState.position.pixels;
      expect(offset, greaterThan(0));
      expect(find.byType(LocalMediaDetailPage), findsNothing);
      final queries = counting.queries;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-edit')),
        400,
        scrollable: find
            .descendant(
              of: find.byType(HomePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('home-edit'))),
        alignment: .5,
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('home-edit')));
      await settle(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      final controller = container.read(homeLayoutProvider.notifier);
      expect(canFocusMore(), isFalse);
      controller.move(HomeModule.favorites, HomeModule.stats);
      await settle(tester);
      expect(tester.state(favorites), same(rowState));
      expect(horizontalState.position.pixels, offset);
      Finder module(HomeModule module) => find.byWidgetPredicate(
        (widget) => widget is HomeEditableModule && widget.module == module,
        skipOffstage: false,
      );
      await tester.ensureVisible(module(HomeModule.favorites));
      await settle(tester);
      final start = tester.getCenter(module(HomeModule.stats));
      final target = tester.getCenter(module(HomeModule.favorites));
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.mouse,
      );
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 80));
      await gesture.moveTo(target);
      await tester.pump(const Duration(milliseconds: 80));
      await gesture.up();
      await settle(tester);
      final layout = container.read(homeLayoutProvider).layout;
      expect(
        layout.order.indexOf(HomeModule.stats),
        lessThan(layout.order.indexOf(HomeModule.favorites)),
      );
      expect(tester.state(favorites), same(rowState));
      expect(horizontalState.position.pixels, offset);
      expect(counting.queries, queries);
      expect(launcher.opened, isEmpty);
      expect(tester.takeException(), isNull);

      // Removing is the original right-click action, rather than a new inline X.
      await tester.ensureVisible(module(HomeModule.favorites));
      await settle(tester);
      await tester.tapAt(
        tester.getCenter(module(HomeModule.favorites)),
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除收藏'));
      await settle(tester);
      expect(favorites, findsNothing);
      await tester.tap(find.byKey(const ValueKey('home-layout-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home-add-favorites')));
      await settle(tester);
      expect(
        container.read(homeLayoutProvider).layout.order.last,
        HomeModule.favorites,
      );
      await tester.ensureVisible(favorites);
      await settle(tester);
      expect(
        tester
            .state<ScrollableState>(
              find.descendant(of: favorites, matching: find.byType(Scrollable)),
            )
            .position
            .pixels,
        offset,
      );
      expect(counting.queries, queries);
      await tester.tap(find.byKey(const ValueKey('home-layout-done')));
      await settle(tester);
      expect(find.byType(HomeLayoutEditorDock), findsNothing);
      expect(canFocusMore(), isTrue);
      expect(launcher.opened, isEmpty);
      final saved = await HomeLayoutRepository(sources.database).load();
      expect(saved.order.last, HomeModule.favorites);
      await tester.pumpWidget(const SizedBox.shrink());
      await pump(tester, home: counting);
      final restarted = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      expect(restarted.read(homeLayoutProvider).layout.sameAs(saved), true);
      expect(restarted.read(homeLayoutProvider).editing, false);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'layout save failure keeps editor and draft; retry and reset save without touching videos',
    (tester) async {
      await seed('保留影片');
      final repository = _FailingLayout(sources.database);
      await pump(tester, layoutRepository: repository);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-edit')),
        400,
        scrollable: find
            .descendant(
              of: find.byType(HomePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const ValueKey('home-edit')));
      await settle(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomePage)),
      );
      container.read(homeLayoutProvider.notifier).hide(HomeModule.hero);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('home-layout-done')));
      await settle(tester);
      expect(find.byType(HomeLayoutEditorDock), findsOneWidget);
      expect(find.text('首页布局保存失败，当前调整已保留，请重试。'), findsOneWidget);
      expect(find.byType(HomeHero), findsNothing);
      repository.fail = false;
      await tester.tap(find.text('重试'));
      await settle(tester);
      expect((await repository.load()).hidden, {HomeModule.hero});
      expect(find.text('首页布局保存失败，当前调整已保留，请重试。'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('home-layout-reset')));
      await settle(tester);
      expect(find.byType(HomeHero), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-layout-done')));
      await settle(tester);
      expect((await repository.load()).canReset, false);
      expect(
        (await sources.browse(local.id, topLevelOnly: true)).items.single.title,
        '保留影片',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'edit dock follows overview/search and add popover exposes no deferred modules',
    (tester) async {
      await seed('影片');
      await pump(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-edit')),
        400,
        scrollable: find
            .descendant(
              of: find.byType(HomePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const ValueKey('home-edit')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('home-layout-add')));
      await tester.pumpAndSettle();
      expect(find.text('所有组件均已添加'), findsOneWidget);
      expect(find.text('音乐推荐'), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('home-search-field'));
      await tester.sendEventToBinding(
        PointerScrollEvent(
          position: tester.getCenter(find.byType(HomePage)),
          scrollDelta: const Offset(0, -3000),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(search, '影片');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump(const Duration(milliseconds: 180));
      await settle(tester);
      expect(find.byType(HomeLayoutEditorDock), findsNothing);
      await tester.enterText(search, '');
      await tester.pump(const Duration(milliseconds: 180));
      await settle(tester);
      expect(find.byType(HomeLayoutEditorDock), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'home editor dock and add panel fit minimum desktop $brightness',
      (tester) async {
        await seed('布局预览影片');
        final preview = GlobalKey();
        await pump(
          tester,
          preview: preview,
          size: const Size(1088, 720),
          brightness: brightness,
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('home-edit')),
          400,
          scrollable: find
              .descendant(
                of: find.byType(HomePage),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await settle(tester);
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey('home-edit'))),
          alignment: .5,
        );
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('home-edit')));
        await settle(tester);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(HomePage)),
        );
        container.read(homeLayoutProvider.notifier).hide(HomeModule.stats);
        container.read(homeLayoutProvider.notifier).hide(HomeModule.highRated);
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('home-layout-add')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-add-stats')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('home-add-highRated')),
          findsOneWidget,
        );
        expect(
          tester
              .getBottomRight(find.byKey(const ValueKey('home-add-highRated')))
              .dy,
          lessThan(
            tester.getTopLeft(find.byKey(const ValueKey('home-layout-add'))).dy,
          ),
        );
        expect(tester.takeException(), isNull);
        if (Theme.of(tester.element(find.byType(HomePage))).platform ==
            TargetPlatform.windows) {
          await tester.runAsync(() async {
            final boundary =
                preview.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 1);
            try {
              final bytes = await image.toByteData(format: ImageByteFormat.png);
              await Directory('build/home-layout').create(recursive: true);
              await File(
                'build/home-layout/editor-${brightness == Brightness.dark ? 'dark' : 'light'}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
            } finally {
              image.dispose();
            }
          });
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('home-layout-reset')));
        await settle(tester);
        await tester.tap(find.byKey(const ValueKey('home-layout-done')));
        await settle(tester);
        expect(find.byType(HomeLayoutEditorDock), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }),
    );
  }

  testWidgets('hidden collection defers pagination and resumes at its offset', (
    tester,
  ) async {
    for (var i = 0; i < 40; i++) {
      await seed('影片$i', favorite: true);
    }
    final counting = _CountingHome(sources);
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          homeRepositoryProvider.overrideWithValue(counting),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: visible,
              builder: (_, enabled, child) =>
                  TickerMode(enabled: enabled, child: child!),
              child: const HomeCollectionPage(
                collection: HomeCollection.favorites,
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    visible.value = false;
    await tester.pump();
    final bottom = scroll.position.maxScrollExtent;
    expect(bottom, greaterThan(0));
    scroll.jumpTo(bottom);
    await settle(tester);
    expect(counting.laterPages, isEmpty);
    visible.value = true;
    await settle(tester);
    expect(counting.laterPages.single.offset, 36);
    expect(scroll.offset, bottom);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dragging near viewport edge scrolls and release stops it', (
    tester,
  ) async {
    for (var i = 0; i < 20; i++) {
      await seed('影片$i', favorite: true);
    }
    await pump(tester);
    final homeScroll = find
        .descendant(
          of: find.byType(HomePage),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home-edit')),
      400,
      scrollable: homeScroll,
    );
    await tester.tap(find.byKey(const ValueKey('home-edit')));
    await settle(tester);
    final stats = find.byWidgetPredicate(
      (w) => w is HomeEditableModule && w.module == HomeModule.stats,
      skipOffstage: false,
    );
    await tester.ensureVisible(stats);
    await settle(tester);
    final scroll = tester.state<ScrollableState>(homeScroll).position;
    final before = scroll.pixels;
    final gesture = await tester.startGesture(
      tester.getCenter(stats),
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveBy(const Offset(0, 20));
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.moveTo(
      Offset(
        tester.getCenter(stats).dx,
        tester.getBottomRight(find.byType(HomePage)).dy - 4,
      ),
    );
    await tester.pump(const Duration(milliseconds: 160));
    expect(scroll.pixels, greaterThan(before));
    final lifecycle = tester.binding.handleAppLifecycleStateChanged;
    final atHide = scroll.pixels;
    lifecycle(AppLifecycleState.inactive);
    lifecycle(AppLifecycleState.hidden);
    try {
      await tester.pump(const Duration(milliseconds: 200));
      expect(scroll.pixels, atHide);
    } finally {
      lifecycle(AppLifecycleState.inactive);
      lifecycle(AppLifecycleState.resumed);
    }
    await gesture.up();
    await settle(tester);
    final stopped = scroll.pixels;
    await tester.pump(const Duration(milliseconds: 200));
    expect(scroll.pixels, stopped);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'homepage search debounces, submits immediately and clears back to overview',
    (tester) async {
      await seed('贝加尔湖');
      await seed('其他影片');
      await pump(tester);
      final field = find.byKey(const ValueKey('home-search-field'));
      await tester.enterText(field, 'bje');
      await tester.pump(const Duration(milliseconds: 179));
      expect(find.byType(HomeSearchResults), findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      await settle(tester);
      expect(find.byType(HomeSearchResults), findsOneWidget);
      expect(
        find.byKey(
          ValueKey('home-search-open-${(sourceId: local.id, localId: '贝加尔湖')}'),
        ),
        findsOneWidget,
      );
      expect(find.text('其他影片'), findsNothing);
      expect(
        tester
            .widget<LocalMediaArtwork>(find.byType(LocalMediaArtwork).first)
            .minimumDecodeWidth,
        searchPosterDecodeWidth,
      );
      await tester.enterText(field, '没有这个标题');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(
        tester.widget<HomeSearchResults>(find.byType(HomeSearchResults)).query,
        '没有这个标题',
      );
      await settle(tester);
      expect(find.text('无匹配结果'), findsOneWidget);
      await tester.enterText(field, '');
      await tester.pump(const Duration(milliseconds: 180));
      await settle(tester);
      expect(find.byType(HomeSearchResults), findsNothing);
      expect(
        find.byKey(const ValueKey('home-stat-影片'), skipOffstage: false),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets('local genre search displays the matching metadata', (
    tester,
  ) async {
    await seed('远星');
    await sources.database.customStatement(
      'INSERT INTO local_movie_metadata VALUES(?,?,?)',
      [local.id, '远星', '{"candidate":{"rating":9.4,"genres":["科幻"]}}'],
    );
    await pump(tester);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      'kehuan',
    );
    await settle(tester);
    expect(find.textContaining('科幻 · ★ 9.4'), findsOneWidget);
  });

  testWidgets(
    'returning from search detail shows updated progress on overview',
    (tester) async {
      await seed('远星', played: true);
      await pump(tester);
      final film = (sourceId: local.id, localId: '远星');
      final field = find.byKey(const ValueKey('home-search-field'));
      expect(find.textContaining('已看 20%'), findsWidgets);
      await tester.enterText(field, '远星');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('home-search-open-$film')));
      await settle(tester);
      expect(find.byType(LocalMediaDetailPage), findsOneWidget);
      await PlaybackRepository(sources.database).save(
        film,
        position: const Duration(seconds: 33),
        duration: const Duration(seconds: 100),
      );
      ProviderScope.containerOf(
        tester.element(find.byType(LocalMediaDetailPage)),
        listen: false,
      ).read(homePlaybackRevisionsProvider.notifier).refresh([local.id]);
      await tester.tap(find.text('返回').last);
      await settle(tester);
      expect(tester.widget<TextField>(field).controller!.text, '远星');
      final editor = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(editor.focusNode.hasFocus, isFalse);
      final selected = tester.widget<InkWell>(
        find.byKey(ValueKey('home-search-open-$film')),
      );
      expect(selected.focusNode!.hasFocus, isTrue);
      await tester.enterText(field, '');
      await settle(tester);
      expect(find.textContaining('已看 33%'), findsWidgets);
      expect(find.textContaining('已看 20%'), findsNothing);
    },
  );

  testWidgets('checkpoint updates visible cards without reloading home lists', (
    tester,
  ) async {
    await seed('远星', played: true);
    final home = _CountingHome(sources);
    await pump(tester, home: home);
    final queries = home.queries;
    final film = (sourceId: local.id, localId: '远星');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
      listen: false,
    );
    await PlaybackRepository(sources.database).save(
      film,
      position: const Duration(seconds: 42),
      duration: const Duration(seconds: 100),
    );
    final notifier = container.read(playbackCheckpointProvider.notifier);
    notifier.refresh((sourceId: 'other', localId: film.localId));
    await settle(tester);
    expect(find.textContaining('已看 20%'), findsWidgets);
    notifier.refresh(film);
    await settle(tester);
    expect(find.textContaining('已看 42%'), findsWidgets);
    expect(home.queries, queries);
  });

  testWidgets(
    'hidden checkpoints reload once when the main window is visible',
    (tester) async {
      await seed('远星', played: true);
      final film = (sourceId: local.id, localId: '远星');
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      addTearDown(container.dispose);
      final record = playbackRecordProvider(film);
      var reads = 0;
      container.listen(record, (_, next) {
        if (next.hasValue && !next.isLoading) reads++;
      });
      await container.read(record.future);
      final notifier = container.read(playbackCheckpointProvider.notifier);
      final lifecycle = tester.binding.handleAppLifecycleStateChanged;
      lifecycle(AppLifecycleState.inactive);
      lifecycle(AppLifecycleState.hidden);
      try {
        for (final seconds in [35, 42]) {
          await PlaybackRepository(sources.database).save(
            film,
            position: Duration(seconds: seconds),
            duration: const Duration(seconds: 100),
          );
          notifier.refresh(film);
          expect((await container.read(record.future)).position.inSeconds, 20);
        }
        lifecycle(AppLifecycleState.inactive);
        expect((await container.read(record.future)).position.inSeconds, 42);
      } finally {
        lifecycle(AppLifecycleState.resumed);
      }
      await tester.pump(Duration.zero);
      expect(container.read(playbackCheckpointProvider), film);
      expect(reads, 2);
    },
  );

  testWidgets('home search series detail resumes the unfinished episode', (
    tester,
  ) async {
    await seed('远星', series: true);
    for (final number in [1, 2]) {
      await sources.database.customStatement(
        '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,parent_id,season_number,episode_number)
           VALUES (?,?,?,'episode',0,1000,'video','远星',1,?)''',
        [local.id, 'ep$number', '第$number集', number],
      );
    }
    await PlaybackRepository(sources.database).save(
      (sourceId: local.id, localId: 'ep2'),
      position: const Duration(seconds: 42),
      duration: const Duration(seconds: 100),
    );
    await sources.database.customStatement(
      "INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,parent_id,season_number,episode_number) VALUES (?, 'ep3','第二季首集','episode',0,1000,'video','远星',2,1)",
      [local.id],
    );
    final launcher = _Launcher();
    await pump(tester, launcher: launcher);
    await tester.enterText(
      find.byKey(const ValueKey('home-search-field')),
      '远星',
    );
    await settle(tester);
    await tester.tap(
      find.byKey(
        ValueKey('home-search-open-${(sourceId: local.id, localId: '远星')}'),
      ),
    );
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('media-detail-actions')),
        matching: find.text('播放'),
      ),
    );
    await settle(tester);
    expect(launcher.opened, [(sourceId: local.id, localId: 'ep2')]);
    final nextSeason = find.byKey(const ValueKey('media-season-header-2'));
    await tester.ensureVisible(nextSeason);
    await tester.tap(nextSeason);
    await settle(tester);
    final third = (sourceId: local.id, localId: 'ep3');
    final tile = find.byKey(ValueKey(('detail-episode', third)));
    await tester.ensureVisible(tile);
    await tester.tapAt(tester.getBottomLeft(tile) + const Offset(32, -36));
    await settle(tester);
    final play = find.descendant(
      of: find.byKey(const ValueKey('media-detail-actions')),
      matching: find.text('播放'),
    );
    await tester.ensureVisible(play);
    await tester.tap(play);
    await settle(tester);
    expect(launcher.opened.last, third);
    await tester.tap(find.byKey(const ValueKey('media-season-header-1')));
    await settle(tester);
    await tester.tap(play);
    await settle(tester);
    expect(launcher.opened.last.localId, 'ep2');
  });

  testWidgets(
    'desktop library rows follow catalog order and open the sidebar destination',
    (tester) async {
      await sources.database.customStatement(
        "UPDATE sources SET kind='emby' WHERE id=?",
        [local.id],
      );
      final library = EmbyLibraryRepository(sources);
      await library.replaceViews(local.id, [
        const EmbyLibrary(id: 'z', name: '电影'),
        const EmbyLibrary(id: 'empty', name: '空库'),
        const EmbyLibrary(id: 'a', name: '电影'),
      ]);
      for (final id in ['z', 'a']) {
        await seed(id, played: true);
        await sources.database.customStatement(
          'INSERT INTO remote_media_metadata VALUES (?,?,?)',
          [
            local.id,
            id,
            jsonEncode({
              'externalId': id,
              'libraryId': id,
              'collectionType': 'movies',
            }),
          ],
        );
      }
      await pump(tester, size: const Size(1440, 940));
      final router = GoRouter.of(tester.element(find.byType(HomePage)));
      final path = '/sources/${local.id}?library=';
      Finder more(String id) =>
          find.byKey(ValueKey('home-more-$path$id'), skipOffstage: false);
      final recent = find.byKey(const ValueKey('home-more-recentlyPlayed'));
      final added = find.byKey(const ValueKey('home-more-recentlyAdded'));
      expect(
        tester.getTopLeft(recent).dy,
        lessThan(tester.getTopLeft(added).dy),
      );
      await tester.tap(added);
      await settle(tester);
      expect(
        tester
            .widget<HomeCollectionPage>(find.byType(HomeCollectionPage))
            .collection,
        HomeCollection.recentlyAdded,
      );
      router.pop();
      await settle(tester);
      await tester.scrollUntilVisible(
        more('a'),
        300,
        scrollable: find
            .descendant(
              of: find.byType(HomePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await settle(tester);
      expect(more('empty'), findsNothing);
      expect(
        tester.getTopLeft(more('z')).dy,
        lessThan(tester.getTopLeft(more('a')).dy),
      );
      await tester.tap(more('a'));
      await settle(tester);
      final fromHome = router.routerDelegate.currentConfiguration.uri;
      expect(fromHome.toString(), '${path}a');
      router.go('/');
      await settle(tester);
      await tester.tap(
        find.byKey(ValueKey('emby-sidebar-${local.id}-videos-a')),
      );
      await settle(tester);
      expect(router.routerDelegate.currentConfiguration.uri, fromHome);
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
  );

  testWidgets(
    'desktop source picker scopes home without changing tree or global search',
    (tester) async {
      await seed('星球甲');
      final other = await sources.add(
        kind: MediaSourceKind.emby,
        name: '第二个来源',
        location: 'emby://fixture/second',
      );
      await sources.database.customStatement(
        "UPDATE sources SET kind='localFolder',last_scan=1 WHERE id=?",
        [other.id],
      );
      await sources.database.customStatement(
        "INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,is_series) VALUES (?,?,?,'movie',0,1000,'video',0)",
        [other.id, '星球乙', '星球乙'],
      );
      await pump(tester);
      Finder byKey(String key) => find.byKey(ValueKey(key));
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await settle(tester);
      }

      void expectSource(String id) {
        expect(
          tester
              .widget<HomeHero>(find.byType(HomeHero))
              .board
              .hero
              .map((v) => v.source.id),
          [id],
        );
      }

      await tap(byKey('sidebar-source-${local.id}'));
      expect(byKey('sidebar-directory-${local.id}'), findsNothing);
      for (final id in [other.id, local.id, other.id]) {
        await tap(byKey('home-source-menu'));
        expect(find.byType(CheckedPopupMenuItem<String>), findsNWidgets(2));
        expect(find.text('全部媒体库'), findsNothing);
        await tap(byKey('home-source-$id'));
        expectSource(id);
        expect(byKey('sidebar-directory-${local.id}'), findsNothing);
      }
      await tap(byKey('sidebar-source-${local.id}'));
      await tap(byKey('sidebar-directory-${local.id}'));
      expect(byKey('home-source-menu'), findsNothing);
      final modifier =
          Theme.of(tester.element(byKey('home-search-field'))).platform ==
              TargetPlatform.macOS
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft;
      await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(modifier);
      await tester.pump();
      final field = tester.widget<TextField>(byKey('home-search-field'));
      expect(field.focusNode!.hasFocus, isTrue);
      await tester.enterText(byKey('home-search-field'), '取消待处理的搜索');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 220));
      expect(field.controller!.text, isEmpty);
      expect(find.byType(HomeSearchResults), findsNothing);
      await tester.enterText(byKey('home-search-field'), '星');
      await settle(tester);
      expect(field.focusNode!.hasFocus, isTrue);
      await tester.enterText(byKey('home-search-field'), '星球');
      await settle(tester);
      for (final item in [
        (sourceId: local.id, localId: '星球甲'),
        (sourceId: other.id, localId: '星球乙'),
      ]) {
        expect(byKey('home-search-open-$item'), findsOneWidget);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(HomeSearchResults), findsNothing);
      expect(byKey('home-source-menu'), findsNothing);
      await tap(find.byTooltip('后退'));
      expectSource(other.id);
      await tap(find.byTooltip('前进'));
      expect(byKey('home-source-menu'), findsNothing);
      await tap(byKey('nav-首页'));
      expectSource(other.id);
      await tester.enterText(byKey('home-search-field'), '星球');
      await settle(tester);
      await tap(find.byTooltip('清空全局搜索'));
      expectSource(other.id);
      tester.view.physicalSize = const Size(900, 720);
      await settle(tester);
      expect(tester.getSize(byKey('desktop-rail')).width, 70);
      await tap(byKey('sidebar-toggle-show'));
      await tap(byKey('sidebar-directory-${local.id}'));
      expect(byKey('desktop-rail'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'lazy search retains query and scroll across refresh and detail return',
    (tester) async {
      for (var n = 0; n < 48; n++) {
        await seed('影片$n');
      }
      await pump(tester);
      final field = find.byKey(const ValueKey('home-search-field'));
      await tester.enterText(field, '影片');
      await tester.pump(const Duration(milliseconds: 180));
      await settle(tester);
      final view = find.ancestor(
        of: find.byType(HomeSearchResults),
        matching: find.byType(CustomScrollView),
      );
      final scrollable = find
          .descendant(of: view, matching: find.byType(Scrollable))
          .first;
      final state = tester.state<ScrollableState>(scrollable);
      expect(
        find.text('影片47'),
        findsNothing,
        reason: 'offscreen rows are lazy',
      );
      await tester.drag(view, const Offset(0, -1100));
      await settle(tester);
      final offset = state.position.pixels;
      expect(offset, greaterThan(600));
      sources.traceChanged();
      await settle(tester);
      expect(tester.state(scrollable), same(state));
      expect(state.position.pixels, closeTo(offset, .5));
      final rows = find.byWidgetPredicate(
        (w) =>
            w is InkWell &&
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('home-search-open-'),
      );
      final visible = rows.hitTestable().first;
      await tester.tap(visible);
      await settle(tester);
      expect(find.byType(LocalMediaDetailPage), findsOneWidget);
      await tester.tap(find.text('返回').last);
      await settle(tester);
      expect(
        tester.widget<HomeSearchResults>(find.byType(HomeSearchResults)).query,
        '影片',
      );
      expect(tester.state(scrollable), same(state));
      expect(state.position.pixels, closeTo(offset, .5));
      state.position.jumpTo(0);
      await settle(tester);
      expect(tester.widget<TextField>(field).controller!.text, '影片');
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets(
    'search header and grouped rows render at desktop minimum width',
    (tester) async {
      await seed('影片1');
      await seed('影片2');
      await seed('影片系列', series: true);
      final preview = GlobalKey();
      await pump(tester, preview: preview);
      tester.view.physicalSize = const Size(1088, 720);
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('home-search-field')),
        '影片',
      );
      await tester.pump(const Duration(milliseconds: 180));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tester.runAsync(() async {
        final boundary =
            preview.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ImageByteFormat.png);
          await Directory('build/home-search').create(recursive: true);
          await File('build/home-search/search-preview.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    },
    variant: TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'home chrome uses focused search, elevated stats and neutral section actions',
    (tester) async {
      for (var n = 0; n < 3; n++) {
        await seed('视觉影片$n');
      }
      await pump(
        tester,
        size: const Size(1088, 720),
        brightness: Brightness.dark,
      );

      final searchSurface = find.byKey(const ValueKey('home-search-surface'));
      final beforeSearch = tester.widget<AnimatedContainer>(searchSurface);
      final beforeBorder =
          (beforeSearch.decoration! as BoxDecoration).border! as Border;
      await tester.tap(find.byKey(const ValueKey('home-search-field')));
      await tester.pump(const Duration(milliseconds: 180));
      final afterSearch = tester.widget<AnimatedContainer>(searchSurface);
      final afterBorder =
          (afterSearch.decoration! as BoxDecoration).border! as Border;
      expect(afterBorder.top.color, isNot(beforeBorder.top.color));
      expect(afterBorder.top.width, DesignTokens.focusWidth);
      expect(afterBorder.dimensions, beforeBorder.dimensions);

      final stat = find.byKey(
        const ValueKey('home-stat-card-影片'),
        skipOffstage: false,
      );
      await tester.ensureVisible(stat);
      await settle(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(stat));
      await tester.pump(const Duration(milliseconds: 180));
      final elevated = tester.widget<AnimatedContainer>(stat);
      expect(elevated.transform!.getTranslation().y, -4);
      expect((elevated.decoration! as BoxDecoration).boxShadow, isNotEmpty);

      await tester.drag(
        find.descendant(
          of: find.byType(HomePage),
          matching: find.byType(CustomScrollView),
        ),
        const Offset(0, -420),
      );
      await settle(tester);
      final dashboardButtonFinder = find.text('进入仪表盘 ›');
      final dashboardButton = tester.widget<TextButton>(
        find.ancestor(
          of: dashboardButtonFinder,
          matching: find.byType(TextButton),
        ),
      );
      final actionColor = dashboardButton.style?.foregroundColor?.resolve({});
      expect(
        actionColor,
        isNot(
          Theme.of(tester.element(dashboardButtonFinder)).colorScheme.primary,
        ),
      );
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('home overview remains usable in compact desktop viewport', (
    tester,
  ) async {
    for (var n = 0; n < 3; n++) {
      await seed('紧凑影片$n');
    }
    await pump(tester, size: const Size(680, 382), brightness: Brightness.dark);
    expect(find.byKey(const ValueKey('home-search-field')), findsOneWidget);
    expect(find.byType(HomeHero), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.drag(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.byType(CustomScrollView),
      ),
      const Offset(0, -720),
    );
    await settle(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('home-runtime-score'), skipOffstage: false),
    );
    await settle(tester);
    expect(find.text('运行状态'), findsOneWidget);
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets(
    'home displays cached modules, plays, enters details and returns in its own branch',
    (tester) async {
      await seed('本地影片', played: true, favorite: true);
      await seed('测试电视剧', series: true, favorite: true);
      final launcher = _Launcher();
      final preview = GlobalKey();
      await pump(tester, launcher: launcher, preview: preview);
      expect(find.byType(HomePage), findsOneWidget);
      expect(
        find.byKey(const ValueKey(HomeCollection.recentlyPlayed)),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('home-stat-影片'), skipOffstage: false),
      );
      await settle(tester);
      expect(find.text('继续观看 · 剧集', skipOffstage: false), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('home-stat-影片'))).data,
        '1',
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('home-stat-系列'))).data,
        '1',
      );
      final film = (sourceId: local.id, localId: '本地影片');
      await tester.ensureVisible(
        find.byKey(ValueKey('home-open-$film'), skipOffstage: false).first,
      );
      await settle(tester);
      final open = find.byKey(ValueKey('home-open-$film')).first;
      final fallback = tester.widget<LocalPosterPlaceholder>(
        find
            .descendant(
              of: find.ancestor(of: open, matching: find.byType(HomeVideoCard)),
              matching: find.byType(LocalPosterPlaceholder),
            )
            .first,
      );
      expect(fallback.title, '本地影片');
      expect(fallback.showCaption, isFalse);
      final cardFocus = Focus.of(
        tester.element(
          find.descendant(of: open, matching: find.byType(SizedBox)).last,
        ),
      );
      cardFocus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await settle(tester);
      expect(find.text('播放'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(cardFocus.hasFocus, isTrue);
      expect(launcher.opened, isEmpty);
      await tester.tap(
        find.byKey(ValueKey('home-open-$film')).first,
        buttons: 2,
      );
      await settle(tester);
      await tester.tap(find.text('播放').last);
      await settle(tester);
      expect(launcher.opened, [film]);
      await tester.tap(open);
      await settle(tester);
      expect(launcher.opened, [film, film]);
      final poster = find.descendant(
        of: find.byKey(const ValueKey(HomeCollection.recentlyAdded)),
        matching: find.byKey(ValueKey('home-open-$film')),
      );
      await tester.ensureVisible(poster);
      await settle(tester);
      await tester.tap(poster);
      await settle(tester);
      expect(find.byType(LocalMediaDetailPage), findsOneWidget);
      await tester.tap(find.text('返回'));
      await settle(tester);
      expect(find.byType(LocalMediaDetailPage), findsNothing);
      // Widget render inspection is separate from release/native verification.
      await tester.runAsync(() async {
        final boundary =
            preview.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        await Directory('build/home-h1').create(recursive: true);
        await File('build/home-h1/home-preview.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }),
  );

  testWidgets('next-up view skips later pages of a movie-only source', (
    tester,
  ) async {
    for (var n = 1; n <= 37; n++) {
      await seed('影片$n', played: true);
    }
    final remote = await sources.add(
      kind: MediaSourceKind.emby,
      name: '剧集库',
      location: 'emby://fixture/next',
    );
    await sources.database.customStatement(
      'UPDATE sources SET last_scan=1 WHERE id=?',
      [remote.id],
    );
    await sources.database.customStatement(
      '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,parent_id,episode_number,is_series)
         VALUES (?1,'show','系列','tvShow',0,1000,'video',NULL,NULL,1),
                (?1,'ep1','第一集','episode',0,1000,'video','show',1,0),
                (?1,'ep2','第二集','episode',0,1000,'video','show',2,0)''',
      [remote.id],
    );
    await PlaybackRepository(sources.database)
        .markWatched([(sourceId: remote.id, localId: 'ep1')], true);
    final home = _CountingHome(sources);
    await pump(tester, home: home);
    final more = find.byKey(
      const ValueKey('home-more-continueWatching'),
      skipOffstage: false,
    );
    await tester.ensureVisible(more);
    await settle(tester);
    await tester.tap(more);
    await settle(tester);
    expect(find.text('已载入 1 项'), findsOneWidget);
    expect(
      find.byKey(
        ValueKey('home-open-${(sourceId: remote.id, localId: 'ep2')}'),
      ),
      findsOneWidget,
    );
    expect(home.laterPages, isEmpty);
  });

  testWidgets('recommendation retry coalesces clicks while recovering', (
    tester,
  ) async {
    final recovery = Completer<List<HomeVideo>>();
    var reads = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          homeRecommendationCandidatesProvider.overrideWith((ref, id) async {
            if (++reads == 1) throw const SourceFailure('推荐读取失败');
            return recovery.future;
          }),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: HomeCollectionPage(collection: HomeCollection.highRated),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.textContaining('推荐读取失败'), findsOneWidget);
    final retry = tester
        .widget<TextButton>(find.widgetWithText(TextButton, '重试'))
        .onPressed!;
    retry();
    await tester.pump();
    retry();
    await tester.pump();
    expect(reads, 2);
    recovery.complete([]);
    await settle(tester);
    expect(find.text('暂无内容'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final slow in [false, true]) {
    testWidgets(
      slow
          ? 'a stalled source allows another source to paginate'
          : 'collection retry reads only the failed offset',
      (tester) async {
        for (var i = 0; i < 40; i++) {
          await seed('影片 $i', favorite: true);
        }
        final remote = await sources.add(
          kind: MediaSourceKind.emby,
          name: '远程库',
          location: 'emby://fixture/slow',
        );
        final counting = _CountingHome(sources)..failNextPage = true;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceRepositoryProvider.overrideWithValue(sources),
              homeRepositoryProvider.overrideWithValue(
                slow ? _SlowSource(sources, remote.id) : counting,
              ),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: HomeCollectionPage(collection: HomeCollection.favorites),
              ),
            ),
          ),
        );
        await settle(tester);
        final scroll = tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .controller!;
        scroll.jumpTo(scroll.position.maxScrollExtent);
        await settle(tester);
        scroll.jumpTo(0);
        await settle(tester);
        if (!slow) {
          expect(find.textContaining('分页失败'), findsOneWidget);
          expect(counting.laterPages.single.offset, 36);
          final reads = counting.queries;
          counting.failNextPage = false;
          await tester.tap(find.text('重试'));
          await settle(tester);
          expect(counting.queries, reads + 1);
          expect(counting.laterPages.last, counting.laterPages.first);
        }
        expect(find.text('已载入 40 项'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'view-more reads beyond 36 and detail return restores the collection',
    (tester) async {
      for (var n = 0; n < 50; n++) {
        await seed('影片 ${n.toString().padLeft(2, '0')}', favorite: true);
      }
      await pump(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('home-more-favorites')),
        350,
        scrollable: find
            .descendant(
              of: find.byType(HomePage),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('home-more-favorites')),
      );
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('home-more-favorites')));
      await settle(tester);
      expect(find.byType(HomeCollectionPage), findsOneWidget);
      expect(find.text('已载入 36 项'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(
          ValueKey('home-open-${(sourceId: local.id, localId: '影片 49')}'),
        ),
        450,
        scrollable: find.byType(Scrollable).last,
      );
      final collectionView = find.descendant(
        of: find.byType(HomeCollectionPage),
        matching: find.byType(CustomScrollView),
      );
      final offset = tester
          .widget<CustomScrollView>(collectionView)
          .controller!
          .offset;
      expect(offset, greaterThan(0));
      final card = tester.widget<HomeVideoCard>(
        find.byType(HomeVideoCard).last,
      );
      await tester.tap(
        find.byKey(ValueKey('home-open-${card.video.item.identity}')),
      );
      await settle(tester);
      expect(find.byType(LocalMediaDetailPage), findsOneWidget);
      await tester.tap(find.text('返回'));
      await settle(tester);
      expect(find.byType(HomeCollectionPage), findsOneWidget);
      final scroll = tester.widget<CustomScrollView>(collectionView);
      expect(scroll.controller!.offset, closeTo(offset, .5));
      scroll.controller!.jumpTo(0);
      await settle(tester);
      expect(find.text('已载入 50 项'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'new movie-only library has hero without any watchlist favorites or playback',
    (tester) async {
      for (var n = 0; n < 3; n++) {
        await seed('新影片$n');
      }
      await sources.database.customStatement(
        'UPDATE media_library_preferences SET watchlist=0,user_rating=NULL',
      );
      final launcher = _Launcher();
      final preview = GlobalKey();
      await pump(tester, launcher: launcher, preview: preview);
      expect(find.byType(HomeHero), findsOneWidget);
      expect(find.text('继续观看 · 剧集'), findsNothing);
      expect(
        find.descendant(of: find.byType(HomePage), matching: find.text('收藏')),
        findsNothing,
      );
      await tester.runAsync(() async {
        final boundary =
            preview.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        try {
          final bytes = await image.toByteData(format: ImageByteFormat.png);
          await Directory('build/home-h2').create(recursive: true);
          await File('build/home-h2/home-preview.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
      await tester.tap(find.text('立即播放'));
      await settle(tester);
      expect(launcher.opened, hasLength(1));
      await tester.tap(find.byTooltip('加入想看'));
      await settle(tester);
      expect(find.byTooltip('移出想看'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(HomePage),
          matching: find.text('想看', skipOffstage: false),
          skipOffstage: false,
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('home-hero-dot-1')));
      await settle(tester);
      expect(find.byTooltip('加入想看'), findsOneWidget);
      final selected = tester
          .widget<HomeHero>(find.byType(HomeHero))
          .board
          .hero[1];
      final field = find.byKey(const ValueKey('home-search-field'));
      await tester.enterText(field, '搜索');
      await tester.pump(const Duration(milliseconds: 180));
      await settle(tester);
      expect(find.byType(HomeHero), findsNothing);
      await tester.enterText(field, '');
      await tester.pump(const Duration(milliseconds: 180));
      await settle(tester);
      expect(
        find.byKey(ValueKey('home-hero-title-${selected.item.identity}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    'recommendation view-more keeps board order and returns to overview',
    (tester) async {
      for (var n = 0; n < 20; n++) {
        await seed('剧集$n', series: true);
      }
      await pump(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('home-more-seriesRecommendations')),
      );
      await settle(tester);
      await tester.tap(
        find.byKey(const ValueKey('home-more-seriesRecommendations')),
      );
      await settle(tester);
      expect(find.byType(HomeCollectionPage), findsOneWidget);
      expect(find.text('剧集推荐'), findsOneWidget);
      await tester.tap(find.text('返回'));
      await settle(tester);
      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'offline source allows local playback and retries only its own stats',
    (tester) async {
      await seed('可用影片', played: true);
      final remote = await sources.add(
        kind: MediaSourceKind.emby,
        name: '远程库',
        location: 'emby://fixture/unavailable',
      );
      await sources.database.customStatement(
        'UPDATE sources SET last_scan=1 WHERE id=?',
        [remote.id],
      );
      final repository = _CountingHome(sources)..failingSource = remote.id;
      final launcher = _Launcher();
      await pump(tester, home: repository, launcher: launcher);
      expect(find.textContaining('暂时离线'), findsOneWidget);
      expect(find.text('可用影片'), findsWidgets);
      await tester.tap(find.text('继续播放'));
      await settle(tester);
      expect(launcher.opened.single, (sourceId: local.id, localId: '可用影片'));
      expect(find.textContaining('暂时离线'), findsOneWidget);
      final reads = repository.statsReads[local.id];
      final failed = repository.statsReads[remote.id]!;
      final queries = repository.queries;
      repository.failingSource = null;
      await tester.tap(find.text('重试'));
      await settle(tester);
      expect(find.textContaining('暂时离线'), findsNothing);
      expect(repository.statsReads[local.id], reads);
      expect(repository.statsReads[remote.id], failed + 1);
      expect(repository.queries, queries + 1);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'one slow source does not hide available content or falsely report empty',
    (tester) async {
      await seed('可用影片', played: true);
      final slow = await sources.add(
        kind: MediaSourceKind.emby,
        name: '慢来源',
        location: 'emby://fixture/slow',
      );
      await sources.database.customStatement(
        'UPDATE sources SET last_scan=1 WHERE id=?',
        [slow.id],
      );
      await pump(tester, home: _SlowSource(sources, slow.id));
      expect(find.text('可用影片'), findsWidgets);
      expect(find.text('媒体源待添加'), findsNothing);
      expect(find.text('正在整理媒体库… 已有内容可先浏览。'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
