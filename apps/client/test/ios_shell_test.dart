import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'
    show Brightness, Size, TextInputAction, Theme;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/domain/video_library.dart';
import 'package:reelnest/features/home/application/ios_detail_artwork_providers.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/metadata/application/tmdb_providers.dart';
import 'package:reelnest/features/playback/application/ios_playback_backend.dart';
import 'package:reelnest/features/playback/domain/playback_media_source.dart';
import 'package:reelnest/features/playback/application/online_subtitle_providers.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_pip_overlay.dart';
import 'package:reelnest/features/playback/presentation/ios/ios_playback_request.dart';
import 'package:reelnest/features/ratings/data/mdblist_client.dart';
import 'package:reelnest/features/ratings/domain/media_rating.dart';
import 'package:reelnest/features/ratings/application/ratings_providers.dart';
import 'package:reelnest/features/ratings/data/ratings_settings_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';
import 'package:reelnest/platform/app_platform.dart';
import 'package:reelnest/shell/ios_shell.dart';
import 'package:reelnest/storage/preference_store.dart';
import 'package:reelnest/ui/ios/ios_theme.dart';

import 'support/fake_online_subtitle_settings.dart';
import 'support/fake_tmdb_settings.dart';
import 'support/memory_credential_store.dart';
import 'support/recording_source_scans.dart';
import 'support/test_database.dart';

class _PipCoordinator implements IosPlaybackCoordinator {
  final _session = ValueNotifier<PlaybackSession?>(null);
  int closeCalls = 0;

  @override
  PlaybackSession? get session => _session.value;

  @override
  ValueListenable<PlaybackSession?> get sessionListenable => _session;

  @override
  Stream<MediaIdentity> get checkpointChanges =>
      const Stream<MediaIdentity>.empty();

  @override
  Future<PlaybackSession> open(
    MediaIdentity identity, {
    Future<void> Function()? waitForSurface,
    Duration? startAt,
    PlaybackMediaSourceSelection? source,
  }) => throw UnimplementedError();

  @override
  Future<PlaybackSession?> close({bool discardProgress = false}) async {
    closeCalls++;
    _session.value = null;
    return null;
  }

  void dispose() => _session.dispose();
}

class _EmptySearchHomeRepository extends HomeRepository {
  _EmptySearchHomeRepository(super.sources);

  @override
  Future<List<HomeVideo>> search(
    String sourceId,
    String query, {
    required String scope,
    required ScanCancellation cancellation,
  }) async => const [];
}

HomeVideo _shellVideo(
  MediaSource source,
  String id,
  String title, {
  String type = 'movie',
  bool favorite = false,
  bool watchlist = false,
}) {
  final identity = (sourceId: source.id, localId: id);
  return HomeVideo(
    source: source,
    favorite: favorite,
    entry: VideoLibraryEntry(
      item: IndexedMedia(
        identity: identity,
        title: title,
        type: type,
        bytes: 1024,
        modified: DateTime(2026, 1, 1),
        remote: RemoteMediaMetadata(
          externalId: id,
          libraryId: type == 'tvShow' ? 'shows' : 'movies',
          favorite: favorite,
        ),
      ),
      record: PlaybackRecord(identity: identity),
      createdAt: DateTime(2026, 1, 1),
      watchlist: watchlist,
    ),
  );
}

class _FilterSearchHomeRepository extends HomeRepository {
  _FilterSearchHomeRepository(super.sources, this.items);

  final Map<String, List<HomeVideo>> items;

  @override
  Future<List<HomeVideo>> search(
    String sourceId,
    String query, {
    required String scope,
    required ScanCancellation cancellation,
  }) async => query.contains('沙丘') ? items[sourceId] ?? const [] : const [];
}

class _PagedHomeRepository extends HomeRepository {
  _PagedHomeRepository(super.sources, this.pages);

  final Map<HomeCollection, List<HomeVideo>> pages;

