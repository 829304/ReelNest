import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/features/health/application/maintenance_task_controller.dart';
import 'package:reelnest/features/health/application/missing_index_cleanup.dart';
import 'package:reelnest/features/health/data/health_repository.dart';
import 'package:reelnest/features/health/domain/local_health_evaluator.dart';
import 'package:reelnest/features/health/domain/video_health_evaluator.dart';
import 'package:reelnest/features/health/domain/maintenance_task.dart';
import 'package:reelnest/features/metadata/application/metadata_supplement_service.dart';
import 'package:reelnest/features/metadata/application/tmdb_video_service.dart';
import 'package:reelnest/features/metadata/data/metadata_history_repository.dart';
import 'package:reelnest/features/metadata/data/tmdb_artwork_store.dart';
import 'package:reelnest/features/metadata/data/tmdb_settings_repository.dart';
import 'package:reelnest/features/metadata/data/video_nfo_writer.dart';
import 'package:reelnest/features/metadata/domain/metadata_supplement_state.dart';
import 'package:reelnest/features/metadata/domain/tmdb_models.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/sources/filesystem/local_metadata_service.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';

import 'support/tmdb_fixture.dart';

class _Store implements CredentialStore {
  @override
  Future<String?> read() async => 'fixture';
  @override
  Future<void> write(String value) async {}
  @override
  Future<void> clear() async {}
}

