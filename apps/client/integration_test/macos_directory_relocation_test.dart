import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/transient_playback_resolver.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/platform/macos_directory_grants.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a moved directory needs a fresh grant and retains its index', (
    tester,
  ) async {
    final temp = Directory(await Directory.systemTemp.resolveSymbolicLinks());
    final sandbox = await temp.createTemp('reelnest-relocation-');
    SourceRepository open() => SourceRepository(
      database: LibraryDatabase(
        NativeDatabase(File(p.join(sandbox.path, 'library.sqlite'))),
      ),
      adapters: {
        MediaSourceKind.localFolder: FileSourceAdapter(),
        MediaSourceKind.removableDrive: FileSourceAdapter(),
      },
      directoryGrants: MacosDirectoryGrants(support: () async => sandbox),
    );
    Future<String> bookmark() async => (await Directory(
      p.join(sandbox.path, 'DirectoryBookmarks'),
    ).list().single).path;

    var repository = open();
    addTearDown(() async {
      await repository.close();
      await sandbox.delete(recursive: true);
    });
    final root = await Directory(p.join(sandbox.path, '影片')).create();
    const name = 'Film.mkv';
    await File(p.join(root.path, name)).writeAsString('fixture');
    final source = await repository.add(
      kind: MediaSourceKind.localFolder,
      name: 'Films',
      location: root.path,
      minimumFileSize: 0,
    );
    final item = (sourceId: source.id, localId: name);
    await repository.scan(source.id);
    final original = await bookmark();

    // Keep the engine alive while a removable root disappears, a different
    // directory occupies its path, then the original root returns.
    final drive = await Directory(p.join(sandbox.path, '移动盘')).create();
    await File(p.join(drive.path, name)).writeAsString('original');
    final removable = await repository.add(
      kind: MediaSourceKind.removableDrive,
      name: 'Drive',
      location: drive.path,
      minimumFileSize: 0,
    );
    final movie = (sourceId: removable.id, localId: name);
    await repository.scan(removable.id);
    final offline = await drive.rename(p.join(sandbox.path, 'offline'));
    expect(await repository.isReachable(removable), isFalse);
    await drive.create();
    await File(p.join(drive.path, name)).writeAsString('replacement');
    await expectLater(
      repository.scan(removable.id),
      throwsA(isA<SourceFailure>()),
    );
    await expectLater(
      resolveIndexedVideoPath(repository, removable, movie),
      throwsA(isA<SourceFailure>()),
    );
    expect((await repository.browse(removable.id)).total, 1);
    await drive.rename(p.join(sandbox.path, 'other'));
    await offline.rename(drive.path);
    expect(await repository.isReachable(removable), isTrue);
    expect(
      await resolveIndexedVideoPath(repository, removable, movie),
      p.join(drive.path, name),
    );
    await repository.remove(removable.id);
    await repository.close();

    final moved = await root.rename(p.join(sandbox.path, '新 目录'));
    repository = open();
    expect(await repository.isReachable(source), isFalse);
    await expectLater(
      repository.scan(source.id),
      throwsA(isA<SourceFailure>()),
    );
    expect((await repository.browse(source.id)).total, 1);
    expect(await bookmark(), original);
    await repository.close();

    // A different, readable folder at the old path must not erase the library.
    await root.create();
    repository = open();
    expect(await repository.isReachable(source), isFalse);
    await expectLater(
      repository.scan(source.id),
      throwsA(isA<SourceFailure>()),
    );
    expect((await repository.browse(source.id)).total, 1);
    expect(await bookmark(), original);

    // A same-name file on the replacement must never play for the old item.
    await File(p.join(root.path, name)).writeAsString('different file');
    await expectLater(
      resolveIndexedVideoPath(repository, source, item),
      throwsA(isA<SourceFailure>()),
    );
    await repository.relocate(source.id, moved.path);
    expect(await bookmark(), isNot(original));
    expect(await File(original).exists(), isFalse);
    await repository.close();

    repository = open();
    final restored = await repository.source(source.id);
    expect(restored.location, moved.path);
    expect(restored.accessIdentity, isNot(source.accessIdentity));
    expect(await repository.isReachable(restored), isTrue);
    expect((await repository.browse(source.id)).total, 1);
    await repository.scan(source.id);
    expect((await repository.browse(source.id)).total, 1);
    expect(
      await resolveIndexedVideoPath(repository, restored, item),
      p.join(moved.path, name),
    );
  }, skip: !Platform.isMacOS);
}
