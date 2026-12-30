import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter/material.dart' show Brightness, Size, Theme;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_detail.dart';
import 'package:reelnest/api/emby/emby_season.dart';
import 'package:reelnest/api/remote_media_models.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/domain/video_library.dart';
import 'package:reelnest/platform/external_links.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/application/ios_detail_artwork_providers.dart';
import 'package:reelnest/features/home/application/ios_detail_providers.dart';
import 'package:reelnest/features/home/application/ios_home_providers.dart';
import 'package:reelnest/features/home/application/ios_movie_work.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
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
import 'package:reelnest/features/playback/application/ios_playback_backend.dart';
import 'package:reelnest/features/playback/domain/playback_media_source.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/api/remote_media_client.dart';
import 'package:reelnest/features/sources/application/emby_library_providers.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/data/emby_detail_repository.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/presentation/media_server_brand_mark.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';
import 'package:reelnest/platform/share_text.dart';
import 'package:reelnest/shell/ios_dock.dart';
import 'package:reelnest/shell/ios_shell.dart';

import 'support/fake_online_subtitle_settings.dart';
import 'support/fake_tmdb_settings.dart';
import 'support/memory_credential_store.dart';
import 'support/recording_source_scans.dart';
import 'support/test_database.dart';

MediaSource _source({
  String id = 'emby-1',
  String name = '家庭 Emby',
  MediaSourceKind kind = MediaSourceKind.emby,
  bool unscanned = false,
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
  lastScan: unscanned ? null : DateTime(2026, 1, 2),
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

class _HomeConnections extends EmbyConnectionRepository {
  _HomeConnections(this.source, SourceRepository sources)
    : super(
        sources: sources,
        client: Completer<RemoteMediaClient>().future,
        stores: (_) => MemoryCredentialStore(),
      );

  final MediaSource source;

  @override
  Future<List<EmbyLibrary>> libraries(
    String id, {
    ScanCancellation? cancellation,
  }) async => const [];

  @override
  Future<MediaSource> selectLibraries(
    String id, {
    required bool all,
    required Iterable<String> selected,
    bool? metadata,
    bool? health,
    RemoteTraceSyncMode? trace,
  }) async => source;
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
  String? detailRefreshError,
  SourceRepository? repositoryOverride,
  Map<String, bool>? reachability,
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
          (ref) async =>
              reachability ?? {for (final source in sources) source.id: true},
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
              refreshError: detailRefreshError,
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
    final items = all.skip(offset).take(limit).toList(growable: false);
    final next = offset + items.length;
    return HomeVideoPage(items, nextOffset: next, hasMore: next < all.length);
  }
}

class _FailingHomeRepository extends HomeRepository {
  _FailingHomeRepository(super.sources);

  @override
  Future<HomeVideoPage> page(
    String sourceId,
    HomeCollection collection, {
    int offset = 0,
    int limit = 36,
    double threshold = .9,
  }) async => throw const SourceFailure('最近播放读取失败');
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

  testWidgets(
    'iOS home shows offline cached notice when the active source is unreachable',
    (tester) async {
      final source = _source();
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [_video(source, 'hero', '缓存电影')]),
        reachability: {source.id: false},
      );
      expect(find.textContaining('当前离线，已显示本机缓存内容。'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('iOS home library settings cancel does not trigger remote sync', (
    tester,
  ) async {
    final source = _source();
    final repository = memorySources();
    addTearDown(repository.close);
    final connections = _HomeConnections(source, repository);
    addTearDown(connections.dispose);
    await _pumpHome(
      tester,
      repositoryOverride: repository,
      sources: [source],
      board: HomeRecommendation(hero: [_video(source, 'hero', '首页电影')]),
      extraOverrides: [
        embyConnectionProvider.overrideWithValue(connections),
        sourceScansProvider.overrideWith(RecordingSourceScans.new),
      ],
    );
    final scans = ProviderScope.containerOf(
      tester.element(find.byType(ReelNestApp)),
    ).read(sourceScansProvider.notifier) as RecordingSourceScans;
    await tester.tap(find.byKey(const ValueKey('ios-home-sources')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-library-menu-settings')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-settings-sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('remote-libraries-empty')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ios-source-settings-cancel')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-settings-sheet')),
      findsNothing,
    );
    expect(scans.scanned, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS home library settings entry is disabled while syncing', (
    tester,
  ) async {
    final source = _source();
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [_video(source, 'hero', '首页电影')]),
      extraOverrides: [
        sourceScansProvider.overrideWith(
          () => RecordingSourceScans({
            source.id: const SourceScanState(running: true),
          }),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-home-sources')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-library-menu-settings')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-settings-sheet')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('ios-library-menu-settings')),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'iOS series work detail switches seasons episodes and media info',
    (tester) async {
      final source = _source();
      final series = _video(
        source,
        'series-1',
        '漫长的季节',
        type: 'tvShow',
        rating: 9.4,
        genres: const ['悬疑', '剧情'],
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
      const cast = [
        EmbyPerson(key: 'p1', name: '范伟', role: '王响', category: 'cast'),
        EmbyPerson(key: 'p2', name: '秦昊', role: '龚彪', category: 'cast'),
      ];
      EmbyDetail detailFor(MediaIdentity identity) {
        if (identity.localId == series.item.identity.localId) {
          return EmbyDetail(
            itemId: identity.localId,
            people: cast,
            backdropCount: 2,
            hasPoster: true,
            technical: const EmbyTechnicalInfo(),
            genres: const ['悬疑', '剧情'],
            overview: '一桩跨越二十年的悬案。',
            firstAirDate: '2023-01-01T00:00:00Z',
            endDate: '2023-06-30T00:00:00Z',
          );
        }
        final meta = identity.localId == 'episode-3'
            ? (file: '漫长的季节 - S02E01 - 第三集.mkv', title: '第三集')
            : (file: '漫长的季节 - S01E02 - 第二集.mkv', title: '第二集');
        return EmbyDetail(
          itemId: identity.localId,
          people: const [],
          backdropCount: 0,
          hasPoster: true,
          technical: const EmbyTechnicalInfo(
            durationMs: 2880000,
            size: 2147483648,
            width: 3840,
            height: 2160,
            videoCodec: 'hevc',
            container: 'mkv',
          ),
          mediaFileName: meta.file,
          streams: [
            EmbyMediaStream(
              type: 'video',
              displayTitle: '4K HEVC',
              title: meta.title,
              codec: 'hevc',
              width: 3840,
              height: 2160,
            ),
            EmbyMediaStream(
              type: 'audio',
              displayTitle: 'AAC stereo',
              codec: 'aac',
              channels: 2,
              sampleRate: 44100,
              isDefault: true,
            ),
          ],
        );
      }

      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [video]),
        detailBuilder: detailFor,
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
            (ref, id) async =>
                id == ep2Identity ? ep2Record : PlaybackRecord(identity: id),
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
      expect(find.text('漫长的季节'), findsWidgets);
      expect(find.text('继续播放'), findsOneWidget);
      expect(find.text('上次播放到: 25:00'), findsOneWidget);
      expect(find.text('2023/1/1 - 2023/6/30'), findsOneWidget);
      expect(find.text('悬疑,剧情'), findsOneWidget);
      expect(find.textContaining('共 2 季'), findsOneWidget);
      expect(find.textContaining('「漫长的季节 · 第1季 · 第2集」'), findsOneWidget);
      expect(find.textContaining('线索浮现。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-episode-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-episode-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-episode-3')),
        findsNothing,
      );

      final detailScroll = find.descendant(
        of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('范伟'),
        260,
        scrollable: detailScroll.first,
      );
      expect(find.text('演员'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('ios-detail-still-0')),
        260,
        scrollable: detailScroll.first,
      );
      expect(find.text('剧照'), findsOneWidget);
      expect(find.text('2 张'), findsOneWidget);
      final still = find.byKey(const ValueKey('ios-detail-still-0'));
      await tester.ensureVisible(still);
      await tester.pumpAndSettle();
      await tester.tap(still);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-still-viewer')),
        findsOneWidget,
      );
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-still-viewer-close')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('风格'),
        260,
        scrollable: detailScroll.first,
      );
      expect(find.text('风格'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('ios-detail-file-card')),
        260,
        scrollable: detailScroll.first,
      );
      expect(find.text('漫长的季节 - S01E02 - 第二集.mkv'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-detail-media-card-0')),
        findsOneWidget,
      );
      expect(find.textContaining('标题: 4K HEVC'), findsOneWidget);

      // The season picker is an in-page menu and switching resets the episode.
      await tester.drag(detailScroll.first, const Offset(0, 1400));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-series-season-picker')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-series-season-menu')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-season-option-2')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-season-option-2')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-episode-2-episode-3')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-episode-2')),
        findsNothing,
      );
      expect(find.textContaining('「漫长的季节 · 第2季 · 第1集」'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);
      expect(find.text('继续播放'), findsNothing);

      // Selecting an episode updates only this work page, without pushing.
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-episode-2-episode-3')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('新的篇章。'), findsOneWidget);
      expect(find.text('漫长的季节 - S02E01 - 第三集.mkv'), findsOneWidget);

      // 查看全部 opens the season grid; picking a row returns to the work page.
      await tester.tap(find.byKey(const ValueKey('ios-series-season-picker')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-season-option-1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-series-see-all')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-season-all-page')), findsOneWidget);
      expect(find.text('漫长的季节 第1季'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-season-all-episode-episode-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-season-all-episode-episode-2')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-season-all-episode-episode-1')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-season-all-page')), findsNothing);
      expect(find.textContaining('「漫长的季节 · 第1季 · 第1集」'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);
      expect(find.text('继续播放'), findsNothing);

      // Back still returns directly to the home tab: no episode-detail entry.
      await tester.tap(find.byKey(const ValueKey('ios-detail-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-home-hero')), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS episode cards open the parent work detail selected at that episode',
    (tester) async {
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
        seasonNumber: 2,
        episodeNumber: 3,
        overview: '线索浮现。',
        progress: .5,
        lastPlayedAt: DateTime(2026, 1, 3),
      );
      final episode2Video = HomeVideo(
        source: source,
        entry: VideoLibraryEntry(
          item: IndexedMedia(
            identity: episode2.item.identity,
            title: episode2.item.title,
            type: 'episode',
            bytes: 1024,
            modified: DateTime(2026, 1, 1),
            seasonNumber: 2,
            episodeNumber: 3,
            parentId: 'series-1',
            overview: '线索浮现。',
            remote: episode2.item.remote,
          ),
          record: episode2.entry.record,
          createdAt: DateTime(2026, 1, 1),
        ),
      );
      final location = iosWorkDetailLocation(episode2Video);
      final uri = Uri.parse(location);
      expect(uri.pathSegments[0], 'media');
      expect(uri.queryParameters['season'], '2');
      expect(uri.queryParameters['episode'], 'episode-2');
      expect(
        iosMediaPreviewIdentity(
          sourceId: uri.pathSegments[1],
          mediaKey: uri.pathSegments[2],
        ),
        series.item.identity,
      );

      await _pumpHome(
        tester,
        sources: [source],
        collections: {
          HomeCollection.continueWatching: [episode2Video],
        },
        extraOverrides: [
          iosDetailRootProvider.overrideWith(
            (ref, video) async => IosDetailResolution(root: series.item),
          ),
          sourceSeasonsProvider.overrideWith(
            (ref, identity) async => const [
              IndexedSeason(number: 1, episodeCount: 1),
              IndexedSeason(number: 2, episodeCount: 1),
            ],
          ),
          iosSeasonEpisodesProvider.overrideWith(
            (ref, key) async =>
                key.season == 1 ? [episode1.item] : [episode2.item],
          ),
          playbackRecordProvider.overrideWith(
            (ref, id) async => id == episode2.item.identity
                ? episode2.entry.record
                : PlaybackRecord(identity: id),
          ),
        ],
      );
      await tester.tap(
        find.byKey(
          const ValueKey('ios-home-card-continueWatching-emby-1-episode-2'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
      expect(find.text('漫长的季节'), findsWidgets);
      expect(find.text('继续播放'), findsOneWidget);
      expect(find.text('上次播放到: 50:00'), findsOneWidget);
      expect(find.textContaining('「漫长的季节 · 第2季 · 第3集」'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-detail-episode-2-episode-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-episode-1')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('ios-detail-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-detail-back')), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS episode without its parent work never renders a single-episode page',
    (tester) async {
      final source = _source();
      final episode = _video(
        source,
        'episode-orphan',
        '孤立剧集',
        type: 'episode',
        seasonNumber: 1,
        episodeNumber: 1,
        progress: .4,
        lastPlayedAt: DateTime(2026, 1, 3),
      );
      await _pumpHome(
        tester,
        sources: [source],
        collections: {
          HomeCollection.continueWatching: [episode],
        },
        extraOverrides: [
          playbackRecordProvider.overrideWith(
            (ref, id) async => id == episode.item.identity
                ? episode.entry.record
                : PlaybackRecord(identity: id),
          ),
        ],
      );
      await tester.tap(
        find.byKey(
          const ValueKey(
            'ios-home-card-continueWatching-emby-1-episode-orphan',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('所属作品不可用'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-detail-unavailable-retry')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ios-detail-play')), findsNothing);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS series rail chunks episodes and shows the complete season grid',
    (tester) async {
      final source = _source();
      final series = _video(
        source,
        'series-long',
        '长剧',
        type: 'tvShow',
        rating: 8.8,
        genres: const ['剧情'],
        year: 2024,
      );
      final episodes = [
        for (var i = 1; i <= 12; i++)
          _video(
            source,
            'ep-$i',
            '第$i集标题',
            type: 'episode',
            seasonNumber: 1,
            episodeNumber: i,
            overview: '第$i集简介。',
          ),
      ];
      final lastRecord = PlaybackRecord(
        identity: episodes.last.item.identity,
        position: const Duration(minutes: 10),
        duration: const Duration(minutes: 45),
        lastPlayedAt: DateTime(2026, 1, 5),
      );
      final seriesVideo = HomeVideo(
        source: source,
        entry: series.entry.withEpisodePlayback([lastRecord]),
      );
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [seriesVideo]),
        extraOverrides: [
          sourceSeasonsProvider.overrideWith(
            (ref, identity) async => const [
              IndexedSeason(number: 1, episodeCount: 12),
            ],
          ),
          iosSeasonEpisodesProvider.overrideWith(
            (ref, key) async => episodes.map((e) => e.item).toList(),
          ),
          playbackRecordProvider.overrideWith(
            (ref, id) async => id == episodes.last.item.identity
                ? lastRecord
                : PlaybackRecord(identity: id),
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-detail-play')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-series-range-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-series-range-1')), findsOneWidget);
      expect(find.text('1-10'), findsOneWidget);
      expect(find.text('11-12'), findsOneWidget);
      // The most recent episode selects the second chunk.
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-12')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-1')),
        findsNothing,
      );
      final rangeScroll = find.descendant(
        of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('ios-series-range-0')),
        200,
        scrollable: rangeScroll.first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-series-range-0')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-12')),
        findsNothing,
      );
      expect(find.textContaining('「长剧 · 第1季 · 第1集」'), findsOneWidget);
      expect(find.text('播放'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ios-series-see-all')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-season-all-page')), findsOneWidget);
      expect(find.text('长剧 第1季'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-season-all-episode-ep-5')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-season-all-episode-ep-5')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-season-all-page')), findsNothing);
      expect(find.textContaining('「长剧 · 第1季 · 第5集」'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS series stills follow the selected episode and fall back to series stills',
    (tester) async {
      final source = _source();
      final series = _video(
        source,
        'series-stills',
        '剧照测试剧',
        type: 'tvShow',
        rating: 8.2,
        genres: const ['剧情'],
        year: 2024,
      );
      final ep1 = _video(
        source,
        'ep-still-1',
        '第一集',
        type: 'episode',
        seasonNumber: 1,
        episodeNumber: 1,
        overview: '第一集简介。',
      );
      final ep2 = _video(
        source,
        'ep-still-2',
        '第二集',
        type: 'episode',
        seasonNumber: 1,
        episodeNumber: 2,
        overview: '第二集简介。',
      );
      EmbyDetail detailFor(MediaIdentity identity) {
        if (identity.localId == 'series-stills') {
          return const EmbyDetail(
            itemId: 'series-stills',
            people: [],
            backdropCount: 2,
            hasPoster: true,
            technical: EmbyTechnicalInfo(),
            genres: ['剧情'],
          );
        }
        if (identity.localId == 'ep-still-2') {
          return const EmbyDetail(
            itemId: 'ep-still-2',
            people: [],
            backdropCount: 1,
            hasPoster: false,
            technical: EmbyTechnicalInfo(),
          );
        }
        return const EmbyDetail(
          itemId: 'ep-still-1',
          people: [],
          backdropCount: 0,
          hasPoster: false,
          technical: EmbyTechnicalInfo(),
        );
      }

      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [series]),
        detailBuilder: detailFor,
        extraOverrides: [
          sourceSeasonsProvider.overrideWith(
            (ref, identity) async => const [
              IndexedSeason(number: 1, episodeCount: 2),
            ],
          ),
          iosSeasonEpisodesProvider.overrideWith(
            (ref, key) async => [ep1.item, ep2.item],
          ),
          playbackRecordProvider.overrideWith(
            (ref, id) async => PlaybackRecord(identity: id),
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      expect(find.text('剧照测试剧'), findsWidgets);

      // The first episode has no own backdrops: use the series stills.
      expect(find.text('2 张'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-detail-stills-series-stills')),
        findsOneWidget,
      );
      final detailScroll = find.descendant(
        of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
        matching: find.byType(Scrollable),
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('ios-detail-still-0')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-detail-still-0')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-still-viewer')),
        findsOneWidget,
      );
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-still-viewer-close')));
      await tester.pumpAndSettle();

      // Switching to the second episode replaces the strip with its own still.
      await tester.drag(detailScroll.first, const Offset(0, 1600));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-still-2')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-still-2')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('「剧照测试剧 · 第1季 · 第2集」'), findsOneWidget);
      expect(find.text('1 张'), findsOneWidget);
      expect(find.text('2 张'), findsNothing);
      expect(
        find.byKey(const ValueKey('ios-detail-stills-ep-still-2')),
        findsOneWidget,
      );
      final still = find.byKey(const ValueKey('ios-detail-still-0'));
      await tester.ensureVisible(still);
      await tester.pumpAndSettle();
      await tester.tap(still);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-still-viewer')),
        findsOneWidget,
      );
      expect(find.text('1 / 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-still-viewer-close')));
      await tester.pumpAndSettle();

      // Switching back to an episode without stills restores series fallback.
      await tester.drag(detailScroll.first, const Offset(0, 1600));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-episode-1-ep-still-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 张'), findsOneWidget);
      expect(find.text('1 张'), findsNothing);
      expect(
        find.byKey(const ValueKey('ios-detail-stills-series-stills')),
        findsOneWidget,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS split movie uses one work page with parts, resume and current-part info',
    (tester) async {
      final source = _source();
      IndexedMedia movieItem(
        String id,
        String title, {
        required int durationMs,
        required int bytes,
      }) => IndexedMedia(
        identity: (sourceId: source.id, localId: id),
        title: title,
        type: 'movie',
        bytes: bytes,
        modified: DateTime(2026, 1, 1),
        year: 2020,
        overview: '大电影简介。',
        remote: RemoteMediaMetadata(
          externalId: id,
          tmdbId: 777,
          libraryId: 'library-movies',
          libraryName: '电影',
          collectionType: 'movies',
          rating: 8.5,
          durationMs: durationMs,
          genres: const ['动作', '冒险'],
          videoCodec: 'hevc',
          resolution: '3840x2160',
        ),
      );
      final workItem = movieItem('movie-work', '大电影', durationMs: 0, bytes: 0);
      final part1 = movieItem(
        'part-1',
        '大电影 - CD1',
        durationMs: 9600000,
        bytes: 10737418240,
      );
      final part2 = movieItem(
        'part-2',
        '大电影 - CD2',
        durationMs: 9000000,
        bytes: 8589934592,
      );
      final work = IosMovieWork(
        root: workItem,
        title: '大电影',
        pieces: [
          IosMoviePiece(item: part1, ordinal: 1, label: 'CD1'),
          IosMoviePiece(item: part2, ordinal: 2, label: 'CD2'),
        ],
      );
      final part1Record = PlaybackRecord(
        identity: part1.identity,
        position: const Duration(minutes: 160),
        duration: const Duration(minutes: 160),
        watched: true,
        lastPlayedAt: DateTime(2026, 1, 2),
      );
      final part2Record = PlaybackRecord(
        identity: part2.identity,
        position: const Duration(minutes: 12),
        duration: const Duration(minutes: 150),
        lastPlayedAt: DateTime(2026, 1, 5),
      );
      EmbyDetail detailFor(MediaIdentity identity) {
        switch (identity.localId) {
          case 'movie-work':
            return const EmbyDetail(
              itemId: 'movie-work',
              people: [
                EmbyPerson(
                  key: 'cast-1',
                  name: '主演甲',
                  role: '角色甲',
                  category: 'cast',
                ),
              ],
              backdropCount: 2,
              hasPoster: false,
              technical: EmbyTechnicalInfo(),
              overview: '大电影简介。',
              genres: ['动作', '冒险'],
              firstAirDate: '2020-01-01T00:00:00Z',
            );
          case 'part-1':
            return const EmbyDetail(
              itemId: 'part-1',
              people: [],
              backdropCount: 0,
              hasPoster: false,
              technical: EmbyTechnicalInfo(
                durationMs: 9600000,
                size: 10737418240,
                width: 3840,
                height: 2160,
                videoCodec: 'hevc',
                container: 'mkv',
              ),
              mediaFileName: '大电影 - CD1.mkv',
              streams: [
                EmbyMediaStream(
                  type: 'video',
                  displayTitle: '4K HEVC CD1',
                  codec: 'hevc',
                  width: 3840,
                  height: 2160,
                ),
              ],
            );
          default:
            return const EmbyDetail(
              itemId: 'part-2',
              people: [],
              backdropCount: 0,
              hasPoster: false,
              technical: EmbyTechnicalInfo(
                durationMs: 9000000,
                size: 8589934592,
                width: 3840,
                height: 2160,
                videoCodec: 'hevc',
                container: 'mkv',
              ),
              mediaFileName: '大电影 - CD2.mkv',
              streams: [
                EmbyMediaStream(
                  type: 'video',
                  displayTitle: '4K HEVC CD2',
                  codec: 'hevc',
                  width: 3840,
                  height: 2160,
                ),
              ],
            );
        }
      }

      final fakeActions = _FakeDetailActions();
      final fakeShare = _FakeShareService();
      final workVideo = HomeVideo(
        source: source,
        entry: VideoLibraryEntry(
          item: workItem,
          record: PlaybackRecord(identity: workItem.identity),
          createdAt: DateTime(2026, 1, 1),
        ),
      );
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [workVideo]),
        detailBuilder: detailFor,
        extraOverrides: [
          iosMovieGroupProvider.overrideWith((ref, identity) async => work),
          playbackRecordProvider.overrideWith((ref, id) async {
            if (id == part1.identity) return part1Record;
            if (id == part2.identity) return part2Record;
            return PlaybackRecord(identity: id);
          }),
          videoPreferencesProvider.overrideWith(
            (ref, id) async =>
                (watchlist: false, favorite: false, rating: null),
          ),
          iosDetailActionsProvider.overrideWithValue(fakeActions.asActions),
          shareTextServiceProvider.overrideWithValue(fakeShare),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      expect(find.text('大电影'), findsWidgets);
      expect(find.text('分卷'), findsOneWidget);
      expect(find.text('共 2 部'), findsOneWidget);
      expect(find.textContaining('5小时 10分钟'), findsOneWidget);
      expect(find.textContaining('18.00 GB'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-detail-part-part-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-part-part-2')),
        findsOneWidget,
      );
      expect(find.textContaining('大电影 · 第1季'), findsNothing);

      // Entry is the generic work item: CD2 is in progress, so it is selected.
      expect(find.text('继续播放'), findsOneWidget);
      expect(find.text('上次播放到: CD2 12:00'), findsOneWidget);
      expect(find.text('大电影 - CD2.mkv'), findsOneWidget);
      expect(find.textContaining('标题: 4K HEVC CD2'), findsOneWidget);
      expect(find.text('2 张'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ios-detail-favorite')));
      await tester.pumpAndSettle();
      expect(fakeActions.favoriteIds, [part1.identity, part2.identity]);
      expect(find.text('已收藏'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      final part1Card = find.byKey(const ValueKey('ios-detail-part-part-1'));
      await Scrollable.ensureVisible(
        tester.element(part1Card),
        alignment: .4,
        duration: Duration.zero,
      );
      await tester.pumpAndSettle();
      await tester.tap(part1Card);
      await tester.pumpAndSettle();
      expect(find.text('重新播放'), findsOneWidget);
      expect(find.textContaining('上次播放到: CD2'), findsNothing);
      expect(find.text('大电影 - CD1.mkv'), findsOneWidget);
      expect(find.textContaining('标题: 4K HEVC CD1'), findsOneWidget);
      expect(find.text('大电影 - CD2.mkv'), findsNothing);

      // Marking the work watched applies to every part of the split movie.
      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-detail-more-watched')));
      await tester.pumpAndSettle();
      expect(fakeActions.watchedIds, [part1.identity, part2.identity]);
      expect(fakeActions.watchedCalls, [true, true]);
      expect(find.text('已标记为已观看'), findsWidgets);
      await tester.pump(const Duration(seconds: 3));

      // Part switching happened on the same page; back returns to home.
      await tester.tap(find.byKey(const ValueKey('ios-detail-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-detail-back')), findsNothing);
      expect(find.byKey(const ValueKey('ios-home-hero')), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS detail play button opens the player route and can return on failure',
    (tester) async {
      final source = _source();
      final movie = _video(
        source,
        'movie-play',
        '播放测试电影',
        rating: 8.1,
        year: 2024,
      );
      final coordinator = _FailingPlaybackCoordinator();
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [movie]),
        extraOverrides: [
          iosPlaybackBackendProvider.overrideWithValue(coordinator),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-detail-play')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-player-page')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-player-error')), findsOneWidget);
      expect(find.text('测试播放失败'), findsOneWidget);
      expect(find.text('播放测试电影'), findsWidgets);
      expect(coordinator.openedIdentity, movie.item.identity);
      await tester.tap(find.byKey(const ValueKey('ios-player-error-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-player-page')), findsNothing);
      expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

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
      extraOverrides: [
        homeRepositoryProvider.overrideWith(
          (ref) => _PagedHomeRepository(ref.read(sourceRepositoryProvider), {
            HomeCollection.recentlyPlayed: [played],
          }),
        ),
      ],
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

  testWidgets('iOS home shows my media folders, recent and library rows', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(
      source,
      'movie-1',
      '星际穿越',
      rating: 9.2,
      genres: const ['科幻'],
      year: 2014,
      updatedAt: DateTime(2026, 1, 4),
    );
    final movie2 = _video(
      source,
      'movie-2',
      '霸王别姬',
      rating: 9.6,
      genres: const ['剧情'],
      year: 1993,
      updatedAt: DateTime(2026, 1, 3),
    );
    final series = _video(
      source,
      'series-1',
      '漫长的季节',
      type: 'tvShow',
      rating: 9.4,
      genres: const ['悬疑'],
      year: 2023,
      updatedAt: DateTime(2026, 1, 5),
    );
    final snapshot = EmbyVideoSnapshot(
      source: source,
      libraries: const [
        EmbyLibrary(
          id: 'library-movies',
          name: '动画电影',
          collectionType: 'movies',
        ),
        EmbyLibrary(
          id: 'library-shows',
          name: '国产剧',
          collectionType: 'tvshows',
        ),
      ],
      entries: [movie.entry, movie2.entry, series.entry],
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      extraOverrides: [
        embyVideoSnapshotProvider.overrideWith((ref, id) async => snapshot),
        homeThresholdProvider.overrideWith((ref) async => .9),
      ],
    );
    Future<void> waitUntil(bool Function() done) async {
      for (var i = 0; i < 200; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 3)),
        );
        await tester.pump(const Duration(milliseconds: 10));
        if (done()) return;
      }
      fail('home library section condition was not met');
    }

    await waitUntil(
      () => find
          .byKey(const ValueKey('ios-home-library-folder-library-movies'))
          .evaluate()
          .isNotEmpty,
    );
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-home-library-folder-library-movies')),
      260,
      scrollable: scroll.first,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-home-library-folder-library-shows')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('ios-home-library-folder-library-movies')),
    );
    await tester.pumpAndSettle();
    await waitUntil(
      () => find
          .byKey(const ValueKey('ios-library-item-emby-1-movie-1'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.byKey(const ValueKey('ios-browse-back')), findsOneWidget);
    expect(find.text('动画电影'), findsWidgets);
    expect(
      find.byKey(const ValueKey('ios-library-item-emby-1-series-1')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('ios-browse-back')));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-home-row-more-recent')),
      260,
      scrollable: scroll.first,
    );
    await tester.pumpAndSettle();
    expect(find.text('最近更新'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-home-row-more-library-library-shows')),
      260,
      scrollable: scroll.first,
    );
    await tester.tap(
      find.byKey(const ValueKey('ios-home-row-more-library-library-shows')),
    );
    await tester.pumpAndSettle();
    await waitUntil(
      () => find
          .byKey(const ValueKey('ios-library-item-emby-1-series-1'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text('国产剧'), findsWidgets);
    expect(
      find.byKey(const ValueKey('ios-library-item-emby-1-movie-1')),
      findsNothing,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS home row 查看全部 opens a collection page and returns', (
    tester,
  ) async {
    final source = _source();
    final hero = _video(source, 'movie-1', '星际穿越', rating: 9.2);
    final ep1 = _video(
      source,
      'episode-1',
      '第一集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 1,
      progress: .4,
      lastPlayedAt: DateTime(2026, 1, 4),
    );
    final ep2 = _video(
      source,
      'episode-2',
      '第二集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 2,
      progress: .2,
      lastPlayedAt: DateTime(2026, 1, 3),
    );
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [hero]),
      collections: {
        HomeCollection.continueWatching: [ep1, ep2],
      },
      extraOverrides: [
        homeRepositoryProvider.overrideWith(
          (ref) => _PagedHomeRepository(ref.read(sourceRepositoryProvider), {
            HomeCollection.continueWatching: [ep1, ep2],
          }),
        ),
      ],
    );
    final more = find.byKey(
      const ValueKey('ios-home-row-more-continueWatching'),
    );
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(more, 260, scrollable: scroll.first);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-collection-back')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-episode-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-episode-2')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('ios-collection-item-emby-1-episode-1')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-detail-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-collection-back')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-collection-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-home-hero')), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS collection page loads the next page near the end', (
    tester,
  ) async {
    final source = _source();
    final hero = _video(source, 'movie-hero', '星际穿越', rating: 9.2);
    final items = [
      for (var i = 1; i <= 40; i++)
        _video(
          source,
          'recent-$i',
          '最近播放 $i',
          year: 2000 + i,
          progress: .3,
          lastPlayedAt: DateTime(2026, 1, 10).subtract(Duration(hours: i)),
        ),
    ];
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [hero]),
      collections: {HomeCollection.recentlyPlayed: items.take(12).toList()},
      extraOverrides: [
        homeRepositoryProvider.overrideWith(
          (ref) => _PagedHomeRepository(ref.read(sourceRepositoryProvider), {
            HomeCollection.recentlyPlayed: items,
          }),
        ),
      ],
    );
    final more = find.byKey(const ValueKey('ios-home-row-more-recentlyPlayed'));
    final homeScroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(more, 260, scrollable: homeScroll.first);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-recent-1')),
      findsOneWidget,
    );
    final collectionScroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-collection-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-collection-item-emby-1-recent-40')),
      500,
      scrollable: collectionScroll.first,
      maxScrolls: 80,
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-recent-40')),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS recommendation row uses its scored list for 查看全部', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(source, 'movie-1', '星际穿越', rating: 9.2);
    final high1 = _video(source, 'movie-2', '霸王别姬', rating: 9.6);
    final high2 = _video(source, 'movie-3', '黑暗骑士', rating: 9.0);
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie], highRated: [high1, high2]),
      collections: {
        HomeCollection.highRated: [high1, high2],
      },
    );
    final more = find.byKey(const ValueKey('ios-home-row-more-highRated'));
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(more, 260, scrollable: scroll.first);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-collection-back')), findsOneWidget);
    expect(find.text('家庭 Emby · 2 项'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-movie-2')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-collection-item-emby-1-movie-3')),
      findsOneWidget,
    );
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

  testWidgets(
    'iOS movie detail ignores anime display classification and appends extension',
    (tester) async {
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
            (ref, id) async =>
                (watchlist: false, favorite: false, rating: null),
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-detail-title')), findsOneWidget);
      expect(find.text('演员'), findsNothing);
      expect(find.text('剧集'), findsNothing);
      expect(find.text('动画电影示例 (1988) - 1080p.mkv'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  test(
    'iOS textless detail poster selection filters language and ranks stably',
    () {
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
    },
  );

  testWidgets(
    'iOS movie detail falls back to poster wall cover when no textless poster',
    (tester) async {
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
            (ref, id) async =>
                (watchlist: false, favorite: false, rating: null),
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
      expect(
        find.byKey(const ValueKey('ios-detail-hero-image')),
        findsOneWidget,
      );
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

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

  testWidgets(
    'iOS home hero uses textless artwork, ambient palette and local Logo',
    (tester) async {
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
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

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

  testWidgets(
    'iOS movie detail ambient palette drives background, hero image and status bar',
    (tester) async {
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
        movieArtwork: IosMovieArtwork(bytes: artworkBytes, palette: ambient),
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
            (ref, id) async =>
                (watchlist: false, favorite: false, rating: null),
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
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS single movie detail uses VidHub layout, actions and info cards',
    (tester) async {
      final source = _source();
      final movie = _video(
        source,
        'movie-knight',
        '神探蒲松龄',
        rating: 8.7,
        genres: const ['动作', '冒险', '家庭'],
        overview:
            '隐居深山老林的蒲松龄不仅是一名文采飞扬的文学家，更是一个身怀绝技的捉妖高手。在某次珠宝盗窃案中，蒲松龄和金华县菜鸟捕快严飞结识。',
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
        detailBuilder: (identity) => EmbyDetail(
          itemId: 'movie-knight',
          people: [
            EmbyPerson(
              key: 'director',
              name: '严嘉',
              role: '导演',
              category: 'crew',
            ),
            EmbyPerson(key: 'actor', name: '成龙', role: '蒲松龄', category: 'cast'),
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
            (ref, id) async =>
                (watchlist: false, favorite: false, rating: null),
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
      expect(find.text('演员'), findsOneWidget);
      expect(find.text('剧照'), findsOneWidget);
      expect(find.text('风格'), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-detail-cast-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-detail-still-0')), findsOneWidget);
      expect(find.text('相关影片'), findsNothing);
      expect(
        find.byKey(const ValueKey('ios-detail-media-card-0')),
        findsOneWidget,
      );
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
      expect(
        find.byKey(const ValueKey('ios-detail-still-viewer')),
        findsOneWidget,
      );
      expect(find.text('1 / 3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-still-viewer-close')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-more-menu')),
        findsOneWidget,
      );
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
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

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
      detailBuilder: (identity) => EmbyDetail(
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
    expect(find.text('演员'), findsNothing);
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
      detailBuilder: (identity) => EmbyDetail(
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

  testWidgets(
    'iOS series detail loads episodes on demand while the source is unscanned',
    (tester) async {
      final source = _source(unscanned: true);
      final series = _video(source, 'series-1', '未完成同步的剧集', type: 'tvShow');
      final episode = _video(
        source,
        'episode-1',
        '第一集',
        type: 'episode',
        seasonNumber: 1,
        episodeNumber: 1,
      );
      final gate = Completer<void>();
      var foregroundCalls = 0;
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [series]),
        extraOverrides: [
          sourceSeasonsProvider.overrideWith(
            (ref, identity) async => const <IndexedSeason>[],
          ),
          iosSeriesForegroundEpisodesProvider.overrideWith((
            ref,
            identity,
          ) async {
            foregroundCalls++;
            await gate.future;
            throw const SourceFailure('测试剧集读取失败');
          }),
          iosSeasonEpisodesProvider.overrideWith(
            (ref, key) async => key.season == 1 ? [episode.item] : const [],
          ),
          playbackRecordProvider.overrideWith(
            (ref, id) async => PlaybackRecord(identity: id),
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 420));
      expect(foregroundCalls, 1);
      final detailScroll = find.descendant(
        of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.text('正在读取服务端剧集…'),
        240,
        scrollable: detailScroll.first,
      );
      expect(find.text('正在读取服务端剧集…'), findsOneWidget);

      gate.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final errorText = find.text('服务端剧集读取失败，请检查连接后重试。');
      await tester.ensureVisible(errorText);
      await tester.pump();
      expect(errorText, findsOneWidget);
      final retry = find.text('重试');
      await tester.ensureVisible(retry);
      await tester.pump();
      await tester.tap(retry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(foregroundCalls, 2);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS series detail more menu marks a season and the whole series watched',
    (tester) async {
      final source = _source();
      final series = _video(source, 'series-1', '批量标记剧集', type: 'tvShow');
      final episode1 = _video(
        source,
        'episode-1',
        '第一集',
        type: 'episode',
        seasonNumber: 1,
        episodeNumber: 1,
      );
      final episode2 = _video(
        source,
        'episode-2',
        '第二集',
        type: 'episode',
        seasonNumber: 1,
        episodeNumber: 2,
      );
      final episode3 = _video(
        source,
        'episode-3',
        '第三集',
        type: 'episode',
        seasonNumber: 2,
        episodeNumber: 1,
      );
      final batchRequests = <({int? season, List<MediaIdentity> ids})>[];
      final markCalls = <({List<MediaIdentity> ids, bool watched})>[];
      final clearCalls = <List<MediaIdentity>>[];
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [series]),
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
            (ref, id) async => PlaybackRecord(identity: id),
          ),
          iosSeriesBatchWatchedProvider.overrideWith((ref, key) async {
            final ids = key.season == null
                ? [
                    episode1.item.identity,
                    episode2.item.identity,
                    episode3.item.identity,
                  ]
                : key.season == 1
                ? [episode1.item.identity, episode2.item.identity]
                : [episode3.item.identity];
            batchRequests.add((season: key.season, ids: ids));
            return (ids: ids, allWatched: false);
          }),
          iosMarkPlayedProvider.overrideWithValue((ids, watched) async {
            markCalls.add((ids: ids.toList(), watched: watched));
            return 0;
          }),
          iosClearHistoryProvider.overrideWithValue((ids) async {
            clearCalls.add(ids.toList());
            return 0;
          }),
          iosMarkPlayedBatchProvider.overrideWithValue((
            ids,
            watched, {
            cancellation,
            onProgress,
          }) async {
            final list = ids.toList();
            onProgress?.call(0, list.length);
            markCalls.add((ids: list, watched: watched));
            onProgress?.call(list.length, list.length);
            return 0;
          }),
          iosClearHistoryBatchProvider.overrideWithValue((
            ids, {
            cancellation,
            onProgress,
          }) async {
            final list = ids.toList();
            onProgress?.call(0, list.length);
            clearCalls.add(list);
            onProgress?.call(list.length, list.length);
            return 0;
          }),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-more-season-watched')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-more-season-watched')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-more-series-unwatched')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-more-season-clear-history')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ios-detail-more-series-clear-history')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-more-season-watched')),
      );
      await tester.pumpAndSettle();
      expect(batchRequests.last.season, 1);
      expect(markCalls.single.watched, isTrue);
      expect(markCalls.single.ids, [
        episode1.item.identity,
        episode2.item.identity,
      ]);
      expect(find.text('已标记 2 集为已观看'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-more-series-unwatched')),
      );
      await tester.pumpAndSettle();
      expect(batchRequests.last.season, isNull);
      expect(markCalls.last.watched, isFalse);
      expect(markCalls.last.ids, [
        episode1.item.identity,
        episode2.item.identity,
        episode3.item.identity,
      ]);
      expect(find.text('已取消 3 集为未观看'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-more-season-clear-history')),
      );
      await tester.pumpAndSettle();
      expect(clearCalls.last, [episode1.item.identity, episode2.item.identity]);
      expect(find.text('已清除 2 集播放记录'), findsWidgets);

      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-more-series-clear-history')),
      );
      await tester.pumpAndSettle();
      expect(clearCalls.last, [
        series.item.identity,
        episode1.item.identity,
        episode2.item.identity,
        episode3.item.identity,
      ]);
      expect(find.text('已清除 3 集播放记录'), findsWidgets);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('iOS series detail batch write reports progress and cancels', (
    tester,
  ) async {
    final source = _source();
    final series = _video(source, 'series-1', '取消测试剧集', type: 'tvShow');
    final ep1 = _video(
      source,
      'ep-1',
      '第一集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 1,
    );
    final ep2 = _video(
      source,
      'ep-2',
      '第二集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 2,
    );
    final gate = Completer<void>();
    final started = Completer<void>();
    var completed = false;
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [series]),
      extraOverrides: [
        sourceSeasonsProvider.overrideWith(
          (ref, identity) async => const [
            IndexedSeason(number: 1, episodeCount: 2),
          ],
        ),
        iosSeasonEpisodesProvider.overrideWith(
          (ref, key) async => [ep1.item, ep2.item],
        ),
        playbackRecordProvider.overrideWith(
          (ref, id) async => PlaybackRecord(identity: id),
        ),
        iosSeriesBatchWatchedProvider.overrideWith((ref, key) async {
          final ids = [ep1.item.identity, ep2.item.identity];
          return (ids: ids, allWatched: false);
        }),
        iosMarkPlayedBatchProvider.overrideWithValue((
          ids,
          watched, {
          cancellation,
          onProgress,
        }) async {
          final list = ids.toList();
          onProgress?.call(0, list.length);
          final unlisten = cancellation?.listen(() {
            if (!gate.isCompleted) gate.complete();
          });
          if (!started.isCompleted) started.complete();
          await gate.future;
          unlisten?.call();
          cancellation?.check();
          completed = true;
          onProgress?.call(list.length, list.length);
          return 0;
        }),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('ios-detail-more-series-watched')),
    );
    await tester.pump();
    expect(started.isCompleted, isTrue);
    expect(
      find.byKey(const ValueKey('ios-series-batch-progress')),
      findsOneWidget,
    );
    expect(find.text('正在写回 0 / 2 集…'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-series-batch-cancel')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ios-series-batch-cancel')));
    await tester.pumpAndSettle();
    expect(completed, isFalse);
    expect(
      find.byKey(const ValueKey('ios-series-batch-progress')),
      findsNothing,
    );
    expect(find.text('已取消批量操作，已写回 0 / 2 集，本机状态已保存。'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'iOS home menu refresh and pull refresh trigger remote server sync',
    (tester) async {
      final source = _source();
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [_video(source, 'movie-1', '刷新测试影片')]),
        extraOverrides: [
          sourceScansProvider.overrideWith(RecordingSourceScans.new),
        ],
      );
      final scans = ProviderScope.containerOf(
        tester.element(find.byType(ReelNestApp)),
      ).read(sourceScansProvider.notifier) as RecordingSourceScans;
      await tester.tap(find.byKey(const ValueKey('ios-home-sources')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-library-menu-refresh')));
      await tester.pumpAndSettle();
      expect(scans.scanned, [source.id]);

      final scroll = tester.widget<CustomScrollView>(
        find.byKey(const PageStorageKey<String>('ios-home-scroll')),
      );
      final refreshControl = scroll.slivers
          .whereType<CupertinoSliverRefreshControl>()
          .single;
      await refreshControl.onRefresh!();
      await tester.pump();
      expect(scans.scanned, [source.id, source.id]);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS movie detail sets personal rating and clears playback history',
    (tester) async {
      final source = _source();
      final movie = _video(
        source,
        'movie-rate',
        '个人评级电影',
        rating: 8.2,
        year: 2020,
      );
      final ratingCalls = <({List<MediaIdentity> ids, double? rating})>[];
      final clearCalls = <List<MediaIdentity>>[];
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [movie]),
        detailBuilder: (identity) => const EmbyDetail(
          itemId: 'movie-rate',
          people: [],
          backdropCount: 0,
          hasPoster: false,
          technical: EmbyTechnicalInfo(durationMs: 6000000),
          overview: '用于评级和清除记录测试的电影。',
        ),
        extraOverrides: [
          playbackRecordProvider.overrideWith(
            (ref, id) async => PlaybackRecord(
              identity: id,
              position: const Duration(minutes: 12),
              duration: const Duration(minutes: 100),
            ),
          ),
          videoPreferencesProvider.overrideWith(
            (ref, id) async => (watchlist: false, favorite: false, rating: 3.0),
          ),
          iosSetRatingProvider.overrideWithValue((ids, value) async {
            ratingCalls.add((ids: ids.toList(), rating: value));
          }),
          iosClearHistoryProvider.overrideWithValue((ids) async {
            clearCalls.add(ids.toList());
            return 0;
          }),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-more-rating')),
        findsOneWidget,
      );
      expect(find.text('我的评级 3 星'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-detail-more-rating')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-rating-sheet')), findsOneWidget);
      expect(find.text('个人评级'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('ios-rating-star-4')));
      await tester.pumpAndSettle();
      expect(ratingCalls, hasLength(1));
      expect(ratingCalls.single.ids, [movie.item.identity]);
      expect(ratingCalls.single.rating, 4.0);
      expect(find.text('已设为 4 星'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ios-detail-more')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('ios-detail-more-clear-history')),
      );
      await tester.pumpAndSettle();
      expect(clearCalls, hasLength(1));
      expect(clearCalls.single, [movie.item.identity]);
      expect(find.text('已清除播放记录'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'iOS detail shows facts, split crew/cast, person page, links and poster viewer',
    (tester) async {
      final source = _source();
      final movie = _video(
        source,
        'movie-meta',
        '资料电影',
        rating: 8.0,
        year: 2021,
      );
      final work = IndexedMedia(
        identity: (sourceId: source.id, localId: 'person-work-1'),
        title: '人物作品',
        type: 'movie',
        bytes: 100,
        modified: DateTime(2021, 1, 1),
        year: 2021,
      );
      final openedLinks = <Uri>[];
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [movie]),
        detailBuilder: (identity) => const EmbyDetail(
          itemId: 'movie-meta',
          people: [
            EmbyPerson(
              key: 'crew-1',
              name: '主创甲',
              role: '导演',
              category: 'crew',
            ),
            EmbyPerson(
              key: 'cast-1',
              name: '演员乙',
              role: '主角',
              category: 'cast',
            ),
          ],
          backdropCount: 0,
          hasPoster: true,
          technical: EmbyTechnicalInfo(durationMs: 6000000),
          status: 'Released',
          companies: ['Studio A'],
          networks: ['Network B'],
          countries: ['US'],
          imdbId: 'tt1234567',
          tmdbId: '42',
          overview: '带完整资料的电影。',
        ),
        extraOverrides: [
          playbackRecordProvider.overrideWith(
            (ref, id) async => PlaybackRecord(identity: id),
          ),
          videoPreferencesProvider.overrideWith(
            (ref, id) async =>
                (watchlist: false, favorite: false, rating: null),
          ),
          externalLinkOpenerProvider.overrideWithValue((uri) async {
            openedLinks.add(uri);
          }),
          embyPersonWorksProvider.overrideWith(
            (ref, key) => Stream.value(EmbyPersonWorks([work], complete: true)),
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-hero-title-0')));
      await tester.pumpAndSettle();
      expect(find.textContaining('状态：Released'), findsOneWidget);
      expect(find.textContaining('制作公司：Studio A'), findsOneWidget);
      expect(find.textContaining('播出平台：Network B'), findsOneWidget);
      expect(find.text('主创'), findsOneWidget);
      expect(find.text('演员'), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-detail-crew-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-detail-cast-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-detail-still-0')), findsOneWidget);

      final detailScroll = find.descendant(
        of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
        matching: find.byType(Scrollable),
      );
      Future<void> reveal(Finder finder) async {
        await tester.scrollUntilVisible(
          finder,
          220,
          scrollable: detailScroll.first,
          maxScrolls: 60,
        );
        await tester.pumpAndSettle();
      }

      await reveal(find.byKey(const ValueKey('ios-detail-link-IMDb')));
      await tester.tap(find.byKey(const ValueKey('ios-detail-link-IMDb')));
      await tester.pumpAndSettle();
      expect(openedLinks, hasLength(1));
      expect(openedLinks.single.toString(), contains('imdb.com'));

      await reveal(find.byKey(const ValueKey('ios-detail-crew-0')));
      await tester.tap(find.byKey(const ValueKey('ios-detail-crew-0')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-person-page')), findsOneWidget);
      final personRegion = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
        find
            .ancestor(
              of: find.byKey(const ValueKey('ios-person-page')),
              matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
            )
            .first,
      );
      expect(personRegion.value.statusBarIconBrightness, Brightness.dark);
      expect(find.text('主创甲'), findsWidgets);
      expect(find.text('人物作品'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-person-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-detail-back')), findsOneWidget);

      await reveal(find.byKey(const ValueKey('ios-detail-still-0')));
      await tester.tap(find.byKey(const ValueKey('ios-detail-still-0')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-detail-still-viewer')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ios-still-zoom-0')), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ios-still-viewer-close')));
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('iOS detail refresh failure offers retry', (tester) async {
    final source = _source();
    final movie = _video(source, 'movie-refresh', '刷新失败电影');
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      detailBuilder: (identity) => const EmbyDetail(
        itemId: 'movie-refresh',
        people: [],
        backdropCount: 0,
        hasPoster: false,
        technical: EmbyTechnicalInfo(durationMs: 6000000),
      ),
      detailRefreshError: '详情更新失败，正在显示本机缓存。',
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
    expect(find.text('详情更新失败，正在显示本机缓存。'), findsOneWidget);
    final retry = find.text('重试');
    expect(retry, findsOneWidget);
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('详情更新失败，正在显示本机缓存。'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets(
    'iOS recent tab paginates, clears playback history and exposes errors',
    (tester) async {
      final source = _source();
      final hero = _video(source, 'movie-hero', '首页电影');
      final played = [
        for (var i = 1; i <= 40; i++)
          _video(
            source,
            'recent-$i',
            '最近播放 $i',
            progress: .3,
            lastPlayedAt: DateTime(2026, 1, 10).subtract(Duration(hours: i)),
          ),
      ];
      final clearCalls = <List<MediaIdentity>>[];
      final expandCalls = <List<MediaIdentity>>[];
      await _pumpHome(
        tester,
        sources: [source],
        board: HomeRecommendation(hero: [hero]),
        extraOverrides: [
          homeRepositoryProvider.overrideWith(
            (ref) => _PagedHomeRepository(ref.read(sourceRepositoryProvider), {
              HomeCollection.recentlyPlayed: played,
            }),
          ),
          iosExpandSeriesTargetsProvider.overrideWithValue((ids) async {
            expandCalls.add(ids.toList());
            return ids.toList();
          }),
          iosClearHistoryProvider.overrideWithValue((ids) async {
            clearCalls.add(ids.toList());
            played.removeWhere((video) => ids.contains(video.item.identity));
            return 0;
          }),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('ios-tab-recent')));
      await tester.pumpAndSettle();
      final recentScroll = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('ios-recent-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        find.byKey(const ValueKey('ios-recent-played-emby-1-recent-40')),
        findsNothing,
      );
      recentScroll.position.jumpTo(recentScroll.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final recentScrollAfterLoad = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byKey(const PageStorageKey<String>('ios-recent-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      recentScrollAfterLoad.position.jumpTo(
        recentScrollAfterLoad.position.maxScrollExtent,
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-recent-played-emby-1-recent-40')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('ios-recent-load-more')), findsNothing);

      recentScrollAfterLoad.position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ios-recent-played-emby-1-recent-1')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('ios-recent-clear-played')));
      await tester.pumpAndSettle();
      expect(find.text('清除播放记录？'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('ios-recent-clear-played-confirm')),
      );
      await tester.pumpAndSettle();
      expect(expandCalls, hasLength(1));
      expect(expandCalls.single, hasLength(40));
      expect(clearCalls, hasLength(1));
      expect(clearCalls.single, hasLength(40));
      expect(find.text('还没有可展示的记录'), findsOneWidget);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('iOS recent tab shows error state with retry', (tester) async {
    final source = _source();
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [_video(source, 'hero', '首页电影')]),
      extraOverrides: [
        homeRepositoryProvider.overrideWith(
          (ref) => _FailingHomeRepository(ref.read(sourceRepositoryProvider)),
        ),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('ios-tab-recent')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-recent-error')), findsOneWidget);
    expect(find.textContaining('最近播放读取失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS detail selects media versions and opens related works', (
    tester,
  ) async {
    final source = _source();
    final movie = _video(source, 'movie-versions', '多版本电影', year: 2024);
    final coordinator = _FailingPlaybackCoordinator();
    await _pumpHome(
      tester,
      sources: [source],
      board: HomeRecommendation(hero: [movie]),
      detailBuilder: (identity) => const EmbyDetail(
        itemId: 'movie-versions',
        people: [],
        backdropCount: 0,
        hasPoster: true,
        technical: EmbyTechnicalInfo(
          durationMs: 6000000,
          width: 1920,
          height: 1080,
        ),
        mediaSources: [
          EmbyMediaSource(
            id: 'version-1080',
            name: '1080p 版本',
            container: 'mkv',
            width: 1920,
            height: 1080,
            videoCodec: 'h264',
            audioCodec: 'aac',
            bitrate: 8000000,
          ),
          EmbyMediaSource(
            id: 'version-4k',
            name: '4K 版本',
            container: 'mp4',
            width: 3840,
            height: 2160,
            videoCodec: 'hevc',
            audioCodec: 'eac3',
            bitrate: 20000000,
          ),
        ],
      ),
      extraOverrides: [
        iosPlaybackBackendProvider.overrideWithValue(coordinator),
        iosRelatedProvider.overrideWith(
          (ref, key) async => const [
            EmbySimilarItem(
              id: 'movie-related',
              name: '相关电影',
              type: 'movie',
              year: 2020,
              rating: 8.2,
              hasPoster: true,
            ),
          ],
        ),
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
    final scroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-detail-versions')),
      260,
      scrollable: scroll.first,
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('ios-detail-version-version-1080')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-detail-version-version-4k')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('ios-detail-version-version-4k')),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-detail-related-0')),
      260,
      scrollable: scroll.first,
    );
    await tester.pump();
    expect(find.text('相关影片'), findsOneWidget);
    expect(find.text('相关电影'), findsOneWidget);
    final state = tester.state<ScrollableState>(scroll.first);
    state.position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-detail-play')));
    await tester.pumpAndSettle();
    expect(coordinator.openedIdentity, movie.item.identity);
    expect(coordinator.openedSource?.mediaSourceId, 'version-4k');
    expect(coordinator.openedSource?.container, 'mp4');
    expect(coordinator.openedSource?.resolution, '3840x2160');
    expect(coordinator.openedSource?.videoCodec, 'hevc');
    expect(coordinator.openedSource?.audioCodec, 'eac3');
    expect(coordinator.openedSource?.bitrate, 20000000);
    await tester.tap(find.byKey(const ValueKey('ios-player-error-close')));
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

class _FailingPlaybackCoordinator implements IosPlaybackCoordinator {
  final ValueNotifier<PlaybackSession?> _session = ValueNotifier(null);
  MediaIdentity? openedIdentity;
  PlaybackMediaSourceSelection? openedSource;

  @override
  PlaybackSession? get session => null;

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
  }) async {
    openedIdentity = identity;
    openedSource = source;
    throw const SourceFailure('测试播放失败');
  }

  @override
  Future<PlaybackSession?> close({bool discardProgress = false}) async => null;
}

class _FakeDetailActions {
  final List<bool> favoriteCalls = [];
  final List<bool> watchlistCalls = [];
  final List<bool> watchedCalls = [];
  final List<MediaIdentity> favoriteIds = [];
  final List<MediaIdentity> watchlistIds = [];
  final List<MediaIdentity> watchedIds = [];

  IosDetailActions get asActions => (
    markWatched: (id, watched) async {
      watchedCalls.add(watched);
      watchedIds.add(id);
      return 0;
    },
    setFavorite: (id, favorite) async {
      favoriteCalls.add(favorite);
      favoriteIds.add(id);
    },
    setWatchlist: (id, watchlist) async {
      watchlistCalls.add(watchlist);
      watchlistIds.add(id);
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
