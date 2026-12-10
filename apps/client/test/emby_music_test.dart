import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/data/emby_music_repository.dart';
import 'package:reelnest/features/music/data/music_repository.dart';
import 'package:reelnest/features/sources/data/emby_browse_repository.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_sync_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';

import 'support/emby_server_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const mpv = String.fromEnvironment('REELNEST_MPV_PATH');
  late EmbyServerFixture server;
  late EmbyClient client;
  late SourceRepository sources;
  late EmbyConnectionRepository connections;
  late MusicRepository music;
  late EmbyMusicRepository emby;
  late MediaSource source;

  setUp(() async {
    server = EmbyServerFixture()
      ..itemPageSize = 1
      ..views = {
        'Items': [
          {'Id': 'a', 'Name': 'Selected music', 'CollectionType': 'music'},
          {'Id': 'b', 'Name': 'Excluded music', 'CollectionType': 'music'},
          {'Id': 'film', 'Name': 'Films', 'CollectionType': 'movies'},
        ],
      }
      ..catalog['a'] = [_track('2', 'A Title', 2), _track('1', 'Z Title', 1)]
      ..catalog['b'] = [_track('hidden', 'Hidden song', 1)];
    await server.start();
    client = EmbyClient(
      deviceId: 'music-test',
      http: HttpOverrides.runWithHttpOverrides(HttpClient.new, _TestHttp()),
    );
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {},
    );
    final credentials = <String, _Store>{};
    connections = EmbyConnectionRepository(
      sources: sources,
      client: Future.value(client),
      stores: (id) => credentials.putIfAbsent(id, _Store.new),
    );
    source = await connections.connect(
      server.address,
      'tester',
      'pw',
      options: SourceOptions(selectedEmbyLibraryIDs: ['a', 'film']),
    );
    music = MusicRepository(sources, connections: () => connections);
    emby = EmbyMusicRepository(
      music,
      EmbyBrowseRepository(sources, connections),
    );
  });

  tearDown(() async {
    await music.close();
    connections.dispose();
    client.close();
    await sources.close();
    await server.close();
  });

  test(
    'music favorites and clears are scoped and a new play restores history',
    () async {
      await emby.importIfNeeded(source.id, ScanCancellation());
      var snapshot = await music.loadRemote(source.id);
      final track = snapshot.recent.single;
      await music.setFavorite(track, true);
      snapshot = await music.loadRemote(source.id);
      expect(snapshot.recent.single.favorite, isTrue);
      await music.clearHistory(source.id, [track]);
      expect((await music.loadRemote(source.id)).recent, isEmpty);
      expect((await music.loadRemote(source.id)).tracks.first.favorite, isTrue);
      await music.recordStarted(track.identity, remote: true);
      final started = (await music.loadRemote(source.id)).recent.single;
      expect(started.identity, track.identity);
      expect(started.playCount, 1);
      await music.clearHistory(source.id, [started]);
      final cleared = await music.loadRemote(source.id);
      expect(cleared.recent, isEmpty);
      expect(cleared.tracks.first.playCount, 1);
    },
  );

  test('publishes the first audio page before later pages and respects selected libraries', () async {
    expect(await emby.available(source.id, ScanCancellation()), isTrue);
    final firstPublished = Completer<void>();
    final finishPage = Completer<void>();
    server.itemsHandler = (request) async {
      final query = request.uri.queryParameters;
      expect(query['ParentId'], 'a');
      expect(query['IncludeItemTypes'], 'Audio');
      final start = int.parse(query['StartIndex']!);
      if (start == 1) {
        firstPublished.complete();
        await finishPage.future;
      }
      request.response.write(
        jsonEncode({
          'Items': [server.catalog['a']![start]],
          'TotalRecordCount': 2,
        }),
      );
      await request.response.close();
    };

    final importing = emby.importIfNeeded(source.id, ScanCancellation());
    try {
      await firstPublished.future.timeout(const Duration(seconds: 5));
      expect(
        (await music.loadRemote(source.id)).tracks.single.title,
        'A Title',
      );
      expect((await sources.source(source.id)).lastScan, isNull);
    } finally {
      finishPage.complete();
      await importing;
    }
    final library = await music.loadRemote(source.id);
    expect(library.tracks.map((track) => track.title), ['A Title', 'Z Title']);
    expect(library.albums.single.tracks.map((track) => track.trackNumber), [
      1,
      2,
    ]);
    expect(library.artists.single.title, 'Fixture artist');
    expect(library.recent.single.identity.localId, '2');
    expect(library.tracks.first.remoteArtworkId, 'album-fixture');
    expect((await music.load()).tracks, isEmpty);

    server.validToken = 'expired';
    final asset = (await music.playableTrack(library.tracks.first.identity))!;
    final uri = Uri.parse(asset.path);
    expect(uri.path, '/proxy/emby/Audio/2/stream.wav');
    expect(uri.queryParameters['Static'], 'true');
    expect(uri.queryParameters['MediaSourceId'], 'media-2');
    expect(uri.queryParameters['api_key'], server.validToken);
    expect(server.loginCount, 2);

    final id = library.tracks.first.identity;
    await music.recordStarted(id, remote: true);
    expect((await music.loadRemote(source.id)).recent.first.playCount, 1);
    expect((await music.restoreQueue([id])).single.remote, isTrue);
    await connections.selectLibraries(
      source.id,
      selected: ['film'],
      all: false,
    );
    expect(await emby.available(source.id, ScanCancellation()), isFalse);
    expect((await music.loadRemote(source.id)).tracks, isEmpty);
    expect(await music.playableTrack(id), isNull);
    expect(await music.restoreQueue([id]), isEmpty);
  });

  test('complete synchronization persists audio metadata and trace mode is respected', () async {
    await connections.selectLibraries(
      source.id,
      selected: ['a'],
      all: false,
      trace: RemoteTraceSyncMode.disabled,
    );
    await EmbySyncRepository(
      sources: sources,
      connections: connections,
    ).synchronize(source.id);
    final snapshot = await music.loadRemote(source.id);
    expect(snapshot.albums.single.tracks.first.trackNumber, 1);
    expect(snapshot.recent, isEmpty);
    final requests = server.requests.length;
    await emby.importIfNeeded(source.id, ScanCancellation());
    expect(server.requests, hasLength(requests));
  });

  test(
    'fills missing song numbers without replacing a complete source snapshot',
    () async {
      await EmbySyncRepository(
        sources: sources,
        connections: connections,
      ).synchronize(source.id);
      final summary = await sources.source(source.id);
      final id = (sourceId: source.id, localId: '2');
      await music.recordStarted(id, remote: true);
      await sources.database.customStatement(
        r"UPDATE remote_media_metadata SET value=json_remove(value, '$.trackNumber') WHERE source_id=?",
        [source.id],
      );
      server.catalog['a']!.add(_track('new', 'Not in the snapshot', 3));
      await emby.importIfNeeded(source.id, ScanCancellation());
      final album = (await music.loadRemote(source.id)).albums.single.tracks;
      expect(album.map((track) => track.trackNumber), [1, 2]);
      expect(album.last.playCount, 1);
      expect((await sources.source(source.id)).lastScan, summary.lastScan);
    },
  );

  test(
    'rejects repeated audio pages and keeps the first page available',
    () async {
      server.itemsHandler = (request) async {
        request.response.write(
          jsonEncode({
            'Items': [server.catalog['a']!.first],
            'TotalRecordCount': 2,
          }),
        );
        await request.response.close();
      };
      await expectLater(
        emby.importIfNeeded(source.id, ScanCancellation()),
        throwsA(isA<SourceFailure>()),
      );
      expect(
        (await music.loadRemote(source.id)).tracks.single.identity.localId,
        '2',
      );
      expect((await sources.source(source.id)).lastScan, isNull);
    },
  );

  test(
    'Windows libmpv streams Emby audio and advances through an album',
    () async {
      MediaKit.ensureInitialized(libmpv: mpv);
      final short = _wave(1);
      final long = _wave(4);
      server.streamHandler = (request) async {
        final audio = request.uri.path.contains('/Audio/1/') ? short : long;
        final range = request.headers.value(HttpHeaders.rangeHeader);
        final start =
            int.tryParse(
              RegExp(r'bytes=(\d+)-').firstMatch(range ?? '')?.group(1) ?? '',
            ) ??
            0;
        final response = request.response;
        response.headers.contentType = ContentType('audio', 'wav');
        response.headers.set('Accept-Ranges', 'bytes');
        if (range != null) {
          response.statusCode = HttpStatus.partialContent;
          response.headers.set(
            'Content-Range',
            'bytes $start-${audio.length - 1}/${audio.length}',
          );
        }
        response.contentLength = audio.length - start;
        response.add(Uint8List.sublistView(audio, start));
        await response.close();
      };

      await emby.importIfNeeded(source.id, ScanCancellation());
      final album = (await music.loadRemote(source.id)).albums.single.tracks;
      final container = ProviderContainer(
        overrides: [musicRepositoryProvider.overrideWithValue(music)],
      );
      final player = container.read(musicPlaybackProvider.notifier);
      MusicPlaybackState read() => container.read(musicPlaybackProvider);
      try {
        await player.setVolume(0);
        await player.play(album.first, queue: album);
        expect(read().error, isNull);
        await _waitFor(
          () =>
              read().current?.identity == album.last.identity && read().playing,
        );
        await player.stop();
        await _waitFor(
          () =>
              server.requests
                  .where(
                    (request) => request.uri.path.endsWith('/Playing/Stopped'),
                  )
                  .length ==
              2,
        );
        final started = server.requests
            .where((request) => request.uri.path.endsWith('/Sessions/Playing'))
            .toList();
        expect(started.map((request) => jsonDecode(request.body)['ItemId']), [
          '1',
          '2',
        ]);
        expect(
          server.requests.where((r) => r.uri.path.contains('/Videos/')),
          isEmpty,
        );
        expect(
          (await music.loadRemote(source.id)).recent.first.identity,
          album.last.identity,
        );
      } finally {
        await player.close();
        container.dispose();
      }
    },
    skip: mpv.isEmpty ? 'Set REELNEST_MPV_PATH for native playback' : false,
  );
}

