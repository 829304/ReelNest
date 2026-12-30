import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/metadata/data/tmdb_artwork_store.dart';
import 'package:reelnest/features/settings/data/local_cover_settings_store.dart';
import 'package:reelnest/features/settings/domain/local_cover_settings.dart';
import 'package:reelnest/features/sources/data/default_local_cover.dart';
import 'package:reelnest/features/sources/data/local_video_cover_generator.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';

import 'support/track_video_fixture.dart';
import 'support/test_database.dart';
import 'support/test_directories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory workspace;
  late Directory media;
  late LibraryDatabase database;
  late TmdbArtworkStore artwork;
  late LocalCoverSettingsStore settings;
  late Uint8List png;
  late SourceRepository repository;

  setUpAll(() async {
    png = (await drawDefaultLocalCover(
      title: 'Test film',
      category: 'Movie',
      aspect: .75,
    ))!;
  });

  setUp(() async {
    workspace = await testTempRoot.createTemp('reelnest-local-cover-');
    media = await Directory(p.join(workspace.path, 'media')).create();
    final library = await Directory(p.join(workspace.path, 'app')).create();
    database = memoryLibraryDatabase();
    artwork = TmdbArtworkStore(library: () async => library);
    settings = LocalCoverSettingsStore(database);
  });

  tearDown(() async {
    await repository.close();
    expect(p.isWithin(testTempRoot.path, workspace.path), isTrue);
    expect(p.basename(workspace.path), startsWith('reelnest-local-cover-'));
    await workspace.delete(recursive: true);
  });

  Future<MediaSource> add([LocalCoverRenderer? render]) async {
    repository = SourceRepository(
      database: database,
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      localCovers: LocalVideoCoverGenerator(
        database,
        artwork: artwork,
        render: render,
      ),
    );
    return repository.add(
      kind: MediaSourceKind.localFolder,
      name: 'Local covers',
      location: media.path,
      minimumFileSize: 0,
    );
  }

  Future<void> video(String relative) async {
    final file = File(p.join(media.path, relative));
    await file.parent.create(recursive: true);
    await file.writeAsString('file index fixture');
  }

  Future<Map<String, IndexedMedia>> scan(MediaSource source) async {
    expect((await repository.scan(source.id)).errors, isEmpty);
    final page = await repository.browse(source.id);
    return {for (final item in page.items) item.title: item};
  }

  test(
    'keeps existing posters and refreshes generated covers on rescan',
    () async {
      await video('First/First.mkv');
      await video('Second/Second.mkv');
      await video('Third/Third.mkv');
      await File(p.join(media.path, 'Third', 'poster.jpg')).writeAsBytes(png);

      final calls = <(String, LocalCoverMode)>[];
      final source = await add((event, selected, _) async {
        calls.add((event.item!.title, selected.mode));
        expect(selected.capturePercent, 10);
        expect(selected.avoidBlackFrames, isTrue);
        return png;
      });
      final first = await scan(source);
      final frame = first['First']!.posterPath!;
      final sidecar = first['Third']!.posterPath;
      expect(TmdbArtworkStore.isLocalCover(frame), isTrue);
      expect(await (await artwork.file(frame)).length(), png.length);
      expect(sidecar, 'Third/poster.jpg');
      expect(calls, hasLength(2));
      expect((await scan(source))['First']!.posterPath, frame);
      expect(calls, hasLength(2));

      final tmdb = await artwork.save(png);
      await database.customStatement(
        'UPDATE media SET poster_path=? WHERE source_id=? AND local_id=?',
        [tmdb, source.id, first['Second']!.identity.localId],
      );
      await database.customStatement(
        'INSERT INTO local_movie_metadata VALUES(?,?,?)',
        [source.id, first['First']!.identity.localId, '{}'],
      );
      await database.customStatement(
        'UPDATE media SET poster_path=NULL WHERE source_id=? AND local_id=?',
        [source.id, first['First']!.identity.localId],
      );
      await settings.update(
        (value) => value.copyWith(mode: LocalCoverMode.generatedDefault),
      );
      final changed = await scan(source);
      expect(
        TmdbArtworkStore.isLocalCover(changed['First']!.posterPath),
        isTrue,
      );
      expect(changed['First']!.posterPath, isNot(frame));
      expect(changed['Second']!.posterPath, tmdb);
      expect(changed['Third']!.posterPath, sidecar);
      expect(calls.last, ('First', LocalCoverMode.generatedDefault));
      expect(calls, hasLength(3));

      await settings.update(
        (value) => value.copyWith(mode: LocalCoverMode.none),
      );
      final disabled = await scan(source);
      expect(disabled['First']!.posterPath, isNull);
      expect(disabled['Second']!.posterPath, tmdb);
      expect(disabled['Third']!.posterPath, sidecar);
      expect(calls, hasLength(3));
      expect(
        (await LocalCoverSettingsStore(database).read()).mode,
        LocalCoverMode.none,
      );
    },
  );

  test(
    'limits concurrent cover jobs and retries failed covers on rescan',
    () async {
      await video('First.mkv');
      await video('Second.mkv');
      await video('Third.mkv');
      final pairStarted = Completer<void>();
      final release = Completer<void>();
      var active = 0;
      var started = 0;
      var peak = 0;
      final source = await add((_, _, _) async {
        active++;
        started++;
        if (active > peak) peak = active;
        if (started == 2) pairStarted.complete();
        final firstPass = started <= 3;
        await release.future;
        active--;
        return firstPass ? null : png;
      });

      final pendingScan = scan(source);
      try {
        await pairStarted.future.timeout(const Duration(seconds: 5));
        expect(started, 2);
      } finally {
        release.complete();
      }
      final first = await pendingScan;
      expect(first, hasLength(3));
      expect(first.values.map((item) => item.posterPath), everyElement(isNull));
      final retried = await scan(source);
      expect(
        retried.values.map(
          (item) => TmdbArtworkStore.isLocalCover(item.posterPath),
        ),
        everyElement(isTrue),
      );
      expect(peak, 2);
      expect(started, 6);
    },
  );

  const library = String.fromEnvironment('REELNEST_MPV_PATH');
  test(
    'local scan retries a black opening at the next screenshot position',
    () async {
      MediaKit.ensureInitialized(libmpv: library);
      await createTrackVideoFixture(
        p.join(media.path, 'Film.mkv'),
        smoothColors: true,
        blackOpeningSeconds: 3,
      );
      final source = await add();

      Future<int> brightestChannel(String reference) async {
        final file = await artwork.file(reference);
        final codec = await ui.instantiateImageCodec(await file.readAsBytes());
        final image = (await codec.getNextFrame()).image;
        try {
          final pixels = (await image.toByteData())!.buffer.asUint8List();
          var brightest = 0;
          for (var i = 0; i < pixels.length; i++) {
            if (i % 4 != 3 && pixels[i] > brightest) brightest = pixels[i];
          }
          return brightest;
        } finally {
          image.dispose();
          codec.dispose();
        }
      }

      final avoidBlack = (await scan(source))['Film']!.posterPath!;
      expect(await brightestChannel(avoidBlack), greaterThan(60));
      await settings.update((value) => value.copyWith(avoidBlackFrames: false));
      final retainBlack = (await scan(source))['Film']!.posterPath!;
      expect(retainBlack, isNot(avoidBlack));
      expect(await brightestChannel(retainBlack), lessThan(16));
    },
    skip: library.isEmpty ? 'Set REELNEST_MPV_PATH for native checks' : false,
  );
}
