import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Theme;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/domain/video_library.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/application/ios_home_providers.dart';
import 'package:reelnest/features/home/domain/home_recommendation.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';

MediaSource _source({
  String id = 'emby-demo',
  String name = '家庭 Emby',
  MediaSourceKind kind = MediaSourceKind.emby,
}) => MediaSource(
  id: id,
  kind: kind,
  name: name,
  location: Uri(
    scheme: 'emby',
    host: '192.168.1.20',
    port: 8096,
    path: '/$id',
  ).toString(),
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
  itemCount: 128,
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
        updatedAt: DateTime(2026, 1, 2),
        remote: RemoteMediaMetadata(
          externalId: id,
          libraryId: type == 'tvShow' || type == 'episode'
              ? 'library-shows'
              : 'library-movies',
          libraryName: type == 'tvShow' || type == 'episode' ? '电视剧' : '电影',
          collectionType: type == 'tvShow' || type == 'episode'
              ? 'tvshows'
              : 'movies',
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS home preview screenshots', (tester) async {
    final source = _source();
    final jellyfin = _source(
      id: 'jellyfin-demo',
      name: '家庭 Jellyfin',
      kind: MediaSourceKind.jellyfin,
    );
    final interstellar = _video(
      source,
      'movie-interstellar',
      '星际穿越',
      rating: 9.2,
      genres: const ['科幻', '冒险'],
      overview: '近未来地球荒芜，一群探险者穿越虫洞，为人类寻找新的家园。',
      year: 2014,
    );
    final dune = _video(
      source,
      'movie-dune-2',
      '沙丘：第二部',
      rating: 8.8,
      genres: const ['科幻', '冒险'],
      overview: '保罗·厄崔迪与弗雷曼人联手，踏上复仇与预言之路。',
      year: 2024,
    );
    final longSeason = _video(
      source,
      'series-long-season',
      '漫长的季节',
      type: 'tvShow',
      rating: 9.4,
      genres: const ['悬疑', '剧情'],
      overview: '一桩跨越二十年的悬案，串起东北小城三个时代的命运。',
      year: 2023,
    );
    final episode1 = _video(
      source,
      'episode-long-1',
      '第一集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 1,
      progress: .42,
      year: 2023,
      lastPlayedAt: DateTime(2026, 1, 4),
    );
    final episode2 = _video(
      source,
      'episode-long-2',
      '第二集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 2,
      progress: .73,
      year: 2023,
      lastPlayedAt: DateTime(2026, 1, 3),
    );
    final blosssoms = _video(
      source,
      'series-blossoms',
      '繁花',
      type: 'tvShow',
      rating: 8.5,
      genres: const ['剧情'],
      year: 2023,
    );
    final threeBody = _video(
      source,
      'series-three-body',
      '三体',
      type: 'tvShow',
      rating: 8.7,
      genres: const ['科幻'],
      year: 2023,
    );
    final oppenheimer = _video(
      source,
      'movie-oppenheimer',
      '奥本海默',
      rating: 8.9,
      genres: const ['传记', '历史'],
      overview: '一位物理学家在时代洪流中，改变了人类历史的走向。',
      year: 2023,
    );
    final farewell = _video(
      source,
      'movie-farewell',
      '霸王别姬',
      rating: 9.6,
      genres: const ['剧情'],
      year: 1993,
    );
    final darkKnight = _video(
      source,
      'movie-dark-knight',
      '黑暗骑士',
      rating: 9.0,
      genres: const ['动作'],
      year: 2008,
    );
    final blackMirror = _video(
      source,
      'series-black-mirror',
      '黑镜',
      type: 'tvShow',
      rating: 8.8,
      genres: const ['科幻'],
      year: 2011,
    );

    final board = HomeRecommendation(
      hero: [
        interstellar,
        dune,
        longSeason,
        oppenheimer,
        farewell,
        darkKnight,
      ],
      series: [threeBody, blosssoms, blackMirror],
      highRated: [farewell, interstellar, darkKnight, oppenheimer, dune],
      recentSeries: [longSeason, blosssoms, threeBody, blackMirror],
      genre: '科幻',
    );
    final collections = <HomeCollection, List<HomeVideo>>{
      HomeCollection.continueWatching: [episode1, episode2],
      HomeCollection.recentSeries: [longSeason, blosssoms, threeBody],
      HomeCollection.highRated: [farewell, interstellar, darkKnight],
      HomeCollection.seriesRecommendations: [threeBody, blosssoms, blackMirror],
      HomeCollection.recentlyPlayed: [interstellar, dune, oppenheimer],
    };

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourcesProvider.overrideWith((ref) async => [source, jellyfin]),
          sidebarSourcesProvider.overrideWith(
            (ref) async => [source, jellyfin],
          ),
          sourceReachabilityProvider.overrideWith(
            (ref) async => {source.id: true, jellyfin.id: true},
          ),
          appVersionProvider.overrideWith(
            (ref) async => AppVersion.parse('0.1.0+1')!,
          ),
          homeRecommendationProvider.overrideWith((ref) async => board),
          homeCollectionProvider.overrideWith(
            (ref, collection) => HomeCollectionState(
              items: collections[collection] ?? const <HomeVideo>[],
            ),
          ),
          iosHomeActiveRecommendationProvider.overrideWith((ref) async {
            final active = ref.watch(iosActiveSourceProvider);
            return active?.id == source.id
                ? board
                : const HomeRecommendation();
          }),
          iosHomeCollectionProvider.overrideWith((ref, collection) {
            final active = ref.watch(iosActiveSourceProvider);
            if (active?.id != source.id) return const HomeCollectionState();
            return HomeCollectionState(
              items: collections[collection] ?? const <HomeVideo>[],
            );
          }),
          homeSeedProvider.overrideWith((ref, id) async {}),
        ],
        child: const ReelNestApp(),
      ),
    );

    Future<void> waitFor(
      String stage,
      bool Function() ready, {
      int attempts = 240,
    }) async {
      for (var i = 0; i < attempts; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        if (ready()) return;
      }
      fail('Timed out at $stage');
    }

    Future<void> settle([int ms = 400]) async {
      await tester.pump();
      await Future<void>.delayed(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> shot(String name, {int holdMs = 2600}) async {
      // ignore: avoid_print
      print('IOS_SHOT:$name');
      await Future<void>.delayed(Duration(milliseconds: holdMs));
      await tester.pump();
    }

    Future<void> tapKey(String key) async {
      final finder = find.byKey(ValueKey(key));
      await waitFor(key, () => finder.evaluate().isNotEmpty);
      await tester.tap(finder);
      await settle();
    }

    await waitFor(
      'iOS home preview',
      () => find.byKey(const ValueKey('ios-home-hero')).evaluate().isNotEmpty,
    );
    expect(find.text('ReelNest'), findsNothing);
    expect(find.byKey(const ValueKey('ios-hero-title-0')), findsOneWidget);

    // Deterministic light theme.
    await tapKey('ios-tab-settings');
    await tapKey('ios-appearance-light');
    await tapKey('ios-tab-home');
    await waitFor(
      'home light',
      () => find.byKey(const ValueKey('ios-home-hero')).evaluate().isNotEmpty,
    );
    await settle(700);
    await shot('home-content-light-top');

    await tapKey('ios-home-sources');
    await settle(350);
    expect(find.text('添加媒体库'), findsOneWidget);
    expect(find.text('刷新首页'), findsOneWidget);
    expect(find.text('媒体库设置（家庭 Emby）'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-menu-source-jellyfin-demo')),
      findsOneWidget,
    );
    await shot('home-library-menu-light');
    await tester.tapAt(const Offset(360, 240));
    await settle(350);
    expect(find.text('添加媒体库'), findsNothing);

    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.drag(scroll.first, const Offset(0, -620));
    await settle(700);
    await shot('home-content-light-rails');

    // Scrolling down collapsed the dock into the compact home button.
    await tapKey('ios-tab-home-mini');
    await settle(400);
    await shot('home-content-light-dock-expanded');

    // Verify a card opens the staged preview route on the simulator.
    await tester.tap(
      find.byKey(
        const ValueKey('ios-home-card-highRated-emby-demo-movie-farewell'),
      ),
    );
    await waitFor(
      'media preview',
      () =>
          find.byKey(const ValueKey('ios-preview-back')).evaluate().isNotEmpty,
    );
    await settle(700);
    await shot('media-preview-light');
    await tapKey('ios-preview-back');

    // Browsing history recorded the opened item for the 最近 tab.
    await tapKey('ios-tab-recent');
    await waitFor('recent tab', () => find.text('最近浏览').evaluate().isNotEmpty);
    expect(
      find.byKey(const ValueKey('ios-recent-browsed-emby-demo-movie-farewell')),
      findsOneWidget,
    );
    await settle(600);
    await shot('recent-light');

    // Back to the top, then dark theme.
    await tapKey('ios-tab-home');
    await settle(900);
    expect(
      tester.state<ScrollableState>(scroll.first).position.pixels,
      0,
    );
    await tapKey('ios-tab-settings');
    await tapKey('ios-appearance-dark');
    await waitFor(
      'dark theme',
      () =>
          Theme.of(
            tester.element(find.byKey(const ValueKey('ios-appearance-dark'))),
          ).brightness ==
          Brightness.dark,
    );
    await tapKey('ios-tab-home');
    await waitFor(
      'home dark',
      () => find.byKey(const ValueKey('ios-home-hero')).evaluate().isNotEmpty,
    );
    await settle(700);
    await shot('home-content-dark-top');
    await tester.drag(scroll.first, const Offset(0, -620));
    await settle(700);
    await shot('home-content-dark-rails');
    await tapKey('ios-tab-home-mini');
    await tapKey('ios-tab-home');
    await settle(700);
    expect(
      tester
          .state<ScrollableState>(
            find
                .descendant(
                  of: find.byKey(
                    const PageStorageKey<String>('ios-home-scroll'),
                  ),
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels,
      0,
    );

    await tapKey('ios-tab-settings');
    await tapKey('ios-appearance-system');
    await settle(500);
  });
}
