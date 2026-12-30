import 'dart:ui' show PointerDeviceKind;

import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/domain/playback_record.dart';
import 'package:reelnest/features/collections/application/manual_video_collection_providers.dart';
import 'package:reelnest/features/sources/application/emby_library_providers.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/public_video_library_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/sources/presentation/public_video_detail_page.dart';
import 'package:reelnest/features/sources/presentation/public_video_sidebar.dart';
import 'package:reelnest/features/sources/presentation/source_library_page.dart';

import 'support/test_database.dart';

class _PublicRepository extends SourceRepository {
  _PublicRepository(this.fixtures)
    : super(database: memoryLibraryDatabase(), adapters: const {});

  final List<MediaSource> fixtures;

  @override
  Future<List<MediaSource>> sources({bool includeCounts = true}) async =>
      fixtures;

  @override
  Future<MediaSource> source(String id, {bool includeCounts = true}) async =>
      fixtures.singleWhere((source) => source.id == id);

  @override
  Future<IndexedMedia> media(MediaIdentity identity) async {
    final index = int.parse(
      RegExp(r'video-(\d+)').firstMatch(identity.localId)!.group(1)!,
    );
    return _entry(identity.sourceId, index).item;
  }
}

class _FixtureHome extends HomeRepository {
  _FixtureHome(super.sources);
  @override
  Future<void> ensurePublic(MediaIdentity id) async {
    await sources.source(id.sourceId);
  }
}

class _PlaybackLauncher implements PlaybackLauncher {
  MediaIdentity? opened;

  @override
  Future<void> open(MediaIdentity identity) async => opened = identity;
}

