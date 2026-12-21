import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/api/http_observability.dart';
import 'package:reelnest/features/music/data/music_batch_lookup.dart';
import 'package:reelnest/features/music/data/music_lookup_client.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/domain/music_lookup.dart';

void main() {
  late HttpServer server;
  late Future<void> Function(HttpRequest) respond;
  late MusicLookupClient client;
  final remoteUris = <Uri>[];
  var clientsCreated = 0;
  const query = MusicLookupQuery(
    title: '  Fixture "Tune" \\ name  ',
    artist: '测试艺术家',
    album: 'Test Album',
  );

  setUp(() async {
    remoteUris.clear();
    clientsCreated = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => unawaited(respond(request)));
    client = MusicLookupClient(
      createHttpClient: () {
        clientsCreated++;
        return _FixtureHttpClient(server.port, remoteUris.add);
      },
    );
  });

  tearDown(() => server.close(force: true));

  test(
    'maps MusicBrainz recording and matching release with literal query fields',
    () async {
      respond = (request) async {
        expect(
          request.headers.value(HttpHeaders.userAgentHeader),
          contains('ReelNest/'),
        );
        expect(
          request.uri.queryParameters['query'],
          r'recording:"Fixture \"Tune\" \\ name" AND artist:"测试艺术家" AND release:"Test Album"',
        );
        await _json(request, {
          'recordings': [
            {
              'id': 'recording',
              'title': 'Fixture Tune',
              'length': 123400,
              'artist-credit': [
                {'name': 'First', 'joinphrase': ' & '},
                {
                  'artist': {'name': 'Second'},
                  'joinphrase': '',
                },
              ],
              'first-release-date': '2022-01',
              'genres': [
                {'name': 'folk', 'count': 1},
                {'name': 'rock', 'count': 5},
                {'name': 'Rock', 'count': 3},
              ],
              'releases': [
                {'title': 'Another Edition'},
                {
                  'title': 'Test Album',
                  'media': [
                    {
                      'tracks': [
                        {'number': '4'},
                      ],
                    },
                  ],
                },
              ],
            },
            {'id': 'recording', 'title': 'Duplicate'},
          ],
        });
      };

      final found = (await client.search(
        MusicLookupProvider.musicBrainz,
        query,
      )).single;
      expect(remoteUris.single.scheme, 'https');
      expect(remoteUris.single.host, 'musicbrainz.org');
      expect(remoteUris.single.path, '/ws/2/recording');
      expect(found.title, 'Fixture Tune');
      expect(found.artist, 'First & Second');
      expect(found.album, 'Test Album');
      expect(found.genre, 'rock, folk');
      expect(found.year, 2022);
      expect(found.trackNumber, 4);
      expect(found.duration, const Duration(milliseconds: 123400));
      expect(found.lyrics, isNull);
    },
  );

  test('reuses one source client across lookup requests', () async {
    respond = (request) => _json(request, {'results': []});
    await client.search(MusicLookupProvider.iTunes, query);
    await client.search(MusicLookupProvider.iTunes, query);
    expect(clientsCreated, 1);
  });

  test(
    'uses ETag conditional GET and reuses a public JSON response on 304',
    () async {
      var calls = 0;
      respond = (request) async {
        calls++;
        if (request.headers.value(HttpHeaders.ifNoneMatchHeader) == '"music"') {
          request.response.statusCode = HttpStatus.notModified;
          await request.response.close();
          return;
        }
        request.response.headers.set(HttpHeaders.etagHeader, '"music"');
        await _json(request, _iTunes);
      };
      final first = await client.search(MusicLookupProvider.iTunes, query);
      final second = await client.search(MusicLookupProvider.iTunes, query);
      expect(first.single.id, second.single.id);
      expect(calls, 2);
      final snapshot = (client as HttpTelemetryClient).httpTelemetry.snapshot();
      expect(snapshot.conditionalRequests, 1);
      expect(snapshot.notModified, 1);
    },
  );

  test(
    'maps iTunes song metadata and ignores non-song search results',
    () async {
      respond = (request) async {
        expect(
          request.uri.queryParameters.keys,
          unorderedEquals(['term', 'media', 'entity', 'limit']),
        );
        expect(request.uri.queryParameters['media'], 'music');
        expect(request.uri.queryParameters['entity'], 'song');
        expect(
          request.uri.queryParameters['term'],
          'Fixture "Tune" \\ name 测试艺术家 Test Album',
        );
        await _json(request, {
          'results': [
            {'kind': 'podcast', 'trackId': 1, 'trackName': 'Skip'},
            {
              'kind': 'song',
              'trackId': 23,
              'trackName': 'Fixture Song',
              'artistName': 'Fixture Artist',
              'collectionName': 'Album',
              'releaseDate': '2021-02-03T00:00:00Z',
              'primaryGenreName': 'Jazz',
              'trackNumber': 2,
              'trackTimeMillis': 200000,
              'artworkUrl100': 'https://unused.invalid/cover.png',
            },
          ],
        });
      };
      final found = (await client.search(
        MusicLookupProvider.iTunes,
        query,
      )).single;
      expect(remoteUris.single.host, 'itunes.apple.com');
      expect(found.id, '23');
      expect(found.genre, 'Jazz');
      expect(found.year, 2021);
      expect(found.trackNumber, 2);
      expect(found.duration, const Duration(seconds: 200));
    },
  );

  test(
    'keeps timed and plain lyrics with synchronized text preferred',
    () async {
      respond = (request) async {
        expect(request.uri.queryParameters, {
          'track_name': 'Title',
          'artist_name': 'Artist',
        });
        await _json(request, [
          {'id': 1, 'trackName': 'Instrumental', 'instrumental': true},
          {
            'id': 2,
            'trackName': 'Untimed',
            'plainLyrics': '  synthetic line  ',
          },
          {
            'id': 3,
            'trackName': 'Timed',
            'duration': 100.5,
            'plainLyrics': 'plain fixture',
            'syncedLyrics': '[00:02.50] synthetic timed line',
          },
        ]);
      };
      final matches = await client.search(
        MusicLookupProvider.lrclib,
        const MusicLookupQuery(title: 'Title', artist: 'Artist'),
      );
      expect(remoteUris.single.host, 'lrclib.net');
      expect(remoteUris.single.path, '/api/search');
      expect(matches.map((m) => m.id), ['2', '3']);
      expect(matches.first.lyrics, 'synthetic line');
      expect(matches.last.plainLyrics, 'plain fixture');
      expect(matches.last.lyrics, '[00:02.50] synthetic timed line');
      expect(matches.last.duration, const Duration(milliseconds: 100500));
    },
  );

  test(
    'batch stages checked Cover Art Archive artwork and timed lyrics',
    () async {
      respond = (request) async {
        switch (request.uri.path) {
          case '/ws/2/recording':
            await _json(request, {
              'recordings': [
                {
                  'id': 'recording',
                  'title': 'Matched song',
                  'releases': [
                    {'id': _releaseId, 'title': 'Matching album'},
                  ],
                },
              ],
            });
          case '/release/$_releaseId/front-500':
            request.response
              ..statusCode = HttpStatus.temporaryRedirect
              ..headers.set(
                HttpHeaders.locationHeader,
                'http://ia123.us.archive.org/download/cover.png',
              );
            await request.response.close();
          case '/download/cover.png':
            request.response
              ..headers.contentType = ContentType('image', 'png')
              ..add(_fixtureCover);
            await request.response.close();
          case '/api/search':
            expect(request.uri.queryParameters, {
              'track_name': 'Matched song',
              'artist_name': 'Fixture artist',
              'album_name': 'Matching album',
            });
            await _json(request, [
              {
                'id': 1,
                'trackName': 'Matched song',
                'plainLyrics': 'fixture line',
                'syncedLyrics': '[00:01.00] fixture line',
              },
            ]);
          default:
            fail('Unexpected request ${request.uri}');
        }
      };

      final match = await MusicBatchLookup(client).match(
        _track,
        provider: MusicLookupProvider.musicBrainz,
        includeLyrics: true,
      );
      expect(match?.artwork, orderedEquals(_fixtureCover));
      expect(match?.lyrics, '[00:01.00] fixture line');
      expect(match?.warnings, isEmpty);
      expect(remoteUris.map((uri) => uri.host), [
        'musicbrainz.org',
        'coverartarchive.org',
        'ia123.us.archive.org',
        'lrclib.net',
      ]);
      expect(remoteUris.every((uri) => uri.scheme == 'https'), isTrue);
      expect(remoteUris[2].hasQuery, isFalse);
    },
  );

  test(
    'batch keeps existing covers and requests lyrics only when selected',
    () async {
      respond = (request) => _json(request, _iTunes);
      final batch = MusicBatchLookup(client);
      final match = await batch.match(
        const MusicTrack(
          identity: (sourceId: 'fixture', localId: 'embedded'),
          title: 'Fixture song',
          artworkPath: 'embedded.png',
        ),
        provider: MusicLookupProvider.iTunes,
        includeLyrics: false,
      );
      expect(match?.candidate.artworkUri?.host, 'is1-ssl.mzstatic.com');
      expect(match?.candidate.artworkUri?.path, '/600x600bb.jpg');
      expect(match?.artwork, isNull);
      expect(match?.lyrics, isNull);
      expect(remoteUris.single.path, '/search');

      remoteUris.clear();
      expect(
        await batch.match(
          const MusicTrack(
            identity: (sourceId: 'fixture', localId: 'remote'),
            title: 'Remote song',
            remote: true,
          ),
          provider: MusicLookupProvider.iTunes,
          includeLyrics: true,
        ),
        isNull,
      );
      expect(remoteUris, isEmpty);
    },
  );

  test(
    'batch preserves the match when artwork or lyrics requests fail',
    () async {
      respond = (request) async {
        if (request.uri.path == '/search') {
          await _json(request, _iTunes);
        } else if (request.uri.path == '/api/search') {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          await request.response.close();
        } else {
          await _json(request, {'invalid': 'artwork'});
        }
      };

      final match = await MusicBatchLookup(client).match(
        _track,
        provider: MusicLookupProvider.iTunes,
        includeLyrics: true,
      );
      expect(match?.candidate.title, 'Matched song');
      expect(match?.artwork, isNull);
      expect(match?.lyrics, isNull);
      expect(match?.warnings, [contains('封面数据格式无效'), contains('LRCLIB 暂时繁忙')]);
    },
  );

  test(
    'artwork redirects cannot leave the provider and downloads are bounded',
    () async {
      respond = (request) async {
        request.response
          ..statusCode = HttpStatus.temporaryRedirect
          ..headers.set(
            HttpHeaders.locationHeader,
            'https://is1-ssl.mzstatic.com.invalid/secret.png',
          );
        await request.response.close();
      };
      final artworkClient = client as MusicLookupArtworkClient;
      final uri = Uri.https('is1-ssl.mzstatic.com', '/cover.png');
      await expectLater(
        artworkClient.fetchArtwork(uri),
        throwsA(
          isA<MusicLookupFailure>().having(
            (error) => error.message,
            'message',
            contains('重定向'),
          ),
        ),
      );
      expect(remoteUris, [uri]);

      respond = (request) async {
        try {
          for (var index = 0; index < 5; index++) {
            request.response.add(Uint8List(1024 * 1024));
            await request.response.flush();
          }
          await request.response.close();
        } on IOException {
          // The client may abort the stream after reaching the byte cap.
        }
      };
      await expectLater(
        artworkClient.fetchArtwork(uri),
        throwsA(
          isA<MusicLookupFailure>().having(
            (error) => error.message,
            'message',
            contains('过大'),
          ),
        ),
      );
    },
  );

  test(
    'batch cancels in-flight cover materialization without starting lyrics',
    () async {
      final reached = Completer<void>();
      final release = Completer<void>();
      respond = (request) async {
        if (request.uri.path == '/search') {
          await _json(request, _iTunes);
          return;
        }
        reached.complete();
        await release.future;
        try {
          await request.response.close();
        } on IOException {
          // The owned connection was closed by the cancelled request.
        }
      };
      final token = ScanCancellation();
      final matching = MusicBatchLookup(client).match(
        _track,
        provider: MusicLookupProvider.iTunes,
        includeLyrics: true,
        cancellation: token,
      );
      try {
        await reached.future.timeout(const Duration(seconds: 4));
        final result = expectLater(matching, throwsA(isA<ScanCancelled>()));
        token.cancel();
        await result.timeout(const Duration(seconds: 2));
        expect(remoteUris.map((uri) => uri.path), [
          '/search',
          '/600x600bb.jpg',
        ]);
      } finally {
        release.complete();
      }
    },
  );

  test(
    'does not send invalid input or forward search fields through redirects',
    () async {
      await expectLater(
        client.search(
          MusicLookupProvider.iTunes,
          const MusicLookupQuery(title: ' '),
        ),
        throwsA(isA<MusicLookupFailure>()),
      );
      expect(remoteUris, isEmpty);
      var requests = 0;
      respond = (request) async {
        requests++;
        request.response
          ..statusCode = HttpStatus.temporaryRedirect
          ..headers.set(HttpHeaders.locationHeader, '/unexpected');
        await request.response.close();
      };
      await expectLater(
        client.search(MusicLookupProvider.iTunes, query),
        throwsA(isA<MusicLookupFailure>()),
      );
      expect(requests, 1);
    },
  );

  test(
    'bounds a chunked payload and reports malformed or throttled responses',
    () async {
      respond = (request) async {
        try {
          for (var index = 0; index < 4; index++) {
            request.response.add(Uint8List(768 * 1024));
            await request.response.flush();
          }
          await request.response.close();
        } on IOException {
          // The client may abort the stream once its cap is reached.
        }
      };
      await expectLater(
        client.search(MusicLookupProvider.lrclib, query),
        throwsA(
          isA<MusicLookupFailure>().having(
            (e) => e.message,
            'message',
            contains('过大'),
          ),
        ),
      );
      respond = (request) async {
        await _json(request, {'unexpected': []});
      };
      await expectLater(
        client.search(MusicLookupProvider.lrclib, query),
        throwsA(
          isA<MusicLookupFailure>().having(
            (e) => e.message,
            'message',
            contains('格式'),
          ),
        ),
      );
      respond = (request) async {
        request.response.statusCode = HttpStatus.tooManyRequests;
        await request.response.close();
      };
      await expectLater(
        client.search(MusicLookupProvider.lrclib, query),
        throwsA(
          isA<MusicLookupFailure>().having(
            (e) => e.message,
            'message',
            contains('繁忙'),
          ),
        ),
      );
    },
  );

  test('cancels an in-flight response without persisting any result', () async {
    final reached = Completer<void>();
    final release = Completer<void>();
    respond = (request) async {
      reached.complete();
      await release.future;
      try {
        await _json(request, []);
      } on IOException {
        // Cancellation closes the owned connection.
      }
    };
    final token = ScanCancellation();
    final search = client.search(
      MusicLookupProvider.lrclib,
      query,
      cancellation: token,
    );
    try {
      await reached.future.timeout(const Duration(seconds: 4));
      final result = expectLater(search, throwsA(isA<ScanCancelled>()));
      token.cancel();
      await result.timeout(const Duration(seconds: 2));
    } finally {
      release.complete();
    }
  });

  test(
    'queues MusicBrainz requests and spaces starts at least one second apart',
    () async {
      final clock = Stopwatch()..start();
      final starts = <Duration>[];
      respond = (request) async {
        starts.add(clock.elapsed);
        await _json(request, {'recordings': []});
      };
      await Future.wait([
        client.search(MusicLookupProvider.musicBrainz, query),
        client.search(MusicLookupProvider.musicBrainz, query),
      ]);
      expect(starts, hasLength(2));
      expect(
        (starts.last - starts.first).inMilliseconds,
        greaterThanOrEqualTo(900),
      );
    },
  );
}

const _releaseId = 'f268b8bc-2768-426b-901b-c7966e76de29';
final _fixtureCover = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
const _track = MusicTrack(
  identity: (sourceId: 'fixture', localId: 'song'),
  title: 'Fixture song',
  artist: 'Fixture artist',
  album: 'Matching album',
);
const _iTunes = {
  'results': [
    {
      'kind': 'song',
      'trackId': 1,
      'trackName': 'Matched song',
      'artworkUrl100': 'https://is1-ssl.mzstatic.com/100x100bb.jpg',
    },
  ],
};

Future<void> _json(HttpRequest request, Object value) async {
  request.response
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(value));
  await request.response.close();
}

class _FixtureHttpClient implements HttpClient {
  _FixtureHttpClient(this.port, this.record);
  final int port;
  final void Function(Uri) record;
  final _client = HttpClient();

  @override
  set connectionTimeout(Duration? timeout) =>
      _client.connectionTimeout = timeout;

  @override
  Future<HttpClientRequest> getUrl(Uri uri) {
    record(uri);
    return _client.getUrl(
      uri.replace(scheme: 'http', host: '127.0.0.1', port: port),
    );
  }

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
