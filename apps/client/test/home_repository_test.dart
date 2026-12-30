import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/home/domain/home_recommendation.dart';
import 'package:reelnest/features/home/domain/home_search.dart';
import 'package:reelnest/features/home/application/home_providers.dart';
import 'package:reelnest/features/library/data/video_preferences_repository.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/data/remote_index_writer.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/application/public_video_library_providers.dart';
import 'package:reelnest/features/sources/data/url_video_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';

import 'support/test_database.dart';
import 'support/query_counter.dart';

void main() {
  late SourceRepository sources;
  late HomeRepository home;
  late VideoPreferencesRepository prefs;
  late MediaSource local, remote;
  Future<MediaSource> source(
    String id, {
    bool file = false,
    String mediaType = 'auto',
  }) async {
    final value = await sources.add(
      sourceId: id,
      kind: MediaSourceKind.emby,
      name: id,
      location: 'emby://fixture/$id',
    );
    await sources.database.customStatement(
      'UPDATE sources SET kind=?,media_type=?,last_scan=1 WHERE id=?',
      [file ? 'localFolder' : 'emby', mediaType, value.id],
    );
    return sources.source(id, includeCounts: false);
  }

  Future<void> seed(
    MediaSource source,
    String id, {
    String type = 'movie',
    String? parent,
    int? season,
    int? episode,
    bool series = false,
    bool favorite = false,
    String library = 'movies',
    String collection = 'movies',
    int position = 0,
    int duration = 100000,
    bool watched = false,
    int date = 1000,
    bool listed = false,
    double rating = 8,
    List<String> genres = const [],
  }) async {
    await sources.database.customStatement(
      '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,
      identity_kind,parent_id,is_series,season_number,episode_number) VALUES (?,?,?,?,0,?,'video',?,?,?,?)''',
      [source.id, id, id, type, date, parent, series ? 1 : 0, season, episode],
    );
    if (source.kind == MediaSourceKind.emby) {
      await sources.database.customStatement(
        'INSERT INTO remote_media_metadata VALUES (?,?,?)',
        [
          source.id,
          id,
          jsonEncode({
            'externalId': id,
            'libraryId': library,
            'collectionType': collection,
            'favorite': favorite,
            'durationMs': duration,
            'positionMs': position,
            'watched': watched,
            'rating': rating,
            'genres': genres,
          }),
        ],
      );
    }
    await sources.database.customStatement(
      'INSERT INTO media_library_preferences VALUES (?,?,?,?,?)',
      [source.id, id, listed ? 1 : 0, rating / 2, date],
    );
    await sources.database.customStatement(
      'INSERT INTO playback_states VALUES (?,?,?,?,?,?)',
      [
        source.id,
        id,
        position,
        duration,
        watched ? 1 : 0,
        position > 0 ? date : 0,
      ],
    );
    if (favorite && source.kind.isFileSource) {
      await prefs.setLocalFavorite((sourceId: source.id, localId: id), true);
    }
  }

  setUp(() async {
    sources = memorySources();
    home = HomeRepository(sources);
    prefs = VideoPreferencesRepository(sources);
    local = await source('local', file: true);
    remote = await source('remote');
  });
  tearDown(() => sources.close());
  List<String> ids(HomeVideoPage page) =>
      page.items.map((v) => v.item.identity.localId).toList();

  test('concurrent home sections share classification only within the same source and request', () async {
    final counter = QueryCounter();
    final repo = SourceRepository(
      database: memoryLibraryDatabase(interceptor: counter),
      adapters: {},
    );
    addTearDown(repo.close);
    final board = HomeRepository(repo);
    for (final id in ['one', 'two']) {
      await repo.add(
        sourceId: id,
        kind: MediaSourceKind.emby,
        name: id,
        location: 'emby://fixture/$id',
      );
    }
    counter.reads.clear();
    int configs() =>
        counter.reads.where((r) => r.sql.contains('0 AS item_count')).length;
    int scans() => counter.reads
        .where((r) => r.sql.contains('AS classification_key'))
        .length;
    await Future.wait([
      board.stats('one', .9),
      board.libraryPreviews('one'),
      board.recommendationCandidates('one'),
      board.page('one', HomeCollection.recentSeries),
      board.page('one', HomeCollection.continueWatching),
      board.page('two', HomeCollection.recentSeries),
    ]);
    expect(configs(), 2);
    expect(scans(), 2);
    await board.page('one', HomeCollection.recentSeries);
    expect(configs(), 3);
    expect(scans(), 3);
  });

  test('desktop rows isolate libraries and order by addition independently of playback', () async {
    await seed(
      remote,
      'show',
      library: 'series',
      type: 'tvShow',
      series: true,
      date: 6000,
    );
    await seed(
      remote,
      'ep',
      library: 'series',
      parent: 'show',
      type: 'episode',
      date: 7000,
      position: 3000,
    );
    for (var i = 0; i < 16; i++) {
      await seed(remote, 'movie-$i', date: 1000 + i);
    }
    await seed(remote, 'excluded', library: 'other', date: 10000);
    await seed(remote, 'audio', type: 'music', date: 12000);
    await seed(local, 'elsewhere', date: 20000);
    await sources.updateSettings(
      remote.id,
      options: SourceOptions(selectedEmbyLibraryIDs: ['movies', 'series']),
    );
    await sources.database.customStatement(
      "UPDATE media SET modified=90000 WHERE local_id='movie-0'",
    );
    final previews = await home.libraryPreviews(remote.id);
    expect(previews.keys, unorderedEquals(['movies', 'series']));
    expect(
      previews['movies']!.map((v) => v.item.title),
      List.generate(12, (n) => 'movie-${15 - n}'),
    );
    expect(previews['series']!.single.item.title, 'show');
    final first = await home.page(
      remote.id,
      HomeCollection.recentlyAdded,
      limit: 2,
    );
    expect(ids(first), ['show', 'movie-15']);
    expect(
      ids(
        await home.page(
          remote.id,
          HomeCollection.recentlyAdded,
          offset: first.nextOffset,
          limit: 1,
        ),
      ),
      ['movie-14'],
    );
    expect(ids(await home.page(remote.id, HomeCollection.recentlyPlayed)), [
      'ep',
    ]);
  });
  test(
    'mixed home uses local metadata for recommendations, search and page cards',
    () async {
      await seed(local, 'same', rating: 0, listed: true);
      await seed(remote, 'same', rating: 6, listed: true);
      await sources.database.customStatement(
        'INSERT INTO local_movie_metadata VALUES(?,?,?)',
        [
          local.id,
          'same',
          jsonEncode({
            'candidate': {
              'rating': 9.4,
              'genres': ['科幻'],
            },
          }),
        ],
      );
      final cards = [
        for (final source in [remote, local])
          ...await home.recommendationCandidates(source.id),
      ];
      final board = HomeRecommendationPolicy.build(
        cards,
        now: DateTime.utc(2026),
      );
      expect(board.hero.single.source.id, local.id);
      expect(board.genre, '科幻');
      expect(board.highRated.single.source.id, local.id);
      final listed = (await home.page(
        local.id,
        HomeCollection.watchlist,
      )).items.single;
      expect(listed.genres, ['科幻']);
      expect(listed.score, 9.4);
      final matches = await home.search(
        local.id,
        'kehuan',
        scope: homeSearchScope(local),
        cancellation: ScanCancellation(),
      );
      expect(matches.single.item.identity, listed.item.identity);
    },
  );

  test('a changed library hides retained pages and recommendations without dropping other sources', () async {
    await seed(local, 'same', position: 25000);
    await seed(remote, 'same', position: 25000);
    final cards = [
      for (final source in [remote, local])
        ...(await home.page(source.id, HomeCollection.continueWatching)).items,
    ];
    final changed = await sources.updateSettings(
      remote.id,
      options: SourceOptions(selectedEmbyLibraryIDs: ['new']),
    );
    var selected = remote;
    final container = ProviderContainer(
      overrides: [
        sidebarSourcesProvider.overrideWith((ref) async => [selected, local]),
        homeRecommendationProvider.overrideWith(
          (ref) async => HomeRecommendation(hero: cards, recentSeries: cards),
        ),
        homeVideoPageProvider.overrideWith(
          (ref, q) async => HomeVideoPage(
            cards.where((v) => v.source.id == q.sourceId).toList(),
            nextOffset: 1,
            hasMore: false,
          ),
        ),
        homeRecommendationCandidatesProvider.overrideWith(
          (ref, id) async => cards.where((v) => v.source.id == id).toList(),
        ),
      ],
    );
    addTearDown(container.dispose);
    final watching = homeCollectionProvider(HomeCollection.continueWatching);
    final recent = homeCollectionProvider(HomeCollection.recentSeries);
    final listeners = [
      for (final provider in [watching, recent])
        container.listen(provider, (_, _) {}),
    ];
    addTearDown(() {
      for (final sub in listeners) {
        sub.close();
      }
    });
    await container.read(sidebarSourcesProvider.future);
    await container.read(homeRecommendationProvider.future);
    for (final source in [local, remote]) {
      await container.read(
        homeVideoPageProvider((
          sourceId: source.id,
          collection: HomeCollection.continueWatching,
          offset: 0,
        )).future,
      );
    }
    await container.pump();
    expect(container.read(watching).items.map((v) => v.source.id), [
      local.id,
      remote.id,
    ]);
    expect(container.read(recent).items, hasLength(2));
    selected = changed;
    container.invalidate(sidebarSourcesProvider);
    await container.read(sidebarSourcesProvider.future);
    await container.pump();
    expect(container.read(watching).items.single.source.id, local.id);
    expect(container.read(recent).items.single.source.id, local.id);
    expect(
      container.read(visibleHomeRecommendationProvider)!.hero.single.source.id,
      local.id,
    );
  });

  test(
    'public video categories use top-level local and URL identities',
    () async {
      final private = await source('vault', file: true, mediaType: 'private');
      final photos = await source('photos', file: true, mediaType: 'photo');
      final second = await source('second', file: true);
      final urls = UrlVideoRepository(sources);
      await urls.add('https://example.test/sample.mp4', title: 'Saved clip');
      final saved = (await urls.list()).single.identity;
      await seed(
        local,
        'clip',
        type: 'homeVideo',
        favorite: true,
        listed: true,
      );
      await seed(second, 'clip', type: 'homeVideo');
      await seed(local, 'series', type: 'tvShow', series: true);
      await seed(local, 'episode', type: 'movie', parent: 'series');
      await seed(private, 'vault-clip', type: 'homeVideo');
      await seed(photos, 'album-clip', type: 'homeVideo');
      await seed(remote, 'remote-clip', type: 'homeVideo');
      await seed(remote, 'remote-anime', type: 'anime');

      expect(await home.publicTopLevelVideoTypes(), {'tvShow', 'homeVideo'});
      final entries = await home.publicCategoryEntries(
        SourceMediaType.homeVideo,
      );
      expect(
        entries.map((entry) => entry.item.identity),
        unorderedEquals([
          (sourceId: local.id, localId: 'clip'),
          (sourceId: second.id, localId: 'clip'),
          saved,
        ]),
      );
      final clip = entries.singleWhere(
        (entry) => entry.item.identity.sourceId == local.id,
      );
      expect(clip.favorite, isTrue);
      expect(clip.watchlist, isTrue);
      expect(await home.publicCategoryEntries(SourceMediaType.movie), isEmpty);
      await home.ensurePublicCategoryMedia(SourceMediaType.homeVideo, saved);
      for (final (type, identity) in [
        (SourceMediaType.movie, saved),
        (SourceMediaType.movie, (sourceId: local.id, localId: 'episode')),
        (
          SourceMediaType.homeVideo,
          (sourceId: remote.id, localId: 'remote-clip'),
        ),
        (
          SourceMediaType.homeVideo,
          (sourceId: private.id, localId: 'vault-clip'),
        ),
      ]) {
        await expectLater(
          home.ensurePublicCategoryMedia(type, identity),
          throwsA(isA<SourceFailure>()),
        );
      }
    },
  );

  test(
    'public navigation refreshes when a URL source appears or disappears',
    () async {
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      addTearDown(container.dispose);
      final categories = container.listen(
        publicVideoCategoriesProvider,
        (_, _) {},
      );
      final query = publicVideoLibraryResultsProvider((
        category: PublicVideoCategory.homeVideos,
        settings: const VideoLibrarySettings(search: 'saved'),
      ));
      final results = container.listen(query, (_, _) {});
      addTearDown(categories.close);
      addTearDown(results.close);
      await container.read(sidebarSourcesProvider.future);
      expect(
        await container.read(publicVideoCategoriesProvider.future),
        isEmpty,
      );
      expect(await container.read(query.future), isEmpty);

      final urls = UrlVideoRepository(sources);
      await urls.add('https://example.test/sample.mp4', title: 'Saved clip');
      await urls.add('https://example.test/other.mp4', title: 'Another clip');
      await container.pump();
      await container.read(sidebarSourcesProvider.future);
      expect(await container.read(publicVideoCategoriesProvider.future), [
        PublicVideoCategory.homeVideos,
      ]);
      expect(
        (await container.read(query.future)).map((entry) => entry.item.title),
        ['Saved clip'],
      );

      await urls.remove(
        (await urls.list()).map((video) => video.identity).toSet(),
      );
      await container.pump();
      await container.read(sidebarSourcesProvider.future);
      expect(
        await container.read(publicVideoCategoriesProvider.future),
        isEmpty,
      );
      expect(await container.read(query.future), isEmpty);
    },
  );

  test(
    'large public categories filter without loading unrelated sources',
    () async {
      await sources.database.transaction(() async {
        for (var index = 0; index < 185; index++) {
          await seed(
            local,
            'clip $index',
            type: 'homeVideo',
            watched: index == 14,
          );
        }
        await seed(
          remote,
          'clip 14 from remote',
          type: 'homeVideo',
          watched: true,
        );
      });
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      addTearDown(container.dispose);
      await container.read(sidebarSourcesProvider.future);
      final query = publicVideoLibraryResultsProvider((
        category: PublicVideoCategory.homeVideos,
        settings: const VideoLibrarySettings(
          filter: LibraryWatchFilter.watched,
        ),
      ));
      final subscription = container.listen(query, (_, _) {});
      addTearDown(subscription.close);
      final results = await container.read(query.future);
      expect(results.map((entry) => entry.item.title), ['clip 14']);
    },
  );

  test(
    'mixed index removal rolls back when any identity has disappeared',
    () async {
      final urls = UrlVideoRepository(sources);
      await urls.add('https://example.test/sample.mp4', title: 'Saved clip');
      final saved = (await urls.list()).single.identity;
      await seed(local, 'clip', type: 'homeVideo');
      final file = (sourceId: local.id, localId: 'clip');
      final stale = (sourceId: local.id, localId: 'gone');
      await expectLater(
        sources.removeIndexedItems({saved, file, stale}),
        throwsA(isA<SourceFailure>()),
      );
      expect((await urls.list()).single.identity, saved);
      expect((await sources.media(file)).identity, file);
      expect(await sources.removeIndexedItems({saved, file}), 2);
      expect(await urls.list(), isEmpty);
      expect(
        (await sources.sources()).map((source) => source.id),
        isNot(contains(saved.sourceId)),
      );
      expect(
        await home.publicCategoryEntries(SourceMediaType.homeVideo),
        isEmpty,
      );
    },
  );

  test(
    'local and Emby share collections but identities and state remain isolated',
    () async {
      await seed(local, 'same', favorite: true, listed: true, position: 20000);
      await seed(remote, 'same', favorite: true, listed: true, position: 30000);
      final favorites = HomeVideoPolicy.merge(HomeCollection.favorites, [
        ...(await home.page(local.id, HomeCollection.favorites)).items,
        ...(await home.page(remote.id, HomeCollection.favorites)).items,
      ]);
      expect(favorites, hasLength(2));
      expect(favorites.map((v) => v.item.identity.sourceId).toSet(), {
        'local',
        'remote',
      });
      expect(
        (await prefs.read((sourceId: remote.id, localId: 'same'))).favorite,
        isTrue,
      );
      await prefs.setLocalFavorite((
        sourceId: local.id,
        localId: 'same',
      ), false);
      expect(
        (await home.page(local.id, HomeCollection.favorites)).items,
        isEmpty,
      );
      expect(
        (await home.page(remote.id, HomeCollection.favorites)).items,
        hasLength(1),
      );
      await prefs.setWatchlist((sourceId: local.id, localId: 'same'), false);
      expect(
        (await home.page(local.id, HomeCollection.watchlist)).items,
        isEmpty,
      );
      expect(
        (await home.page(remote.id, HomeCollection.watchlist)).items,
        hasLength(1),
      );
    },
  );

  test(
    'local batch watchlist and rating update every selected identity',
    () async {
      await seed(local, 'one');
      await seed(local, 'two');
      final selected = [
        (sourceId: local.id, localId: 'one'),
        (sourceId: local.id, localId: 'two'),
      ];
      await prefs.setWatchlistMany(selected, true);
      await prefs.setRatingMany(selected, 4);
      for (final id in selected) {
        final value = await prefs.read(id);
        expect(value.watchlist, isTrue);
        expect(value.rating, 4);
      }
      await prefs.setRatingMany(selected, null);
      expect((await prefs.read(selected.first)).rating, isNull);
    },
  );

  test('private descendants, photo/music sources, music classification and unselected libraries never leak', () async {
    await seed(local, 'vault', type: 'private');
    await seed(
      local,
      'secret-show',
      type: 'tvShow',
      series: true,
      parent: 'vault',
      favorite: true,
      listed: true,
    );
    await seed(
      local,
      'secret-ep',
      type: 'episode',
      parent: 'secret-show',
      favorite: true,
      position: 40000,
    );
    final photos = await source('photos', file: true, mediaType: 'photo');
    await seed(photos, 'photo-video', favorite: true);
    await seed(remote, 'visible', favorite: true);
    await seed(remote, 'excluded', favorite: true, library: 'excluded');
    await seed(remote, 'audio', type: 'music', favorite: true);
    await seed(remote, 'classified-music', collection: 'music', favorite: true);
    await sources.updateSettings(
      remote.id,
      options: SourceOptions(selectedEmbyLibraryIDs: ['movies']),
    );
    expect(ids(await home.page(remote.id, HomeCollection.favorites)), [
      'visible',
    ]);
    expect(await home.recommendationCandidates(local.id), isEmpty);
    expect(await home.recommendationCandidates(photos.id), isEmpty);
    expect(
      (await home.recommendationCandidates(remote.id))
          .map((v) => v.item.identity.localId),
      ['visible'],
    );
    for (final c in HomeCollection.values.where(
      (c) =>
          c != HomeCollection.seriesRecommendations &&
          c != HomeCollection.highRated,
    )) {
      expect((await home.page(local.id, c)).items, isEmpty);
      expect((await home.page(photos.id, c)).items, isEmpty);
    }
    final counts = await home.stats(remote.id, .9);
    expect(counts.movies, 1);
    expect(counts.series, 0);
    expect(counts.unwatched, 1);
    expect((await home.stats(local.id, .9)).episodes, 0);
  });

  test('resume uses fixed 0.95 boundary and next up follows last finished across season gaps', () async {
    await seed(local, 'film', position: 92000);
    await seed(local, 'almost', position: 95000);
    expect(
      ids(
        await home.page(
          local.id,
          HomeCollection.continueWatching,
          threshold: .7,
        ),
      ),
      ['film'],
    );
    await seed(local, 'show', type: 'tvShow', series: true);
    await seed(
      local,
      's0e1',
      type: 'episode',
      parent: 'show',
      season: 0,
      episode: 1,
      watched: true,
    );
    await seed(
      local,
      's1e2',
      type: 'episode',
      parent: 'show',
      season: 1,
      episode: 2,
      watched: true,
    );
    await seed(
      local,
      's2e5',
      type: 'episode',
      parent: 'show',
      season: 2,
      episode: 5,
    );
    await seed(
      local,
      's2e8',
      type: 'episode',
      parent: 'show',
      season: 2,
      episode: 8,
    );
    final combined = HomeVideoPolicy.merge(
      HomeCollection.continueWatching,
      (await home.page(local.id, HomeCollection.continueWatching)).items,
    );
    expect(combined.map((v) => v.item.identity.localId), ['s2e5']);
    expect(
      (await home.playbackTarget((
        sourceId: local.id,
        localId: 'show',
      ), .9)).localId,
      's2e5',
    );
    await PlaybackRepository(sources.database)
        .markWatched([(sourceId: local.id, localId: 's2e8')], true);
    expect(ids(await home.page(local.id, HomeCollection.continueWatching)), [
      'film',
    ]);
  });

  test(
    'next-up preference is applied before the first 36 candidates',
    () async {
      for (var n = 0; n < 45; n++) {
        await seed(local, 'film-$n', position: 30000, date: 1000 + n);
      }
      await seed(local, 'show', type: 'tvShow', series: true);
      await seed(
        local,
        'done',
        type: 'episode',
        parent: 'show',
        episode: 1,
        watched: true,
      );
      await seed(local, 'next', type: 'episode', parent: 'show', episode: 4);
      expect(ids(await home.page(local.id, HomeCollection.continueWatching)), [
        'next',
      ]);
    },
  );

  test('public detail guard follows selection, privacy, classification and removal', () async {
    await seed(remote, 'film', favorite: true, library: 'movies');
    await seed(remote, 'audio', collection: 'music');
    await seed(local, 'vault', type: 'private');
    await seed(local, 'secret', parent: 'vault');
    final id = (sourceId: remote.id, localId: 'film');
    await home.ensurePublic(id);
    expect(
      () => home.ensurePublic((sourceId: remote.id, localId: 'audio')),
      throwsA(isA<SourceFailure>()),
    );
    expect(
      () => home.ensurePublic((sourceId: local.id, localId: 'secret')),
      throwsA(isA<SourceFailure>()),
    );
    await sources.updateSettings(
      remote.id,
      options: SourceOptions(selectedEmbyLibraryIDs: ['other']),
    );
    expect(() => home.ensurePublic(id), throwsA(isA<SourceFailure>()));
    expect(
      (await home.page(remote.id, HomeCollection.favorites)).items,
      isEmpty,
    );
    await sources.remove(remote.id);
    expect(() => home.ensurePublic(id), throwsA(isA<SourceFailure>()));
  });

  test(
    'a cached or fully synchronized source never needs foreground seeding',
    () async {
      await sources.database.customStatement(
        'UPDATE sources SET last_scan=NULL WHERE id=?',
        [remote.id],
      );
      remote = await sources.source(remote.id, includeCounts: false);
      expect(await home.needsSeed(remote), isTrue);
      expect(await home.needsSeed(local), isFalse);
      await seed(remote, 'cached');
      expect(await home.needsSeed(remote), isFalse);
      await sources.database.customStatement(
        'DELETE FROM media WHERE source_id=?',
        [remote.id],
      );
      await sources.database.customStatement(
        'UPDATE sources SET last_scan=1 WHERE id=?',
        [remote.id],
      );
      expect(
        await home.needsSeed(
          await sources.source(remote.id, includeCounts: false),
        ),
        isFalse,
      );
    },
  );

  test('recent history requires traces, clearing blocks delayed checkpoints and refreshes home', () async {
    await seed(local, 'never');
    await seed(remote, 'played', position: 30000);
    expect(
      (await home.page(local.id, HomeCollection.recentlyPlayed)).items,
      isEmpty,
    );
    final id = (sourceId: remote.id, localId: 'played');
    final records = PlaybackRepository(sources.database);
    final epoch = await records.historyEpoch(id);
    await records.clearHistory([id]);
    await records.save(
      id,
      position: const Duration(seconds: 80),
      duration: const Duration(seconds: 100),
      historyEpoch: epoch,
    );
    expect(
      (await home.page(remote.id, HomeCollection.recentlyPlayed)).items,
      isEmpty,
    );
    expect(
      (await home.page(remote.id, HomeCollection.continueWatching)).items,
      isEmpty,
    );
  });

  test(
    'tied pages keep natural order and stop on an exact page boundary',
    () async {
      for (var n = 72; n > 0; n--) {
        await seed(
          remote,
          '影片$n',
          favorite: true,
          listed: true,
          position: 21000,
        );
      }
      for (final collection in [
        HomeCollection.continueWatching,
        HomeCollection.recentlyPlayed,
        HomeCollection.favorites,
        HomeCollection.watchlist,
      ]) {
        final first = await home.page(remote.id, collection);
        final second = await home.page(
          remote.id,
          collection,
          offset: first.nextOffset,
        );
        expect(first.hasMore, isTrue);
        expect(first.nextOffset, 36);
        expect(second.hasMore, isFalse);
        expect(second.nextOffset, 72);
        expect(
          [...ids(first), ...ids(second)],
          [for (var n = 1; n <= 72; n++) '影片$n'],
        );
      }
    },
  );

  test(
    'mixed next-up applies the limit after source isolation and natural order',
    () async {
      for (final source in [remote, local]) {
        for (var n = 1; n <= 20; n++) {
          await seed(source, '剧$n', type: 'tvShow', series: true);
          await seed(
            source,
            '已看$n',
            type: 'episode',
            parent: '剧$n',
            season: 1,
            episode: 9,
            position: 80000,
          );
          await seed(
            source,
            '下集$n',
            type: 'episode',
            parent: '剧$n',
            season: 2,
            episode: 3,
          );
        }
      }
      final pages = [
        for (final source in [remote, local])
          ...(await home.page(
            source.id,
            HomeCollection.continueWatching,
            threshold: .8,
          )).items,
      ];
      final merged = HomeVideoPolicy.merge(
        HomeCollection.continueWatching,
        pages,
        limit: 36,
      );
      expect(merged.map((v) => v.item.identity), [
        for (var n = 1; n <= 18; n++)
          for (final source in [local, remote])
            (sourceId: source.id, localId: '下集$n'),
      ]);
    },
  );

  test(
    'missing episode numbers follow the same order for cards and playback',
    () async {
      await seed(local, 'series', type: 'tvShow', series: true);
      for (final n in [10, 1, 2]) {
        await seed(
          local,
          '单集$n',
          type: 'episode',
          parent: 'series',
          watched: n == 1,
        );
      }
      expect(ids(await home.page(local.id, HomeCollection.continueWatching)), [
        '单集2',
      ]);
      expect(
        (await home.playbackTarget((
          sourceId: local.id,
          localId: 'series',
        ), .9)).localId,
        '单集2',
      );
    },
  );

  test('view-more pages extend beyond initial 36 without details or whole connector snapshot', () async {
    for (var n = 0; n < 75; n++) {
      await seed(
        remote,
        'film-${n.toString().padLeft(3, '0')}',
        favorite: true,
        date: n + 1,
      );
    }
    await sources.database.customStatement(
      'INSERT INTO remote_media_details VALUES (?,?,?,0)',
      [remote.id, 'film-000', 'bad JSON'],
    );
    final first = await home.page(remote.id, HomeCollection.favorites);
    final second = await home.page(
      remote.id,
      HomeCollection.favorites,
      offset: first.nextOffset,
    );
    final third = await home.page(
      remote.id,
      HomeCollection.favorites,
      offset: second.nextOffset,
    );
    expect(first.items, hasLength(36));
    expect(second.items, hasLength(36));
    expect(third.items, hasLength(3));
    expect(third.hasMore, isFalse);
    expect(
      [
        ...first.items,
        ...second.items,
        ...third.items,
      ].map((v) => v.item.identity).toSet(),
      hasLength(75),
    );
    expect(first.items.first.item.identity.localId, 'film-074');
    expect(
      (await home.page(remote.id, HomeCollection.recentSeries)).items,
      isEmpty,
    );
  });

  test('percentage-only series progress is readable and cleared local state suppresses remote fallback', () async {
    await seed(
      remote,
      'percentage-show',
      type: 'tvShow',
      series: true,
      collection: 'tvshows',
    );
    await sources.database.customStatement(
      'DELETE FROM playback_states WHERE source_id=?',
      [remote.id],
    );
    await sources.database.customStatement(
      "UPDATE remote_media_metadata SET value=json_set(value,'\$.playedPercentage',40,'\$.durationMs',NULL) WHERE source_id=?",
      [remote.id],
    );
    final page = await home.page(remote.id, HomeCollection.recentlyPlayed);
    expect(page.items.single.entry.progress, .4);
    expect(page.items.single.entry.record.duration, Duration.zero);
    expect((await home.stats(remote.id, .3)).unwatched, 0);
    expect((await home.stats(remote.id, .9)).unwatched, 1);
    await PlaybackRepository(sources.database)
        .clearHistory([(sourceId: remote.id, localId: 'percentage-show')]);
    expect(
      (await home.page(remote.id, HomeCollection.recentlyPlayed)).items,
      isEmpty,
    );
    expect(
      (await home.page(
        remote.id,
        HomeCollection.recentSeries,
      )).items.single.entry.progress,
      0,
    );
  });

  test('synced empty movie clocks retain percentage until explicitly cleared or locally played', () async {
    await seed(remote, 'percentage-film', duration: 0);
    await sources.database.customStatement(
      "UPDATE remote_media_metadata SET value=json_set(value,'\$.playedPercentage',40) WHERE source_id=?",
      [remote.id],
    );
    final id = (sourceId: remote.id, localId: 'percentage-film');
    final imported = await sources.media(id);
    Future<void> sync(RemoteTraceSyncMode mode) => sources.database.transaction(
      () => RemoteIndexWriter(sources.database).write(
        remote.id,
        [imported],
        traceMode: mode,
        cancellation: ScanCancellation(),
      ),
    );
    await sync(RemoteTraceSyncMode.bidirectional);
    final records = PlaybackRepository(sources.database);
    expect((await records.read(id)).position, Duration.zero);
    expect((await records.read(id)).duration, Duration.zero);
    expect(
      (await home.page(
        remote.id,
        HomeCollection.continueWatching,
      )).items.single.entry.progress,
      .4,
    );
    expect(
      (await home.page(
        remote.id,
        HomeCollection.recentlyPlayed,
      )).items.single.entry.progress,
      .4,
    );
    expect(
      (await home.recommendationCandidates(remote.id)).single.entry.progress,
      .4,
    );
    expect((await home.stats(remote.id, .3)).unwatched, 0);

    final beforeClear = await records.historyEpoch(id);
    await records.clearHistory([id]);
    final afterClear = await records.historyEpoch(id);
    expect(afterClear, isNot(beforeClear));
    await sync(RemoteTraceSyncMode.disabled);
    expect(
      (await home.page(remote.id, HomeCollection.continueWatching)).items,
      isEmpty,
    );
    expect(
      (await home.page(remote.id, HomeCollection.recentlyPlayed)).items,
      isEmpty,
    );
    expect(
      (await home.recommendationCandidates(remote.id)).single.entry.progress,
      0,
    );
    expect((await home.stats(remote.id, .3)).unwatched, 1);

    // Re-imports may legitimately restore remote traces, without admitting
    // stale checkpoints from a player opened before the clear.
    await sync(RemoteTraceSyncMode.importOnly);
    expect(
      (await home.recommendationCandidates(remote.id)).single.entry.progress,
      .4,
    );
    expect(await records.historyEpoch(id), afterClear);
    await records.save(
      id,
      position: const Duration(seconds: 80),
      duration: const Duration(seconds: 100),
      historyEpoch: beforeClear,
    );
    expect(
      (await home.recommendationCandidates(remote.id)).single.entry.progress,
      .4,
    );
    await records.save(
      id,
      position: const Duration(seconds: 10),
      duration: const Duration(seconds: 100),
      historyEpoch: afterClear,
    );
    expect(
      (await home.recommendationCandidates(remote.id)).single.entry.progress,
      .1,
    );
    await records.markWatched([id], false);
    expect(
      (await home.recommendationCandidates(remote.id)).single.entry.progress,
      0,
    );
  });

  test(
    'series playback target uses percentage-only episode progress',
    () async {
      await seed(
        remote,
        'percentage-series',
        type: 'tvShow',
        series: true,
        collection: 'tvshows',
      );
      await seed(
        remote,
        'first',
        type: 'episode',
        parent: 'percentage-series',
        episode: 1,
        duration: 0,
      );
      await seed(
        remote,
        'second',
        type: 'episode',
        parent: 'percentage-series',
        episode: 2,
        duration: 0,
      );
      await sources.database.customStatement(
        "UPDATE remote_media_metadata SET value=json_set(value,'\$.playedPercentage',CASE local_id WHEN 'first' THEN 95 ELSE 40 END) WHERE source_id=? AND local_id IN ('first','second')",
        [remote.id],
      );
      expect(
        await home.playbackTarget((
          sourceId: remote.id,
          localId: 'percentage-series',
        ), .9),
        (sourceId: remote.id, localId: 'second'),
      );
    },
  );

  test('series candidates preserve remote classification and do not include movies', () async {
    await seed(remote, 'movie');
    await seed(remote, 'anime', type: 'movie', collection: 'tvshows');
    await seed(local, 'show', type: 'tvShow', series: true);
    expect(ids(await home.page(remote.id, HomeCollection.recentSeries)), [
      'anime',
    ]);
    expect(ids(await home.page(local.id, HomeCollection.recentSeries)), [
      'show',
    ]);
    final counts = await home.stats(remote.id, .9);
    expect(counts.movies, 1);
    expect(counts.series, 1);
  });

  test(
    'series classification keys preserve empty and multilingual genre arrays',
    () async {
      await seed(
        remote,
        'empty-array-show',
        type: 'tvShow',
        series: true,
        collection: 'tvshows',
      );
      await seed(remote, 'genre-anime', type: 'movie', genres: ['剧情', '动画']);
      await seed(remote, 'ordinary-film', genres: ['剧情']);
      expect(ids(await home.page(remote.id, HomeCollection.recentSeries)), [
        'empty-array-show',
        'genre-anime',
      ]);
    },
  );

  test('recommendation decoding excludes episodes and offline parents require validated child identities', () async {
    await seed(
      remote,
      'series',
      type: 'tvShow',
      series: true,
      collection: 'tvshows',
    );
    await seed(remote, 'episode', type: 'episode', parent: 'series');
    for (var n = 0; n < 190; n++) {
      await seed(remote, 'movie$n');
    }
    final candidates = await home.recommendationCandidates(remote.id);
    expect(candidates, hasLength(191));
    expect(candidates.any((v) => v.item.type == 'episode'), isFalse);
    final child = (sourceId: remote.id, localId: 'episode');
    expect(await home.offlineParents({child}), {
      child,
      (sourceId: remote.id, localId: 'series'),
    });
    expect(await home.offlineParents({}), isEmpty);
    await sources.updateSettings(
      remote.id,
      options: SourceOptions(selectedEmbyLibraryIDs: ['other']),
    );
    expect(await home.recommendationCandidates(remote.id), isEmpty);
    expect(await home.offlineParents({child}), {child});
  });

  test(
    'player revision refreshes all loaded pages only for the affected source',
    () async {
      await seed(local, 'played', position: 20000);
      await seed(remote, 'played', position: 30000);
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      addTearDown(container.dispose);
      HomeQuery query(String id) =>
          (sourceId: id, collection: HomeCollection.recentlyPlayed, offset: 0);
      final subscriptions = [
        for (final id in [local.id, remote.id])
          container.listen(homeVideoPageProvider(query(id)), (_, _) {}),
      ];
      addTearDown(() {
        for (final subscription in subscriptions) {
          subscription.close();
        }
      });
      final oldLocal = await container.read(
        homeVideoPageProvider(query(local.id)).future,
      );
      final oldRemote = await container.read(
        homeVideoPageProvider(query(remote.id)).future,
      );
      await PlaybackRepository(sources.database).save(
        (sourceId: local.id, localId: 'played'),
        position: const Duration(seconds: 60),
        duration: const Duration(seconds: 100),
      );
      container.read(homePlaybackRevisionsProvider.notifier).refresh([
        local.id,
      ]);
      final updated = await container.read(
        homeVideoPageProvider(query(local.id)).future,
      );
      expect(
        updated.items.single.entry.record.position,
        const Duration(seconds: 60),
      );
      expect(identical(updated, oldLocal), isFalse);
      expect(
        identical(
          await container.read(homeVideoPageProvider(query(remote.id)).future),
          oldRemote,
        ),
        isTrue,
      );
    },
  );
}