MediaSource _source(
  String id,
  MediaSourceKind kind, {
  SourceMediaType type = SourceMediaType.auto,
}) => MediaSource(
  id: id,
  kind: kind,
  name: '$id 来源',
  location: kind == MediaSourceKind.url ? 'url://$id' : 'C:/$id',
  mediaType: type,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

VideoLibraryEntry _entry(String sourceId, int index) {
  final identity = (sourceId: sourceId, localId: 'video-$index.mp4');
  return VideoLibraryEntry(
    item: IndexedMedia(
      identity: identity,
      title: '电影 ${index.toString().padLeft(3, '0')}',
      type: 'movie',
      bytes: 1024,
      modified: DateTime(2026),
    ),
    record: PlaybackRecord(identity: identity),
    createdAt: DateTime(2026),
  );
}

void main() {
  testWidgets('sidebar only renders public categories that contain content', (
    tester,
  ) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: PublicVideoSidebar()),
        ),
        GoRoute(
          path: '/library/:category',
          builder: (_, state) => Scaffold(
            body: Column(
              children: [
                const PublicVideoSidebar(),
                Text(state.pathParameters['category']!),
              ],
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          publicVideoCategoriesProvider.overrideWith(
            (ref) async => const [
              PublicVideoCategory.movies,
              PublicVideoCategory.anime,
              PublicVideoCategory.other,
            ],
          ),
          manualVideoCollectionsProvider.overrideWith((ref) async => const []),
          manualVideoCollectionPreviewsProvider.overrideWith(
            (ref, query) async => const {},
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('电影'), findsWidgets);
    expect(find.text('动漫'), findsOneWidget);
    expect(find.text('其他'), findsOneWidget);
    expect(find.text('电视剧'), findsNothing);
    await tester.tap(find.text('动漫'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/library/anime',
    );

    await tester.tap(find.byKey(const ValueKey('public-video-sidebar-header')));
    await tester.pumpAndSettle();
    expect(find.text('电影'), findsNothing);
    expect(find.text('3'), findsOneWidget);
  });

  test(
    'source refinement separates identical video IDs and remains session only',
    () {
      final items = [_entry('files', 1), _entry('urls', 1)];
      final settings = const VideoLibrarySettings(sourceId: 'urls')
          .copyWith(sort: VideoLibrarySort.year);
      expect(
        filterVideoLibrary(items, settings, .9).single.item.identity.sourceId,
        'urls',
      );
      expect(
        VideoLibrarySettings.fromJson(settings.toJson()).sourceId,
        isEmpty,
      );
    },
  );

  test('category scans only matching or automatic file sources', () {
    final matching = publicVideoScanSources([
      _source(
        'movie',
        MediaSourceKind.localFolder,
        type: SourceMediaType.movie,
      ),
      _source('auto', MediaSourceKind.mountedNas),
      _source(
        'tv',
        MediaSourceKind.removableDrive,
        type: SourceMediaType.tvShow,
      ),
      _source('url', MediaSourceKind.url, type: SourceMediaType.movie),
      _source('remote', MediaSourceKind.emby, type: SourceMediaType.movie),
    ], PublicVideoCategory.movies);
    expect(matching.map((source) => source.id), ['movie', 'auto']);
  });

  testWidgets('public page reuses the shared grid and isolates view settings', (
    tester,
  ) async {
    final repository = _PublicRepository([
      _source('files', MediaSourceKind.localFolder),
      _source('urls', MediaSourceKind.url),
    ]);
    addTearDown(repository.close);
    final library = EmbyLibraryRepository(repository);
    final entries = [_entry('files', 0), _entry('urls', 1)];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(repository),
          embyLibraryRepositoryProvider.overrideWithValue(library),
          embyCachedVideosProvider.overrideWith((ref) async => const []),
          publicVideoLibraryResultsProvider.overrideWith(
            (ref, query) async => entries,
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: SourceLibraryPage.public(
              category: PublicVideoCategory.movies,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('电影'), findsWidgets);
    expect(find.textContaining('2 项'), findsOneWidget);
    expect(find.byType(LocalMediaCard), findsNWidgets(2));
    await tester.tap(find.text('已观看'));
    await tester.pumpAndSettle();

    final movieSettings = await library.settings((
      sourceId: 'public-video',
      section: EmbyVideoSection.videos,
      libraryId: 'movies',
    ));
    final animeSettings = await library.settings((
      sourceId: 'public-video',
      section: EmbyVideoSection.videos,
      libraryId: 'anime',
    ));
    expect(movieSettings.filter, LibraryWatchFilter.watched);
    expect(animeSettings.filter, LibraryWatchFilter.all);
    expect(tester.takeException(), isNull);
  });

  testWidgets('public detail route hides rejected identities and can return', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/detail',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('分类页')),
        GoRoute(
          path: '/library/:category',
          builder: (_, _) => const Text('分类页'),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, _) => const PublicVideoDetailPage(
            category: PublicVideoCategory.movies,
            identity: (sourceId: 'remote', localId: 'private'),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          publicVideoDetailAccessProvider.overrideWith(
            (ref, query) async => throw const SourceFailure('此内容不属于当前公共视频分类。'),
          ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(LocalMediaCard), findsNothing);
    expect(find.text('此内容不属于当前公共视频分类。'), findsOneWidget);
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/library/movies',
    );
  });

  testWidgets('real route restores the grid and keeps playback identity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _PublicRepository([
      _source('files', MediaSourceKind.localFolder),
    ]);
    addTearDown(repository.close);
    final library = EmbyLibraryRepository(repository);
    final launcher = _PlaybackLauncher();
    final entries = [
      for (var index = 0; index < 80; index++) _entry('files', index),
    ];
    final router = createRouter(initialLocation: '/library/movies');
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          sourceRepositoryProvider.overrideWithValue(repository),
          embyLibraryRepositoryProvider.overrideWithValue(library),
          embyCachedVideosProvider.overrideWith((ref) async => const []),
          publicVideoCategoriesProvider.overrideWith(
            (ref) async => const [PublicVideoCategory.movies],
          ),
          publicVideoCategoryEntriesProvider.overrideWith(
            (ref, category) async => entries,
          ),
          publicVideoLibraryResultsProvider.overrideWith(
            (ref, query) async => entries,
          ),
          publicVideoDetailAccessProvider.overrideWith((ref, query) async {}),
          homeRepositoryProvider.overrideWithValue(_FixtureHome(repository)),
          playbackLauncherProvider.overrideWithValue(launcher),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer();
    addTearDown(mouse.removePointer);
    final first = find.byType(LocalMediaCard).first;
    await mouse.moveTo(tester.getCenter(first));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('播放').hitTestable());
    await tester.pumpAndSettle();
    expect(launcher.opened, tester.widget<LocalMediaCard>(first).item.identity);
    expect(
      router.routerDelegate.currentConfiguration.uri.path,
      '/library/movies',
    );
    launcher.opened = null;
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    final libraryScroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    libraryScroll.jumpTo(520);
    await tester.pump(const Duration(milliseconds: 300));
    final before = libraryScroll.offset;
    final visibleCard = find.byType(LocalMediaCard).hitTestable().first;
    await tester.tap(visibleCard);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(PublicVideoDetailPage), findsOneWidget);
    expect(find.byKey(const ValueKey('media-detail-back')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('播放'),
      280,
      scrollable: find
          .descendant(
            of: find.byType(PublicVideoDetailPage),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    final play = find.text('播放').hitTestable();
    expect(play, findsOneWidget);
    await tester.tap(play);
    await tester.pump();
    expect(launcher.opened?.sourceId, 'files');

    await tester.tap(find.byKey(const ValueKey('media-detail-back')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PublicVideoDetailPage), findsNothing);
    final restored = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView))
        .controller!;
    expect(restored.offset, greaterThan(0));
    expect((restored.offset - before).abs(), lessThan(320));
    expect(tester.takeException(), isNull);
  });
}
