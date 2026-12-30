import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/collections/application/manual_video_collection_providers.dart';
import 'package:reelnest/features/collections/application/smart_video_collection_providers.dart';
import 'package:reelnest/features/home/presentation/widgets/home_video_row.dart';
import 'package:reelnest/features/library/data/video_preferences_repository.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/sources/application/emby_library_providers.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/emby_library_selection_bar.dart';
import 'package:reelnest/features/sources/presentation/emby_video_context_menu.dart';
import 'package:reelnest/features/sources/presentation/external_playback_actions.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/sources/presentation/local_media_detail_page.dart';
import 'package:reelnest/features/sources/presentation/source_library_page.dart';
import 'package:reelnest/ui/widgets/app_feedback.dart';
import 'package:reelnest/ui/widgets/app_menu_control.dart';

import 'support/test_database.dart';

class _Launcher implements PlaybackLauncher {
  MediaIdentity? opened;

  @override
  Future<void> open(MediaIdentity identity) async => opened = identity;
}

class _RemoteWrites implements EmbyConnectionRepository {
  final marked = <MediaIdentity>[];
  final clearRequests = <MediaIdentity>[];
  final unavailable = <String>{};
  final failedUploads = <String, int>{};

  @override
  Future<int> markPlayed(
    Iterable<MediaIdentity> identities,
    bool watched, {
    bool clearHistory = false,
    ScanCancellation? cancellation,
    void Function(int processed, int total)? onProgress,
  }) async {
    final ids = identities.toList();
    final sourceId = ids.first.sourceId;
    if (ids.any((id) => id.sourceId != sourceId)) {
      throw ArgumentError('One source per batch');
    }
    (clearHistory ? clearRequests : marked).addAll(ids);
    if (unavailable.contains(sourceId)) {
      throw const SourceFailure('此来源不可用。');
    }
    return failedUploads[sourceId] ?? 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<MediaSource> _source(
  SourceRepository sources,
  String id,
  MediaSourceKind kind,
) async {
  await sources.add(
    sourceId: id,
    kind: MediaSourceKind.emby,
    name: '$id 来源',
    location: 'emby://fixture/$id',
  );
  await sources.database.customStatement(
    'UPDATE sources SET kind=?,last_scan=1 WHERE id=?',
    [kind.name, id],
  );
  return sources.source(id, includeCounts: false);
}

Future<MediaIdentity> _media(
  SourceRepository sources,
  String sourceId,
  String localId, {
  bool remote = false,
  int modified = 1000,
}) async {
  await sources.database.customStatement(
    '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind)
       VALUES(?,?,?,'movie',1,?,'video')''',
    [sourceId, localId, localId, modified],
  );
  if (remote) {
    await sources.database.customStatement(
      'INSERT INTO remote_media_metadata(source_id,local_id,value) VALUES(?,?,?)',
      [
        sourceId,
        localId,
        jsonEncode({
          'externalId': localId,
          'libraryId': 'movies',
          'libraryName': '电影',
          'durationMs': 100000,
          'positionMs': 0,
        }),
      ],
    );
  }
  return (sourceId: sourceId, localId: localId);
}

Future<void> _settle(WidgetTester tester) async {
  for (var attempt = 0; attempt < 8; attempt++) {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
  }
  await tester.pump();
}

Future<void> _disposeUi(
  WidgetTester tester,
  ProviderContainer container,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
  container.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SourceRepository sources;
  late EmbyLibraryRepository library;

  setUp(() async {
    sources = memorySources(adapters: const {});
    library = EmbyLibraryRepository(sources);
    await _source(sources, 'local', MediaSourceKind.localFolder);
  });

  tearDown(() => sources.close());

  testWidgets('rule editor saves state and any-mode while cancel is inert', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _media(sources, 'local', 'editor-movie');
    final container = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
    );
    final repository = container.read(smartVideoCollectionRepositoryProvider);
    final collection = await repository.create(name: '原规则');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SourceLibraryPage.smart(collectionId: collection.id),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('smart-collection-edit-rules')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('smart-collection-name')),
      '已更新规则',
    );
    await tester.ensureVisible(
      find.byKey(const ValueKey('smart-collection-show-on-home')),
    );
    await tester.tap(
      find.byKey(const ValueKey('smart-collection-show-on-home')),
    );
    final stateMenu = find.byWidgetPredicate(
      (widget) => widget is AppMenuControl<SmartVideoCollectionStateFilter>,
    );
    await tester.ensureVisible(stateMenu);
    await tester.tap(stateMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('喜欢').last);
    await tester.pumpAndSettle();
    final matchMenu = find.byWidgetPredicate(
      (widget) => widget is AppMenuControl<SmartVideoCollectionRuleMatchMode>,
    );
    await tester.ensureVisible(matchMenu);
    await tester.tap(matchMenu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('满足任一').last);
    await tester.enterText(
      find.byKey(const ValueKey('smart-collection-genre-keyword')),
      '科幻',
    );
    await tester.tap(find.byKey(const ValueKey('smart-collection-save')));
    await _settle(tester);

    final saved = await repository.get(collection.id);
    expect(saved.name, '已更新规则');
    expect(saved.stateFilter, SmartVideoCollectionStateFilter.favorites);
    expect(saved.rules.matchMode, SmartVideoCollectionRuleMatchMode.any);
    expect(saved.rules.genreKeyword, '科幻');
    expect(saved.showOnHome, isTrue);

    await tester.tap(find.byKey(const ValueKey('smart-collection-edit-rules')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('smart-collection-name')),
      '不应保存',
    );
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect((await repository.get(collection.id)).name, '已更新规则');
    await _disposeUi(tester, container);
  });

  testWidgets(
    'sidebar route refreshes rules, keeps remote actions and reports deletion',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final local = await _media(sources, 'local', 'local-movie');
      await _source(sources, 'remote', MediaSourceKind.emby);
      final remote = await _media(
        sources,
        'remote',
        'remote-movie',
        remote: true,
        modified: 2000,
      );
      final writes = _RemoteWrites();
      final container = ProviderContainer(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          embyLibraryRepositoryProvider.overrideWithValue(library),
          embyConnectionProvider.overrideWithValue(writes),
          embyVideoSnapshotProvider.overrideWith(
            (ref, id) => library.snapshot(id),
          ),
        ],
      );
      final repository = container.read(smartVideoCollectionRepositoryProvider);
      final collection = await repository.create(name: '混合智能合集');
      final projected = await container.read(
        smartVideoCollectionEntriesProvider(collection.id).future,
      );
      expect(
        projected.map((item) => item.item.identity),
        containsAll([local, remote]),
      );
      expect(
        (await container.read(sourcesProvider.future))
            .singleWhere((source) => source.id == 'remote')
            .kind,
        MediaSourceKind.emby,
      );
      final router = createRouter();
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await _settle(tester);
      await tester.ensureVisible(find.text('智能合集'));
      await tester.tap(find.text('智能合集'));
      await _settle(tester);
      await tester.ensureVisible(find.text('混合智能合集'));
      await _settle(tester);
      expect(
        find.byKey(ValueKey('smart-collection-sidebar-${collection.id}')),
        findsOneWidget,
      );
      await tester.tap(find.text('混合智能合集'));
      await _settle(tester);
      expect(
        router.routeInformationProvider.value.uri.path,
        '/collections/smart/${collection.id}',
      );
      expect(
        find.byKey(ValueKey(remote)),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .whereType<String>()
            .join(' | '),
      );
      expect(find.byType(EmbyVideoContextMenu), findsOneWidget);
      expect(find.byType(LocalVideoContextMenu), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('local-library-select')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey(local)));
      await tester.tap(find.byKey(ValueKey(remote)));
      await tester.pump();
      expect(find.text('移出库'), findsOneWidget);
      await tester.tap(find.text('已看'));
      await _settle(tester);
      expect(writes.marked, contains(remote));
      expect(
        (await PlaybackRepository(sources.database).read(local)).watched,
        isTrue,
      );

      await repository.update(
        collection.id,
        rules: const SmartVideoCollectionRules(
          source: SmartVideoCollectionSourceRule.local,
        ),
      );
      await _settle(tester);
      expect(find.byKey(ValueKey(local)), findsOneWidget);
      expect(find.byKey(ValueKey(remote)), findsNothing);

      await repository.delete(collection.id);
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('smart-collection-removed')),
        findsOneWidget,
      );
      expect(find.text('此智能集合已删除。'), findsOneWidget);
      await _disposeUi(tester, container);
      debugDefaultTargetPlatformOverride = null;
    },
  );

  testWidgets('smart batch applies per source and reports partial failures', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _source(sources, 'emby', MediaSourceKind.emby);
    await _source(sources, 'jellyfin', MediaSourceKind.jellyfin);
    final local = await _media(sources, 'local', 'local-movie');
    final emby = await _media(sources, 'emby', 'emby-movie', remote: true);
    final jellyfin = await _media(
      sources,
      'jellyfin',
      'jellyfin-movie',
      remote: true,
    );
    final playback = PlaybackRepository(sources.database);
    final preferences = VideoPreferencesRepository(sources);
    await playback.save(
      local,
      position: const Duration(minutes: 1),
      duration: const Duration(minutes: 10),
    );
    final writes = _RemoteWrites();
    final container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        embyConnectionProvider.overrideWithValue(writes),
      ],
    );
    final collection = await container
        .read(smartVideoCollectionRepositoryProvider)
        .create(name: '跨来源批量');

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SourceLibraryPage.smart(collectionId: collection.id),
          ),
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('local-library-select')));
    await tester.pump();

    Finder action(String label) => find.descendant(
      of: find.byType(EmbyLibrarySelectionBar),
      matching: find.text(label),
    );

    await tester.tap(action('全选'));
    await tester.pump();
    expect(action('已选 3'), findsOneWidget);
    await tester.tap(action('已看'));
    await _settle(tester);
    expect(writes.marked, unorderedEquals([emby, jellyfin]));
    expect((await playback.read(local)).watched, isTrue);

    await tester.tap(action('想看'));
    await _settle(tester);
    for (final id in [local, emby, jellyfin]) {
      expect((await preferences.read(id)).watchlist, isTrue);
    }

    await tester.tap(action('评级'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('★★★★'));
    await _settle(tester);
    for (final id in [local, emby, jellyfin]) {
      expect((await preferences.read(id)).rating, 4);
    }

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    writes.unavailable.add(emby.sourceId);
    writes.failedUploads[jellyfin.sourceId] = 1;
    await tester.tap(action('清除记录'));
    await _settle(tester);
    expect(writes.clearRequests, unorderedEquals([emby, jellyfin]));
    final record = await playback.read(local);
    expect(record.watched, isFalse);
    expect(record.position, Duration.zero);
    final notice = tester.widget<AppInlineNotice>(
      find.widgetWithText(
        AppInlineNotice,
        '2 个来源已处理，1 个来源操作失败。\n'
        '已处理条目的本机状态已保存，1 个条目未能写回远程服务器。',
      ),
    );
    expect(notice.kind, AppFeedbackKind.warning);
    await _disposeUi(tester, container);
  });

  testWidgets('real detail route launches playback and restores the grid', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final identities = <MediaIdentity>[];
    for (var index = 0; index < 72; index++) {
      identities.add(
        await _media(
          sources,
          'local',
          'movie-${index.toString().padLeft(3, '0')}',
          modified: index + 1,
        ),
      );
    }
    final launcher = _Launcher();
    final container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        playbackLauncherProvider.overrideWithValue(launcher),
      ],
    );
    final collection = await container
        .read(smartVideoCollectionRepositoryProvider)
        .create(name: '路由智能合集');
    expect(
      await container.read(
        smartVideoCollectionEntriesProvider(collection.id).future,
      ),
      hasLength(72),
    );
    final router = createRouter(
      initialLocation: '/collections/smart/${collection.id}',
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await _settle(tester);
    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    scroll.jumpTo(520);
    await tester.pump(const Duration(milliseconds: 300));
    final before = scroll.offset;
    final card = find.byType(LocalMediaCard).hitTestable().first;
    await tester.tap(card);
    await _settle(tester);
    expect(find.byKey(const ValueKey('media-detail-header')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('播放'),
      260,
      scrollable: find
          .descendant(
            of: find.byType(LocalMediaDetailPage),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    await tester.tap(find.text('播放').hitTestable());
    await tester.pump();
    expect(launcher.opened, isNotNull);
    await tester.tap(find.byKey(const ValueKey('media-detail-back')));
    await _settle(tester);
    final restored = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    expect(restored.offset, greaterThan(0));
    expect(restored.offset, closeTo(before, .5));
    await _disposeUi(tester, container);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('home places published smart rows after manual rows', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1400, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final identity = await _media(sources, 'local', 'home-movie');
    final container = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
    );
    final manual = await container
        .read(manualVideoCollectionRepositoryProvider)
        .create(name: '手动首页', showOnHome: true, items: [identity]);
    final smart = await container
        .read(smartVideoCollectionRepositoryProvider)
        .create(name: '智能首页', showOnHome: true);
    final hidden = await container
        .read(smartVideoCollectionRepositoryProvider)
        .create(name: '默认隐藏');
    final router = createRouter();
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await _settle(tester);
    final manualKey = find.byKey(
      ValueKey('home-manual-collection-${manual.id}'),
    );
    final smartKey = find.byKey(ValueKey('home-smart-collection-${smart.id}'));
    await tester.ensureVisible(
      find.byKey(
        ValueKey('home-smart-collection-${smart.id}'),
        skipOffstage: false,
      ),
    );
    await _settle(tester);
    expect(manualKey, findsOneWidget);
    expect(smartKey, findsOneWidget);
    final rows = tester
        .widgetList<HomeVideoRow>(find.byType(HomeVideoRow))
        .toList();
    expect(
      rows.indexWhere((row) => row.manualCollectionId == manual.id),
      lessThan(rows.indexWhere((row) => row.smartCollectionId == smart.id)),
    );
    expect(
      find.byKey(ValueKey('home-smart-collection-${hidden.id}')),
      findsNothing,
    );
    expect(find.byType(HomeVideoRow), findsAtLeastNWidgets(2));
    await _disposeUi(tester, container);
    debugDefaultTargetPlatformOverride = null;
  });
}