  @override
  Future<HomeVideoPage> page(
    String sourceId,
    HomeCollection collection, {
    int offset = 0,
    int limit = 36,
    double threshold = .9,
  }) async {
    final all = pages[collection] ?? const <HomeVideo>[];
    final pageItems = all.skip(offset).take(limit).toList(growable: false);
    final next = offset + pageItems.length;
    return HomeVideoPage(
      pageItems,
      nextOffset: next,
      hasMore: next < all.length,
    );
  }
}

MediaSource _remoteSource({
  String id = 'emby-1',
  String name = '家庭 Emby',
  MediaSourceKind kind = MediaSourceKind.emby,
}) => MediaSource(
  id: id,
  kind: kind,
  name: name,
  location: Uri(
    scheme: kind.name,
    host: '192.168.1.20',
    port: kind == MediaSourceKind.plex ? 32400 : 8096,
    path: '/$id',
  ).toString(),
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
  itemCount: 12,
  lastScan: DateTime(2026, 1, 2),
);

Future<void> _pumpIosApp(
  WidgetTester tester, {
  List<MediaSource> sources = const [],
  HomeRepository? homeRepository,
  SourceRepository? repositoryOverride,
  RatingsClient? ratingsClient,
  List<Override> extraOverrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final repository = repositoryOverride ?? memorySources();
  if (repositoryOverride == null) addTearDown(repository.close);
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
        ratingsSettingsRepositoryProvider.overrideWithValue(
          RatingsSettingsRepository(store: MemoryCredentialStore()),
        ),
        sourcesProvider.overrideWith((ref) async => sources),
        sidebarSourcesProvider.overrideWith((ref) async => sources),
        sourceReachabilityProvider.overrideWith(
          (ref) async => {for (final source in sources) source.id: true},
        ),
        appVersionProvider.overrideWith(
          (ref) async => AppVersion.parse('0.1.0+1')!,
        ),
        if (homeRepository != null)
          homeRepositoryProvider.overrideWithValue(homeRepository),
        if (ratingsClient != null)
          ratingsClientProvider.overrideWithValue(ratingsClient),
        ...extraOverrides,
      ],
      child: const ReelNestApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('iOS router exposes five tabs and hides desktop-only branches', () {
    final router = createRouter(ios: true);
    addTearDown(router.dispose);
    bool matches(String path) =>
        !router.configuration.findMatch(Uri.parse(path)).isError;
    expect(matches('/'), isTrue);
    expect(matches('/sources'), isTrue);
    expect(matches('/recent'), isTrue);
    expect(matches('/search'), isTrue);
    expect(matches('/settings'), isTrue);
    expect(matches('/player'), isTrue);
    expect(matches('/music'), isFalse);
    expect(matches('/health'), isFalse);
    expect(matches('/sources/emby-1'), isFalse);
  });

  test('desktop router keeps its existing five branches', () {
    final router = createRouter(ios: false);
    addTearDown(router.dispose);
    bool matches(String path) =>
        !router.configuration.findMatch(Uri.parse(path)).isError;
    expect(matches('/'), isTrue);
    expect(matches('/sources'), isTrue);
    expect(matches('/music'), isTrue);
    expect(matches('/health'), isTrue);
    expect(matches('/settings'), isTrue);
    expect(matches('/search'), isFalse);
  });

  test('TargetPlatform iOS selects the iOS router by default', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    expect(usesIosInterface, isTrue);
    expect(usesDesktopInterface, isFalse);
    final router = createRouter();
    addTearDown(router.dispose);
    bool matches(String path) =>
        !router.configuration.findMatch(Uri.parse(path)).isError;
    expect(matches('/search'), isTrue);
    expect(matches('/music'), isFalse);
    expect(matches('/health'), isFalse);
  });

  testWidgets('five-tab iOS shell replaces the legacy mobile tabs', (
    tester,
  ) async {
    await _pumpIosApp(tester);
    expect(find.byType(IosShell), findsOneWidget);
    for (final key in [
      'ios-tab-home',
      'ios-tab-library',
      'ios-tab-recent',
      'ios-tab-search',
      'ios-tab-settings',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
    }
    expect(find.text('最近'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
    expect(find.byKey(const ValueKey('ios-tab-music')), findsNothing);
    expect(find.byKey(const ValueKey('ios-tab-health')), findsNothing);
    expect(find.text('音乐'), findsNothing);
    expect(find.text('仪表盘'), findsNothing);
    expect(find.text('连接你的媒体服务器'), findsOneWidget);
    final titleText = find.text('连接你的媒体服务器');
    final richTitle = tester.widget<RichText>(
      find.descendant(of: titleText, matching: find.byType(RichText)),
    );
    expect(richTitle.text.style?.decoration, isNot(TextDecoration.underline));
    expect(
      DefaultTextStyle.of(tester.element(titleText)).style.decoration,
      isNot(TextDecoration.underline),
    );

    await tester.tap(find.byKey(const ValueKey('ios-tab-library')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-add-server')), findsOneWidget);
    expect(find.text('还没有媒体服务器'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-filter-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('ios-library-search-field')),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('ios-tab-recent')));
    await tester.pumpAndSettle();
    expect(find.text('浏览记录与最近播放'), findsOneWidget);
    expect(find.text('还没有最近记录'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ios-tab-search')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-search-field')), findsOneWidget);
    expect(find.text('还没有可搜索的媒体库'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ios-tab-settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-appearance-system')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-settings-servers')), findsOneWidget);
    expect(find.text('音乐输出'), findsNothing);
    expect(find.text('TMDB'), findsNothing);
    expect(find.text('Trakt'), findsNothing);
    expect(find.text('保险库'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'iOS app overlays the in-app PiP window above tabs without blocking them',
    (tester) async {
      await _pumpIosApp(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ReelNestApp)),
      );
      final sources = container.read(sourceRepositoryProvider);
      final session = PlaybackSession(
        sources: sources,
        records: PlaybackRepository(sources.database),
        createEngine: () => throw UnimplementedError(),
      );
      final coordinator = _PipCoordinator();
      addTearDown(() {
        session.dispose();
        coordinator.dispose();
      });
      container
          .read(iosPipControllerProvider.notifier)
          .start(
            session: session,
            backend: coordinator,
            request: const IosPlaybackRequest(
              identity: (sourceId: 'emby-1', localId: 'movie-1'),
              title: '画中画',
            ),
          );
      await tester.pump();
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-pip-surface')), findsNothing);

      // Taps outside the floating window still reach the shell beneath it.
      await tester.tap(find.byKey(const ValueKey('ios-tab-library')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-add-server')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsOneWidget);

      final before = tester.getRect(
        find.byKey(const ValueKey('ios-pip-overlay')),
      );
      await tester.drag(
        find.byKey(const ValueKey('ios-pip-overlay')),
        const Offset(-60, -100),
      );
      await tester.pump();
      final after = tester.getRect(
        find.byKey(const ValueKey('ios-pip-overlay')),
      );
      expect(after.left, lessThan(before.left - 20));
      expect(after.top, lessThan(before.top - 60));

      await tester.tap(find.byKey(const ValueKey('ios-pip-close')));
      await tester.pumpAndSettle();
      expect(coordinator.closeCalls, 1);
      expect(find.byKey(const ValueKey('ios-pip-overlay')), findsNothing);
      expect(find.byKey(const ValueKey('ios-add-server')), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('add-server sheet lists only Emby, Jellyfin and Plex', (
    tester,
  ) async {
    await _pumpIosApp(tester);
    await tester.tap(find.byKey(const ValueKey('ios-tab-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-add-server')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-server-option-emby')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-server-option-jellyfin')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-server-option-plex')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-server-option-localFolder')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('ios-server-option-url')), findsNothing);
    expect(find.byKey(const ValueKey('ios-server-option-ftp')), findsNothing);
    expect(find.text('本地文件夹'), findsNothing);
    expect(find.text('URL 媒体源'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ios-server-option-jellyfin')));
    await tester.pumpAndSettle();
    // The existing connector form opens for the chosen provider.
    expect(find.byKey(const ValueKey('jellyfin-server')), findsOneWidget);
    await tester.tap(find.text('取消').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('jellyfin-server')), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('remote server card exposes iOS management actions', (
    tester,
  ) async {
    await _pumpIosApp(tester, sources: [_remoteSource()]);
    await tester.tap(find.byKey(const ValueKey('ios-tab-library')));
    await tester.pumpAndSettle();
    expect(find.text('家庭 Emby'), findsOneWidget);
    expect(find.text('在线'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-filter-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('ios-library-layout-button')),
      findsNothing,
    );
    expect(find.text('12 项 · 192.168.1.20:8096'), findsNothing);
    expect(find.textContaining('192.168.1.20:8096'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ios-source-actions-emby-1')));
    await tester.pumpAndSettle();
    expect(find.text('立即同步'), findsOneWidget);
    expect(find.text('重命名…'), findsOneWidget);
    expect(find.text('选库与同步策略…'), findsOneWidget);
    expect(find.text('重新认证…'), findsOneWidget);
    expect(find.text('移除服务器'), findsOneWidget);
    await tester.tap(find.text('移除服务器'));
    await tester.pumpAndSettle();
    expect(find.text('移除媒体服务器？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-source-emby-1')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS source management renames a remote server', (tester) async {
    final repository = memorySources();
    addTearDown(repository.close);
    final fixture = _remoteSource();
    final source = await tester.runAsync(
      () => repository.add(
        sourceId: fixture.id,
        kind: fixture.kind,
        name: fixture.name,
        location: fixture.location,
      ),
    );
    await _pumpIosApp(
      tester,
      repositoryOverride: repository,
      sources: [source!],
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-source-actions-emby-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-source-action-rename')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-rename-sheet')),
      findsOneWidget,
    );
    final input = find.byKey(const ValueKey('ios-source-rename-input'));
    expect(
      tester.widget<CupertinoTextField>(input).controller?.text,
      '家庭 Emby',
    );

    await tester.enterText(input, '   ');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-source-rename-save')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-rename-sheet')),
      findsOneWidget,
    );

    await tester.enterText(input, '书房 Emby');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-source-rename-save')));
    await tester.pumpAndSettle();
    MediaSource? saved;
    for (var i = 0; i < 100; i++) {
      saved = await tester.runAsync(() => repository.source('emby-1'));
      if (saved?.name == '书房 Emby') break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(saved?.name, '书房 Emby');
    expect(find.byKey(const ValueKey('ios-source-rename-sheet')), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS rename failure keeps the sheet input and allows retry', (
    tester,
  ) async {
    final base = memorySources();
    final repository = _FailingRenameRepository(base);
    addTearDown(repository.close);
    final fixture = _remoteSource();
    final source = await tester.runAsync(
      () => repository.add(
        sourceId: fixture.id,
        kind: fixture.kind,
        name: fixture.name,
        location: fixture.location,
      ),
    );
    await _pumpIosApp(
      tester,
      repositoryOverride: repository,
      sources: [source!],
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-source-actions-emby-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-source-action-rename')));
    await tester.pumpAndSettle();
    final sheet = find.byKey(const ValueKey('ios-source-rename-sheet'));
    final input = find.byKey(const ValueKey('ios-source-rename-input'));
    await tester.enterText(input, '失败名称');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-source-rename-save')));
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(tester.widget<CupertinoTextField>(input).controller?.text, '失败名称');
    expect(
      find.byKey(const ValueKey('ios-source-rename-error')),
      findsOneWidget,
    );
    expect(find.text('名称保存失败'), findsOneWidget);

    await tester.enterText(input, '书房 Emby');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-source-rename-save')));
    await tester.pumpAndSettle();
    MediaSource? saved;
    for (var i = 0; i < 100; i++) {
      saved = await tester.runAsync(() => repository.source('emby-1'));
      if (saved?.name == '书房 Emby') break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(saved?.name, '书房 Emby');
    expect(sheet, findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS settings clears the cached artwork files', (tester) async {
    var clearCalls = 0;
    await _pumpIosApp(
      tester,
      extraOverrides: [
        iosClearArtworkCacheProvider.overrideWithValue(() async {
          clearCalls++;
          return 5;
        }),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-settings')));
    await tester.pumpAndSettle();
    final tile = find.byKey(const ValueKey('ios-settings-clear-artwork-cache'));
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-settings-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(tile, 240, scrollable: scroll.first);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('清除图片缓存？'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-cache-clear-confirm')));
    await tester.pumpAndSettle();
    expect(clearCalls, 1);
    expect(find.text('已删除 5 个缓存文件。'), findsOneWidget);
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();
    expect(find.text('已删除 5 个缓存文件。'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS settings changes appearance and links to media servers', (
    tester,
  ) async {
    await _pumpIosApp(tester);
    await tester.tap(find.byKey(const ValueKey('ios-tab-settings')));
    await tester.pumpAndSettle();

    final lightContext = tester.element(
      find.byKey(const ValueKey('ios-appearance-dark')),
    );
    expect(Theme.of(lightContext).brightness, Brightness.light);

    await tester.tap(find.byKey(const ValueKey('ios-appearance-dark')));
    await tester.pumpAndSettle();
    final darkContext = tester.element(
      find.byKey(const ValueKey('ios-appearance-dark')),
    );
    expect(Theme.of(darkContext).brightness, Brightness.dark);
    expect(IosPalette.of(darkContext).background, IosPalette.dark().background);

    await tester.tap(find.byKey(const ValueKey('ios-appearance-light')));
    await tester.pumpAndSettle();
    final newLightContext = tester.element(
      find.byKey(const ValueKey('ios-appearance-light')),
    );
    expect(Theme.of(newLightContext).brightness, Brightness.light);

    await tester.tap(find.byKey(const ValueKey('ios-settings-servers')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-add-server')), findsOneWidget);
    expect(find.text('还没有媒体服务器'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('cross-source search queries only remote sources', (
    tester,
  ) async {
    final repository = memorySources();
    addTearDown(repository.close);
    final home = _EmptySearchHomeRepository(repository);
    await _pumpIosApp(
      tester,
      repositoryOverride: repository,
      sources: [
        _remoteSource(),
        _remoteSource(
          id: 'plex-1',
          name: '客厅 Plex',
          kind: MediaSourceKind.plex,
        ),
      ],
      homeRepository: home,
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-search')));
    await tester.pumpAndSettle();
    expect(find.text('跨 2 个媒体服务器搜索'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('ios-search-field')),
      '沙丘',
    );
    await tester.pumpAndSettle();
    expect(find.text('未找到“沙丘”'), findsOneWidget);

    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ios-search-field')), '');
    await tester.pumpAndSettle();
    expect(find.text('最近搜索'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-search-history-沙丘')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-search-clear-history')));
    await tester.pumpAndSettle();
    expect(find.text('最近搜索'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS search history persists and restores across launches', (
    tester,
  ) async {
    const historyKey = 'ios.search.history';
    final repository = memorySources();
    addTearDown(repository.close);
    final source = _remoteSource();
    final home = _EmptySearchHomeRepository(repository);
    Future<String?> storedHistory() {
      return tester.runAsync<String?>(
        () => repository.database.preferenceValue(historyKey),
      );
    }

    await _pumpIosApp(
      tester,
      repositoryOverride: repository,
      sources: [source],
      homeRepository: home,
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ios-search-field')),
      '沙丘',
    );
    await tester.pumpAndSettle();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    String? persisted;
    for (var i = 0; i < 100; i++) {
      persisted = await storedHistory();
      if (persisted == jsonEncode(['沙丘'])) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(persisted, jsonEncode(['沙丘']));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pumpIosApp(
      tester,
      repositoryOverride: repository,
      sources: [source],
      homeRepository: home,
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-search')));
    await tester.pumpAndSettle();
    final restored = find.byKey(const ValueKey('ios-search-history-沙丘'));
    for (var i = 0; i < 100 && restored.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(restored, findsOneWidget);
    expect(find.text('最近搜索'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ios-search-clear-history')));
    await tester.pumpAndSettle();
    String? cleared = 'pending';
    for (var i = 0; i < 100; i++) {
      cleared = await storedHistory();
      if (cleared == null) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(cleared, isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS search filters results by type and source', (tester) async {
    final repository = memorySources();
    addTearDown(repository.close);
    final emby = _remoteSource();
    final jellyfin = _remoteSource(
      id: 'jellyfin-1',
      name: '家庭 Jellyfin',
      kind: MediaSourceKind.jellyfin,
    );
    final embyMovie = _shellVideo(emby, 'emby-movie', '沙丘');
    final jellyfinSeries = _shellVideo(
      jellyfin,
      'jellyfin-series',
      '沙丘：预言',
      type: 'tvShow',
    );
    final home = _FilterSearchHomeRepository(repository, {
      emby.id: [embyMovie],
      jellyfin.id: [jellyfinSeries],
    });
    await _pumpIosApp(
      tester,
      repositoryOverride: repository,
      sources: [emby, jellyfin],
      homeRepository: home,
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-search')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ios-search-field')),
      '沙丘',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-search-type-all')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-search-result-emby-1-emby-movie')),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey('ios-search-result-jellyfin-1-jellyfin-series'),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('ios-search-source-jellyfin-1')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-search-result-emby-1-emby-movie')),
      findsNothing,
    );
    expect(
      find.byKey(
        const ValueKey('ios-search-result-jellyfin-1-jellyfin-series'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('ios-search-type-movie')));
    await tester.pumpAndSettle();
    expect(find.text('当前筛选下没有匹配内容'), findsOneWidget);
    await tester.tap(find.text('清除筛选'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-search-result-emby-1-emby-movie')),
      findsOneWidget,
    );
    expect(
      find.byKey(
        const ValueKey('ios-search-result-jellyfin-1-jellyfin-series'),
      ),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS settings opens favorites and watchlist collections', (
    tester,
  ) async {
    final repository = memorySources();
    addTearDown(repository.close);
    final source = _remoteSource();
    final favorite = _shellVideo(
      source,
      'movie-favorite',
      '星际穿越',
      favorite: true,
    );
    final watchlist = _shellVideo(
      source,
      'movie-watchlist',
      '霸王别姬',
      watchlist: true,
    );
    final home = _PagedHomeRepository(repository, {
      HomeCollection.favorites: [favorite],
      HomeCollection.watchlist: [watchlist],
    });
    await _pumpIosApp(
      tester,
      repositoryOverride: repository,
      sources: [source],
      homeRepository: home,
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-settings')));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-settings-scroll')),
      matching: find.byType(Scrollable),
    );
    final favorites = find.byKey(const ValueKey('ios-settings-favorites'));
    await tester.scrollUntilVisible(favorites, 220, scrollable: scroll.first);
    await tester.tap(favorites);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-collection-back')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-movie-favorite')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ios-collection-back')));
    await tester.pumpAndSettle();

    final watchList = find.byKey(const ValueKey('ios-settings-watchlist'));
    await tester.scrollUntilVisible(watchList, 200, scrollable: scroll.first);
    await tester.tap(watchList);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-collection-back')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-movie-watchlist')),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS settings collection entries explain missing server', (
    tester,
  ) async {
    await _pumpIosApp(tester);
    await tester.tap(find.byKey(const ValueKey('ios-tab-settings')));
    await tester.pumpAndSettle();
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-settings-scroll')),
      matching: find.byType(Scrollable),
    );
    final favorites = find.byKey(const ValueKey('ios-settings-favorites'));
    await tester.scrollUntilVisible(favorites, 220, scrollable: scroll.first);
    await tester.tap(favorites);
    await tester.pumpAndSettle();
    expect(find.text('尚未连接媒体服务器'), findsOneWidget);
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();
    expect(find.text('尚未连接媒体服务器'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS settings opens the global playback settings page', (
    tester,
  ) async {
    final repository = memorySources();
    addTearDown(repository.close);
    await _pumpIosApp(tester, repositoryOverride: repository);
    await tester.tap(find.byKey(const ValueKey('ios-tab-settings')));
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('ios-settings-playback'));
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-settings-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(entry, 200, scrollable: scroll.first);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('播放设置'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-playback-end-action')),
      findsOneWidget,
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('ios-playback-auto-mark-watched')),
        matching: find.byType(CupertinoSwitch),
      ),
    );
    await tester.pumpAndSettle();
    final options = await tester.runAsync(
      () => PlayerPreferencesRepository(repository.database).options,
    );
    expect(options!.autoMarkWatched, isFalse);
    await tester.tap(find.byKey(const ValueKey('ios-playback-settings-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-settings-playback')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS ratings settings saves, tests and clears MDBList key', (
    tester,
  ) async {
    await _pumpIosApp(tester, ratingsClient: _FakeRatingsClient());
    await tester.tap(find.byKey(const ValueKey('ios-tab-settings')));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('ios-ratings-key-input'));
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-settings-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(input, 280, scrollable: scroll.first);
    expect(find.text('未配置'), findsOneWidget);
    await tester.enterText(input, 'valid-key');
    await tester.tap(find.byKey(const ValueKey('ios-ratings-key-save')));
    await tester.pumpAndSettle();
    expect(find.text('已配置'), findsOneWidget);
    expect(find.text('已保存并通过连接测试。'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-ratings-key-clear')));
    await tester.pumpAndSettle();
    expect(find.text('未配置'), findsOneWidget);
    expect(find.text('已清除 MDBList API Key。'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS library tab can sync every remote source at once', (
    tester,
  ) async {
    final emby = _remoteSource();
    final jellyfin = _remoteSource(
      id: 'jellyfin-1',
      name: '家庭 Jellyfin',
      kind: MediaSourceKind.jellyfin,
    );
    await _pumpIosApp(
      tester,
      sources: [emby, jellyfin],
      extraOverrides: [
        sourceScansProvider.overrideWith(RecordingSourceScans.new),
      ],
    );
    final scans = ProviderScope.containerOf(
      tester.element(find.byType(ReelNestApp)),
    ).read(sourceScansProvider.notifier) as RecordingSourceScans;
    await tester.tap(find.byKey(const ValueKey('ios-tab-library')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-sync-all-sources')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-sync-all-sources')));
    await tester.pump();
    expect(scans.scannedAll, [
      [emby.id, jellyfin.id],
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

class _FakeRatingsClient implements RatingsClient {
  @override
  Future<List<MediaRating>> fetchRatings({
    required String mediaType,
    String? tmdbId,
    String? imdbId,
    required String apiKey,
    ScanCancellation? cancellation,
  }) async => const [];

  @override
  Future<void> validateKey(
    String apiKey, {
    ScanCancellation? cancellation,
  }) async {
    if (apiKey != 'valid-key') throw const RatingsFailure('invalid');
  }
}

class _FailingRenameRepository extends SourceRepository {
  _FailingRenameRepository(SourceRepository base)
    : super(database: base.database, adapters: const {});

  @override
  Future<MediaSource> updateSettings(
    String id, {
    String? name,
    bool? recursive,
    bool? ignoreHidden,
    SourceMediaType? mediaType,
    int? minimumFileSize,
    SourceOptions? options,
    bool allowDuringScan = false,
  }) {
    if (name == '失败名称') {
      return Future.error(const SourceFailure('名称保存失败'));
    }
    return super.updateSettings(
      id,
      name: name,
      recursive: recursive,
      ignoreHidden: ignoreHidden,
      mediaType: mediaType,
      minimumFileSize: minimumFileSize,
      options: options,
      allowDuringScan: allowDuringScan,
    );
  }
}
