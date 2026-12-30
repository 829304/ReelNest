import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/api/emby/emby_item.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/playback_record.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/features/home/application/ios_detail_providers.dart';
import 'package:reelnest/features/home/presentation/ios/ios_home_widgets.dart';
import 'package:reelnest/features/sources/application/emby_library_providers.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_library_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/features/sources/presentation/ios/ios_media_browse_page.dart';

import 'support/recording_source_scans.dart';
import 'support/test_database.dart';

MediaSource _source() => MediaSource(
  id: 'emby-1',
  kind: MediaSourceKind.emby,
  name: '家庭 Emby',
  location: 'emby://192.168.1.20:8096/emby-1',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
  itemCount: 4,
  lastScan: DateTime(2026, 1, 2),
);

const _movieLibrary = EmbyLibrary(
  id: 'library-movies',
  name: '电影',
  collectionType: 'movies',
);
const _showLibrary = EmbyLibrary(
  id: 'library-shows',
  name: '电视剧',
  collectionType: 'tvshows',
);
const _libraries = <EmbyLibrary>[_movieLibrary, _showLibrary];

VideoLibraryEntry _entry(
  MediaSource source,
  String id,
  String title, {
  String type = 'movie',
  String libraryId = 'library-movies',
  String libraryName = '电影',
  String collectionType = 'movies',
  List<String> genres = const [],
  double? rating,
  bool favorite = false,
  bool watchlist = false,
  double progress = 0,
  bool watched = false,
  int? year,
  int? seasonNumber,
  int? episodeNumber,
  DateTime? updatedAt,
  DateTime? createdAt,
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
      seasonNumber: seasonNumber,
      episodeNumber: episodeNumber,
      updatedAt: updatedAt ?? DateTime(2026, 1, 2),
      remote: RemoteMediaMetadata(
        externalId: id,
        libraryId: libraryId,
        libraryName: libraryName,
        collectionType: collectionType,
        rating: rating,
        favorite: favorite,
        genres: genres,
        durationMs: const Duration(minutes: 100).inMilliseconds,
      ),
    ),
    record: PlaybackRecord(
      identity: identity,
      position: Duration(
        milliseconds: (duration.inMilliseconds * progress).round(),
      ),
      duration: progress > 0 || watched ? duration : Duration.zero,
      watched: watched,
    ),
    createdAt: createdAt ?? DateTime(2026, 1, 1),
    watchlist: watchlist,
    searchTerms: [title, ...genres],
  );
}

Future<void> _waitFor(
  WidgetTester tester,
  bool Function() done, {
  String reason = 'condition was not met',
}) async {
  for (var i = 0; i < 240; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3)),
    );
    await tester.pump(const Duration(milliseconds: 10));
    if (done()) return;
  }
  fail(reason);
}

Future<void> _settleOverlay(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 360));
}

Future<VideoLibrarySettings> _waitSettings(
  WidgetTester tester,
  SourceRepository repository,
  EmbyVideoDestination destination,
  bool Function(VideoLibrarySettings value) matches,
) async {
  for (var i = 0; i < 200; i++) {
    final value = await tester.runAsync(
      () => EmbyLibraryRepository(repository).settings(destination),
    );
    if (value != null && matches(value)) return value;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 4)),
    );
    await tester.pump();
  }
  fail('saved library settings did not match');
}

Future<void> _pumpLibrary(
  WidgetTester tester, {
  required SourceRepository repository,
  required MediaSource source,
  required EmbyVideoSnapshot snapshot,
  List<Override> extraOverrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(repository),
        sourcesProvider.overrideWith((ref) async => [source]),
        sourceReachabilityProvider.overrideWith(
          (ref) async => {source.id: true},
        ),
        embyBrowseCatalogProvider.overrideWith(
          (ref, id) async => snapshot.libraries,
        ),
        embyVideoSnapshotProvider.overrideWith((ref, id) async => snapshot),
        embyVideoResultsProvider.overrideWith(
          (ref, query) async => filterVideoLibrary(
            snapshot.scope(query.destination),
            query.settings,
            .9,
          ),
        ),
        ...extraOverrides,
      ],
      child: CupertinoApp(home: IosMediaBrowsePage(sourceId: source.id)),
    ),
  );
  await _waitFor(
    tester,
    () => find
        .byKey(ValueKey('ios-library-item-${source.id}-movie-a'))
        .evaluate()
        .isNotEmpty,
    reason: 'library grid did not render',
  );
}

