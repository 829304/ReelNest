import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/automatic_scan_interval.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/health/application/missing_index_cleanup.dart';
import 'package:reelnest/features/health/domain/local_health_evaluator.dart';
import 'package:reelnest/features/music/data/music_repository.dart';
import 'package:reelnest/features/playback/application/transient_playback_resolver.dart';
import 'package:reelnest/features/sources/application/automatic_source_scanner.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/platform/macos_directory_grants.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/sources/filesystem/local_file_monitor.dart';
import 'package:reelnest/storage/library_database.dart';

import 'support/test_directories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('reelnest/directory_access');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory sandbox, root;
  late SourceRepository repository;
  late _NativeScopes native;

  SourceRepository open() => SourceRepository(
    database: LibraryDatabase(
      NativeDatabase(File(p.join(sandbox.path, 'library.sqlite'))),
    ),
    adapters: {MediaSourceKind.localFolder: _ScopedFiles(native)},
    directoryGrants: MacosDirectoryGrants(support: () async => sandbox),
  );

  Future<MediaSource> add(Directory folder) => repository.add(
    kind: MediaSourceKind.localFolder,
    name: p.basename(folder.path),
    location: folder.path,
    minimumFileSize: 0,
  );

  Future<void> reopen() async {
    await repository.close();
    expect(native.active, isEmpty);
    repository = open();
  }

  Future<List<File>> bookmarks() async => (await Directory(
    p.join(sandbox.path, 'DirectoryBookmarks'),
  ).list().toList()).whereType<File>().toList();

  setUp(() async {
    sandbox = await testTempRoot.createTemp('reelnest-directory-grant-');
    root = await Directory(p.join(sandbox.path, '媒体 库')).create();
    native = _NativeScopes();
    messenger.setMockMethodCallHandler(channel, native.handle);
    repository = open();
  });
  tearDown(() async {
    await repository.close();
    messenger.setMockMethodCallHandler(channel, null);
    expect(native.active, isEmpty);
    expect(native.releases, native.acquisitions);
    await sandbox.delete(recursive: true);
  });

  test(
    'cold video, music and monitoring acquire a single scope before probing',
    () async {
      final file = await File(p.join(root.path, 'Film.mkv'))
          .writeAsString('fixture');
      final song = await File(p.join(root.path, 'Song.mp3'))
          .writeAsString('fixture');
      final source = await add(root);
      final movieId = (sourceId: source.id, localId: 'Film.mkv');
      final musicId = (sourceId: source.id, localId: 'Song.mp3');
      expect((await repository.scan(source.id)).importedItems, 2);
      await reopen();
      await repository.database.transaction(() async {
        await repository.inventory();
        await repository.source(source.id);
        expect(native.restores, 0);
      });
      native.refresh = true;
      expect(
        await resolveIndexedVideoPath(repository, source, movieId),
        file.path,
      );
      expect(await (await bookmarks()).single.readAsBytes(), [2]);
      await Future.wait(List.generate(6, (_) => repository.sources()));
      expect(native.restores, 1);
      await reopen();
      final library = MusicRepository(repository);
      try {
        expect((await library.playableTrack(musicId))?.path, song.path);
      } finally {
        await library.close();
      }
      expect(native.restores, 2);
      await reopen();
      final watcher = _Watch();
      final scanner = AutomaticSourceScanner(
        sources: () => repository.sources(includeCounts: false),
        isReachable: repository.isReachable,
        schedule: (id, {paths}) async {},
        isBusy: () => false,
        changes: repository.changes,
        configurationRevision: () => repository.configurationRevision,
        onError: (error, stack) => fail('$error'),
        watch: (source, _) async {
          expect(native.active.values, contains(source.location));
          watcher.isActive = true;
          return watcher;
        },
      );
      try {
        await scanner.setInterval(AutomaticScanInterval.hourly);
        expect(watcher.isActive, isTrue);
        expect(native.restores, 3);
      } finally {
        await scanner.dispose();
      }
    },
  );

  test(
    'missing grant keeps the index offline until the same root is reauthorized',
    () async {
      final file = await File(p.join(root.path, 'Film.mkv'))
          .writeAsString('fixture');
      final source = await add(root);
      await repository.scan(source.id);
      await file.delete();
      final snapshot =
          await LocalHealthEvaluator(
            paths: p.context,
            exists: (path) async =>
                await FileSystemEntity.type(path) !=
                FileSystemEntityType.notFound,
            sourceAvailable: repository.isSafeDirectory,
          ).evaluate(
            await repository.inventory(),
            cancellation: ScanCancellation(),
          );
      expect(snapshot.safeMissing, hasLength(1));
      await reopen();
      await (await bookmarks()).single.delete();
      expect(await repository.isReachable(source), isFalse);
      await expectLater(
        repository.scan(source.id),
        throwsA(isA<SourceFailure>()),
      );
      final cleanup = await MissingIndexCleanup(repository)
          .remove(snapshot, snapshot.safeMissing);
      expect(cleanup.removed, 0);
      expect((await repository.browse(source.id)).total, 1);
      await repository.relocate(source.id, root.path);
      final renewed = await repository.source(source.id);
      expect(renewed.accessIdentity, isNot(source.accessIdentity));
      expect(await repository.isReachable(renewed), isTrue);
      expect((await repository.browse(source.id)).total, 1);
    },
  );

  test(
    'a replaced mount cannot grant access to a still readable video path',
    () async {
      await File(p.join(root.path, 'Film.mkv')).writeAsString('fixture');
      final source = await add(root);
      await repository.scan(source.id);
      final id = (sourceId: source.id, localId: 'Film.mkv');
      native.identity = 'macos:another-volume:1';
      await expectLater(
        resolveIndexedVideoPath(repository, source, id),
        throwsA(isA<SourceFailure>()),
      );
      expect(native.active, isEmpty);
      await reopen();
      expect(await repository.isSafeDirectory(source), isFalse);
      expect(native.active, isEmpty);
      await expectLater(
        repository.scan(source.id),
        throwsA(isA<SourceFailure>()),
      );
      expect((await repository.browse(source.id)).total, 1);
      expect(await bookmarks(), hasLength(1));
      native.identity = 'macos:volume:1';
      expect(await repository.isReachable(source), isTrue);
    },
  );

  test(
    'SQLite rollback and duplicate adds discard only their own new scopes',
    () async {
      final source = await add(root);
      final original = (await bookmarks()).single.path;
      await expectLater(add(root), throwsA(isA<SourceFailure>()));
      await repository.database.customStatement(
        "CREATE TEMP TRIGGER fail_relocation BEFORE UPDATE ON sources BEGIN SELECT RAISE(ABORT, 'test rollback'); END",
      );
      await expectLater(
        repository.relocate(source.id, root.path),
        throwsA(isA<Exception>()),
      );
      expect((await bookmarks()).single.path, original);
      expect(native.active, hasLength(1));
      await reopen();
      expect(await repository.isReachable(source), isTrue);
      final other = await Directory(p.join(sandbox.path, 'other')).create();
      await repository.relocate(source.id, other.path);
      expect((await bookmarks()).single.path, isNot(original));
      expect(await repository.isReachable(source), isFalse);
      expect(native.active.values.single, other.path);
      await repository.remove(source.id);
      expect(await bookmarks(), isEmpty);
      expect(native.active, isEmpty);
    },
  );

  test('a pending relocation cannot resurrect a deleted source', () async {
    final source = await add(root);
    final started = Completer<void>();
    final resume = Completer<void>();
    native.beforeCreate = () async {
      started.complete();
      await resume.future;
    };
    final relocation = expectLater(
      repository.relocate(source.id, root.path),
      throwsA(isA<SourceFailure>()),
    );
    await started.future;
    final removal = repository.remove(source.id);
    try {
      for (var attempt = 0; attempt < 100; attempt++) {
        if ((await repository.sources()).isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(await repository.sources(), isEmpty);
    } finally {
      resume.complete();
    }
    await Future.wait([relocation, removal]);
    expect(await bookmarks(), isEmpty);
    expect(native.active, isEmpty);
  });
}

class _NativeScopes {
  final active = <String, String>{};
  int acquisitions = 0, releases = 0, restores = 0;
  bool refresh = false;
  String identity = 'macos:volume:1';
  Future<void> Function()? beforeCreate;

  Future<Object?> handle(MethodCall call) async {
    final arguments = call.arguments as Map;
    switch (call.method) {
      case 'release':
        expect(active.remove(arguments['token']), isNotNull);
        releases++;
        return null;
      case 'identity':
        return active.containsValue(arguments['path']) ? identity : null;
      case 'create':
      case 'restore':
        final data = arguments['bookmark'] as Uint8List?;
        if (call.method == 'restore') {
          restores++;
          expect(arguments['expectedIdentity'], startsWith('macos:'));
          expect(data, isNotNull);
        } else {
          await beforeCreate?.call();
        }
        final token = 'token-${++acquisitions}';
        active[token] = arguments['path'] as String;
        return {
          'token': token,
          'identity': identity,
          'bookmark': Uint8List.fromList([refresh ? 2 : 1]),
        };
      default:
        throw MissingPluginException();
    }
  }
}

class _ScopedFiles extends FileSourceAdapter {
  _ScopedFiles(this.native);
  final _NativeScopes native;

  @override
  Future<bool> isReachable(String location) async =>
      native.active.containsValue(location) &&
      await super.isReachable(location);
}

class _Watch implements FileChangeMonitor {
  @override
  bool isActive = false;
  @override
  Future<void> close() async => isActive = false;
}
