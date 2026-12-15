import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/metadata/data/metadata_history_repository.dart';
import 'package:reelnest/features/metadata/data/tmdb_artwork_store.dart';
import 'package:reelnest/features/playback/domain/video_frame_preview.dart';
import 'package:reelnest/features/sources/application/url_video_cover_service.dart';
import 'package:reelnest/features/sources/data/custom_artwork_importer.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/data/url_video_repository.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/storage/runtime_storage_paths.dart';

import 'support/tmdb_fixture.dart' show tmdbFixturePng;
import 'support/test_directories.dart';
import 'support/transient_access_fixture.dart';
import 'support/test_database.dart';

void main() {
  useTransientAccessFixture();
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late SourceRepository sources;
  late UrlVideoRepository urls;
  late TmdbArtworkStore artwork;
  late MediaIdentity id;
  final services = <UrlVideoCoverService>[];

  UrlVideoCoverService service({
    Future<Uint8List?> Function(VideoPreviewResource, VideoPreviewCancellation)?
    generate,
    Future<Uint8List> Function(String, VideoPreviewCancellation)? importImage,
    TmdbArtworkStore? store,
  }) {
    final value = UrlVideoCoverService(
      sources: sources,
      artwork: store ?? artwork,
      generate: generate ?? (_, _) async => tmdbFixturePng,
      importImage: importImage,
    );
    services.add(value);
    return value;
  }

  Future<void> setPoster(String value) => sources.database.customStatement(
    'UPDATE media SET poster_path=? WHERE source_id=? AND local_id=?',
    [value, id.sourceId, id.localId],
  );
  Future<void> waitFor(bool Function() condition) async {
    final until = DateTime.now().add(const Duration(seconds: 3));
    while (!condition()) {
      if (DateTime.now().isAfter(until)) fail('Artwork event timed out');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    services.clear();
    root = await testTempRoot.createTemp('reelnest-url-artwork-');
    sources = memorySources();
    urls = UrlVideoRepository(sources);
    artwork = TmdbArtworkStore(library: () async => root);
    await urls.add('https://host/film.mkv?secret=fixture');
    id = (await urls.list()).single.identity;
  });
  tearDown(() async {
    for (final value in services) {
      await value.dispose();
    }
    await sources.close();
    await root.delete(recursive: true);
  });

  test('import copies validated image, emits change, and is independent of selected file', () async {
    final file = await File(p.join(root.path, 'selected.png'))
        .writeAsBytes(tmdbFixturePng);
    var changes = 0;
    final subscription = sources.changes.listen((_) => changes++);
    try {
      expect(await service().importFile(id, file.path), UrlCoverResult.updated);
      final reference = (await sources.media(id)).posterPath!;
      await file.delete();
      expect(
        await (await artwork.file(reference)).readAsBytes(),
        tmdbFixturePng,
      );
      await waitFor(() => changes > 0);
      expect(reference, startsWith(TmdbArtworkStore.prefix));
    } finally {
      await subscription.cancel();
    }
  });

  test(
    'internal decoder timeout reports failure rather than silent cancellation',
    () async {
      await setPoster('old.png');
      final cover = service(
        generate: (_, token) async {
          token.cancel();
          return null;
        },
      );
      await expectLater(
        cover.capture(id),
        throwsA(
          isA<SourceFailure>().having(
            (e) => e.message,
            'message',
            contains('超时'),
          ),
        ),
      );
      expect((await sources.media(id)).posterPath, 'old.png');
    },
  );

  test('capture reports failure and preserves existing poster', () async {
    await setPoster('old.png');
    await expectLater(
      service(generate: (_, _) async => null).capture(id),
      throwsA(isA<SourceFailure>()),
    );
    expect((await sources.media(id)).posterPath, 'old.png');
  });

  test('invalid and oversized selected images preserve previous poster and original bytes', () async {
    await setPoster('old.png');
    final invalid = await File(p.join(root.path, 'bad.png'))
        .writeAsString('not an image');
    await expectLater(
      service().importFile(id, invalid.path),
      throwsA(isA<SourceFailure>()),
    );
    expect(await invalid.readAsString(), 'not an image');
    final large = File(p.join(root.path, 'large.png'));
    final handle = await large.open(mode: FileMode.write);
    await handle.truncate(CustomArtworkImporter.maxBytes + 1);
    await handle.close();
    await expectLater(
      service().importFile(id, large.path),
      throwsA(isA<SourceFailure>()),
    );
    expect((await sources.media(id)).posterPath, 'old.png');
  });

  test('portable custom image staging rejects an external temporary-directory link', () async {
    final program = await Directory(p.join(root.path, 'program')).create();
    final outside = await Directory(p.join(root.path, 'outside')).create();
    final link = Link(p.join(program.path, 'temp'));
    try {
      await link.create(outside.path);
    } on FileSystemException {
      markTestSkipped('Directory symbolic link permission unavailable');
      return;
    }
    final image = await File(p.join(root.path, 'sample.bmp'))
        .writeAsBytes([66, 77, 0, 0, 0]);
    await expectLater(
      runZoned(
        () => CustomArtworkImporter().read(
          image.path,
          VideoPreviewCancellation(),
        ),
        zoneValues: {
          RuntimeStoragePaths.zoneKey: RuntimeStoragePaths(
            root: program,
            portable: true,
          ),
        },
      ),
      throwsA(
        isA<SourceFailure>().having(
          (e) => e.message,
          'message',
          contains('临时目录'),
        ),
      ),
    );
    expect(await outside.list().length, 0);
    await link.delete();
  });

  test('storage failure preserves previous poster', () async {
    await setPoster('old.png');
    final broken = TmdbArtworkStore(
      library: () async => throw const FileSystemException('private path'),
    );
    await expectLater(
      service(store: broken).capture(id),
      throwsA(
        isA<SourceFailure>().having(
          (e) => e.message,
          'message',
          isNot(contains('private path')),
        ),
      ),
    );
    expect((await sources.media(id)).posterPath, 'old.png');
  });

  test(
    'slow capture from another service cannot overwrite a newer custom poster',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final old = service(
        generate: (_, _) async {
          entered.complete();
          await release.future;
          return tmdbFixturePng;
        },
      );
      final work = old.capture(id);
      await entered.future;
      final newer = service(importImage: (_, _) async => tmdbFixturePng);
      expect(await newer.importFile(id, 'fixture'), UrlCoverResult.updated);
      release.complete();
      expect(await work, UrlCoverResult.superseded);
      expect(
        (await sources.media(id)).posterPath,
        startsWith(TmdbArtworkStore.prefix),
      );
    },
  );

  test('failed newer import still prevents an older capture from changing the cover', () async {
    await setPoster('old.png');
    final entered = Completer<void>(), release = Completer<void>();
    final cover = service(
      generate: (_, _) async {
        entered.complete();
        await release.future;
        return tmdbFixturePng;
      },
    );
    final work = cover.capture(id);
    await entered.future;
    final invalid = await File(p.join(root.path, 'invalid.png'))
        .writeAsString('invalid');
    await expectLater(
      service().importFile(id, invalid.path),
      throwsA(isA<SourceFailure>()),
    );
    release.complete();
    expect(await work, UrlCoverResult.superseded);
    expect((await sources.media(id)).posterPath, 'old.png');
  });

  test('manual URL title and cover have independent history; automatic covers do not', () async {
    final history = MetadataHistoryRepository(sources);
    final original = await sources.media(id);
    final auto = service();
    auto.enqueue([id]);
    await auto.idle;
    expect(await history.latest(id), isNull);

    // Use a different current reference so the imported fixture is a change.
    await sources.database.customStatement(
      'UPDATE media SET poster_path=? WHERE source_id=? AND local_id=?',
      ['old.png', id.sourceId, id.localId],
    );
    final url = await urls.location(id);
    await urls.update(id, url: url, title: 'Edited URL title');
    final title = (await history.latest(id))!;
    final manual = service(importImage: (_, _) async => tmdbFixturePng);
    expect(await manual.importFile(id, 'fixture'), UrlCoverResult.updated);
    final cover = (await history.latest(id))!;
    expect(cover.fields, ['封面']);

    await history.undo(title);
    expect((await sources.media(id)).title, original.title);
    expect((await sources.media(id)).posterPath, isNot('old.png'));
    await history.undo(cover);
    expect((await sources.media(id)).posterPath, 'old.png');
    expect(await urls.location(id), url);
  });

  test('queued automatic work cannot overwrite a manual choice made before it starts', () async {
    var generated = 0;
    final manual = service(importImage: (_, _) async => tmdbFixturePng);
    await manual.importFile(id, 'fixture');
    final auto = service(
      generate: (_, _) async {
        generated++;
        return tmdbFixturePng;
      },
    );
    auto.enqueue([id]);
    await auto.idle;
    expect(generated, 0);
  });

  test(
    'automatic extraction already in progress loses to manual import',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final auto = service(
        generate: (_, _) async {
          entered.complete();
          await release.future;
          return tmdbFixturePng;
        },
      );
      auto.enqueue([id]);
      await entered.future;
      await service(importImage: (_, _) async => tmdbFixturePng)
          .importFile(id, 'fixture');
      final selected = (await sources.media(id)).posterPath;
      release.complete();
      await auto.idle;
      expect((await sources.media(id)).posterPath, selected);
    },
  );

  test('removed and recreated URL rejects old result even when stable ID is reused', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final old = service(
      generate: (_, _) async {
        entered.complete();
        await release.future;
        return tmdbFixturePng;
      },
    );
    final work = old.capture(id);
    await entered.future;
    await urls.remove({id});
    await urls.add('https://host/film.mkv?secret=fixture');
    release.complete();
    expect(await work, UrlCoverResult.superseded);
    expect((await sources.media(id)).posterPath, isNull);
  });

  test('changed URL cannot receive old extraction result', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final old = service(
      generate: (_, _) async {
        entered.complete();
        await release.future;
        return tmdbFixturePng;
      },
    );
    final work = old.capture(id);
    await entered.future;
    final next = await urls.update(
      id,
      url: 'https://host/new.mkv',
      title: 'new',
    );
    release.complete();
    expect(await work, UrlCoverResult.superseded);
    expect((await sources.media(next)).posterPath, isNull);
  });

  test('shutdown cancels manual decode without publishing', () async {
    final entered = Completer<void>();
    final cover = service(
      generate: (_, token) async {
        entered.complete();
        await token.whenCancelled;
        return tmdbFixturePng;
      },
    );
    final work = cover.capture(id);
    await entered.future;
    await cover.dispose().timeout(const Duration(seconds: 1));
    expect(await work, UrlCoverResult.cancelled);
    expect((await sources.media(id)).posterPath, isNull);
  });

  test(
    'database publish failure leaves previous poster and original file intact',
    () async {
      await setPoster('old.png');
      final file = await File(p.join(root.path, 'selected.png'))
          .writeAsBytes(tmdbFixturePng);
      await sources.database.customStatement(
        '''CREATE TRIGGER fail_poster BEFORE UPDATE OF poster_path ON media
      BEGIN SELECT RAISE(ABORT,'fixture'); END''',
      );
      await expectLater(
        service().importFile(id, file.path),
        throwsA(isA<SourceFailure>()),
      );
      expect((await sources.media(id)).posterPath, 'old.png');
      expect(await file.readAsBytes(), tmdbFixturePng);
    },
  );

  test('custom poster and manual preference survive database reopen', () async {
    await sources.close();
    final db = File(p.join(root.path, 'library.sqlite'));
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase(db)),
      adapters: {},
    );
    urls = UrlVideoRepository(sources);
    await urls.add('https://host/film.mkv');
    id = (await urls.list()).single.identity;
    final selected = await File(p.join(root.path, 'selected.png'))
        .writeAsBytes(tmdbFixturePng);
    final first = service();
    await first.importFile(id, selected.path);
    await first.dispose();
    final reference = (await sources.media(id)).posterPath;
    await sources.close();
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase(db)),
      adapters: {},
    );
    urls = UrlVideoRepository(sources);
    expect((await sources.media(id)).posterPath, reference);
    expect(
      await (await artwork.file(reference!)).readAsBytes(),
      tmdbFixturePng,
    );
    var generated = 0;
    final auto = service(
      generate: (_, _) async {
        generated++;
        return tmdbFixturePng;
      },
    );
    auto.enqueue([id]);
    await auto.idle;
    expect(generated, 0);
  });
}