void main() {
  late SourceRepository repository;
  late MediaSource source;
  late List<VideoLibraryEntry> entries;
  late EmbyVideoSnapshot snapshot;

  setUp(() {
    repository = memorySources();
    source = _source();
    entries = [
      _entry(
        source,
        'movie-a',
        '星际穿越',
        genres: const ['科幻', '冒险'],
        rating: 9.2,
        progress: .42,
        year: 2014,
        updatedAt: DateTime(2026, 1, 5),
        createdAt: DateTime(2026, 1, 4),
      ),
      _entry(
        source,
        'movie-b',
        '霸王别姬',
        genres: const ['剧情', '历史'],
        rating: 9.6,
        favorite: true,
        watched: true,
        progress: 1,
        year: 1993,
        updatedAt: DateTime(2026, 1, 3),
        createdAt: DateTime(2026, 1, 3),
      ),
      _entry(
        source,
        'series-c',
        '漫长的季节',
        type: 'tvShow',
        libraryId: 'library-shows',
        libraryName: '电视剧',
        collectionType: 'tvshows',
        genres: const ['悬疑'],
        rating: 9.4,
        favorite: true,
        watchlist: true,
        year: 2023,
        updatedAt: DateTime(2026, 1, 6),
        createdAt: DateTime(2026, 1, 2),
      ),
      _entry(
        source,
        'movie-d',
        '沙丘：第二部',
        genres: const ['科幻'],
        rating: 8.8,
        year: 2024,
        updatedAt: DateTime(2026, 1, 2),
        createdAt: DateTime(2026, 1, 5),
      ),
    ];
    snapshot = EmbyVideoSnapshot(
      source: source,
      libraries: _libraries,
      entries: entries,
    );
  });

  tearDown(() async {
    await repository.close();
  });

  testWidgets('iOS media browse renders grid/list, scopes and search', (
    tester,
  ) async {
    await _pumpLibrary(
      tester,
      repository: repository,
      source: source,
      snapshot: snapshot,
    );
    expect(find.byType(IosHomePosterCard), findsWidgets);
    expect(find.byKey(const ValueKey('ios-browse-back')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-library-scope-all')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-scope-library-movies')),
      findsOneWidget,
    );

    // List layout replaces the poster grid with compact rows.
    await tester.tap(find.byKey(const ValueKey('ios-library-layout-button')));
    await tester.pump();
    expect(find.byType(IosHomePosterCard), findsNothing);
    expect(
      find.byKey(const ValueKey('ios-library-item-emby-1-movie-a')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('ios-library-layout-button')));
    await tester.pump();
    expect(find.byType(IosHomePosterCard), findsWidgets);

    // Library scope switch loads only that library and persists settings.
    await tester.tap(
      find.byKey(const ValueKey('ios-library-scope-library-shows')),
    );
    await _waitFor(
      tester,
      () =>
          find
              .byKey(const ValueKey('ios-library-item-emby-1-series-c'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
              .evaluate()
              .isEmpty,
      reason: 'show library scope did not filter grid',
    );
    final scoped = await tester.runAsync(
      () => EmbyLibraryRepository(repository).settings((
        sourceId: source.id,
        section: EmbyVideoSection.videos,
        libraryId: 'library-shows',
      )),
    );
    expect(scoped, isNotNull);

    await tester.tap(find.byKey(const ValueKey('ios-library-scope-all')));
    await _waitFor(
      tester,
      () => find
          .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
          .evaluate()
          .isNotEmpty,
      reason: 'all scope did not restore grid',
    );

    // In-library search filters with shared title/pinyin matching rules.
    await tester.enterText(
      find.byKey(const ValueKey('ios-library-search-field')),
      '沙丘',
    );
    await tester.pump(const Duration(milliseconds: 260));
    await _waitFor(
      tester,
      () =>
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-d'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
              .evaluate()
              .isEmpty,
      reason: 'library search did not filter results',
    );
    await tester.enterText(
      find.byKey(const ValueKey('ios-library-search-field')),
      '不存在的片名',
    );
    await tester.pump(const Duration(milliseconds: 260));
    await _waitFor(
      tester,
      () => find.text('没有符合筛选条件的内容').evaluate().isNotEmpty,
      reason: 'empty filtered state did not render',
    );
    await tester.tap(find.text('清除筛选'));
    await _waitFor(
      tester,
      () => find
          .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
          .evaluate()
          .isNotEmpty,
      reason: 'clear filters did not restore results',
    );
    expect(
      tester
          .widget<CupertinoSearchTextField>(
            find.byKey(const ValueKey('ios-library-search-field')),
          )
          .controller
          ?.text,
      isEmpty,
    );
  });

  testWidgets('iOS media browse filter, genre and sort persist per view', (
    tester,
  ) async {
    await _pumpLibrary(
      tester,
      repository: repository,
      source: source,
      snapshot: snapshot,
    );

    // Watchlist filter.
    await tester.tap(find.byKey(const ValueKey('ios-library-filter-button')));
    await _settleOverlay(tester);
    await tester.tap(
      find.byKey(const ValueKey('ios-library-filter-watchlist')),
    );
    await _settleOverlay(tester);
    await _waitFor(
      tester,
      () =>
          find
              .byKey(const ValueKey('ios-library-item-emby-1-series-c'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
              .evaluate()
              .isEmpty,
      reason: 'watchlist filter did not apply',
    );
    final destination = (
      sourceId: source.id,
      section: EmbyVideoSection.videos,
      libraryId: null,
    );
    await _waitFor(tester, () => true);
    var saved = await tester.runAsync(
      () => EmbyLibraryRepository(repository).settings(destination),
    );
    expect(saved?.filter, LibraryWatchFilter.watchlist);

    // Favorites filter.
    await tester.tap(find.byKey(const ValueKey('ios-library-filter-button')));
    await _settleOverlay(tester);
    await tester.tap(
      find.byKey(const ValueKey('ios-library-filter-favorites')),
    );
    await _settleOverlay(tester);
    await _waitFor(
      tester,
      () =>
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-b'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-series-c'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
              .evaluate()
              .isEmpty,
      reason: 'favorites filter did not apply',
    );

    // Reset to all, then apply a genre filter.
    await tester.tap(find.byKey(const ValueKey('ios-library-filter-button')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-library-filter-all')));
    await _settleOverlay(tester);
    await _waitFor(
      tester,
      () => find
          .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(find.byKey(const ValueKey('ios-library-genre-button')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-library-genre-科幻')));
    await _settleOverlay(tester);
    await _waitFor(
      tester,
      () =>
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-a'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-d'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-movie-b'))
              .evaluate()
              .isEmpty &&
          find
              .byKey(const ValueKey('ios-library-item-emby-1-series-c'))
              .evaluate()
              .isEmpty,
      reason: 'genre filter did not apply',
    );
    await _waitSettings(
      tester,
      repository,
      destination,
      (value) => value.filter == LibraryWatchFilter.all,
    );

    // Sort sheet updates order and reverse direction.
    await tester.tap(find.byKey(const ValueKey('ios-library-genre-button')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-library-genre-all')));
    await _settleOverlay(tester);
    await _waitFor(
      tester,
      () => find
          .byKey(const ValueKey('ios-library-item-emby-1-movie-b'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.tap(find.byKey(const ValueKey('ios-library-sort-button')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-library-sort-title')));
    await _settleOverlay(tester);
    await _waitSettings(
      tester,
      repository,
      destination,
      (value) => value.sort == VideoLibrarySort.title,
    );
    await tester.tap(find.byKey(const ValueKey('ios-library-sort-button')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-library-sort-reverse')));
    await tester.pump();
    await _waitSettings(
      tester,
      repository,
      destination,
      (value) => value.reverse && value.sort == VideoLibrarySort.title,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('iOS media browse refresh triggers remote server sync', (
    tester,
  ) async {
    await _pumpLibrary(
      tester,
      repository: repository,
      source: source,
      snapshot: snapshot,
      extraOverrides: [
        sourceScansProvider.overrideWith(RecordingSourceScans.new),
      ],
    );
    final scans = ProviderScope.containerOf(
      tester.element(find.byType(IosMediaBrowsePage)),
    ).read(sourceScansProvider.notifier) as RecordingSourceScans;
    final scroll = tester.widget<CustomScrollView>(
      find.byKey(const PageStorageKey<String>('ios-browse-scroll')),
    );
    final refreshControl = scroll.slivers
        .whereType<CupertinoSliverRefreshControl>()
        .single;
    await refreshControl.onRefresh!();
    await tester.pump();
    expect(scans.scanned, [source.id]);
  });

  testWidgets('iOS media browse batch selection marks, rates and clears', (
    tester,
  ) async {
    final marked = <(List<MediaIdentity>, bool)>[];
    final cleared = <List<MediaIdentity>>[];
    final rated = <(List<MediaIdentity>, double?)>[];
    final expanded = <List<MediaIdentity>>[];
    await _pumpLibrary(
      tester,
      repository: repository,
      source: source,
      snapshot: snapshot,
      extraOverrides: [
        iosExpandSeriesTargetsProvider.overrideWithValue((ids) async {
          expanded.add(ids.toList());
          return [
            for (final id in ids) ...[
              id,
              if (id.localId == 'series-c')
                (sourceId: source.id, localId: 'series-c-episode-1'),
            ],
          ];
        }),
        iosMarkPlayedBatchProvider.overrideWithValue((
          ids,
          watched, {
          cancellation,
          onProgress,
        }) async {
          final list = ids.toList();
          onProgress?.call(0, list.length);
          marked.add((list, watched));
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
          cleared.add(list);
          onProgress?.call(list.length, list.length);
          return 0;
        }),
        iosSetRatingProvider.overrideWithValue((ids, rating) async {
          rated.add((ids.toList(), rating));
        }),
      ],
    );
    final movieA = find.byKey(
      const ValueKey('ios-library-item-emby-1-movie-a'),
    );
    final movieB = find.byKey(
      const ValueKey('ios-library-item-emby-1-movie-b'),
    );

    await tester.longPress(movieA);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-library-selection-bar')),
      findsOneWidget,
    );
    expect(find.text('已选 1 项'), findsOneWidget);
    await tester.tap(movieB);
    await tester.pump();
    expect(find.text('已选 2 项'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-library-batch-actions')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-batch-watched')));
    await tester.pumpAndSettle();
    expect(expanded, hasLength(1));
    expect(marked, hasLength(1));
    expect(marked.single.$2, isTrue);
    expect(marked.single.$1.toSet(), {
      (sourceId: source.id, localId: 'movie-a'),
      (sourceId: source.id, localId: 'movie-b'),
    });
    expect(find.text('已标记 2 项为已观看'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-selection-bar')),
      findsNothing,
    );
    await _waitFor(
      tester,
      () => movieA.evaluate().isNotEmpty && movieB.evaluate().isNotEmpty,
      reason: 'grid did not restore after batch action',
    );

    await tester.tap(find.byKey(const ValueKey('ios-library-select-button')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-library-select-all')));
    await tester.pump();
    expect(find.text('已选 4 项'), findsOneWidget);
    expect(find.text('清除'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-library-batch-actions')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-batch-rate')));
    await _settleOverlay(tester);
    expect(find.byKey(const ValueKey('ios-rating-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-rating-star-4')));
    await tester.pumpAndSettle();
    expect(rated, hasLength(1));
    expect(rated.single.$2, 4);
    expect(rated.single.$1, hasLength(4));
    expect(find.text('已设为 4 星'), findsOneWidget);
    await _waitFor(
      tester,
      () => movieA.evaluate().isNotEmpty,
      reason: 'grid did not restore after rating',
    );

    await tester.tap(find.byKey(const ValueKey('ios-library-select-button')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-library-select-all')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-library-batch-actions')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-batch-clear-history')));
    await tester.pumpAndSettle();
    expect(expanded, hasLength(2));
    expect(cleared, hasLength(1));
    expect(cleared.single, hasLength(5));
    expect(
      cleared.single,
      contains((sourceId: source.id, localId: 'series-c-episode-1')),
    );
    expect(find.text('已清除 5 项的播放记录'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-selection-bar')),
      findsNothing,
    );
  });

  testWidgets(
    'iOS media browse quick item actions and batch watchlist/remove',
    (tester) async {
      final watchlistCalls = <(List<MediaIdentity>, bool)>[];
      final removeCalls = <List<MediaIdentity>>[];
      final favoriteCalls = <(MediaIdentity, bool)>[];
      final marked = <(List<MediaIdentity>, bool)>[];
      await _pumpLibrary(
        tester,
        repository: repository,
        source: source,
        snapshot: snapshot,
        extraOverrides: [
          iosExpandSeriesTargetsProvider.overrideWithValue(
            (ids) async => ids.toList(),
          ),
          iosWatchlistBatchProvider.overrideWithValue((ids, value) async {
            watchlistCalls.add((ids.toList(), value));
          }),
          iosRemoveFromLibraryBatchProvider.overrideWithValue((ids) async {
            removeCalls.add(ids.toList());
            return ids.length;
          }),
          iosMarkPlayedProvider.overrideWithValue((ids, watched) async {
            marked.add((ids.toList(), watched));
            return 0;
          }),
          iosDetailActionsProvider.overrideWithValue((
            markWatched: (id, watched) async => 0,
            setFavorite: (id, favorite) async {
              favoriteCalls.add((id, favorite));
            },
            setWatchlist: (id, watchlist) async {},
          )),
        ],
      );
      final moreA = find.byKey(
        const ValueKey('ios-library-more-emby-1-movie-a'),
      );
      final movieA = find.byKey(
        const ValueKey('ios-library-item-emby-1-movie-a'),
      );
      final movieB = find.byKey(
        const ValueKey('ios-library-item-emby-1-movie-b'),
      );

      await tester.tap(moreA);
      await _settleOverlay(tester);
      expect(
        find.byKey(const ValueKey('ios-library-item-action-clear-history')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('ios-library-item-action-watchlist')),
      );
      await tester.pumpAndSettle();
      expect(watchlistCalls.single.$1, [
        (sourceId: source.id, localId: 'movie-a'),
      ]);
      expect(watchlistCalls.single.$2, isTrue);
      expect(find.text('已加入想看'), findsOneWidget);
      await _waitFor(tester, () => movieA.evaluate().isNotEmpty);

      await tester.tap(
        find.byKey(const ValueKey('ios-library-more-emby-1-movie-a')),
      );
      await _settleOverlay(tester);
      await tester.tap(
        find.byKey(const ValueKey('ios-library-item-action-favorite')),
      );
      await tester.pumpAndSettle();
      expect(favoriteCalls.single.$1, (
        sourceId: source.id,
        localId: 'movie-a',
      ));
      expect(favoriteCalls.single.$2, isTrue);
      expect(find.text('已喜欢'), findsOneWidget);
      await _waitFor(tester, () => movieA.evaluate().isNotEmpty);

      await tester.tap(
        find.byKey(const ValueKey('ios-library-more-emby-1-movie-a')),
      );
      await _settleOverlay(tester);
      await tester.tap(
        find.byKey(const ValueKey('ios-library-item-action-watched')),
      );
      await tester.pumpAndSettle();
      expect(marked.single.$1, [(sourceId: source.id, localId: 'movie-a')]);
      expect(marked.single.$2, isTrue);
      expect(find.text('已标记为已观看'), findsOneWidget);
      await _waitFor(tester, () => movieA.evaluate().isNotEmpty);

      await tester.tap(find.byKey(const ValueKey('ios-library-select-button')));
      await tester.pump();
      await tester.tap(movieA);
      await tester.pump();
      await tester.tap(movieB);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ios-library-batch-actions')));
      await _settleOverlay(tester);
      await tester.tap(find.byKey(const ValueKey('ios-batch-watchlist')));
      await tester.pumpAndSettle();
      expect(watchlistCalls.last.$1.toSet(), {
        (sourceId: source.id, localId: 'movie-a'),
        (sourceId: source.id, localId: 'movie-b'),
      });
      expect(watchlistCalls.last.$2, isTrue);
      expect(find.text('已加入 2 项想看'), findsOneWidget);
      await _waitFor(
        tester,
        () => movieA.evaluate().isNotEmpty && movieB.evaluate().isNotEmpty,
      );

      await tester.tap(find.byKey(const ValueKey('ios-library-select-button')));
      await tester.pump();
      await tester.tap(movieA);
      await tester.pump();
      await tester.tap(movieB);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ios-library-batch-actions')));
      await _settleOverlay(tester);
      await tester.tap(find.byKey(const ValueKey('ios-batch-remove')));
      await tester.pumpAndSettle();
      expect(find.text('移出所选 2 个条目？'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(removeCalls, isEmpty);
      await tester.tap(find.byKey(const ValueKey('ios-library-batch-actions')));
      await _settleOverlay(tester);
      await tester.tap(find.byKey(const ValueKey('ios-batch-remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('ios-batch-remove-confirm')));
      await tester.pumpAndSettle();
      expect(removeCalls.single.toSet(), {
        (sourceId: source.id, localId: 'movie-a'),
        (sourceId: source.id, localId: 'movie-b'),
      });
      expect(find.text('已移出 2 项'), findsOneWidget);
    },
  );

  testWidgets('iOS media browse batch write reports progress and cancels', (
    tester,
  ) async {
    final started = Completer<void>();
    final gate = Completer<void>();
    var completed = false;
    await _pumpLibrary(
      tester,
      repository: repository,
      source: source,
      snapshot: snapshot,
      extraOverrides: [
        iosExpandSeriesTargetsProvider.overrideWithValue(
          (ids) async => ids.toList(),
        ),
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
    await tester.tap(find.byKey(const ValueKey('ios-library-select-button')));
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('ios-library-item-emby-1-movie-a')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey('ios-library-item-emby-1-movie-b')),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-library-batch-actions')));
    await _settleOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('ios-batch-watched')));
    await tester.pump();
    expect(started.isCompleted, isTrue);
    expect(
      find.byKey(const ValueKey('ios-library-batch-progress')),
      findsOneWidget,
    );
    expect(find.text('处理中 0/2'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-batch-cancel')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('ios-library-batch-cancel')));
    await tester.pumpAndSettle();
    expect(completed, isFalse);
    expect(find.textContaining('已取消批量操作'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-library-selection-bar')),
      findsNothing,
    );
  });

  testWidgets('iOS media browse progressively loads an unsynced library', (
    tester,
  ) async {
    final source = (await tester.runAsync(
      () => repository.add(
        sourceId: 'emby-unsynced',
        kind: MediaSourceKind.emby,
        name: '渐进浏览测试',
        location: 'emby://fixture/emby-unsynced',
      ),
    ))!;
    await tester.runAsync(
      () => EmbyLibraryRepository(repository).replaceViews(source.id, const [
        EmbyLibrary(id: 'movies', name: '电影', collectionType: 'movies'),
      ]),
    );
    final client = EmbyClient(deviceId: 'ios-browse-fixture');
    final pages = _Pages(repository, client);
    addTearDown(() {
      pages.dispose();
      client.close();
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(repository),
          sourcesProvider.overrideWith((ref) async => [source]),
          sourceReachabilityProvider.overrideWith(
            (ref) async => {source.id: true},
          ),
          embyConnectionProvider.overrideWithValue(pages),
        ],
        child: CupertinoApp(home: IosMediaBrowsePage(sourceId: source.id)),
      ),
    );
    await _waitFor(
      tester,
      () => find
          .byKey(ValueKey('ios-library-item-${source.id}-film-0'))
          .evaluate()
          .isNotEmpty,
      reason: 'first progressive page did not render',
    );
    expect(pages.starts, [0]);
    final scroll = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(const PageStorageKey<String>('ios-browse-scroll')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await _waitFor(
      tester,
      () => pages.starts.length >= 2,
      reason: 'scrolling did not load the second page',
    );
    expect(pages.starts, [0, 60]);
    await tester.pumpAndSettle();
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await _waitFor(
      tester,
      () => pages.starts.length >= 3,
      reason: 'scrolling did not load the third page',
    );
    expect(pages.starts, [0, 60, 120]);
    await tester.pumpAndSettle();
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ios-library-load-more')), findsNothing);
    expect(
      find.byKey(const ValueKey('ios-library-browse-error')),
      findsNothing,
    );
    expect(
      find.byKey(ValueKey('ios-library-item-${source.id}-film-179')),
      findsOneWidget,
    );
  });
}

class _Pages extends EmbyConnectionRepository {
  _Pages(SourceRepository sources, EmbyClient client)
    : super(
        sources: sources,
        client: Future.value(client),
        stores: (_) => throw StateError('No real login in progressive test'),
      );

  final starts = <int>[];

  @override
  Future<EmbyItemPage> browsePage(
    String id, {
    String? parentId,
    String? personKey,
    bool episodesOnly = false,
    required int start,
    int limit = 60,
    ScanCancellation? cancellation,
  }) async {
    cancellation?.check();
    starts.add(start);
    return EmbyItemPage.fromJson({
      'TotalRecordCount': 180,
      'Items': [
        for (var n = start; n < (start + limit).clamp(0, 180); n++)
          {
            'Id': 'film-$n',
            'Name': 'Film ${n.toString().padLeft(3, '0')}',
            'Type': 'Movie',
          },
      ],
    });
  }
}
