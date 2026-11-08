import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/collections/application/smart_video_collection_providers.dart';
import 'package:reelnest/features/collections/data/smart_video_collection_repository.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/library/data/video_preferences_repository.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/domain/playback_record.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/data/url_video_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/storage/library_database.dart';

final _now = DateTime(2026, 11, 5, 12);
HomeVideo _video({
  String type = 'movie',
  MediaSourceKind kind = MediaSourceKind.localFolder,
  int? year,
  bool favorite = false,
  bool watchlist = false,
  bool watched = false,
  double progress = 0,
  double? rating,
  double? userRating,
  List<String> genres = const [],
  DateTime? createdAt,
  String? parent,
}) {
  const identity = (sourceId: 'fixture', localId: 'same');
  return HomeVideo(
    source: MediaSource(
      id: 'fixture',
      kind: kind,
      name: 'test',
      location: 'fixture',
      createdAt: _now,
      updatedAt: _now,
    ),
    genres: genres,
    metadataRating: rating,
    entry: VideoLibraryEntry(
      item: IndexedMedia(
        identity: identity,
        title: 'Video',
        type: type,
        bytes: 1,
        modified: _now,
        year: year,
        parentId: parent,
      ),
      record: PlaybackRecord(identity: identity, watched: watched),
      createdAt: createdAt ?? _now,
      reportedProgress: progress,
      watchlist: watchlist,
      localFavorite: favorite,
      providerRating: rating,
      userRating: userRating,
    ),
  );
}

bool _matches(
  SmartVideoCollection definition,
  HomeVideo video, [
  double threshold = .9,
]) => definition.matches(video, watchedThreshold: threshold, now: _now);

Future<void> _source(
  SourceRepository sources,
  String id, {
  MediaSourceKind kind = MediaSourceKind.localFolder,
  String mediaType = 'auto',
}) async {
  await sources.add(
    sourceId: id,
    kind: MediaSourceKind.emby,
    name: id,
    location: 'emby://fixture/$id',
  );
  await sources.database.customStatement(
    'UPDATE sources SET kind=?,media_type=? WHERE id=?',
    [kind.name, mediaType, id],
  );
}

