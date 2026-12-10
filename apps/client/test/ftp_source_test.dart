import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:reelnest/domain/ftp_location.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/metadata/data/video_nfo_writer.dart';
import 'package:reelnest/features/metadata/domain/nfo_metadata_update.dart';
import 'package:reelnest/features/music/data/music_repository.dart';
import 'package:reelnest/features/music/data/music_tag_writer.dart';
import 'package:reelnest/sources/ftp/ftp_file_editor.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/data/ftp_source_repository.dart'
    show loadFtpCredentials;
import 'package:reelnest/sources/ftp/ftp_client.dart';
import 'package:reelnest/sources/ftp/ftp_playback_proxy.dart';
import 'package:reelnest/sources/ftp/ftp_source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/features/playback/application/external_playback_service.dart';
import 'package:reelnest/features/playback/application/quick_preview_provider.dart';
import 'package:reelnest/features/playback/data/external_player_settings_repository.dart';
import 'package:reelnest/features/playback/domain/external_player_settings.dart';
import 'package:reelnest/features/sources/application/ftp_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/platform/external_player_gateway.dart';

import 'support/fake_video_engine.dart';
import 'support/smoke_fixtures.dart' show MemoryCredentialStore;

void main() {
  const tlsFixture = String.fromEnvironment('REELNEST_FTP_TLS_FIXTURE');
  const secureAddress = String.fromEnvironment('REELNEST_FTP_TLS_ADDRESS');
  test(
    'FTPS verifies certificates and reads a protected data channel',
    () async {
      final root = FtpLocation.parse(secureAddress);
      final credentials = FtpCredentials(
        username: 'fixture',
        password: 'test:pass',
      );
      await expectLater(
        const FtpClient().list(root, credentials),
        throwsA(isA<SourceFailure>()),
      );
      final verified = FtpClient(
        certificateAuthorityFile: '$tlsFixture/ftp.pem',
      );
      final files = await verified.list(root, credentials);
      expect(files.first.name, '片子 演示.MP4');
      final file = root.child(files.first.name, directory: false);
      final bytes = await verified
          .read(file, credentials, offset: 5, end: 12)
          .expand((block) => block)
          .toList();
      expect(bytes, _FtpFixture.payload.sublist(5, 13));
    },
    skip: !Platform.isWindows || tlsFixture.isEmpty || secureAddress.isEmpty,
  );

  test(
    'FTP locations preserve case and cannot embed credentials or separators',
    () {
      final root = FtpLocation.parse('ftps://NAS.local:21/Media%20Files/');
      expect(root.uri.toString(), 'ftps://nas.local:21/Media%20Files/');
      expect(root.explicitTls, isTrue);
      expect(root.file('Show/测试.MKV').uri.pathSegments, [
        'Media Files',
        'Show',
        '测试.MKV',
      ]);
      expect(() => root.file('../Other.mp4'), throwsA(isA<SourceFailure>()));
      expect(
        () => FtpLocation.parse('ftp://name:pass@host/Movies'),
        throwsA(isA<SourceFailure>()),
      );
      expect(
        () => FtpLocation.parse('ftp://host/a%2Fb/'),
        throwsA(isA<SourceFailure>()),
      );
    },
  );

  test('MLSD preserves spaces, ignores directory aliases, and rejects corrupt results', () {
    final entries = FtpClient.parseDirectory(
      'type=cdir; .\r\n'
      'type=OS.unix=slink; outside\r\n'
      'type=dir; Shows\r\n'
      'type=file;size=42;modify=20260102030405.000; 中文 视频.MP4\r\n',
    );
    expect(entries.map((entry) => entry.name), ['Shows', '中文 视频.MP4']);
    expect(entries.last.bytes, 42);
    expect(entries.last.modified, DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(
      () => FtpClient.parseDirectory('type=file; bad.mp4'),
      throwsA(isA<SourceFailure>()),
    );
  });

  test('Windows curl scans an FTP folder, preserves index on error and seeks through the proxy', () async {
    final server = await _FtpFixture.start();
    addTearDown(server.close);
    const client = FtpClient();
    final credentials = FtpCredentials(
      username: 'fixture',
      password: 'test:pass',
    );
    final repository = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {
        MediaSourceKind.ftp: FtpSourceAdapter(client, (_) async => credentials),
      },
    );
    addTearDown(repository.close);
    final source = await repository.add(
      kind: MediaSourceKind.ftp,
      name: 'Fixture FTP',
      location: server.address,
      minimumFileSize: 0,
    );
    expect(await repository.isReachable(source), isTrue);
    final report = await repository.scan(source.id);
    expect(report.importedItems, 1);
    final rows = await repository.indexedSource(source.id);
    expect(rows.single.identity.localId, '片子 演示.MP4');
    expect(rows.single.bytes, _FtpFixture.payload.length);
    server.refuseListing = true;
    await expectLater(
      repository.scan(source.id),
      throwsA(isA<SourceFailure>()),
    );
    expect(
      (await repository.indexedSource(source.id)).single.identity,
      rows.single.identity,
    );

    final proxy = await FtpPlaybackProxy.open(
      FtpLocation.parse(source.location).file(rows.single.identity.localId),
      credentials,
      rows.single.bytes,
      client: client,
    );
    addTearDown(proxy.close);
    final http = HttpClient();
    addTearDown(() => http.close(force: true));
    final request = await http.getUrl(proxy.uri);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=5-12');
    final response = await request.close();
    expect(response.statusCode, HttpStatus.partialContent);
    expect(
      response.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 5-12/64',
    );
    expect(
      await response.expand((bytes) => bytes).toList(),
      _FtpFixture.payload.sublist(5, 13),
    );
    expect(proxy.uri.userInfo, isEmpty);
    expect(server.commands, contains('REST 5'));
    expect(server.commands, contains('PASS test:pass'));
    final wrong = await (await http.getUrl(proxy.uri.replace(path: '/wrong')))
        .close();
    expect(wrong.statusCode, HttpStatus.notFound);
    await wrong.drain<void>();
  }, skip: !Platform.isWindows);

  for (final secure in [false, true]) {
    final protocol = secure ? 'FTPS' : 'FTP';
    test(
      '$protocol preview and external open use separate credential-free proxy lifetimes',
      () async {
        final server = secure ? null : await _FtpFixture.start();
        if (server != null) addTearDown(server.close);
        final client = secure
            ? FtpClient(certificateAuthorityFile: '$tlsFixture/ftp.pem')
            : const FtpClient();
        final stores = <String, MemoryCredentialStore>{};
        MemoryCredentialStore store(String key) =>
            stores.putIfAbsent(key, MemoryCredentialStore.new);
        final sources = SourceRepository(
          database: LibraryDatabase(NativeDatabase.memory()),
          adapters: {
            MediaSourceKind.ftp: FtpSourceAdapter(
              client,
              (source) => loadFtpCredentials(source, stores: store),
            ),
          },
        );
        addTearDown(sources.close);
        final ftp = FtpSourceRepository(sources, client, stores: store);
        final source = await ftp.add(
          server?.address ?? secureAddress,
          username: 'fixture',
          password: 'test:pass',
        );
        await sources.updateSettings(source.id, minimumFileSize: 0);
        await sources.scan(source.id);
        final item = (await sources.indexedSource(source.id)).single;
        final engine = FakeVideoEngine();
        final container = ProviderContainer(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(sources),
            ftpSourceRepositoryProvider.overrideWithValue(ftp),
            quickPreviewEngineProvider.overrideWithValue(() => engine),
          ],
        );
        addTearDown(container.dispose);
        final subscription = container.listen(
          quickPreviewProvider(item.identity),
          (_, _) {},
        );
        final preview = subscription.read();
        await preview.ready;
        expect(preview.error, isNull);
        expect(engine.clock.volume, 0);
        final previewUri = Uri.parse(engine.openedPath!);

        final gateway = _FtpExternalGateway();
        final external = ExternalPlaybackService(
          sources: sources,
          settings: ExternalPlayerSettingsRepository(sources.database),
          gateway: gateway,
          openFtp: ftp.openPlayback,
        );
        addTearDown(external.dispose);
        await external.openLibrary(item.identity);
        final externalUri = gateway.launched.single;
        expect(externalUri, isNot(previewUri));
        await external.openLibrary(item.identity);
        expect(gateway.launched, [externalUri, externalUri]);
        expect(external.retainedResources, 1);

        final http = HttpClient();
        addTearDown(() => http.close(force: true));
        Future<void> readRange(Uri uri) async {
          expect(uri.host, InternetAddress.loopbackIPv4.address);
          expect(uri.userInfo, isEmpty);
          expect(uri.toString(), isNot(contains('test:pass')));
          final request = await http.getUrl(uri);
          request.headers.set(HttpHeaders.rangeHeader, 'bytes=5-12');
          final response = await request.close();
          expect(response.statusCode, HttpStatus.partialContent);
          expect(
            await response.expand((block) => block).toList(),
            _FtpFixture.payload.sublist(5, 13),
          );
        }

        await readRange(previewUri);
        await preview.close();
        await expectLater(
          Socket.connect(
            previewUri.host,
            previewUri.port,
          ).then((s) => s.destroy()),
          throwsA(isA<SocketException>()),
        );
        await readRange(externalUri);
        await external.dispose();
        await expectLater(
          Socket.connect(
            externalUri.host,
            externalUri.port,
          ).then((s) => s.destroy()),
          throwsA(isA<SocketException>()),
        );
        subscription.close();
      },
      skip:
          !Platform.isWindows ||
          secure && (tlsFixture.isEmpty || secureAddress.isEmpty),
    );
  }

  test('FTP publishes a verified edit and preserves files on refusal or external change', () async {
    final server = await _FtpFixture.start();
    addTearDown(server.close);
    final folder = await Directory.systemTemp.createTemp('reelnest-ftp-edit-');
    addTearDown(folder.delete);
    final editor = FtpFileEditor(temporary: () async => folder);
    final root = FtpLocation.parse(server.address);
    final file = root.file('影片.nfo');
    final creds = FtpCredentials(username: 'fixture', password: 'test:pass');
    Future<bool> write(
      String text, {
      bool mustExist = true,
      void Function()? beforeCommit,
    }) => editor.edit(
      file,
      creds,
      maximumBytes: 4096,
      mustExist: mustExist,
      cancellation: ScanCancellation(),
      validate: () async {},
      prepare: (temporary) async {
        await temporary.writeAsString(text);
        beforeCommit?.call();
        return (result: true, publish: true);
      },
    );
    expect(await write('<movie>first</movie>', mustExist: false), isTrue);
    expect(utf8.decode(server.files[file.name]!), '<movie>first</movie>');
    expect(
      server.commands.any((command) => command.startsWith('RNTO ')),
      isTrue,
    );

    server.refuseRename = true;
    await expectLater(
      write('<movie>rejected</movie>'),
      throwsA(isA<SourceFailure>()),
    );
    expect(utf8.decode(server.files[file.name]!), '<movie>first</movie>');
    server.refuseRename = false;
    await expectLater(
      write(
        '<movie>new</movie>',
        beforeCommit: () {
          server.files[file.name] = utf8.encode('<movie>other</movie>');
        },
      ),
      throwsA(isA<SourceFailure>()),
    );
    expect(utf8.decode(server.files[file.name]!), '<movie>other</movie>');
    expect(
      server.files.keys.where(
        (name) => name.startsWith('.reelnest-ftp-upload-'),
      ),
      isEmpty,
    );
  }, skip: !Platform.isWindows);

  test(
    'FTP NFO write merges metadata and preserves existing custom XML',
    () async {
      final server = await _FtpFixture.start();
      addTearDown(server.close);
      final folder = await Directory.systemTemp.createTemp('reelnest-ftp-nfo-');
      addTearDown(folder.delete);
      final file = FtpLocation.parse(server.address).file('影片.nfo');
      server.files[file.name] = utf8.encode(
        '<movie><title>Existing</title><tag>library custom tag</tag></movie>',
      );
      final cancellation = ScanCancellation();
      final result = await FtpFileEditor(temporary: () async => folder).edit(
        file,
        FtpCredentials(username: 'fixture', password: 'test:pass'),
        maximumBytes: VideoNfoWriter.maximumBytes,
        mustExist: false,
        cancellation: cancellation,
        validate: () async {},
        prepare: (local) async {
          final result = await VideoNfoWriter().write(
            root: local.parent.path,
            target: local.path,
            rootTag: 'movie',
            fallbackTitle: 'File name',
            update: const NfoMetadataUpdate(title: 'Updated', year: 2025),
            cancellation: cancellation,
            validate: () async {},
          );
          return (result: result, publish: result.written);
        },
      );
      expect(result.written, isTrue, reason: result.warning);
      final text = utf8.decode(server.files[file.name]!);
      expect(text, contains('<title>Updated</title>'));
      expect(text, contains('<year>2025</year>'));
      expect(text, contains('<tag>library custom tag</tag>'));
    },
    skip: !Platform.isWindows,
  );

  const mpv = String.fromEnvironment('REELNEST_MPV_PATH');
  const ffmpeg = String.fromEnvironment('REELNEST_FFMPEG_PATH');
  test('FTP scans music, keeps source-scoped history and safely writes a real FLAC', () async {
    final temp = await Directory.systemTemp.createTemp('reelnest-ftp-audio-');
    final audio = File('${temp.path}/input.flac');
    addTearDown(() async {
      if (await audio.exists()) await audio.delete();
      await temp.delete();
    });
    final created = await Process.run(ffmpeg, [
      '-nostdin',
      '-v',
      'error',
      '-f',
      'lavfi',
      '-i',
      'sine=d=0.6',
      '-c:a',
      'flac',
      '-metadata',
      'title=Fixture song',
      '-metadata',
      'artist=Fixture artist',
      '-metadata',
      'album=Fixture album',
      audio.path,
    ]);
    expect(created.exitCode, 0, reason: created.stderr.toString());
    final original = await audio.readAsBytes();
    const filename = '01 曲目.flac';
    final server = await _FtpFixture.start(
      initial: {filename: original, '01 曲目.lrc': utf8.encode('[00:00.00]测试歌词')},
    );
    addTearDown(server.close);
    const client = FtpClient();
    final credentials = FtpCredentials(
      username: 'fixture',
      password: 'test:pass',
    );
    final sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {
        MediaSourceKind.ftp: FtpSourceAdapter(client, (_) async => credentials),
      },
    );
    addTearDown(sources.close);
    final music = MusicRepository(
      sources,
      tagWriter: MusicTagWriter(executable: ffmpeg),
      ftpCredentials: (_) async => credentials,
      ftpEditor: FtpFileEditor(temporary: () async => temp),
    );
    addTearDown(music.close);
    final source = await sources.add(
      kind: MediaSourceKind.ftp,
      name: 'FTP audio',
      location: server.address,
      mediaType: SourceMediaType.music,
      minimumFileSize: 0,
    );
    expect((await sources.scan(source.id)).importedItems, 1);
    await music.refreshTags(1);
    final track = (await music.load()).tracks.single;
    expect(track.networkFile, isTrue);
    expect(track.title, 'Fixture song');
    expect(track.album, 'Fixture album');
    expect(track.artist, 'Fixture artist');
    expect(await music.lyrics(track), '[00:00.00]测试歌词');

    final asset = (await music.playableTrack(track.identity))!;
    addTearDown(asset.ftp!.close);
    expect(Uri.parse(asset.path).host, '127.0.0.1');
    await music.recordStarted(track.identity);
    expect((await music.load()).recent.single.identity, track.identity);
    await music.applyTags(track, {'title': 'Index edit'});
    expect(server.files[filename], original);
    final result = await music.applyTags(track, {
      'title': 'FTP 写回',
    }, writeFileTags: true);
    expect(result.didWriteFile, isTrue);
    expect((await music.load()).tracks.single.title, 'FTP 写回');
    expect(server.files[filename], isNot(original));
    await audio.writeAsBytes(server.files[filename]!);
    final info = await Process.run(ffmpeg, [
      '-nostdin',
      '-v',
      'error',
      '-i',
      audio.path,
      '-f',
      'ffmetadata',
      '-',
    ], stdoutEncoding: utf8);
    expect(info.exitCode, 0);
    expect(info.stdout, contains('FTP 写回'));
  }, skip: !Platform.isWindows || ffmpeg.isEmpty);

  test('native mpv opens and seeks an indexed FTP video through the proxy', () async {
    final directory = await Directory.systemTemp.createTemp(
      'reelnest-ftp-media-',
    );
    final sample = File('${directory.path}/fixture.mp4');
    addTearDown(() async {
      if (await sample.exists()) await sample.delete();
      await directory.delete();
    });
    final generated = await Process.run(ffmpeg, [
      '-nostdin',
      '-v',
      'error',
      '-f',
      'lavfi',
      '-i',
      'testsrc2=size=160x96:rate=24',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=880:sample_rate=48000',
      '-t',
      '4',
      '-c:v',
      'mpeg4',
      '-c:a',
      'aac',
      sample.path,
    ]);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());
    final media = await sample.readAsBytes();
    final server = await _FtpFixture.start(content: media);
    addTearDown(server.close);
    final proxy = await FtpPlaybackProxy.open(
      FtpLocation.parse(server.address).file('片子 演示.MP4'),
      FtpCredentials(username: 'fixture', password: 'test:pass'),
      media.length,
    );
    addTearDown(proxy.close);
    final http = HttpClient();
    addTearDown(() => http.close(force: true));
    final response = await (await http.getUrl(proxy.uri)).close();
    expect(await response.expand((block) => block).toList(), media);
    MediaKit.ensureInitialized(libmpv: mpv);
    final player = Player(
      configuration: const PlayerConfiguration(
        vo: 'null',
        logLevel: MPVLogLevel.debug,
      ),
    );
    addTearDown(player.dispose);
    final events = <String>[];
    final logging = player.stream.log.listen(
      (line) => events.add(line.toString()),
    );
    addTearDown(logging.cancel);
    final duration = player.stream.duration.firstWhere(
      (time) => time.inMilliseconds > 3500,
    );
    await (player.platform as NativePlayer).setProperty('ao', 'null');
    await player.open(Media(proxy.uri.toString()), play: false);
    await duration.timeout(
      const Duration(seconds: 10),
      onTimeout: () => fail(
        'No decoded duration: ${player.state.duration}; ${server.commands.map((s) => s.split(' ').first).toList()}',
      ),
    );
    final started = player.stream.position.firstWhere(
      (time) => time.inMilliseconds >= 150,
    );
    await player.play();
    await started.timeout(
      const Duration(seconds: 10),
      onTimeout: () => fail(
        'No playback: ${player.state.position}, buffering ${player.state.buffering}; ${server.commands.map((s) => s.split(' ').first).toList()}; ${events.reversed.take(24).toList()}',
      ),
    );
    await player.seek(const Duration(seconds: 2));
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (player.state.position.inMilliseconds < 1900 &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    expect(player.state.position.inMilliseconds, greaterThanOrEqualTo(1900));
  }, skip: !Platform.isWindows || mpv.isEmpty || ffmpeg.isEmpty);
}