Map<String, dynamic> _track(String id, String name, int number) => {
  'Id': id,
  'Name': name,
  'Type': 'Audio',
  'Artists': ['Fixture artist'],
  'Album': 'Fixture album',
  'AlbumId': 'album-fixture',
  'AlbumPrimaryImageTag': 'cover-v1',
  'IndexNumber': number,
  'ProductionYear': 2024,
  'RunTimeTicks': 10000000,
  if (id == '2') 'UserData': {'LastPlayedDate': '2025-01-01T00:00:00Z'},
  'MediaSources': [
    {'Id': 'media-$id', 'Container': 'wav'},
  ],
};

Future<void> _waitFor(bool Function() check) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!check()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Remote music did not reach expected state.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
  }
}

Uint8List _wave(int seconds) {
  const rate = 16000;
  final size = rate * seconds * 2;
  final wave = ByteData(44 + size)
    ..setUint32(0, 0x52494646)
    ..setUint32(4, 36 + size, Endian.little)
    ..setUint32(8, 0x57415645)
    ..setUint32(12, 0x666d7420)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(36, 0x64617461)
    ..setUint32(40, size, Endian.little);
  return wave.buffer.asUint8List();
}

class _TestHttp extends HttpOverrides {}

class _Store implements CredentialStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
  @override
  Future<void> clear() async => value = null;
}
