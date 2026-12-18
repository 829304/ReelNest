import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Size, Theme;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/domain/video_library.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/application/ios_home_providers.dart';
import 'package:reelnest/features/home/domain/home_recommendation.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/home/presentation/ios/ios_home_navigation.dart';
import 'package:reelnest/features/home/presentation/ios/ios_home_widgets.dart';
import 'package:reelnest/features/metadata/application/tmdb_providers.dart';
import 'package:reelnest/features/playback/application/online_subtitle_providers.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/presentation/media_server_brand_mark.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';
import 'package:reelnest/shell/ios_dock.dart';
import 'package:reelnest/shell/ios_shell.dart';

import 'support/fake_online_subtitle_settings.dart';
import 'support/fake_tmdb_settings.dart';
import 'support/memory_credential_store.dart';
import 'support/test_database.dart';

MediaSource _source({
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

HomeVideo _video(
  MediaSource source,
  String id,
  String title, {
  String type = 'movie',
  double? rating,
  List<String> genres = const [],
  String? overview,
  int? year,
  int? seasonNumber,
  int? episodeNumber,
  double progress = 0,
  DateTime? lastPlayedAt,
  DateTime? updatedAt,
}) {
  final identity = (sourceId: source.id, localId: id);
  final duration = const Duration(minutes: 100);
  return HomeVideo(
    source: source,
    entry: VideoLibraryEntry(
      item: IndexedMedia(
        identity: identity,
        title: title,
        type: type,
        bytes: 1024,
        modified: DateTime(2026, 1, 1),
        year: year,
        seasonNumber: seasonNumber,
        episodeNumber: episodeNumber,
        parentId: type == 'episode' ? 'series-parent' : null,
        overview: overview,
        updatedAt: updatedAt ?? DateTime(2026, 1, 2),
        remote: RemoteMediaMetadata(
          externalId: id,
          libraryId: 'library-1',
          libraryName: '电影',
          rating: rating,
          genres: genres,
        ),
      ),
      record: PlaybackRecord(
        identity: identity,
        position: Duration(
          milliseconds: (duration.inMilliseconds * progress).round(),
        ),
        duration: progress > 0 ? duration : Duration.zero,
        lastPlayedAt: lastPlayedAt,
      ),
      createdAt: DateTime(2026, 1, 1),
    ),
  );
}

Future<void> _pumpHome(
  WidgetTester tester, {
  List<MediaSource> sources = const [],
  HomeRecommendation? board,
  Map<String, HomeRecommendation>? boards,
  Map<HomeCollection, List<HomeVideo>> collections = const {},
  Map<String, Map<HomeCollection, List<HomeVideo>>>? sourceCollections,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 852);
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
        sourcesProvider.overrideWith((ref) async => sources),
        sidebarSourcesProvider.overrideWith((ref) async => sources),
        sourceReachabilityProvider.overrideWith(
          (ref) async => {for (final source in sources) source.id: true},
        ),
        appVersionProvider.overrideWith(
          (ref) async => AppVersion.parse('0.1.0+1')!,
        ),
        homeRecommendationProvider.overrideWith(
          (ref) async => board ?? const HomeRecommendation(),
        ),
        homeCollectionProvider.overrideWith(
          (ref, collection) => HomeCollectionState(
            items: collections[collection] ?? const <HomeVideo>[],
          ),
        ),
        iosHomeActiveRecommendationProvider.overrideWith((ref) async {
          if (boards != null) {
            final active = ref.watch(iosActiveSourceProvider);
            return boards[active?.id] ?? const HomeRecommendation();
          }
          return board ?? const HomeRecommendation();
        }),
        iosHomeCollectionProvider.overrideWith((ref, collection) {
          if (sourceCollections != null) {
            final active = ref.watch(iosActiveSourceProvider);
            return HomeCollectionState(
              items:
                  sourceCollections[active?.id]?[collection] ??
                  const <HomeVideo>[],
            );
          }
          return HomeCollectionState(
            items: collections[collection] ?? const <HomeVideo>[],
          );
        }),
        homeSeedProvider.overrideWith((ref, id) async {}),
      ],
      child: const ReelNestApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('iOS media preview route matches and decodes a home card identity', () {
    final identity = (sourceId: 'emby-1', localId: 'movie:星际穿越/1');
    final location = iosMediaPreviewLocation(identity);
    expect(location, startsWith('/media/emby-1/'));
    final key = Uri.parse(location).pathSegments.last;
    expect(
      iosMediaPreviewIdentity(sourceId: 'emby-1', mediaKey: key),
      identity,
    );
    expect(iosMediaPreviewIdentity(sourceId: 'emby-1', mediaKey: ''), isNull);
  });

  testWidgets('iOS home shows hero, rows and opens the preview page', (
    tester,
  ) async {
    final source = _source();
    final hero = _video(
      source,
      'movie-1',
      '星际穿越',
      rating: 9.2,
      genres: const ['科幻', '冒险'],
      overview: '近未来地球荒芜，一群探险者穿越虫洞，为人类寻找新的家园。',
      year: 2014,
    );
    final episode = _video(
      source,
      'episode-1',
      '第一集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 1,
      progress: .42,
      year: 2023,
      lastPlayedAt: DateTime(2026, 1, 3),
    );
    final recent = _video(
      source,
      'series-1',
      '漫长的季节',
      type: 'tvShow',
      rating: 9.4,
      genres: const ['悬疑'],
      year: 2023,
    );
    final high = _video(
      source,
      'movie-2',
      '沙丘：第二部',
      rating: 8.8,
      genres: const ['科幻'],
      year: 2024,
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(
        hero: [hero],
        highRated: [high],
        series: [recent],
        recentSeries: [recent],
        genre: '科幻',
      ),
      collections: {
        HomeCollection.continueWatching: [episode],
        HomeCollection.recentSeries: [recent],
        HomeCollection.highRated: [high],
        HomeCollection.seriesRecommendations: [recent],
        HomeCollection.recentlyPlayed: [hero, high],
      },
    );

    expect(find.byKey(const ValueKey('ios-home-hero')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-hero-title-0')), findsOneWidget);
    expect(find.text('星际穿越'), findsWidgets);
    expect(find.text('继续观看'), findsOneWidget);
    expect(find.text('最近添加'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-home-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-home-sources')), findsOneWidget);
    expect(find.text('家庭 Emby'), findsOneWidget);
    expect(find.text('ReelNest'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-preview-back')), findsOneWidget);
    expect(find.textContaining('完整详情页与 iOS 播放页将在后续批次接入。'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-preview-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-home-hero')), findsOneWidget);

    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('高分精选'),
      300,
      scrollable: scroll.first,
    );
    expect(find.text('高分精选'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('剧集推荐'),
      300,
      scrollable: scroll.first,
    );
    expect(find.text('剧集推荐'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('最近播放'),
      300,
      scrollable: scroll.first,
    );
    expect(find.text('最近播放'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-home-card-highRated-emby-1-movie-2')),
      -300,
      scrollable: scroll.first,
    );
    await tester.tap(
      find.byKey(const ValueKey('ios-home-card-highRated-emby-1-movie-2')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-preview-back')), findsOneWidget);
    expect(find.text('沙丘：第二部'), findsWidgets);
    expect(find.textContaining('完整详情页与 iOS 播放页将在后续批次接入。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ios-preview-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-preview-back')), findsNothing);
    expect(find.byKey(const ValueKey('ios-home-sources')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'iOS home shows six hero slides and fits the continue banner above dock',
    (tester) async {
      final source = _source();
      final heroes = List.generate(
        6,
        (index) => _video(
          source,
          'hero-$index',
          '精选影片 $index',
          rating: 9.5 - index * .1,
          year: 2020 + index,
        ),
      );
      final episode = _video(
        source,
        'episode-1',
        '第一集',
        type: 'episode',
        seasonNumber: 1,
        episodeNumber: 1,
        progress: .42,
        year: 2023,
        lastPlayedAt: DateTime(2026, 1, 3),
      );
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: heroes),
        collections: {
          HomeCollection.continueWatching: [episode],
        },
      );
      final hero = tester.widget<IosHomeHero>(find.byType(IosHomeHero));
      expect(hero.items, hasLength(6));
      expect(find.byKey(const ValueKey('ios-hero-dot-5')), findsWidgets);

      final card = find.byKey(
        const ValueKey('ios-home-card-continueWatching-emby-1-episode-1'),
      );
      expect(card, findsOneWidget);
      final bottom = tester.getBottomLeft(card).dy;
      // 852 viewport - 8 dock bottom - 56 dock height - 10 gap.
      expect(bottom, closeTo(778, 2));
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('iOS library menu switches active library and shows brand logo', (
    tester,
  ) async {
    final emby = _source();
    final jellyfin = _source(
      id: 'jellyfin-1',
      name: '家庭 Jellyfin',
      kind: MediaSourceKind.jellyfin,
    );
    final embyHero = _video(emby, 'movie-1', '星际穿越', rating: 9.2, year: 2014);
    final jellyfinHero = _video(
      jellyfin,
      'movie-2',
      '沙丘：第二部',
      rating: 8.8,
      year: 2024,
    );
    await _pumpHome(
      tester,
      sources: [emby, jellyfin],
      boards: {
        emby.id: HomeRecommendation(hero: [embyHero]),
        jellyfin.id: HomeRecommendation(hero: [jellyfinHero]),
      },
      sourceCollections: {
        emby.id: {
          HomeCollection.continueWatching: [embyHero],
        },
        jellyfin.id: {
          HomeCollection.continueWatching: [jellyfinHero],
        },
      },
    );
    expect(find.text('家庭 Emby'), findsOneWidget);
    expect(
      tester
          .widget<MediaServerBrandMark>(
            find.byKey(const ValueKey('ios-home-source-brand')),
          )
          .kind,
      MediaSourceKind.emby,
    );
    expect(find.byKey(const ValueKey('ios-hero-title-0')), findsOneWidget);
    expect(find.text('星际穿越'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('ios-home-sources')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-library-menu-add')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-menu-refresh')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-library-menu-settings')),
      findsOneWidget,
    );
    expect(find.text('添加媒体库'), findsOneWidget);
    expect(find.text('刷新首页'), findsOneWidget);
    expect(find.text('媒体库设置（家庭 Emby）'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-menu-source-jellyfin-1')),
      findsOneWidget,
    );
    expect(find.text('家庭 Jellyfin'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('ios-library-menu-source-jellyfin-1')),
    );
    await tester.pumpAndSettle();
    expect(find.text('家庭 Jellyfin'), findsOneWidget);
    expect(
      tester
          .widget<MediaServerBrandMark>(
            find.byKey(const ValueKey('ios-home-source-brand')),
          )
          .kind,
      MediaSourceKind.jellyfin,
    );
    expect(find.text('沙丘：第二部'), findsWidgets);
    expect(find.text('星际穿越'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ios-home-sources')));
    await tester.pumpAndSettle();
    expect(find.text('媒体库设置（家庭 Jellyfin）'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-menu-source-emby-1')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ios-library-menu-refresh')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-library-menu-add')), findsNothing);
    expect(find.text('沙丘：第二部'), findsWidgets);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('recent tab shows browsing history and recently played', (
    tester,
  ) async {
    final source = _source();
    final hero = _video(source, 'movie-1', '星际穿越', rating: 9.2, year: 2014);
    final played = _video(
      source,
      'movie-2',
      '沙丘：第二部',
      rating: 8.8,
      year: 2024,
      progress: .3,
      lastPlayedAt: DateTime(2026, 1, 3),
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [hero]),
      collections: {
        HomeCollection.recentlyPlayed: [played],
      },
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-recent')));
    await tester.pumpAndSettle();
    expect(find.text('浏览记录与最近播放'), findsOneWidget);
    expect(find.text('最近播放'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-recent-played-emby-1-movie-2')),
      findsOneWidget,
    );
    expect(find.text('最近浏览'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey('ios-recent-played-emby-1-movie-2')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-preview-back')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-preview-back')));
    await tester.pumpAndSettle();

    expect(find.text('最近浏览'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-recent-browsed-emby-1-movie-2')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ios-recent-clear')));
    await tester.pumpAndSettle();
    expect(find.text('最近浏览'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS dock collapses on scroll down and expands from home', (
    tester,
  ) async {
    final source = _source();
    final hero = _video(source, 'movie-1', '星际穿越', rating: 9.2, year: 2014);
    final other = _video(source, 'movie-2', '沙丘：第二部', rating: 8.8, year: 2024);
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [hero], highRated: [other]),
      collections: {
        HomeCollection.continueWatching: [hero],
        HomeCollection.recentSeries: [hero],
        HomeCollection.recentlyPlayed: [hero, other],
      },
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(IosShell)),
    );
    expect(container.read(iosDockCollapsedProvider), isFalse);

    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.drag(scroll.first, const Offset(0, -520));
    await tester.pumpAndSettle();
    expect(container.read(iosDockCollapsedProvider), isTrue);

    await tester.tap(find.byKey(const ValueKey('ios-tab-home-mini')));
    await tester.pumpAndSettle();
    expect(container.read(iosDockCollapsedProvider), isFalse);

    await tester.tap(find.byKey(const ValueKey('ios-tab-home')));
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(scroll.first).position.pixels, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS home keeps the connection onboarding when empty', (
    tester,
  ) async {
    await _pumpHome(tester);
    expect(find.text('连接你的媒体服务器'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-home-add-server')), findsOneWidget);
    expect(find.text('Emby'), findsOneWidget);
    expect(find.text('Jellyfin'), findsOneWidget);
    expect(find.text('Plex'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-home-hero')), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS home shows the empty library state for an idle server', (
    tester,
  ) async {
    final source = _source();
    await _pumpHome(tester, sources: [source]);
    expect(find.text('还没有可展示的影片'), findsOneWidget);
    expect(find.text('管理媒体服务器'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-home-hero')), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS home warm palette differs between light and dark', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await _pumpHome(tester);
    final lightBg = Theme.of(tester.element(find.text('连接你的媒体服务器')))
        .scaffoldBackgroundColor;
    expect(lightBg, const Color(0xFFF6F1E8));

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    final darkBg = Theme.of(tester.element(find.text('连接你的媒体服务器')))
        .scaffoldBackgroundColor;
    expect(darkBg, const Color(0xFF0D0A07));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