class _FtpExternalGateway implements ExternalPlayerGateway {
  final launched = <Uri>[];
  final path = p.join(r'C:\players', 'vlc.exe');

  @override
  Future<List<ExternalPlayerApplication>> availablePlayers({
    String? customPath,
  }) async => [ExternalPlayerApplication(name: 'VLC', path: path)];

  @override
  Future<void> validateApplication(String path) async =>
      expect(path, this.path);

  @override
  Future<void> launch(String location, {String? applicationPath}) async {
    expect(applicationPath, path);
    launched.add(Uri.parse(location));
  }
}

class _FtpFixture {
  _FtpFixture(this._control, this.files);
  final ServerSocket _control;
  final Map<String, List<int>> files;
  final commands = <String>[];
  final _connections = <Socket>{};
  bool refuseListing = false;
  bool refuseRename = false;

  static final payload = List.generate(64, (index) => index);
  static Future<_FtpFixture> start({
    List<int>? content,
    Map<String, List<int>>? initial,
  }) async {
    final fixture = _FtpFixture(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
      {
        ...initial ?? {'片子 演示.MP4': content ?? payload, '.hidden.mp4': payload},
      },
    );
    fixture._control.listen((socket) {
      fixture._connections.add(socket);
      unawaited(fixture._serve(socket));
    });
    return fixture;
  }