Future<MediaIdentity> _seed(
  SourceRepository sources,
  String source,
  String id, {
  String type = 'movie',
  String? parent,
  int? year = 2024,
  int modified = 1000,
  String? library,
}) async {
  await sources.database.customStatement(
    '''
    INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,parent_id,year)
    VALUES(?,?,?,?,1,?,'video',?,?)
  ''',
    [source, id, id, type, modified, parent, year],
  );
  if (library != null) {
    await sources.database.customStatement(
      'INSERT INTO remote_media_metadata VALUES(?,?,?)',
      [
        source,
        id,
        jsonEncode({
          'externalId': id,
          'libraryId': library,
          'durationMs': 100000,
          'positionMs': 0,
          'genres': ['Action'],
          'rating': 8.5,
        }),
      ],
    );
  }
  return (sourceId: source, localId: id);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'type scope is mandatory and all/any combines every enabled condition',
    () {
      final all = SmartVideoCollection(
        name: 'test',
        mediaScope: SmartVideoCollectionMediaScope.movies,
        stateFilter: SmartVideoCollectionStateFilter.favorites,
        recency: SmartVideoCollectionRecency.sevenDays,
        rules: const SmartVideoCollectionRules(
          year: SmartVideoCollectionYearRule.since2020,
        ),
      );
      expect(_matches(all, _video(year: 2024, favorite: true)), isTrue);
      expect(_matches(all, _video(year: 2010, favorite: true)), isFalse);
      final any = all.copyWith(
        rules: all.rules.copyWith(
          matchMode: SmartVideoCollectionRuleMatchMode.any,
        ),
      );
      expect(
        _matches(
          any,
          _video(year: 2010, createdAt: DateTime(2020), favorite: true),
        ),
        isTrue,
      );
      expect(
        _matches(any, _video(year: 2010, createdAt: DateTime(2020))),
        isFalse,
      );
      expect(
        _matches(any, _video(type: 'tvShow', year: 2024, favorite: true)),
        isFalse,
      );
      for (final type in [
        'music',
        'private',
        'privateCollection',
        'photo',
        'episode',
      ]) {
        expect(_matches(SmartVideoCollection(), _video(type: type)), isFalse);
      }
      expect(
        _matches(SmartVideoCollection(), _video(parent: 'series')),
        isFalse,
      );
      expect(_matches(SmartVideoCollection(), _video()), isTrue);
    },
  );

  test(
    'watching, watched and unwatched normalize progress and invalid thresholds',
    () {
      final watching = SmartVideoCollection(
        stateFilter: SmartVideoCollectionStateFilter.watching,
      );
      final watched = watching.copyWith(
        stateFilter: SmartVideoCollectionStateFilter.watched,
      );
      final unwatched = watching.copyWith(
        stateFilter: SmartVideoCollectionStateFilter.unwatched,
      );
      for (final progress in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        -1.0,
        0.0,
      ]) {
        expect(_matches(watching, _video(progress: progress)), isFalse);
        expect(_matches(watched, _video(progress: progress)), isFalse);
        expect(_matches(unwatched, _video(progress: progress)), isTrue);
      }
      expect(_matches(watching, _video(progress: .5)), isTrue);
      expect(_matches(watched, _video(watched: true)), isTrue);
      for (final threshold in [double.nan, double.infinity, -1.0, 0.0, 2.0]) {
        expect(_matches(watched, _video(progress: .95), threshold), isTrue);
        expect(_matches(unwatched, _video(progress: .95), threshold), isFalse);
      }
    },
  );

  test('ratings use independent scales and nonfinite values are unrated', () {
    final provider = SmartVideoCollection(
      rules: const SmartVideoCollectionRules(
        providerRating: SmartVideoCollectionProviderRatingRule.atLeastNine,
      ),
    );
    expect(_matches(provider, _video(rating: 1, userRating: 5)), isFalse);
    expect(_matches(provider, _video(rating: 9)), isTrue);
    final user = provider.copyWith(
      rules: const SmartVideoCollectionRules(
        userRating: SmartVideoCollectionUserRatingRule.atLeastFour,
      ),
    );
    expect(_matches(user, _video(rating: 10, userRating: 3)), isFalse);
    expect(_matches(user, _video(userRating: 4)), isTrue);
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(
        SmartVideoCollectionProviderRatingRule.unrated.matches(value),
        isTrue,
      );
      expect(
        SmartVideoCollectionProviderRatingRule.belowSix.matches(value),
        isFalse,
      );
      expect(SmartVideoCollectionUserRatingRule.unrated.matches(value), isTrue);
      expect(SmartVideoCollectionUserRatingRule.rated.matches(value), isFalse);
    }
  });

  test('calendar cutoff is inclusive and date expiry retains time of day', () {
    final definition = SmartVideoCollection(
      recency: SmartVideoCollectionRecency.sevenDays,
    );
    final cutoff = DateTime(2026, 10, 29, 12);
    expect(_matches(definition, _video(createdAt: cutoff)), isTrue);
    expect(
      _matches(
        definition,
        _video(createdAt: cutoff.subtract(const Duration(microseconds: 1))),
      ),
      isFalse,
    );
    final next = definition.nextExpiry([_video(createdAt: cutoff)], _now);
    expect(next, _now.add(const Duration(milliseconds: 1)));
    expect(SmartVideoCollection().nextExpiry([_video()], _now), isNull);
  });

  test(
    'genre folding, source rules and year boundaries follow the original',
    () {
      final genre = SmartVideoCollection(
        rules: const SmartVideoCollectionRules(genreKeyword: ' 科幻，ＤＲＡＭＡ '),
      );
      expect(_matches(genre, _video(genres: ['Dráma'])), isTrue);
      expect(_matches(genre, _video(genres: ['动作', '科幻'])), isTrue);
      expect(_matches(genre, _video(genres: ['Action'])), isFalse);
      expect(SmartVideoCollectionYearRule.since2020.matches(2020), isTrue);
      expect(SmartVideoCollectionYearRule.before2000.matches(2000), isFalse);
      expect(SmartVideoCollectionYearRule.before1990.matches(null), isFalse);
      final remote = genre.copyWith(
        rules: const SmartVideoCollectionRules(
          source: SmartVideoCollectionSourceRule.emby,
        ),
      );
      for (final kind in [
        MediaSourceKind.emby,
        MediaSourceKind.jellyfin,
        MediaSourceKind.plex,
      ]) {
        expect(_matches(remote, _video(kind: kind)), isTrue);
      }
      expect(_matches(remote, _video()), isFalse);
      expect(
        _matches(
          remote.copyWith(
            rules: const SmartVideoCollectionRules(
              source: SmartVideoCollectionSourceRule.local,
            ),
          ),
          _video(kind: MediaSourceKind.url),
        ),
        isTrue,
      );
    },
  );

  group('database and live projections', () {
    late SourceRepository sources;
    late ProviderContainer container;
    late SmartVideoCollectionRepository repository;
    setUp(() async {
      sources = SourceRepository(
        database: LibraryDatabase(NativeDatabase.memory()),
        adapters: {},
      );
      await _source(sources, 'local');
      container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      repository = container.read(smartVideoCollectionRepositoryProvider);
    });
    tearDown(() async {
      container.dispose();
      await sources.close();
    });
    test('local URL and selected remote libraries participate; hidden scopes never leak', () async {
      await _source(sources, 'remote', kind: MediaSourceKind.emby);
      await _source(sources, 'private', mediaType: 'private');
      await sources.database.customStatement(
        'UPDATE sources SET options=? WHERE id=?',
        [
          jsonEncode({
            'selectedEmbyLibraryIDs': ['films'],
          }),
          'remote',
        ],
      );
      final a = await _seed(sources, 'local', 'same');
      final b = await _seed(
        sources,
        'remote',
        'same',
        library: 'films',
        modified: 2000,
      );
      await _seed(sources, 'remote', 'unselected', library: 'hidden');
      await _seed(sources, 'private', 'hidden-movie');
      await _seed(sources, 'local', 'private-parent', type: 'private');
      await _seed(sources, 'local', 'hidden-child', parent: 'private-parent');
      await _seed(sources, 'local', 'episode', type: 'episode', parent: 'same');
      final urls = UrlVideoRepository(sources);
      await urls.add('https://example.test/clip.mp4');
      final url = (await urls.list()).single.identity;
      final definition = await repository.create(name: '全部');
      final provider = smartVideoCollectionEntriesProvider(definition.id);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      final videos = await container.read(provider.future);
      expect(videos.map((v) => v.item.identity), unorderedEquals([a, b, url]));
      expect(
        videos.indexWhere((v) => v.item.identity == b),
        lessThan(videos.indexWhere((v) => v.item.identity == a)),
      );
    });

    test(
      'changing selected server libraries refreshes results and detail access',
      () async {
        await _source(sources, 'remote', kind: MediaSourceKind.emby);
        final a = await _seed(sources, 'remote', 'a', library: 'library-a');
        final b = await _seed(sources, 'remote', 'b', library: 'library-b');
        Future<void> selectLibrary(String library) async {
          await sources.database.customStatement(
            'UPDATE sources SET options=? WHERE id=?',
            [
              jsonEncode({
                'selectedEmbyLibraryIDs': [library],
              }),
              'remote',
            ],
          );
          sources.configurationChanged(['remote']);
        }

        await selectLibrary('library-a');
        final definition = await repository.create(name: '远程');
        final provider = smartVideoCollectionEntriesProvider(definition.id);
        final access = smartVideoCollectionEntryAccessProvider((
          collectionId: definition.id,
          identity: a,
        ));
        final subscription = container.listen(provider, (_, _) {});
        final accessSubscription = container.listen(access, (_, _) {});
        addTearDown(subscription.close);
        addTearDown(accessSubscription.close);
        expect((await container.read(provider.future)).single.item.identity, a);
        await container.read(access.future);
        await selectLibrary('library-b');
        await container.pump();
        expect((await container.read(provider.future)).single.item.identity, b);
        await expectLater(
          container.read(access.future),
          throwsA(isA<SourceFailure>()),
        );
      },
    );

    test(
      'local metadata genres and independent provider ratings are projected',
      () async {
        final id = await _seed(sources, 'local', 'metadata');
        await sources.database.customStatement(
          'INSERT INTO local_movie_metadata VALUES(?,?,?)',
          [
            id.sourceId,
            id.localId,
            jsonEncode({
              'candidate': {
                'rating': 8.5,
                'genres': ['科幻'],
              },
            }),
          ],
        );
        final definition = await repository.create(
          name: '科幻高分',
          rules: const SmartVideoCollectionRules(
            genreKeyword: '科幻',
            providerRating: SmartVideoCollectionProviderRatingRule.atLeastEight,
          ),
        );
        final provider = smartVideoCollectionEntriesProvider(definition.id);
        final subscription = container.listen(provider, (_, _) {});
        addTearDown(subscription.close);
        expect(
          (await container.read(provider.future)).single.item.identity,
          id,
        );
      },
    );

    test('trace, rules, preference and source mutations refresh results and detail access', () async {
      final id = await _seed(sources, 'local', 'watched');
      final definition = await repository.create(
        name: '未观看',
        stateFilter: SmartVideoCollectionStateFilter.unwatched,
      );
      final provider = smartVideoCollectionEntriesProvider(definition.id);
      final access = smartVideoCollectionEntryAccessProvider((
        collectionId: definition.id,
        identity: id,
      ));
      final subscription = container.listen(provider, (_, _) {});
      final accessSubscription = container.listen(access, (_, _) {});
      addTearDown(subscription.close);
      addTearDown(accessSubscription.close);
      expect((await container.read(provider.future)).single.item.identity, id);
      await container.read(access.future);
      await PlaybackRepository(sources.database).markWatched([id], true);
      sources.traceChanged(sourceIds: ['local']);
      await container.pump();
      expect(await container.read(provider.future), isEmpty);
      await expectLater(
        container.read(access.future),
        throwsA(isA<SourceFailure>()),
      );
      await repository.update(
        definition.id,
        stateFilter: SmartVideoCollectionStateFilter.any,
        rules: const SmartVideoCollectionRules(
          userRating: SmartVideoCollectionUserRatingRule.atLeastFour,
        ),
      );
      await container.pump();
      expect(await container.read(provider.future), isEmpty);
      await VideoPreferencesRepository(sources).setRatingMany([id], 4);
      await container.pump();
      expect((await container.read(provider.future)).single.item.identity, id);
      await sources.remove('local');
      await container.pump();
      await container.read(sidebarSourcesProvider.future);
      expect(await container.read(provider.future), isEmpty);
    });

    test(
      'an open collection expires old entries without a library write',
      () async {
        final now = DateTime.now();
        final created = DateTime(
          now.year,
          now.month,
          now.day - 7,
          now.hour,
          now.minute,
          now.second,
          now.millisecond,
        ).add(const Duration(seconds: 2));
        final id = await _seed(
          sources,
          'local',
          'expiring',
          modified: created.millisecondsSinceEpoch,
        );
        final definition = await repository.create(
          name: '近期',
          recency: SmartVideoCollectionRecency.sevenDays,
        );
        final provider = smartVideoCollectionEntriesProvider(definition.id);
        final subscription = container.listen(provider, (_, _) {});
        addTearDown(subscription.close);
        expect(
          (await container.read(provider.future)).single.item.identity,
          id,
        );
        await Future<void>.delayed(const Duration(milliseconds: 2150));
        await container.pump();
        expect(await container.read(provider.future), isEmpty);
      },
    );

    test('published previews are bounded and large rule evaluation uses a sendable snapshot', () async {
      await sources.database.transaction(() async {
        for (var index = 0; index < 185; index++) {
          await _seed(sources, 'local', 'movie-$index', modified: index);
        }
      });
      final shown = await repository.create(name: '首页', showOnHome: true);
      await repository.create(name: '隐藏');
      final provider = smartVideoCollectionEntriesProvider(shown.id);
      final subscription = container.listen(provider, (_, _) {});
      addTearDown(subscription.close);
      final videos = await container.read(provider.future);
      expect(videos.length, 185);
      expect(videos.first.item.identity.localId, 'movie-184');
      final previews = smartVideoCollectionPreviewsProvider((
        publishedOnly: true,
        limit: 12,
      ));
      final previewSubscription = container.listen(previews, (_, _) {});
      addTearDown(previewSubscription.close);
      final result = await container.read(previews.future);
      expect(result.keys, [shown.id]);
      expect(result[shown.id]!.length, 12);
      await repository.delete(shown.id);
      await container.pump();
      expect(await container.read(previews.future), isEmpty);
      expect(
        await sources.media(videos.first.item.identity),
        isA<IndexedMedia>(),
      );
    });

    test('concurrent edits merge the latest fields and malformed rules default per field', () async {
      final definition = await repository.create(
        name: ' ',
        rules: const SmartVideoCollectionRules(
          year: SmartVideoCollectionYearRule.since2020,
        ),
      );
      expect(definition.name, '智能集合');
      expect(definition.showOnHome, isFalse);
      await Future.wait([
        repository.update(definition.id, name: '新名'),
        repository.update(definition.id, showOnHome: true),
      ]);
      final saved = await repository.get(definition.id);
      expect(saved.name, '新名');
      expect(saved.showOnHome, isTrue);
      expect(saved.rules.year, SmartVideoCollectionYearRule.since2020);
      await sources.database.customStatement(
        'UPDATE video_smart_collections SET rules_json=? WHERE id=?',
        [
          '{"matchMode":"future","year":"since2010","userRating":"rated","genreKeyword":"  科幻 "}',
          definition.id,
        ],
      );
      final decoded = await repository.get(definition.id);
      expect(decoded.rules.matchMode, SmartVideoCollectionRuleMatchMode.all);
      expect(decoded.rules.year, SmartVideoCollectionYearRule.since2010);
      expect(
        decoded.rules.userRating,
        SmartVideoCollectionUserRatingRule.rated,
      );
      expect(decoded.rules.genreKeyword, '科幻');
    });
  });

  test('rules and home visibility survive a database reopen', () async {
    final directory = await Directory.systemTemp.createTemp(
      'reelnest-smart-test-',
    );
    final file = File(p.join(directory.path, 'library.sqlite'));
    late String id;
    final first = LibraryDatabase(NativeDatabase(file));
    final writer = SmartVideoCollectionRepository(first);
    try {
      id = (await writer.create(
        name: '持久规则',
        recency: SmartVideoCollectionRecency.thirtyDays,
        showOnHome: true,
        rules: const SmartVideoCollectionRules(
          source: SmartVideoCollectionSourceRule.emby,
        ),
      )).id;
    } finally {
      await writer.close();
      await first.close();
    }
    final reopened = LibraryDatabase(NativeDatabase(file));
    final reader = SmartVideoCollectionRepository(reopened);
    try {
      final saved = await reader.get(id);
      expect(saved.recency, SmartVideoCollectionRecency.thirtyDays);
      expect(saved.showOnHome, isTrue);
      expect(saved.rules.source, SmartVideoCollectionSourceRule.emby);
    } finally {
      await reader.close();
      await reopened.close();
      await file.delete();
      await directory.delete();
    }
  });
}
