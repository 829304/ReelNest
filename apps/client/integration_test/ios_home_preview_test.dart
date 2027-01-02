import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Theme;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reelnest/api/emby/emby_detail.dart';
import 'package:reelnest/api/emby/emby_season.dart';
import 'package:reelnest/api/remote_media_models.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/domain/video_library.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/application/ios_detail_artwork_providers.dart';
import 'package:reelnest/features/home/application/ios_detail_providers.dart';
import 'package:reelnest/features/home/application/ios_home_providers.dart';
import 'package:reelnest/features/home/presentation/ios/ios_movie_detail_page.dart';
import 'package:reelnest/features/home/domain/home_search.dart';
import 'package:reelnest/features/home/domain/home_recommendation.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/ratings/application/ratings_providers.dart';
import 'package:reelnest/features/ratings/domain/media_rating.dart';
import 'package:reelnest/features/search/application/ios_search_providers.dart';
import 'package:reelnest/features/sources/application/emby_library_providers.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_detail_repository.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';
import 'package:reelnest/platform/share_text.dart';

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
  String? parentId,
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
        parentId: type == 'episode' ? (parentId ?? 'series-parent') : null,
        overview: overview,
        updatedAt: DateTime(2026, 1, 2),
        remote: RemoteMediaMetadata(
          externalId: id,
          tmdbId: 12230,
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

VideoLibraryEntry _libraryEntry(
  MediaSource source,
  String id,
  String title, {
  String type = 'movie',
  String libraryId = 'library-movies',
  String libraryName = '电影',
  String collectionType = 'movies',
  List<String> genres = const [],
  double? rating,
  int? year,
  double progress = 0,
  bool favorite = false,
  bool watchlist = false,
}) {
  final identity = (sourceId: source.id, localId: id);
  const duration = Duration(minutes: 100);
  return VideoLibraryEntry(
    item: IndexedMedia(
      identity: identity,
      title: title,
      type: type,
      bytes: 1024,
      modified: DateTime(2026, 1, 1),
      year: year,
      updatedAt: DateTime(2026, 1, 2),
      remote: RemoteMediaMetadata(
        externalId: id,
        libraryId: libraryId,
        libraryName: libraryName,
        collectionType: collectionType,
        rating: rating,
        favorite: favorite,
        genres: genres,
        durationMs: duration.inMilliseconds,
      ),
    ),
    record: PlaybackRecord(
      identity: identity,
      position: Duration(
        milliseconds: (duration.inMilliseconds * progress).round(),
      ),
      duration: progress > 0 ? duration : Duration.zero,
    ),
    createdAt: DateTime(2026, 1, 1),
    watchlist: watchlist,
    searchTerms: [title, ...genres],
  );
}

Future<Uint8List> _gradientPng(List<Color> colors) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder, const ui.Rect.fromLTWH(0, 0, 640, 360));
  final paint = ui.Paint()
    ..shader = ui.Gradient.linear(
      const ui.Offset(0, 0),
      const ui.Offset(640, 360),
      colors,
    );
  canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 640, 360), paint);
  final glow = ui.Paint()
    ..color = const Color(0x33FFFFFF)
    ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 42);
  canvas.drawCircle(const ui.Offset(470, 110), 110, glow);
  canvas.drawCircle(const ui.Offset(140, 300), 90, glow);
  final image = await recorder.endRecording().toImage(640, 360);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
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
    var longSeason = _video(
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
    final longEp1 = _video(
      source,
      'episode-long-season-1',
      '第一集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 1,
      parentId: 'series-long-season',
      overview: '桦林小城的一桩旧案，把几个人的命运牵在一起。',
      year: 2023,
    );
    final longEp2 = _video(
      source,
      'episode-long-season-2',
      '第二集',
      type: 'episode',
      seasonNumber: 1,
      episodeNumber: 2,
      parentId: 'series-long-season',
      overview: '旧案线索逐渐浮现，也带来了新的疑问。',
      year: 2023,
    );
    final longEp3 = _video(
      source,
      'episode-long-season-3',
      '第三集',
      type: 'episode',
      seasonNumber: 2,
      episodeNumber: 1,
      parentId: 'series-long-season',
      overview: '时间来到另一个季节，新的篇章开启。',
      year: 2023,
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

    final records = <MediaIdentity, PlaybackRecord>{
      farewell.item.identity: PlaybackRecord(
        identity: farewell.item.identity,
        position: const Duration(minutes: 42),
        duration: const Duration(minutes: 100),
        lastPlayedAt: DateTime(2026, 1, 5),
      ),
      longEp2.item.identity: PlaybackRecord(
        identity: longEp2.item.identity,
        position: const Duration(minutes: 22),
        duration: const Duration(minutes: 45),
        lastPlayedAt: DateTime(2026, 1, 4),
      ),
    };
    longSeason = HomeVideo(
      source: longSeason.source,
      entry: longSeason.entry.withEpisodePlayback([
        records[longEp2.item.identity]!,
      ]),
      favorite: longSeason.favorite,
      metadataRating: longSeason.metadataRating,
      genres: longSeason.genres,
    );
    final board = HomeRecommendation(
      hero: [interstellar, dune, longSeason, oppenheimer, farewell, darkKnight],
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
    const previewLibraries = [
      EmbyLibrary(id: 'library-movies', name: '电影', collectionType: 'movies'),
      EmbyLibrary(id: 'library-shows', name: '电视剧', collectionType: 'tvshows'),
    ];
    final previewLibrarySnapshot = EmbyVideoSnapshot(
      source: source,
      libraries: previewLibraries,
      entries: [
        _libraryEntry(
          source,
          'movie-interstellar',
          '星际穿越',
          genres: const ['科幻', '冒险'],
          rating: 9.2,
          year: 2014,
          progress: .42,
          favorite: true,
        ),
        _libraryEntry(
          source,
          'movie-dune-2',
          '沙丘：第二部',
          genres: const ['科幻', '冒险'],
          rating: 8.8,
          year: 2024,
        ),
        _libraryEntry(
          source,
          'movie-farewell',
          '霸王别姬',
          genres: const ['剧情'],
          rating: 9.6,
          year: 1993,
          favorite: true,
          watchlist: true,
        ),
        _libraryEntry(
          source,
          'movie-oppenheimer',
          '奥本海默',
          genres: const ['传记', '历史'],
          rating: 8.9,
          year: 2023,
        ),
        _libraryEntry(
          source,
          'movie-dark-knight',
          '黑暗骑士',
          genres: const ['动作'],
          rating: 9.0,
          year: 2008,
          progress: .18,
        ),
        _libraryEntry(
          source,
          'series-long-season',
          '漫长的季节',
          type: 'tvShow',
          libraryId: 'library-shows',
          libraryName: '电视剧',
          collectionType: 'tvshows',
          genres: const ['悬疑', '剧情'],
          rating: 9.4,
          year: 2023,
          favorite: true,
          watchlist: true,
        ),
        _libraryEntry(
          source,
          'series-three-body',
          '三体',
          type: 'tvShow',
          libraryId: 'library-shows',
          libraryName: '电视剧',
          collectionType: 'tvshows',
          genres: const ['科幻'],
          rating: 8.7,
          year: 2023,
        ),
        _libraryEntry(
          source,
          'series-blossoms',
          '繁花',
          type: 'tvShow',
          libraryId: 'library-shows',
          libraryName: '电视剧',
          collectionType: 'tvshows',
          genres: const ['剧情'],
          rating: 8.5,
          year: 2023,
        ),
        _libraryEntry(
          source,
          'series-black-mirror',
          '黑镜',
          type: 'tvShow',
          libraryId: 'library-shows',
          libraryName: '电视剧',
          collectionType: 'tvshows',
          genres: const ['科幻'],
          rating: 8.8,
          year: 2011,
          watchlist: true,
        ),
      ],
    );
    final stillPngs = [
      await _gradientPng(const [Color(0xFF223447), Color(0xFF8B5A36)]),
      await _gradientPng(const [Color(0xFF45304E), Color(0xFFC18A4A)]),
      await _gradientPng(const [Color(0xFF1B3B3A), Color(0xFF7D5B3B)]),
    ];
    final heroLightBytes = await _gradientPng(const [
      Color(0xFFD9CBB8),
      Color(0xFF8FB3C7),
    ]);
    final heroDarkBytes = await _gradientPng(const [
      Color(0xFFB51D24),
      Color(0xFF5C0E13),
    ]);
    const lightAmbient = IosAmbientPalette(
      background: Color(0xFFEFE8DC),
      average: Color(0xFFC7B8A3),
      isDark: false,
      topIsDark: false,
    );
    const darkAmbient = IosAmbientPalette(
      background: Color(0xFF67131B),
      average: Color(0xFFB71C24),
      isDark: true,
      topIsDark: true,
    );
    var useDarkAmbient = false;
    EmbyDetail detailFor(
      MediaIdentity identity, {
      required String overview,
      required List<String> genres,
      int durationMs = 6000000,
    }) => EmbyDetail(
      itemId: identity.localId,
      backdropCount: 3,
      hasPoster: true,
      overview: overview,
      contentRating: 'PG-13',
      countries: const ['美国'],
      genres: genres,
      technical: EmbyTechnicalInfo(
        videoCodec: 'h264',
        audioCodec: 'dts',
        width: 1920,
        height: 1080,
        bitrate: 13151000,
        size: 10737418240,
        container: 'mkv',
        durationMs: durationMs,
      ),
      mediaFileName:
          '${identity.localId == 'movie-farewell' ? '霸王别姬 (1993)' : identity.localId} - 1080p.mkv',
      ratings: const [
        EmbyRating(source: 'imdb', value: 7.3),
        EmbyRating(source: 'trakt', value: 7.5),
        EmbyRating(source: 'rottentomatoesCritics', value: 98, percent: true),
        EmbyRating(source: 'rottentomatoesAudience', value: 76, percent: true),
      ],
      streams: const [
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
      people: const [
        EmbyPerson(
          key: 'crew-1',
          name: '陈凯歌',
          role: '导演',
          category: 'crew',
          imageId: 'person-1',
        ),
        EmbyPerson(
          key: 'cast-1',
          name: '张国荣',
          role: '程蝶衣',
          category: 'cast',
          imageId: 'person-2',
        ),
        EmbyPerson(
          key: 'cast-2',
          name: '张丰毅',
          role: '段小楼',
          category: 'cast',
          imageId: 'person-3',
        ),
        EmbyPerson(
          key: 'cast-3',
          name: '巩俐',
          role: '菊仙',
          category: 'cast',
          imageId: 'person-4',
        ),
      ],
    );
    final watchedCalls = <bool>[];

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
            return active?.id == source.id ? board : const HomeRecommendation();
          }),
          iosHomeCollectionProvider.overrideWith((ref, collection) {
            final active = ref.watch(iosActiveSourceProvider);
            if (active?.id != source.id) return const HomeCollectionState();
            return HomeCollectionState(
              items: collections[collection] ?? const <HomeVideo>[],
            );
          }),
          homeSeedProvider.overrideWith((ref, id) async {}),
          embyBrowseCatalogProvider.overrideWith(
            (ref, id) async =>
                id == source.id ? previewLibraries : const <EmbyLibrary>[],
          ),
          embyVideoSnapshotProvider.overrideWith(
            (ref, id) async => previewLibrarySnapshot,
          ),
          embyVideoResultsProvider.overrideWith(
            (ref, query) async => filterVideoLibrary(
              previewLibrarySnapshot.scope(query.destination),
              query.settings,
              .9,
            ),
          ),
          embyDetailProvider.overrideWith((ref, key) {
            final identity = key.identity;
            final detail = switch (identity.localId) {
              'series-long-season' => detailFor(
                identity,
                overview: '一桩跨越二十年的悬案，串起东北小城三个时代的命运。',
                genres: const ['悬疑', '剧情'],
              ),
              'episode-long-season-1' => detailFor(
                identity,
                overview: '桦林小城的一桩旧案，把几个人的命运牵在一起。',
                genres: const ['悬疑', '剧情'],
                durationMs: 2820000,
              ),
              'episode-long-season-2' => detailFor(
                identity,
                overview: '旧案线索逐渐浮现，也带来了新的疑问。',
                genres: const ['悬疑', '剧情'],
                durationMs: 2700000,
              ),
              'episode-long-season-3' => detailFor(
                identity,
                overview: '时间来到另一个季节，新的篇章开启。',
                genres: const ['悬疑', '剧情'],
                durationMs: 2760000,
              ),
              'movie-farewell' => detailFor(
                identity,
                overview: '两位京剧伶人半个世纪的悲欢离合。',
                genres: const ['剧情', '历史'],
              ),
              _ => detailFor(
                identity,
                overview: '一段跨越星际的旅程。',
                genres: const ['科幻', '冒险'],
              ),
            };
            return Stream.value(
              EmbyDetailSnapshot(detail, DateTime.utc(2026, 1, 2)),
            );
          }),
          embyDetailImageProvider.overrideWith(
            (ref, key) async => stillPngs[key.index % stillPngs.length],
          ),
          iosMovieRemoteArtworkProvider.overrideWith(
            (ref, key) async => IosMovieArtwork(
              bytes: useDarkAmbient ? heroDarkBytes : heroLightBytes,
              palette: useDarkAmbient ? darkAmbient : lightAmbient,
              source: IosDetailPosterSource.embyTextless,
            ),
          ),
          iosMovieCoverArtworkProvider.overrideWith((ref, key) async => null),
          iosMovieLogoProvider.overrideWith((ref, key) async => null),
          mediaRatingsProvider.overrideWith(
            (ref, key) async => MediaRatings(
              fetchedAt: DateTime.utc(2026, 1, 2),
              items: const [
                MediaRating(source: 'imdb', value: 7.3),
                MediaRating(source: 'trakt', value: 7.5),
                MediaRating(
                  source: 'rottentomatoesCritics',
                  value: 98,
                  percent: true,
                ),
                MediaRating(
                  source: 'rottentomatoesAudience',
                  value: 76,
                  percent: true,
                ),
              ],
            ),
          ),
          iosSeriesSeasonsProvider.overrideWith(
            (ref, key) async =>
                key.series.localId == longSeason.item.identity.localId
                ? const [
                    IosSeasonEntry(
                      indexed: IndexedSeason(number: 1, episodeCount: 2),
                      remote: EmbySeason(
                        id: 'season-long-1',
                        name: '第1季',
                        indexNumber: 1,
                        hasPoster: false,
                      ),
                    ),
                    IosSeasonEntry(
                      indexed: IndexedSeason(number: 2, episodeCount: 1),
                      remote: EmbySeason(
                        id: 'season-long-2',
                        name: '第2季',
                        indexNumber: 2,
                        hasPoster: false,
                      ),
                    ),
                  ]
                : const [],
          ),
          iosRelatedProvider.overrideWith(
            (ref, key) async => const [
              EmbySimilarItem(
                id: 'similar-1',
                name: '逃离疯人院',
                type: 'movie',
                year: 2024,
                rating: 8.0,
                hasPoster: true,
              ),
              EmbySimilarItem(
                id: 'similar-2',
                name: '我在未来等你',
                type: 'movie',
                year: 2019,
                rating: 7.5,
                hasPoster: true,
              ),
            ],
          ),
          iosSeasonEpisodesProvider.overrideWith((ref, key) async {
            if (key.series.localId != longSeason.item.identity.localId) {
              return const [];
            }
            return key.season == 1
                ? [longEp1.item, longEp2.item]
                : [longEp3.item];
          }),
          playbackRecordProvider.overrideWith(
            (ref, id) async => records[id] ?? PlaybackRecord(identity: id),
          ),
          iosDetailActionsProvider.overrideWithValue((
            markWatched: (id, watched) async {
              watchedCalls.add(watched);
              return 0;
            },
            setFavorite: (id, favorite) async {},
            setWatchlist: (id, watchlist) async {},
          )),
          shareTextServiceProvider.overrideWithValue(const _NoopShareService()),
          iosSearchProvider.overrideWith(
            (ref, key) async => HomeSearchState.merge(
              [farewell, longSeason, interstellar],
              loading: false,
              partial: false,
              errors: const {},
            ),
          ),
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
    final farewellCard = find.byKey(
      const ValueKey('ios-home-card-highRated-emby-demo-movie-farewell'),
    );
    await tester.scrollUntilVisible(
      farewellCard,
      300,
      scrollable: scroll.first,
    );
    await Scrollable.ensureVisible(
      tester.element(farewellCard),
      alignment: .5,
      duration: Duration.zero,
    );
    await tester.pumpAndSettle();
    await settle(300);
    await tester.tap(farewellCard);
    await waitFor(
      'media detail',
      () => find.byKey(const ValueKey('ios-detail-back')).evaluate().isNotEmpty,
    );
    await settle(700);
    expect(find.text('继续播放'), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-detail-title')), findsOneWidget);
    await shot('media-detail-light');
    final detailScroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-detail-scroll')),
      matching: find.byType(Scrollable),
    );
    await tester.drag(detailScroll.first, const Offset(0, -360));
    await settle(600);
    final detailStillCard = find.byKey(const ValueKey('ios-detail-still-0'));
    await waitFor('detail stills', () => detailStillCard.evaluate().isNotEmpty);
    await tester.ensureVisible(detailStillCard);
    await settle(450);
    await shot('media-detail-stills-light');
    await tapKey('ios-detail-still-0');
    await waitFor(
      'still viewer',
      () => find
          .byKey(const ValueKey('ios-detail-still-viewer'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(500);
    await shot('still-viewer-light');
    await tapKey('ios-still-viewer-close');
    await settle(350);
    final fileCard = find.byKey(const ValueKey('ios-detail-file-card'));
    await tester.ensureVisible(fileCard);
    await settle(500);
    await shot('media-detail-info-light');
    await tester.drag(detailScroll.first, const Offset(0, 1600));
    await settle(500);
    await tapKey('ios-detail-more');
    await waitFor(
      'detail more menu',
      () => find
          .byKey(const ValueKey('ios-detail-more-menu'))
          .evaluate()
          .isNotEmpty,
    );
    expect(find.text('下载'), findsNothing);
    expect(find.text('标记为已观看'), findsOneWidget);
    expect(find.text('标记为未观看'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    await settle(400);
    await shot('media-detail-more-light');
    await tapKey('ios-detail-more-watched');
    await waitFor(
      'watched toast',
      () => find.text('已标记为已观看').evaluate().isNotEmpty,
    );
    expect(watchedCalls, [true]);
    await settle(400);
    await tapKey('ios-detail-back');
    await settle(350);

    // Search results open the same detail page, including series seasons.
    await tapKey('ios-tab-search');
    await waitFor(
      'search field',
      () =>
          find.byKey(const ValueKey('ios-search-field')).evaluate().isNotEmpty,
    );
    final searchField = find.byKey(const ValueKey('ios-search-field'));
    await tester.tap(searchField);
    await settle(300);
    await tester.enterText(searchField, '漫长的季节');
    await settle(800);
    await shot('search-filters-light', holdMs: 1000);
    await tester.drag(
      find.byKey(const PageStorageKey<String>('ios-search-scroll')),
      const Offset(0, -360),
    );
    await settle(500);
    await shot('search-results-light', holdMs: 1100);
    final seriesResult = find.byKey(
      const ValueKey('ios-search-result-emby-demo-series-long-season'),
    );
    await waitFor(
      'search series result',
      () => seriesResult.evaluate().isNotEmpty,
    );
    await tester.tap(seriesResult);
    await waitFor(
      'series detail',
      () => find.byKey(const ValueKey('ios-detail-back')).evaluate().isNotEmpty,
    );
    await waitFor(
      'series episodes',
      () => find
          .byKey(const ValueKey('ios-detail-episode-1-episode-long-season-2'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(500);
    expect(find.text('继续播放'), findsOneWidget);
    expect(find.text('上次播放到: 22:00'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-series-season-picker')),
      findsOneWidget,
    );
    await shot('media-detail-series-light');
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-detail-episode-1-episode-long-season-2')),
      240,
      scrollable: detailScroll.first,
    );
    await settle(500);
    await shot('media-detail-series-episodes-light');
    await tester.drag(detailScroll.first, const Offset(0, 180));
    await settle(350);
    await tapKey('ios-series-season-picker');
    await waitFor(
      'season menu',
      () => find
          .byKey(const ValueKey('ios-series-season-menu'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(400);
    await shot('media-detail-series-season-menu-light');
    await tapKey('ios-detail-season-option-2');
    await settle(500);
    expect(
      find.byKey(const ValueKey('ios-detail-episode-2-episode-long-season-3')),
      findsOneWidget,
    );
    expect(find.textContaining('「漫长的季节 · 第2季 · 第1集」'), findsOneWidget);
    await shot('media-detail-series-season2-light');
    await tapKey('ios-series-see-all');
    await waitFor(
      'season all page',
      () => find
          .byKey(const ValueKey('ios-season-all-page'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(500);
    await shot('media-detail-series-all-light');
    await tapKey('ios-season-all-episode-episode-long-season-3');
    await settle(500);
    expect(find.byKey(const ValueKey('ios-season-all-page')), findsNothing);
    await settle(600);
    final stillsSection = find.text('剧照');
    await waitFor('series stills', () => stillsSection.evaluate().isNotEmpty);
    await tester.ensureVisible(stillsSection);
    await settle(500);
    await shot('media-detail-series-stills-light');
    final stillCard = find
        .descendant(
          of: find.byType(IosDetailStillStrip),
          matching: find.byType(GestureDetector),
        )
        .first;
    await tester.ensureVisible(stillCard);
    await tester.pumpAndSettle();
    await tester.tap(stillCard);
    await waitFor(
      'series still viewer',
      () => find
          .byKey(const ValueKey('ios-detail-still-viewer'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(400);
    await shot('media-detail-series-still-viewer-light');
    await tapKey('ios-still-viewer-close');
    await settle(350);
    final relatedTitle = find.text('相关影片');
    await waitFor('series related', () => relatedTitle.evaluate().isNotEmpty);
    await tester.ensureVisible(relatedTitle);
    await settle(500);
    await shot('media-detail-series-related-light');
    await tapKey('ios-detail-back');
    await settle(350);

    // Browsing history recorded the opened item for the 最近 tab.
    await tapKey('ios-tab-recent');
    await waitFor('recent tab', () => find.text('最近浏览').evaluate().isNotEmpty);
    expect(
      find.byKey(const ValueKey('ios-recent-browsed-emby-demo-movie-farewell')),
      findsOneWidget,
    );
    await settle(600);
    await shot('recent-light');

    // Home media folders and library browse page.
    await tapKey('ios-tab-home');
    await settle(700);
    await tester.drag(scroll.first, const Offset(0, 2000));
    await settle(700);
    await shot('home-content-light-media');
    final folder = find.byKey(
      const ValueKey('ios-home-library-folder-library-movies'),
    );
    await tester.scrollUntilVisible(folder, 300, scrollable: scroll.first);
    await Scrollable.ensureVisible(
      tester.element(folder),
      alignment: .45,
      duration: Duration.zero,
    );
    await tester.pumpAndSettle();
    await settle(450);
    await shot('library-folders-light', holdMs: 1200);
    await tester.tap(folder);
    await waitFor(
      'library grid',
      () => find
          .byKey(
            const ValueKey('ios-library-item-emby-demo-movie-interstellar'),
          )
          .evaluate()
          .isNotEmpty,
    );
    await settle(500);
    await shot('library-grid-light', holdMs: 1200);
    await tapKey('ios-library-filter-button');
    await settle(450);
    await shot('library-filter-sheet-light');
    await tapKey('ios-library-filter-watchlist');
    await waitFor(
      'library watchlist filter',
      () => find
          .byKey(const ValueKey('ios-library-item-emby-demo-movie-farewell'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(450);
    await shot('library-watchlist-light', holdMs: 1200);
    await tapKey('ios-library-filter-button');
    await settle(350);
    await tapKey('ios-library-filter-all');
    await waitFor(
      'library filter reset',
      () => find
          .byKey(
            const ValueKey('ios-library-item-emby-demo-movie-interstellar'),
          )
          .evaluate()
          .isNotEmpty,
    );
    await tapKey('ios-library-scope-library-shows');
    await waitFor(
      'library show scope',
      () => find
          .byKey(const ValueKey('ios-library-item-emby-demo-series-three-body'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(450);
    await shot('library-shows-light', holdMs: 1200);
    await tapKey('ios-library-scope-all');
    await waitFor(
      'library all scope',
      () => find
          .byKey(
            const ValueKey('ios-library-item-emby-demo-movie-interstellar'),
          )
          .evaluate()
          .isNotEmpty,
    );
    await tapKey('ios-library-layout-button');
    await settle(500);
    await shot('library-list-light', holdMs: 1200);
    await tapKey('ios-browse-back');
    await settle(450);

    // Media library tab is server/library management, not content browsing.
    await tester.drag(scroll.first, const Offset(0, 2000));
    await settle(600);
    await tapKey('ios-tab-library');
    await waitFor(
      'library management',
      () => find
          .byKey(const ValueKey('ios-source-emby-demo'))
          .evaluate()
          .isNotEmpty,
    );
    expect(
      find.byKey(const ValueKey('ios-library-filter-button')),
      findsNothing,
    );
    await settle(500);
    await shot('library-management-light', holdMs: 1200);

    // Back to the top, then dark theme.
    await tapKey('ios-tab-home');
    await settle(900);
    expect(tester.state<ScrollableState>(scroll.first).position.pixels, 0);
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

    // Dark ambient palette follows the artwork instead of the system theme.
    useDarkAmbient = true;
    final darkCard = find.byKey(
      const ValueKey('ios-home-card-highRated-emby-demo-movie-farewell'),
    );
    await tester.scrollUntilVisible(darkCard, 300, scrollable: scroll.first);
    await Scrollable.ensureVisible(
      tester.element(darkCard),
      alignment: .45,
      duration: Duration.zero,
    );
    await tester.pumpAndSettle();
    await settle(300);
    await tester.tap(darkCard);
    await waitFor(
      'dark media detail',
      () => find.byKey(const ValueKey('ios-detail-back')).evaluate().isNotEmpty,
    );
    await settle(700);
    await shot('media-detail-dark');
    await tapKey('ios-detail-back');
    await waitFor(
      'dark detail closed',
      () => find.byKey(const ValueKey('ios-detail-back')).evaluate().isEmpty,
    );
    await settle(500);
    if (find.byKey(const ValueKey('ios-tab-home-mini')).evaluate().isNotEmpty) {
      await tapKey('ios-tab-home-mini');
      await settle(400);
    }

    await tapKey('ios-tab-settings');
    await tapKey('ios-appearance-system');
    await settle(500);
  });
}

class _NoopShareService implements ShareTextService {
  const _NoopShareService();

  @override
  Future<void> share({required String text, String? subject}) async {}
}