  String get address => 'ftp://127.0.0.1:${_control.port}/Movies/';

  Future<void> _serve(Socket socket) async {
    ServerSocket? passive;
    Future<Socket>? pending;
    var offset = 0;
    String? renameFrom;
    void reply(String text) => socket.add(utf8.encode('$text\r\n'));
    try {
      reply('220 ready');
      await for (final command
          in socket
              .cast<List<int>>()
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        commands.add(command);
        final verb = command.split(' ').first;
        final name = command.length == verb.length
            ? ''
            : command.substring(verb.length + 1).split('/').last;
        switch (verb) {
          case 'USER':
            reply('331 password');
          case 'PASS':
            reply('230 logged in');
          case 'PWD':
            reply('257 "/"');
          case 'CWD':
            reply('250 changed');
          case 'TYPE':
            reply('200 type set');
          case 'EPSV':
          case 'PASV':
            await passive?.close();
            final next = await ServerSocket.bind(
              InternetAddress.loopbackIPv4,
              0,
            );
            passive = next;
            pending = next.first;
            final port = next.port;
            if (verb == 'EPSV') {
              reply('229 Entering Extended Passive Mode (|||$port|)');
            } else {
              final high = port ~/ 256, low = port % 256;
              reply('227 Entering Passive Mode (127,0,0,1,$high,$low)');
            }
          case 'SIZE':
            final bytes = files[name];
            reply(bytes == null ? '550 unavailable' : '213 ${bytes.length}');
          case 'RNFR':
            renameFrom = files.containsKey(name) ? name : null;
            reply(renameFrom == null ? '550 absent' : '350 rename target');
          case 'RNTO':
            if (refuseRename || renameFrom == null) {
              reply('550 replacement refused');
            } else {
              files[name] = files.remove(renameFrom)!;
              reply('250 complete');
            }
          case 'DELE':
            reply(files.remove(name) == null ? '550 absent' : '250 removed');
          case 'REST':
            offset = int.parse(command.substring(5));
            reply('350 resumed');
          case 'STOR':
            reply('150 opening data');
            final child = await pending!;
            files[name] = await child.expand((block) => block).toList();
            await child.close();
            reply('226 stored');
          case 'MLSD':
          case 'RETR':
            if (verb == 'RETR' && !files.containsKey(name)) {
              reply('550 unavailable');
              continue;
            }
            if (verb == 'MLSD' && refuseListing) {
              reply('550 permission denied');
              continue;
            }
            reply('150 opening data');
            final child = await pending!;
            if (verb == 'MLSD') {
              child.add(
                utf8.encode(
                  files.entries
                      .map(
                        (entry) =>
                            'type=file;size=${entry.value.length};modify=20261204123456; ${entry.key}\r\n',
                      )
                      .join(),
                ),
              );
            } else {
              child.add(files[name]!.sublist(offset));
            }
            await child.flush();
            await child.close();
            reply('226 completed');
          case 'QUIT':
            reply('221 goodbye');
            await socket.flush();
            return;
          default:
            reply('200 ok');
        }
      }
    } on SocketException {
      // Cancellation and early consumption of a requested range can close a socket.
    } finally {
      await passive?.close();
      _connections.remove(socket);
      socket.destroy();
    }
  }

  Future<void> close() async {
    await _control.close();
    for (final socket in _connections.toList()) {
      socket.destroy();
    }
  }
}
