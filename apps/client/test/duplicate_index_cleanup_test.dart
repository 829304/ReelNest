import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/library_health.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_scan.dart';
import 'package:reelnest/features/collections/data/manual_video_collection_repository.dart';
import 'package:reelnest/features/health/application/duplicate_index_cleanup.dart';
import 'package:reelnest/features/health/domain/local_health_evaluator.dart';
import 'package:reelnest/features/health/domain/video_health_evaluator.dart';
import 'package:reelnest/features/library/data/video_preferences_repository.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';

class _Folders implements SourceAdapter {
  final scanGate = Completer<void>();

  @override
  Future<String> validateLocation(String location) async => location;

  @override
  Future<bool> isReachable(String location) async => true;

  @override
  Stream<SourceScanEvent> scan(
    MediaSource source,
    ScanCancellation cancellation,
  ) async* {
    await scanGate.future;
    cancellation.check();
    yield const ScanCatalogued(0);
  }
}

void main() {
  late Directory directory;
  late SourceRepository repository;
  late DuplicateIndexCleanup cleanup;
  late VideoHealthEvaluator evaluator;
  late _Folders folders;

  Future<MediaIdentity> addItem(
    String source,
    String id, {
    String title = '同一部电影',
    String type = 'movie',
    int? year,
    String? parent,
    bool series = false,
  }) async {
    await repository.database.customStatement(
      '''
      INSERT INTO media(source_id,local_id,title,type,year,bytes,modified,
        identity_kind,parent_id,is_series,series_directory)
      VALUES (?,?,?,?,?,1,1,'video',?,?,?)
      ''',
      [
        source,
        id,
        title,
        type,
        year,
        parent,
        series ? 1 : 0,
        series ? id : null,
      ],
    );
    return (sourceId: source, localId: id);
  }

  Future<LibraryHealthSnapshot> detect() async => evaluator.evaluate(
    await repository.inventory(),
    cancellation: ScanCancellation(),
  );

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reelnest-duplicates-');
    folders = _Folders();
    repository = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.localFolder: folders},
    );
    for (final id in ['a', 'b', 'c']) {
      await repository.add(
        sourceId: id,
        kind: MediaSourceKind.localFolder,
        name: id,
        location: p.join(directory.path, id),
      );
    }
    evaluator = VideoHealthEvaluator(
      LocalHealthEvaluator(paths: p.context, exists: (_) async => true),
    );
    cleanup = DuplicateIndexCleanup(repository, evaluator);
  });

  tearDown(() async {
    await repository.close();
    await directory.delete(recursive: true);
  });

  test('removes only selected indexes and refreshes health', () async {
    final kept = await addItem('a', 'same.mkv', year: 2024);
    final removed = await addItem('b', 'same.mkv', year: 2024);
    final otherYear = await addItem('c', 'same.mkv', year: 2025);
    final file = File(p.join(directory.path, 'b', 'same.mkv'));
    await file.create(recursive: true);
    await file.writeAsString('fixture media');

    final playback = PlaybackRepository(repository.database);
    await playback.save(
      kept,
      position: const Duration(seconds: 30),
      duration: const Duration(minutes: 10),
    );
    await playback.markWatched([removed], true);
    final preferences = VideoPreferencesRepository(repository);
    await preferences.setWatchlist(kept, true);
    await preferences.setRatingMany([kept], 4);
    await preferences.setRatingMany([removed], 2);
    final manual = ManualVideoCollectionRepository(repository.database);
    addTearDown(manual.close);
    final collection = await manual.create(name: '合集', items: [kept, removed]);
    final snapshot = await detect();
    final group = snapshot.duplicates.single;
    final changed = repository.changes.first;
    expect(
      await cleanup.remove(snapshot: snapshot, group: group, keeping: kept),
      1,
    );
    await changed;

    expect(
      (await repository.inventory()).items.map((item) => item.identity),
      unorderedEquals([kept, otherYear]),
    );
    expect(await file.readAsString(), 'fixture media');
    expect((await playback.read(kept)).position, const Duration(seconds: 30));
    expect((await playback.read(removed)).watched, isFalse);
    expect((await preferences.read(kept)).watchlist, isTrue);
    expect((await preferences.read(kept)).rating, 4);
    expect(
      (await manual.list())
          .singleWhere((item) => item.id == collection.id)
          .itemIds,
      [kept],
    );
    expect((await detect()).duplicates, isEmpty);

    // A scan may index the same media identity again. Its deleted local state
    // belongs to the old index row and must not silently reappear.
    expect(await addItem('b', 'same.mkv', year: 2024), removed);
    expect((await playback.read(removed)).watched, isFalse);
    expect((await preferences.read(removed)).rating, isNull);
    expect(
      (await manual.list())
          .singleWhere((item) => item.id == collection.id)
          .itemIds,
      [kept],
    );
  });

  test(
    'duplicate series removes only the other series and its episodes',
    () async {
      final kept = await addItem('a', 'series', type: 'tvShow', series: true);
      await addItem('b', 'series', type: 'tvShow', series: true);
      final episode = await addItem(
        'a',
        'ep.mkv',
        type: 'episode',
        parent: 'series',
      );
      await addItem('b', 'ep.mkv', type: 'episode', parent: 'series');
      final snapshot = await detect();
      expect(
        await cleanup.remove(
          snapshot: snapshot,
          group: snapshot.duplicates.single,
          keeping: kept,
        ),
        1,
      );
      expect(
        (await repository.inventory()).items.map((item) => item.identity),
        unorderedEquals([kept, episode]),
      );
    },
  );

  test('refuses a changed group or a replaced version after detection', () async {
    final kept = await addItem('a', 'same.mkv');
    await addItem('b', 'same.mkv');
    final original = await detect();
    final newcomer = await addItem('c', 'same.mkv');
    Future<int> remove(LibraryHealthSnapshot snapshot) => cleanup.remove(
      snapshot: snapshot,
      group: snapshot.duplicates.single,
      keeping: kept,
    );
    await expectLater(remove(original), throwsA(isA<SourceFailure>()));
    expect((await detect()).duplicates.single, hasLength(3));
    await repository.removeIndexedItems({newcomer});
    final beforeReplacement = await detect();
    await repository.database.customStatement(
      "UPDATE media SET modified=2 WHERE source_id='b' AND local_id='same.mkv'",
    );
    await expectLater(remove(beforeReplacement), throwsA(isA<SourceFailure>()));
    expect((await detect()).duplicates.single, hasLength(2));

    final beforeMountChange = await detect();
    await repository.database.customStatement(
      "UPDATE sources SET access_identity='replacement' WHERE id='b'",
    );
    await expectLater(remove(beforeMountChange), throwsA(isA<SourceFailure>()));
    expect((await detect()).duplicates.single, hasLength(2));
  });

  test('refuses a series subtree expanded after detection', () async {
    final kept = await addItem('a', 'series', type: 'tvShow', series: true);
    await addItem('b', 'series', type: 'tvShow', series: true);
    final snapshot = await detect();
    final child = await addItem(
      'b',
      'new.mkv',
      type: 'episode',
      parent: 'series',
    );
    await expectLater(
      cleanup.remove(
        snapshot: snapshot,
        group: snapshot.duplicates.single,
        keeping: kept,
      ),
      throwsA(isA<SourceFailure>()),
    );
    expect(await repository.media(child), isNotNull);
  });

  test(
    'refuses mutation during a scan or if the retained index disappeared',
    () async {
      final kept = await addItem('a', 'same.mkv');
      final other = await addItem('b', 'same.mkv');
      final snapshot = await detect();
      Future<int> remove() => cleanup.remove(
        snapshot: snapshot,
        group: snapshot.duplicates.single,
        keeping: kept,
      );
      final scan = repository.scan('a');
      final cancelled = expectLater(scan, throwsA(isA<ScanCancelled>()));
      try {
        await expectLater(remove(), throwsA(isA<SourceFailure>()));
      } finally {
        repository.cancel('a');
        folders.scanGate.complete();
        await cancelled;
      }
      await repository.removeIndexedItems({kept});
      await expectLater(remove(), throwsA(isA<SourceFailure>()));
      expect(await repository.media(other), isNotNull);
    },
  );

  test('failed deletion rolls back all rows and playback changes', () async {
    final kept = await addItem('a', 'same.mkv');
    final other = await addItem('b', 'same.mkv');
    final rejected = await addItem('c', 'same.mkv');
    final playback = PlaybackRepository(repository.database);
    await playback.markWatched([other, rejected], true);
    final snapshot = await detect();
    await repository.database.customStatement('''
      CREATE TRIGGER reject_duplicate_delete BEFORE DELETE ON media
      WHEN OLD.source_id = 'c' BEGIN SELECT RAISE(ABORT, 'fixture'); END
      ''');
    await expectLater(
      cleanup.remove(
        snapshot: snapshot,
        group: snapshot.duplicates.single,
        keeping: kept,
      ),
      throwsA(isA<Exception>()),
    );
    expect((await detect()).duplicates.single, hasLength(3));
    expect((await playback.read(other)).watched, isTrue);
    expect((await playback.read(rejected)).watched, isTrue);
  });
}