void main() {
  late Directory sandbox, media, art;
  late SourceRepository sources;
  late TmdbFixture fixture;
  late TmdbSettingsRepository settings;
  late TmdbVideoService movie, series;
  late MediaSource source;
  Future<void> file(String name) async {
    final f = File(p.join(media.path, name));
    await f.parent.create(recursive: true);
    await f.writeAsString('media fixture');
  }

  Future<void> rescan() async {
    await sources.scan(source.id);
  }

  Future<IndexedMedia> film() async =>
      (await sources.indexedSource(source.id))
          .firstWhere((i) => i.type == 'movie');
  Future<IndexedMedia> show() async =>
      (await sources.indexedSource(source.id)).firstWhere((i) => i.isSeries);
  Future<void> enable() async {
    await sources.updateSettings(
      source.id,
      options: SourceOptions(preferMetadataWriteToSource: true),
    );
  }

  TmdbVideoService service(bool tv, {VideoNfoWriter? writer}) =>
      TmdbVideoService(
        sources: sources,
        settings: settings,
        client: fixture.client(),
        artwork: TmdbArtworkStore(library: () async => art),
        kind: tv ? TmdbMediaKind.tv : TmdbMediaKind.movie,
        nfoWriter: writer,
      );
  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('reelnest-nfo-supplement-');
    media = await Directory(p.join(sandbox.path, 'media')).create();
    art = await Directory(p.join(sandbox.path, 'art')).create();
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      identityLookup: (_) async => 'fixture-volume',
    );
    source = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'library',
      location: media.path,
      minimumFileSize: 0,
    );
    await file('Film.2015.mkv');
    await file('Show/Season 1/Show.S01E01.mkv');
    await rescan();
    fixture = await TmdbFixture.start();
    settings = TmdbSettingsRepository(sources.database, store: _Store());
    movie = service(false);
    series = service(true);
  });
  tearDown(() async {
    await movie.dispose();
    await series.dispose();
    await fixture.close();
    await sources.close();
    expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
    await sandbox.delete(recursive: true);
  });
  Future<TmdbCandidate> selected(TmdbVideoService service) async =>
      (await service.search('Film Show')).first;

  test('history rewinds successive movie matches and retains a later unrelated edit', () async {
    final item = await film();
    final history = MetadataHistoryRepository(sources);
    final candidate = await selected(movie);
    await movie.apply(item.identity, candidate);
    final first = (await history.latest(item.identity))!;
    final firstDetails = (await movie.metadata(item.identity))!.toJson();
    expect(first.fields, contains('TMDB 资料'));

    await movie.apply(
      item.identity,
      const TmdbCandidate(id: 2, title: 'Another film'),
    );
    final second = (await history.latest(item.identity))!;
    expect(second.id, greaterThan(first.id));
    await expectLater(history.undo(first), throwsA(isA<SourceFailure>()));
    expect((await movie.metadata(item.identity))!.candidate.id, 2);
    await history.undo(second);
    expect((await movie.metadata(item.identity))!.toJson(), firstDetails);

    await sources.database.customStatement(
      'UPDATE media SET missing=1 WHERE source_id=? AND local_id=?',
      [item.identity.sourceId, item.identity.localId],
    );
    await history.undo(first);
    expect(await movie.metadata(item.identity), isNull);
    final restored = await sources.media(item.identity);
    expect(restored.title, item.title);
    expect(restored.overview, item.overview);
    expect(restored.posterPath, item.posterPath);
    expect(restored.missing, isTrue);
    expect((await history.load()).recordCount, 0);
  });

  test('series and its episode payloads restore as one batch', () async {
    final item = await show();
    final child = (await sources.indexedChildren(item.identity)).single;
    final history = MetadataHistoryRepository(sources);
    await series.apply(item.identity, await selected(series));
    expect(await series.episodeMetadata(child.identity), isNotNull);
    final batches = (await history.load()).batches;
    expect(batches, hasLength(1));
    expect(batches.single.fields, contains('TMDB 单集资料'));

    final matched = await sources.media(child.identity);
    const update = 'UPDATE media SET title=? WHERE source_id=? AND local_id=?';
    final childKey = [child.identity.sourceId, child.identity.localId];
    await sources.database.customStatement(update, [
      'Concurrent episode edit',
      ...childKey,
    ]);
    await expectLater(
      history.undo(batches.single),
      throwsA(isA<SourceFailure>()),
    );
    expect(await series.metadata(item.identity), isNotNull);
    expect(
      (await sources.media(child.identity)).title,
      'Concurrent episode edit',
    );
    await sources.database.customStatement(update, [
      matched.title,
      ...childKey,
    ]);
    await history.undo(batches.single);
    expect(await series.metadata(item.identity), isNull);
    expect(await series.episodeMetadata(child.identity), isNull);
    expect((await sources.media(child.identity)).title, child.title);
    expect((await sources.media(child.identity)).overview, child.overview);
    expect((await sources.media(item.identity)).title, item.title);
  });

  test(
    'opening a detail page does not automatically repeat a reverted enrichment',
    () async {
      final item = await film();
      final candidate = await selected(movie);
      final history = MetadataHistoryRepository(sources);
      await movie.apply(item.identity, candidate);
      final partial = TmdbMetadata(candidate: candidate);
      await sources.database.customStatement(
        'UPDATE local_movie_metadata SET value=? WHERE source_id=? AND local_id=?',
        [
          jsonEncode(partial.toJson()),
          item.identity.sourceId,
          item.identity.localId,
        ],
      );
      await movie.supplementDetails(item.identity);
      final details = (await history.latest(item.identity))!;
      expect(details.fields, ['TMDB 资料']);
      await history.undo(details);
      expect((await movie.metadata(item.identity))!.toJson(), partial.toJson());

      final requests = fixture.requests.length;
      await movie.supplementDetails(item.identity, skipChecked: true);
      expect(fixture.requests.length, requests);
      expect((await movie.metadata(item.identity))!.toJson(), partial.toJson());
    },
  );

  test(
    'source rollback leaves no correction and undo never rewrites NFO',
    () async {
      await enable();
      final item = await film();
      final candidate = await selected(movie);
      final history = MetadataHistoryRepository(sources);
      await expectLater(
        movie.apply(
          item.identity,
          candidate,
          validateCommit: () async =>
              throw const SourceFailure('commit blocked'),
        ),
        throwsA(isA<SourceFailure>()),
      );
      expect(await history.latest(item.identity), isNull);
      expect(await movie.metadata(item.identity), isNull);

      await movie.apply(item.identity, candidate, supplementOnly: true);
      final sidecar = File(p.join(media.path, 'Film.2015.nfo'));
      final written = await sidecar.readAsString();
      await history.undo((await history.latest(item.identity))!);
      expect(await sidecar.readAsString(), written);
      expect(await movie.metadata(item.identity), isNull);
    },
  );

  test(
    'vault lock hides history and rejects a previously shown action',
    () async {
      final item = await film();
      var unlocked = true;
      final history = MetadataHistoryRepository(
        sources,
        vaultUnlocked: () => unlocked,
      );
      await movie.apply(item.identity, await selected(movie));
      final batch = (await history.latest(item.identity))!;
      await sources.database.customStatement(
        "UPDATE sources SET media_type='privateCollection' WHERE id=?",
        [item.identity.sourceId],
      );
      expect((await history.load()).batches.single.id, batch.id);
      unlocked = false;
      expect((await history.load()).recordCount, 0);
      expect((await history.load()).batches, isEmpty);
      expect(await history.latest(item.identity), isNull);
      await expectLater(history.undo(batch), throwsA(isA<SourceFailure>()));
      expect(await movie.metadata(item.identity), isNotNull);
      unlocked = true;
      await history.undo(batch);
      expect(await movie.metadata(item.identity), isNull);
    },
  );

  test(
    'ordinary TMDB matching does not write NFO even with source opt-in',
    () async {
      await enable();
      final item = await film();
      await movie.apply(item.identity, await selected(movie));
      expect(await File(p.join(media.path, 'Film.2015.nfo')).exists(), isFalse);
      expect(await movie.metadata(item.identity), isNotNull);
    },
  );
  test('supplement defaults to index only and preserves existing descriptive fields', () async {
    final item = await film();
    await sources.database.customStatement(
      'UPDATE media SET overview=? WHERE source_id=? AND local_id=?',
      ['Existing overview', source.id, item.identity.localId],
    );
    await movie.apply(
      item.identity,
      await selected(movie),
      supplementOnly: true,
    );
    final updated = await sources.media(item.identity);
    expect(updated.year, 2015);
    expect(updated.overview, 'Existing overview');
    expect(await File(p.join(media.path, 'Film.2015.nfo')).exists(), isFalse);
  });
  test(
    'localized matched identity keeps edited title and existing cover',
    () async {
      final item = await film();
      final candidate = await selected(movie);
      await movie.apply(item.identity, candidate);
      final poster = (await sources.media(item.identity)).posterPath;
      await sources.database.customStatement(
        'UPDATE media SET title=?,overview=? WHERE source_id=? AND local_id=?',
        ['Manual title', 'Keep overview', source.id, item.identity.localId],
      );
      fixture.requests.clear();
      await movie.apply(item.identity, candidate, supplementOnly: true);
      final updated = await sources.media(item.identity);
      expect(updated.title, 'Manual title');
      expect(updated.overview, 'Keep overview');
      expect(updated.posterPath, poster);
      expect(
        fixture.requests.where((u) => u.path.startsWith('/t/p/')),
        isEmpty,
      );
    },
  );
  test('opted-in supplementation writes a safe independent NFO without modifying media', () async {
    await enable();
    final item = await film();
    final original = await File(p.join(media.path, item.identity.localId))
        .readAsBytes();
    final sidecar = File(p.join(media.path, 'Film.2015.nfo'));
    await sidecar.writeAsString(
      '<movie custom="keep"><studio>Independent</studio><uniqueid type="imdb">tt1</uniqueid></movie>',
    );
    final result = await movie.apply(
      item.identity,
      await selected(movie),
      supplementOnly: true,
    );
    expect(result.warnings, isEmpty);
    final xml = XmlDocument.parse(await sidecar.readAsString());
    expect(xml.rootElement.getAttribute('custom'), 'keep');
    expect(
      xml.rootElement.findElements('studio').single.innerText,
      'Independent',
    );
    expect(xml.rootElement.findElements('uniqueid').first.innerText, 'tt1');
    expect(
      await File(p.join(media.path, item.identity.localId)).readAsBytes(),
      original,
    );
    expect(await File(p.join(media.path, 'movie.nfo')).exists(), isFalse);
    final readback = await LocalMetadataService().forFile(
      p.join(media.path, item.identity.localId),
      readNFO: true,
      preferLocalArtwork: false,
    );
    expect(
      readback.title,
      xml.rootElement.findElements('title').single.innerText,
    );
    expect(readback.overview, 'Detailed overview');
    await rescan();
    expect((await sources.media(item.identity)).title, readback.title);
  });
  test(
    'malformed NFO is retained while confirmed index metadata still commits',
    () async {
      await enable();
      final item = await film();
      final sidecar = File(p.join(media.path, 'Film.2015.nfo'));
      await sidecar.writeAsString('<movie><broken>');
      final result = await movie.apply(
        item.identity,
        await selected(movie),
        supplementOnly: true,
      );
      expect(result.warnings.any((w) => w.contains('NFO')), isTrue);
      expect(await sidecar.readAsString(), '<movie><broken>');
      expect(await movie.metadata(item.identity), isNotNull);
    },
  );
  test('series supplementation writes only common tvshow.nfo and leaves episode metadata alone', () async {
    await enable();
    final item = await show();
    final children = await sources.indexedChildren(item.identity);
    await series.apply(
      item.identity,
      await selected(series),
      supplementOnly: true,
    );
    expect(
      await File(p.join(media.path, 'Show', 'tvshow.nfo')).exists(),
      isTrue,
    );
    final after = await sources.indexedChildren(item.identity);
    expect(
      after.map((e) => (e.title, e.overview)),
      children.map((e) => (e.title, e.overview)),
    );
    expect(fixture.requests.where((u) => u.path.contains('/season/')), isEmpty);
    expect(await File(p.join(media.path, 'tvshow.nfo')).exists(), isFalse);
  });
  test('writeback observes late source opt-out without reverting committed index data', () async {
    await enable();
    final item = await film();
    final sidecar = File(p.join(media.path, 'Film.2015.nfo'));
    const original = '<movie><studio>Keep</studio></movie>';
    await sidecar.writeAsString(original);
    final guarded = service(
      false,
      writer: VideoNfoWriter(
        beforeCommit: () async {
          await sources.updateSettings(
            source.id,
            options: SourceOptions(preferMetadataWriteToSource: false),
          );
        },
      ),
    );
    try {
      final result = await guarded.apply(
        item.identity,
        await selected(guarded),
        supplementOnly: true,
      );
      expect(result.warnings, isNotEmpty);
      expect(await sidecar.readAsString(), original);
      expect(await guarded.metadata(item.identity), isNotNull);
    } finally {
      await guarded.dispose();
    }
  });
  test('health supplement workflow fills both movie and series via the shared matcher', () async {
    await enable();
    MetadataSupplementState state = const MetadataSupplementState();
    var failSearch = true;
    Future<void> respond(HttpRequest request) async {
      if (request.uri.path.startsWith('/3/search/')) {
        if (failSearch) {
          request.response.statusCode = 503;
          await request.response.close();
          return;
        }
        await fixture.json(request, {
          'results': [
            request.uri.path.endsWith('/tv')
                ? fixture.tvCandidate(1)
                : fixture.candidate(1),
          ],
        });
      } else {
        fixture.intercept = null;
        try {
          await fixture.handle(request);
        } finally {
          fixture.intercept = respond;
        }
      }
    }

    fixture.intercept = respond;
    final candidates = [await film(), await show()];
    final maintenance = LibraryMaintenanceController(
      sources.database,
      missingCleanup: MissingIndexCleanup(sources),
      loadFreshHealth: () async => throw StateError('Unexpected cleanup retry'),
    );
    final workflow = MetadataSupplementService(
      sources: sources,
      settings: settings,
      movie: movie,
      series: series,
      loadCandidates: () async => [
        for (final item in candidates) (item: item, detailOnly: false),
      ],
      isScanning: () => false,
      onState: (s) {
        state = s;
        maintenance.updateMetadata(s);
      },
    );
    try {
      await maintenance.runMetadata(
        start: workflow.start,
        cancel: workflow.cancel,
      );
      final failed = maintenance.state.value.tasks.single;
      expect(failed.status, LibraryMaintenanceStatus.failed);
      expect(state.failed, 2);
      expect(maintenance.canRetry(failed), isTrue);

      failSearch = false;
      await maintenance.runMetadata(
        start: workflow.start,
        cancel: workflow.cancel,
        retryTaskId: failed.id,
      );
      expect(
        maintenance.state.value.tasks.first.status,
        LibraryMaintenanceStatus.completed,
      );
      expect(state.updated, 2);
      expect(state.failed, 0);
      expect(state.warningCount, 0);
      expect(state.running, isFalse);
      expect(await File(p.join(media.path, 'Film.2015.nfo')).exists(), isTrue);
      expect(
        await File(p.join(media.path, 'Show', 'tvshow.nfo')).exists(),
        isTrue,
      );
    } finally {
      await workflow.dispose();
      await maintenance.dispose();
    }
  });
  test(
    'FTP detail gaps can be supplemented without probing local paths',
    () async {
      final now = DateTime.utc(2026);
      const id = (sourceId: 'ftp-films', localId: 'Film.mp4');
      final source = MediaSource(
        id: id.sourceId,
        kind: MediaSourceKind.ftp,
        name: 'FTP films',
        location: 'ftp://127.0.0.1/Movies/',
        createdAt: now,
        updatedAt: now,
      );
      final item = IndexedMedia(
        identity: id,
        title: 'Film',
        type: 'movie',
        bytes: 128,
        modified: now,
        year: 2025,
        overview: 'A complete overview.',
        posterPath: 'cover.jpg',
      );
      final evaluator = VideoHealthEvaluator(
        LocalHealthEvaluator(
          paths: p.context,
          exists: (_) async => throw StateError('FTP path treated as local'),
        ),
      );
      final snapshot = await evaluator.evaluate(
        (sources: [source], items: [item]),
        cancellation: ScanCancellation(),
        storedDetailGaps: {
          id: ['推荐'],
        },
      );

      expect(snapshot.metadataGaps, isEmpty);
      expect(snapshot.detailGaps[id], ['推荐']);
      expect(snapshot.missing, isEmpty);
      expect(snapshot.duplicates, isEmpty);
    },
  );

  test(
    'stored and supplemented details change only the actual health gaps',
    () async {
      final item = await film();
      final selected = (await movie.search('Film')).first;
      await movie.apply(item.identity, selected);
      final saved = (await movie.metadata(item.identity))!;
      final older = TmdbMetadata(
        candidate: saved.candidate,
        imdbId: saved.imdbId,
        cast: saved.cast,
      );
      await sources.database.customStatement(
        'UPDATE local_movie_metadata SET value=? WHERE source_id=? AND local_id=?',
        [
          jsonEncode(older.toJson()),
          item.identity.sourceId,
          item.identity.localId,
        ],
      );
      final before = await sources.media(item.identity);
      final health = HealthRepository(sources.database);
      addTearDown(health.close);

      Future<List<String>?> gaps() async {
        final snapshot =
            await VideoHealthEvaluator(
              LocalHealthEvaluator(paths: p.context, exists: (_) async => true),
            ).evaluate(
              await sources.inventory(),
              cancellation: ScanCancellation(),
              storedDetailGaps: await readDetailGaps(
                await health.detailMetadataRows(),
              ),
            );
        return snapshot.detailGaps[item.identity];
      }

      expect(await gaps(), ['艺术照', '推荐']);
      expect(older.cast, isNotEmpty);
      expect(older.imdbId, isNotNull);
      fixture.failDetail = true;
      await expectLater(
        movie.supplementDetails(item.identity, expectedTmdbId: selected.id),
        throwsA(isA<SourceFailure>()),
      );
      expect(await gaps(), ['艺术照', '推荐']);
      expect((await movie.metadata(item.identity))!.detailChecked, isFalse);

      var includeRecommendations = false;
      fixture.failDetail = false;
      fixture.intercept = (request) {
        expect(request.uri.path, '/3/movie/${selected.id}');
        final movie = fixture.movie(selected.id);
        return fixture.json(request, {
          ...movie,
          'images': {
            'backdrops': [
              {'file_path': '/detail.png'},
            ],
          },
          'recommendations': {
            'results': [
              if (includeRecommendations) fixture.candidate(selected.id + 1),
            ],
          },
        });
      };
      expect(
        await movie.supplementDetails(
          item.identity,
          expectedTmdbId: selected.id,
        ),
        ['推荐'],
      );
      expect(await gaps(), ['推荐']);
      final requestCount = fixture.requests.length;
      expect(
        await movie.supplementDetails(
          item.identity,
          expectedTmdbId: selected.id,
          skipChecked: true,
        ),
        ['推荐'],
      );
      expect(fixture.requests, hasLength(requestCount));

      includeRecommendations = true;
      MetadataSupplementState state = const MetadataSupplementState();
      final batch = MetadataSupplementService(
        sources: sources,
        settings: settings,
        movie: movie,
        series: series,
        loadCandidates: () async => [(item: before, detailOnly: true)],
        isScanning: () => false,
        onState: (value) => state = value,
      );
      try {
        await batch.start();
        expect(state.updated, 1);
        expect(state.failed, 0);
        expect(await gaps(), isNull);
        expect(fixture.requests.skip(requestCount).map((uri) => uri.path), [
          '/3/movie/${selected.id}',
        ]);
        final after = (await movie.metadata(item.identity))!;
        expect(after.candidate.id, selected.id);
        expect(after.imdbId, older.imdbId);
        expect(
          after.cast.map((person) => person.id),
          older.cast.map((person) => person.id),
        );
        expect(
          after.detailArtwork.single.fullUrl,
          endsWith('/original/detail.png'),
        );
        expect(after.recommendations.single.id, selected.id + 1);
        expect((await sources.media(item.identity)).title, before.title);
        expect(
          await File(p.join(media.path, 'Film.2015.nfo')).exists(),
          isFalse,
        );
      } finally {
        await batch.dispose();
      }
    },
  );
  test('details fetched before a source opt-out cannot commit', () async {
    final item = await film();
    final candidate = (await movie.search('Film')).first;
    await movie.apply(item.identity, candidate);
    final before = (await movie.metadata(item.identity))!.toJson();
    final requested = Completer<void>();
    final release = Completer<void>();
    fixture.intercept = (request) async {
      requested.complete();
      await release.future;
      await fixture.json(request, {
        ...fixture.movie(candidate.id),
        'images': {
          'backdrops': [
            {'file_path': '/blocked.png'},
          ],
        },
      });
    };
    final work = expectLater(
      movie.supplementDetails(item.identity, expectedTmdbId: candidate.id),
      throwsA(isA<SourceFailure>()),
    );
    try {
      await requested.future;
      await sources.updateSettings(
        source.id,
        options: SourceOptions(includeInMetadataFetch: false),
      );
    } finally {
      release.complete();
      await work;
    }
    expect((await movie.metadata(item.identity))!.toJson(), before);
  });
}
