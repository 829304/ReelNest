import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/smb_location.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/domain/source_scan.dart';
import 'package:reelnest/features/sources/data/network_device_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/platform/windows_smb_connection.dart';
import 'package:reelnest/sources/source_adapter.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';

void main() {
  test(
    'Win32 opens a directory handle and returns a repeatable file identity',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('reelnest-smb-id-');
      try {
        final first = await Directory.fromUri(sandbox.uri.resolve('first/'))
            .create();
        final second = await Directory.fromUri(sandbox.uri.resolve('second/'))
            .create();
        final ordinaryFile = await File.fromUri(sandbox.uri.resolve('third'))
            .create();
        final key = await windowsSmbDirectoryIdentity(first.path);
        expect(key, isNotNull);
        expect(await windowsSmbDirectoryIdentity(first.path), key);
        expect(await windowsSmbDirectoryIdentity(second.path), isNot(key));
        expect(await windowsSmbDirectoryIdentity(ordinaryFile.path), isNull);
      } finally {
        await sandbox.delete(recursive: true);
      }
    },
    skip: !Platform.isWindows,
  );

  test('SMB paths resolve a share and keep the selected subtree bounded', () {
    final location = SmbLocation.parse('SMB://NAS:445/Movies/My%20Films/');
    expect(location.shareRoot, r'\\nas\Movies');
    expect(location.directory, r'\\nas\Movies\My Films');
    expect(
      location.contains(
        SmbLocation.fromDirectory(r'\\?\UNC\NAS\movies\my films\4K'),
      ),
      isTrue,
    );
    expect(
      location.contains(
        SmbLocation.fromDirectory(r'\\nas\Movies\My Films Backup'),
      ),
      isFalse,
    );
    expect(SmbLocation.parse(r'\\NAS\Movies').directory, r'\\nas\Movies');
  });

  test('rejects cross-protocol, credential-bearing and unsafe names', () {
    for (final address in [
      'smb://nas',
      'smb://user:secret@nas/Films',
      'smb://nas:1445/Films',
      'smb://nas/Films/%2e%2e',
      'smb://nas/Films/a%2fb',
      'smb://nas/Films%5cOther',
      'smb://nas/Films/a%00b',
      'smb://nas/Films?other',
      'smb://nas@SSL/Films',
      r'\\.\C:\Windows',
      'ftp://nas/Films',
      'ftps://nas/Films',
    ]) {
      expect(() => SmbLocation.parse(address), throwsA(isA<SourceFailure>()));
    }
  });

  late SourceRepository sources;
  late NetworkDeviceRepository devices;
  late _Files files;
  late Map<String, _MemoryCredentials> stores;
  late List<({String share, String? username, String? password})> connections;
  late String? identity;
  late bool reachOnConnect;
  const root = r'\\nas\Films';

  setUp(() {
    identity = 'smb-directory-one';
    reachOnConnect = true;
    files = _Files();
    connections = [];
    stores = {};
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.networkDevice: files},
      identityLookup: (_) async => files.online ? identity : null,
    );
    devices = NetworkDeviceRepository(
      sources: sources,
      connectShare: (share, {username, password}) async {
        connections.add((share: share, username: username, password: password));
        if (reachOnConnect) files.online = true;
      },
      stores: (id) => stores.putIfAbsent(id, _MemoryCredentials.new),
    );
  });

  tearDown(() => sources.close());

  test(
    'adds a distinct file source and saves auth outside the library',
    () async {
      final address = SmbLocation.parse('smb://NAS/Films');
      expect(
        await devices.connect(address, username: 'nas-user', password: ' A B '),
        root,
      );
      final source = await devices.add(
        address,
        directory: r'\\NAS\Films\Drama',
        username: 'nas-user',
        password: ' A B ',
        mediaType: SourceMediaType.homeVideo,
        options: SourceOptions(preferMetadataWriteToSource: true),
      );
      expect(source.kind, MediaSourceKind.networkDevice);
      expect(source.kind.isFileSource, isTrue);
      expect(source.location, r'\\nas\Films\Drama');
      expect(source.accessIdentity, 'smb-directory-one');
      expect(source.options.includeInMetadataFetch, isFalse);
      expect(source.options.preferMetadataWriteToSource, isFalse);
      expect(jsonDecode(stores[source.id]!.value!)['password'], ' A B ');
      final row =
          (await sources.database.customSelect('SELECT * FROM sources').get())
              .single;
      expect(row.data.values.join(' '), isNot(contains('nas-user')));
      expect(row.data.values.join(' '), isNot(contains(' A B ')));

      files.online = false;
      await devices.reconnect(source);
      expect(
        connections,
        List.filled(2, (share: root, username: 'nas-user', password: ' A B ')),
      );
      expect(await sources.isReachable(source), isTrue);
      await devices.remove(source.id);
      expect(await sources.sources(), isEmpty);
      expect(stores[source.id]!.value, isNull);
    },
  );

  test(
    'failed reconnect leaves the media index and original identity intact',
    () async {
      final address = SmbLocation.parse(root);
      await devices.connect(address);
      final source = await devices.add(address, directory: root);
      await sources.database.customStatement(
        '''INSERT INTO media (source_id, local_id, title, type, bytes, modified, identity_kind)
         VALUES (?, 'one.mp4', 'One', 'movie', 100, 0, 'file')''',
        [source.id],
      );
      files.online = false;
      reachOnConnect = false;
      await expectLater(
        devices.reconnect(source),
        throwsA(isA<SourceFailure>()),
      );
      expect(connections.last, (share: root, username: null, password: null));
      expect(await sources.isReachable(source), isFalse);

      files.online = true;
      identity = 'different-share-volume';
      await expectLater(
        devices.reconnect(source),
        throwsA(isA<SourceFailure>()),
      );
      await expectLater(sources.scan(source.id), throwsA(isA<SourceFailure>()));
      expect(
        (await sources.source(source.id)).accessIdentity,
        'smb-directory-one',
      );
      expect(
        (await sources.media((sourceId: source.id, localId: 'one.mp4'))).title,
        'One',
      );
    },
  );

  test(
    'failed index removal restores the original saved credentials',
    () async {
      final address = SmbLocation.parse(root);
      await devices.connect(address, username: 'user', password: 'password');
      final source = await devices.add(
        address,
        directory: root,
        username: 'user',
        password: 'password',
      );
      final previous = stores[source.id]!.value;
      await sources.database.customStatement("""
      CREATE TRIGGER reject_remove BEFORE DELETE ON sources
      BEGIN SELECT RAISE(ABORT, 'fixture'); END
    """);
      await expectLater(devices.remove(source.id), throwsA(isA<Exception>()));
      expect((await sources.source(source.id)).id, source.id);
      expect(stores[source.id]!.value, previous);
    },
  );

  test('rejects directories outside the opened share and clears failed add credentials', () async {
    final address = SmbLocation.parse(root);
    await devices.connect(address);
    await expectLater(
      devices.add(address, directory: r'\\nas\Other\a'),
      throwsA(isA<SourceFailure>()),
    );
    expect(stores, isEmpty);

    files.resolved = r'\\nas\Other';
    await expectLater(
      devices.add(
        address,
        directory: root,
        username: 'user',
        password: 'password',
      ),
      throwsA(isA<SourceFailure>()),
    );
    expect(await sources.sources(), isEmpty);
    expect(stores.values.single.value, isNull);
  });
}

class _Files implements SourceAdapter {
  bool online = false;
  String? resolved;

  @override
  Future<String> validateLocation(String location) async {
    if (!online) throw const SourceFailure('offline');
    return resolved ?? location;
  }

  @override
  Future<bool> isReachable(String location) async => online;

  @override
  Stream<SourceScanEvent> scan(
    MediaSource source,
    ScanCancellation cancellation,
  ) => const Stream.empty();
}

class _MemoryCredentials implements CredentialStore {
  String? value;

  @override
  Future<void> clear() async {
    value = null;
  }

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String value) async {
    this.value = value;
  }
}
