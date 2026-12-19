import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/material.dart' show Brightness, Size, Theme;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_detail.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/domain/video_library.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/application/ios_detail_artwork_providers.dart';
import 'package:reelnest/features/home/application/ios_detail_providers.dart';
import 'package:reelnest/features/home/application/ios_home_providers.dart';
import 'package:reelnest/features/home/domain/home_recommendation.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/home/presentation/ios/ios_home_navigation.dart';
import 'package:reelnest/features/home/presentation/ios/ios_home_widgets.dart';
import 'package:reelnest/features/library/application/video_preferences_provider.dart';
import 'package:reelnest/features/metadata/application/tmdb_providers.dart';
import 'package:reelnest/features/playback/application/online_subtitle_providers.dart';
import 'package:reelnest/features/ratings/application/ratings_providers.dart';
import 'package:reelnest/features/ratings/domain/media_rating.dart';
import 'package:reelnest/features/ratings/data/ratings_settings_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/data/emby_detail_repository.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/presentation/media_server_brand_mark.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';
import 'package:reelnest/platform/share_text.dart';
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
  String? libraryName,
  String? collectionType,
  int? tmdbId,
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
          tmdbId: tmdbId,
          libraryId: type == 'tvShow' || type == 'episode'
              ? 'library-shows'
              : 'library-movies',
          libraryName:
              libraryName ??
              (type == 'tvShow' || type == 'episode' ? '电视剧' : '电影'),
          collectionType:
              collectionType ??
              (type == 'tvShow' || type == 'episode' ? 'tvshows' : 'movies'),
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
  int backdropCount = 0,
  List<EmbyPerson> cast = const [],
  EmbyDetail Function(MediaIdentity identity)? detailBuilder,
  MediaRatings? mediaRatings,
  IosMovieArtwork? movieArtwork,
  IosMovieArtwork? coverArtwork,
  Uint8List? logoBytes,
  List<Override> extraOverrides = const [],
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
        embyDetailProvider.overrideWith(
          (ref, key) => Stream.value(
            EmbyDetailSnapshot(
              detailBuilder?.call(key.identity) ??
                  EmbyDetail(
                    itemId: key.identity.localId,
                    people: cast,
                    backdropCount: backdropCount,
                    hasPoster: true,
                    technical: const EmbyTechnicalInfo(
                      durationMs: 6000000,
                      width: 1920,
                      height: 1080,
                      videoCodec: 'h264',
                    ),
                  ),
              DateTime(2026, 1, 2),
            ),
          ),
        ),
        embyDetailImageProvider.overrideWith(
          (ref, key) async => base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
          ),
        ),
        iosMovieRemoteArtworkProvider.overrideWith(
          (ref, key) async => movieArtwork,
        ),
        iosMovieCoverArtworkProvider.overrideWith(
          (ref, key) async => coverArtwork,
        ),
        iosMovieLogoProvider.overrideWith(
          (ref, key) async => logoBytes == null
              ? null
              : IosMovieLogo(bytes: logoBytes, luminance: .9),
        ),
        mediaRatingsProvider.overrideWith((ref, key) async => mediaRatings),
        ...extraOverrides,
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
    expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-play')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-overview')), findsOneWidget);
    expect(find.text('简介'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('ios-detail-back')));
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
    expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
    expect(find.text('沙丘：第二部'), findsWidgets);
    expect(find.byKey(const ValueKey('ios-detail-play')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ios-detail-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-back')), findsNothing);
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

  testWidgets('iOS detail shows series seasons episodes progress and stills', (
    tester,
  ) async {
    final source = _source();
    final series = _video(
      source,
      'series-1',
      '漫长的季节',
      type: 'tvShow',
      rating: 9.4,
      genres: const ['悬疑'],
      overview: '一桩跨越二十年的悬案。',
      year: 2023,
    );
    final episode1 = _video(
      source,
      'episode-1',
      '第一集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 1,
      overview: '故事开始。',
    );
    final episode2 = _video(
      source,
      'episode-2',
      '第二集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 2,
      overview: '线索浮现。',
    );
    final episode3 = _video(
      source,
      'episode-3',
      '第三集',
      type: 'episode',
      seasonNumber: 2,
      episodeNumber: 1,
      overview: '新的篇章。',
    );
    final ep2Identity = episode2.item.identity;
    final ep2Record = PlaybackRecord(
      identity: ep2Identity,
      position: const Duration(minutes: 25),
      duration: const Duration(minutes: 50),
      lastPlayedAt: DateTime(2026, 1, 3),
    );
    final video = HomeVideo(
      source: source,
      entry: series.entry.withEpisodePlayback([ep2Record]),
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [video]),
      backdropCount: 3,
      cast: const [
        EmbyPerson(
          key: 'p1',
          name: '范伟',
          role: '王响',
          category: 'cast',
        ),
        EmbyPerson(
          key: 'p2',
          name: '秦昊',
          role: '龚彪',
          category: 'cast',
        ),
      ],
      extraOverrides: [
        sourceSeasonsProvider.overrideWith(
          (ref, identity) async => const [
            IndexedSeason(number: 1, episodeCount: 2),
            IndexedSeason(number: 2, episodeCount: 1),
          ],
        ),
        iosSeasonEpisodesProvider.overrideWith(
          (ref, key) async => key.season == 1
              ? [episode1.item, episode2.item]
              : [episode3.item],
        ),
        playbackRecordProvider.overrideWith(
          (ref, id) async => id == ep2Identity
              ? ep2Record
              : PlaybackRecord(identity: id),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
    expect(find.text('漫长的季节'), findsWidgets);
    expect(find.text('继续播放'), findsOneWidget);
    expect(find.textContaining('已观看 25:00 / 50:00'), findsOneWidget);
    expect(find.textContaining('S01E02'), findsWidgets);
    final detailScroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-detail-season-2')),
      260,
      scrollable: detailScroll.first,
    );
    await tester.tap(find.byKey(const ValueKey('ios-detail-season-2')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-detail-episode-2-episode-3')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ios-detail-episode-1-episode-2')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('ios-detail-episode-2-episode-3')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-detail-still-1')),
      260,
      scrollable: detailScroll.first,
    );
    expect(find.text('剧照'), findsOneWidget);
    expect(find.text('3 张'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-still-0')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('范伟'),
      260,
      scrollable: detailScroll.first,
    );
    expect(find.text('演员'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-detail-still-1')),
      -260,
      scrollable: detailScroll.first,
    );

    // Still viewer opens on the tapped still and closes back to detail.
    await tester.tap(find.byKey(const ValueKey('ios-detail-still-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-still-viewer')), findsOneWidget);
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-still-viewer-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-still-viewer')), findsNothing);
    expect(find.byKey(const ValueKey('ios-detail-play')), findsOneWidget);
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
    expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-detail-back')));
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



  testWidgets('iOS movie detail ignores anime display classification and appends extension', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-anime',
      '动画电影示例',
      rating: 8.2,
      genres: const ['动画', '科幻'],
      year: 1988,
      libraryName: '动画电影',
      collectionType: 'movies',
    );
    expect(movie.item.displayType, 'anime');
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      detailBuilder: (identity) => const EmbyDetail(
        itemId: 'movie-anime',
        people: [],
        backdropCount: 0,
        hasPoster: false,
        technical: EmbyTechnicalInfo(
          durationMs: 6000000,
          size: 1073741824,
          width: 1920,
          height: 1080,
          videoCodec: 'h264',
          container: 'mkv',
        ),
        mediaFileName: '动画电影示例 (1988) - 1080p',
      ),
      extraOverrides: [
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
        videoPreferencesProvider.overrideWith(
          (ref, id) async => (watchlist: false, favorite: false, rating: null),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-title')), findsOneWidget);
    expect(find.text('演职人员'), findsNothing);
    expect(find.text('剧集'), findsNothing);
    expect(find.text('动画电影示例 (1988) - 1080p.mkv'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));



  test('iOS textless detail poster selection filters language and ranks stably', () {
    const candidates = [
      IosDetailPosterCandidate(
        url: 'https://image.tmdb.org/p/en-high.jpg',
        type: 'Primary',
        language: 'en',
        width: 1000,
        height: 1500,
        score: 9,
      ),
      IosDetailPosterCandidate(
        url: 'https://image.tmdb.org/p/sentinel.jpg',
        type: 'Primary',
        width: 1000,
        height: 1500,
        score: 100000,
      ),
      IosDetailPosterCandidate(
        url: 'https://image.tmdb.org/p/textless-landscape.jpg',
        type: 'Primary',
        width: 1500,
        height: 1000,
        score: 50,
      ),
      IosDetailPosterCandidate(
        url: 'https://image.tmdb.org/p/textless-low.jpg',
        type: 'Primary',
        language: 'xx',
        width: 1000,
        height: 1500,
        score: 7,
      ),
      IosDetailPosterCandidate(
        url: 'https://image.tmdb.org/p/textless-best.jpg',
        type: 'Primary',
        width: 1000,
        height: 1426,
        score: 14,
      ),
      IosDetailPosterCandidate(
        url: 'https://image.tmdb.org/p/backdrop.jpg',
        type: 'Backdrop',
        width: 1920,
        height: 1080,
        score: 30,
      ),
    ];
    final selected = selectTextlessPoster(candidates);
    expect(selected?.url, 'https://image.tmdb.org/p/textless-best.jpg');
    expect(selectTextlessPoster(const []), isNull);
    expect(
      selectTextlessPoster(candidates.where((c) => c.language == 'en')),
      isNull,
    );
  });

  testWidgets('iOS movie detail falls back to poster wall cover when no textless poster', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-cover-fallback',
      '封面回退电影',
      rating: 7.5,
      genres: const ['剧情'],
      year: 2021,
    );
    final coverBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final coverPalette = const IosAmbientPalette(
      background: Color(0xFFEFE8DC),
      average: Color(0xFFD8CBB5),
      isDark: false,
      topIsDark: false,
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      coverArtwork: IosMovieArtwork(
        bytes: coverBytes,
        palette: coverPalette,
        source: IosDetailPosterSource.cover,
      ),
      detailBuilder: (identity) => const EmbyDetail(
        itemId: 'movie-cover-fallback',
        people: [],
        backdropCount: 0,
        hasPoster: true,
        technical: EmbyTechnicalInfo(durationMs: 6000000),
      ),
      extraOverrides: [
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
        videoPreferencesProvider.overrideWith(
          (ref, id) async => (watchlist: false, favorite: false, rating: null),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<CupertinoPageScaffold>(
      find
          .ancestor(
            of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
            matching: find.byType(CupertinoPageScaffold),
          )
          .first,
    );
    expect(scaffold.backgroundColor, coverPalette.background);
    expect(find.byKey(const ValueKey('ios-detail-hero-image')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));




  testWidgets('iOS home hero and detail show external platform ratings', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-rated',
      '评分电影',
      rating: 8.0,
      genres: const ['动画'],
      overview: '一段简介。',
      year: 2024,
      tmdbId: 149,
    );
    final ratings = MediaRatings(
      fetchedAt: DateTime.utc(2026, 1, 2),
      items: const [
        MediaRating(source: 'imdb', value: 8.0),
        MediaRating(source: 'trakt', value: 8.1),
        MediaRating(source: 'rottentomatoesCritics', value: 91, percent: true),
        MediaRating(source: 'rottentomatoesAudience', value: 90, percent: true),
      ],
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      mediaRatings: ratings,
      detailBuilder: (identity) => const EmbyDetail(
        itemId: 'movie-rated',
        people: [],
        backdropCount: 0,
        hasPoster: false,
        technical: EmbyTechnicalInfo(durationMs: 6000000),
      ),
      extraOverrides: [
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
        videoPreferencesProvider.overrideWith(
          (ref, id) async => (watchlist: false, favorite: false, rating: null),
        ),
      ],
    );
    expect(find.text('IMDb'), findsOneWidget);
    expect(find.text('8.1'), findsOneWidget);
    expect(find.text('91%'), findsOneWidget);
    expect(find.text('90%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-title')), findsOneWidget);
    expect(find.text('IMDb'), findsOneWidget);
    expect(find.text('91%'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS home hero uses textless artwork, ambient palette and local Logo', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-home-logo',
      '首页轮播电影',
      rating: 8.6,
      genres: const ['动画', '冒险'],
      overview: '一段动态主图轮播简介。',
      year: 2024,
    );
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final ambient = const IosAmbientPalette(
      background: Color(0xFF7A1118),
      average: Color(0xFFB71C24),
      isDark: true,
      topIsDark: true,
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      movieArtwork: IosMovieArtwork(
        bytes: bytes,
        palette: ambient,
        source: IosDetailPosterSource.embyTextless,
      ),
      logoBytes: bytes,
    );
    expect(
      find.byKey(const ValueKey('ios-home-hero-image-0')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('ios-hero-title-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-hero-logo-0')), findsOneWidget);
    expect(find.text('首页轮播电影'), findsNothing);
    expect(
      tester
          .widgetList<Text>(find.byType(Text))
          .any((t) => (t.textSpan?.toPlainText() ?? '').contains('8.6')),
      isTrue,
    );
    final scaffold = tester.widget<CupertinoPageScaffold>(
      find
          .ancestor(
            of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
            matching: find.byType(CupertinoPageScaffold),
          )
          .first,
    );
    expect(scaffold.backgroundColor, ambient.background);
    expect(
      find.byKey(const ValueKey('ios-home-ambient-background')),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS movie detail overlays local Logo and falls back to text', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-logo',
      '阿基拉',
      rating: 7.9,
      genres: const ['动画'],
      year: 1988,
    );
    final logoBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      logoBytes: logoBytes,
      detailBuilder: (identity) => const EmbyDetail(
        itemId: 'movie-logo',
        people: [],
        backdropCount: 0,
        hasPoster: false,
        hasLogo: true,
        technical: EmbyTechnicalInfo(durationMs: 6000000),
      ),
      extraOverrides: [
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
        videoPreferencesProvider.overrideWith(
          (ref, id) async => (watchlist: false, favorite: false, rating: null),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-title')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-logo')), findsOneWidget);
    expect(find.text('阿基拉'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS movie detail ambient palette drives background, hero image and status bar', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final source = _source();
    final movie = _video(
      source,
      'movie-ambient',
      '动态配色电影',
      rating: 8.0,
      genres: const ['剧情'],
      year: 2022,
    );
    final artworkBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final ambient = IosAmbientPalette(
      background: const Color(0xFFB81C24),
      average: const Color(0xFFC91E27),
      isDark: true,
      topIsDark: true,
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      movieArtwork: IosMovieArtwork(
        bytes: artworkBytes,
        palette: ambient,
      ),
      detailBuilder: (identity) => const EmbyDetail(
        itemId: 'movie-ambient',
        people: [],
        backdropCount: 0,
        hasPoster: false,
        technical: EmbyTechnicalInfo(durationMs: 6000000),
      ),
      extraOverrides: [
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
        videoPreferencesProvider.overrideWith(
          (ref, id) async => (watchlist: false, favorite: false, rating: null),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<CupertinoPageScaffold>(
      find
          .ancestor(
            of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
            matching: find.byType(CupertinoPageScaffold),
          )
          .first,
    );
    expect(scaffold.backgroundColor, ambient.background);
    expect(
      find.byKey(const ValueKey('ios-detail-hero-image')),
      findsOneWidget,
    );
    final playTrack = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('ios-detail-play-track')),
    );
    expect(playTrack.color, const Color(0xB8FFFFFF));
    final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
      find
          .ancestor(
            of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
            matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
          )
          .first,
    );
    expect(region.value.statusBarIconBrightness, Brightness.light);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS single movie detail uses VidHub layout, actions and info cards', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-knight',
      '神探蒲松龄',
      rating: 8.7,
      genres: const ['动作', '冒险', '家庭'],
      overview: '隐居深山老林的蒲松龄不仅是一名文采飞扬的文学家，更是一个身怀绝技的捉妖高手。在某次珠宝盗窃案中，蒲松龄和金华县菜鸟捕快严飞结识。',
      year: 2019,
    );
    final identity = movie.item.identity;
    final record = PlaybackRecord(
      identity: identity,
      position: const Duration(minutes: 20),
      duration: const Duration(minutes: 108),
      lastPlayedAt: DateTime(2026, 1, 4),
    );
    final fakeActions = _FakeDetailActions();
    final fakeShare = _FakeShareService();
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      detailBuilder: (identity) =>
          EmbyDetail(

                itemId: 'movie-knight',
                people: [
                  EmbyPerson(
                    key: 'director',
                    name: '严嘉',
                    role: '导演',
                    category: 'crew',
                  ),
                  EmbyPerson(
                    key: 'actor',
                    name: '成龙',
                    role: '蒲松龄',
                    category: 'cast',
                  ),
                ],
                backdropCount: 3,
                hasPoster: true,
                technical: EmbyTechnicalInfo(
                  durationMs: 6480000,
                  size: 10737418240,
                  width: 1920,
                  height: 1080,
                  videoCodec: 'h264',
                  audioCodec: 'dts',
                  container: 'mkv',
                  bitrate: 13151000,
                ),
                overview: '隐居深山老林的蒲松龄，身怀绝技的捉妖高手。',
                contentRating: 'PG',
                genres: ['动作', '冒险', '家庭'],
                firstAirDate: '2019-02-05T00:00:00Z',
                streams: [
                  EmbyMediaStream(
                    type: 'video',
                    displayTitle: '1080p H264',
                    title: '南瓜压制@CMCT',
                    language: 'Chinese',
                    codec: 'h264',
                    profile: 'High',
                    level: 41,
                    width: 1920,
                    height: 1080,
                    aspectRatio: '16:9',
                    frameRate: 24,
                    bitrate: 13151000,
                    videoRange: 'SDR',
                    bitDepth: 8,
                    pixelFormat: 'yuv420p',
                    refFrames: 1,
                  ),
                  EmbyMediaStream(
                    type: 'audio',
                    displayTitle: 'Chinese DTS 5.1',
                    title: '国语',
                    language: 'Chinese',
                    codec: 'dts',
                    channelLayout: '5.1',
                    channels: 6,
                    sampleRate: 48000,
                    profile: 'DTS',
                    bitrate: 1536000,
                    isDefault: true,
                  ),
                  EmbyMediaStream(
                    type: 'subtitle',
                    displayTitle: 'Chinese ASS',
                    language: 'Chinese',
                    codec: 'ass',
                    isDefault: true,
                  ),
                ],
                mediaFileName: '神探蒲松龄 (2019) - 1080p.mkv',
                ratings: [
                  EmbyRating(source: 'imdb', value: 7.3),
                  EmbyRating(source: 'trakt', value: 7.5),
                  EmbyRating(
                    source: 'rottentomatoesCritics',
                    value: 98,
                    percent: true,
                  ),
                  EmbyRating(
                    source: 'rottentomatoesAudience',
                    value: 76,
                    percent: true,
                  ),
                ],
          ),
      extraOverrides: [
        playbackRecordProvider.overrideWith((ref, id) async => record),
        videoPreferencesProvider.overrideWith(
          (ref, id) async => (watchlist: false, favorite: false, rating: null),
        ),
        iosDetailActionsProvider.overrideWithValue(fakeActions.asActions),
        shareTextServiceProvider.overrideWithValue(fakeShare),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-more')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-title')), findsOneWidget);
    expect(find.text('继续播放'), findsOneWidget);
    expect(find.text('8.7'), findsOneWidget);
    expect(find.text('2019/2/5'), findsOneWidget);
    expect(find.text('动作,冒险,家庭'), findsOneWidget);
    expect(find.text('PG'), findsOneWidget);
    expect(find.textContaining('1小时 48分钟'), findsWidgets);
    expect(find.textContaining('10.00 GB'), findsWidgets);
    expect(find.textContaining('1080p H264'), findsWidgets);
    expect(find.text('简介'), findsNothing);
    expect(find.byKey(const ValueKey('ios-detail-overview')), findsOneWidget);
    expect(find.text('上次播放到: 20:00'), findsOneWidget);
    final progressFill = tester.widget<FractionallySizedBox>(
      find.byKey(const ValueKey('ios-detail-play-progress')),
    );
    expect(progressFill.widthFactor, closeTo(20 / 108, .001));
    expect(find.text('IMDb'), findsOneWidget);
    expect(find.text('7.3'), findsOneWidget);
    expect(find.text('7.5'), findsOneWidget);
    expect(find.text('98%'), findsOneWidget);
    expect(find.text('76%'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ios-detail-favorite')));
    await tester.pumpAndSettle();
    expect(fakeActions.favoriteCalls, [true]);
    expect(find.text('已收藏'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-detail-watchlist')));
    await tester.pumpAndSettle();
    expect(fakeActions.watchlistCalls, [true]);
    await tester.pump(const Duration(seconds: 3));

    final detailScroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('音视频字幕信息'),
      240,
      scrollable: detailScroll.first,
    );
    expect(find.text('演职人员'), findsOneWidget);
    expect(find.text('剧照'), findsOneWidget);
    expect(find.text('风格'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-cast-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-still-0')), findsOneWidget);
    expect(find.text('相关影片'), findsNothing);
    expect(find.byKey(const ValueKey('ios-detail-media-card-0')), findsOneWidget);
    expect(find.textContaining('标题: 1080p H264'), findsOneWidget);
    expect(find.textContaining('内嵌标题: 南瓜压制@CMCT'), findsOneWidget);
    expect(find.textContaining('声道数: 6 ch'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-detail-file-card')),
      240,
      scrollable: detailScroll.first,
    );
    expect(find.text('神探蒲松龄 (2019) - 1080p.mkv'), findsOneWidget);

    final still = find.byKey(const ValueKey('ios-detail-still-0'));
    await tester.ensureVisible(still);
    await tester.pumpAndSettle();
    await tester.tap(still);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-still-viewer')), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-still-viewer-close')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-more-menu')), findsOneWidget);
    expect(find.text('下载'), findsNothing);
    expect(find.text('标记为已观看'), findsOneWidget);
    expect(find.text('标记为未观看'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-detail-more-watched')));
    await tester.pumpAndSettle();
    expect(fakeActions.watchedCalls, [true]);
    expect(find.text('已标记为已观看'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-detail-more-share')));
    await tester.pumpAndSettle();
    expect(fakeShare.texts, hasLength(1));
    expect(fakeShare.texts.single, contains('神探蒲松龄'));
    await tester.pump(const Duration(seconds: 3));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS single movie detail hides unavailable sections', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-bare',
      '无扩展信息电影',
      rating: 7.1,
      year: 2020,
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      detailBuilder: (identity) =>
          EmbyDetail(

                itemId: 'movie-bare',
                people: [],
                backdropCount: 0,
                hasPoster: false,
                technical: EmbyTechnicalInfo(durationMs: 6000000),
          ),
      extraOverrides: [
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
        videoPreferencesProvider.overrideWith(
          (ref, id) async => (watchlist: false, favorite: false, rating: null),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-title')), findsOneWidget);
    expect(find.text('播放'), findsOneWidget);
    expect(find.text('演职人员'), findsNothing);
    expect(find.text('剧照'), findsNothing);
    expect(find.text('风格'), findsNothing);
    expect(find.text('音视频字幕信息'), findsNothing);
    expect(find.text('相关影片'), findsNothing);
    expect(find.text('IMDb'), findsNothing);
    expect(find.text('上次播放到: 01:40:00'), findsNothing);
    expect(find.byKey(const ValueKey('ios-detail-file-card')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS single movie detail dark mode uses charcoal palette', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final source = _source();
    final movie = _video(
      source,
      'movie-dark',
      '暗色电影',
      rating: 8.0,
      genres: const ['剧情'],
      year: 2022,
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      detailBuilder: (identity) =>
          EmbyDetail(

                itemId: 'movie-dark',
                people: [],
                backdropCount: 0,
                hasPoster: false,
                technical: EmbyTechnicalInfo(durationMs: 6000000),
          ),
      extraOverrides: [
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    final scaffold = tester.widget<CupertinoPageScaffold>(
      find
          .ancestor(
            of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
            matching: find.byType(CupertinoPageScaffold),
          )
          .first,
    );
    expect(scaffold.backgroundColor, const Color(0xFF333333));
    final playTrack = tester.widget<ColoredBox>(
      find.byKey(const ValueKey('ios-detail-play-track')),
    );
    expect(playTrack.color, const Color(0x99D9D9DB));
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


class _FakeDetailActions {
  final List<bool> favoriteCalls = [];
  final List<bool> watchlistCalls = [];
  final List<bool> watchedCalls = [];

  IosDetailActions get asActions => (
    markWatched: (id, watched) async {
      watchedCalls.add(watched);
      return 0;
    },
    setFavorite: (id, favorite) async {
      favoriteCalls.add(favorite);
    },
    setWatchlist: (id, watchlist) async {
      watchlistCalls.add(watchlist);
    },
  );
}

class _FakeShareService implements ShareTextService {
  final List<String> texts = [];

  @override
  Future<void> share({required String text, String? subject}) async {
    texts.add(text);
  }
}
