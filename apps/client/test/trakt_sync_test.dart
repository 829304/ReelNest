import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/library/data/video_preferences_repository.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/trakt/application/trakt_providers.dart';
import 'package:reelnest/features/trakt/data/trakt_client.dart';
import 'package:reelnest/features/trakt/data/trakt_library.dart';
import 'package:reelnest/storage/credential_store.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';

void main() {
  late Directory media;
  late SourceRepository sources;
  late ProviderContainer container;
  late _Fixture fixture;
  late _Credentials secrets;
  late TraktController controller;
  late TraktLibrary library;
  late MediaIdentity movie, other, series, episode;

  setUp(() async {
    media = await Directory.systemTemp.createTemp('reelnest-trakt-test-');
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      identityLookup: (_) async => 'fixture',
    );
    final source = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Fixture',
      location: media.path,
      minimumFileSize: 0,
    );
    for (final path in [
      'Movie.2018.mp4',
      'Other.2019.mp4',
      'Show/Specials/Show.S00E01.mp4',
    ]) {
      final file = File(p.join(media.path, path));
      await file.parent.create(recursive: true);
      await file.writeAsString('fixture');
    }
    await sources.scan(source.id);
    final inventory = await sources.indexedSource(source.id);
    movie = inventory.singleWhere((item) => item.title == 'Movie').identity;
    other = inventory.singleWhere((item) => item.title == 'Other').identity;
    series = inventory.singleWhere((item) => item.isSeries).identity;
    episode = inventory.singleWhere((item) => item.type == 'episode').identity;
    for (final (id, tmdb, table) in [
      (movie, 100, 'local_movie_metadata'),
      (other, 200, 'local_movie_metadata'),
      (series, 300, 'local_series_metadata'),
    ]) {
      await sources.database.customStatement(
        'INSERT INTO $table VALUES(?,?,?)',
        [
          id.sourceId,
          id.localId,
          jsonEncode({
            'candidate': {'id': tmdb},
          }),
        ],
      );
    }
    library = TraktLibrary(sources.database);
    fixture = await _Fixture.start();
    secrets = _Credentials();
    container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        traktCredentialsProvider.overrideWithValue(secrets),
        traktClientProvider.overrideWith((ref) {
          final client = TraktClient(auth: fixture.auth, api: fixture.api);
          ref.onDispose(client.dispose);
          return client;
        }),
      ],
    );
    await container.read(traktProvider.future);
    controller = container.read(traktProvider.notifier);
  });

  tearDown(() async {
    await controller.close();
    container.dispose();
    await fixture.close();
    await sources.close();
    expect(p.isWithin(Directory.systemTemp.path, media.path), isTrue);
    await media.delete(recursive: true);
  });

  Future<void> connect() async {
    await controller.configure('fixture-client');
    await controller.connect();
    expect(container.read(traktProvider).requireValue.connected, isTrue);
  }

  test('device login, refresh, complete paginated import and three conflict resolutions', () async {
    await connect();
    expect(fixture.authRequests, [
      '/oauth/device/code',
      '/oauth/device/token',
      '/oauth/device/token',
    ]);
    expect(jsonDecode(secrets.value!)['access'], 'first-access');
    final playback = PlaybackRepository(sources.database);
    final prefs = VideoPreferencesRepository(sources);
    await playback.markWatched([episode], true, publishTrakt: false);
    expect(await controller.importState(), 4);
    expect(jsonDecode(secrets.value!)['refresh'], 'rotated-refresh');
    expect(fixture.watchlistMoviePages, [1, 2]);
    expect((await playback.read(movie)).watched, isFalse);
    final conflicts = await controller.conflicts();
    final watchedMovie = conflicts.singleWhere(
      (c) => c.identity == movie && c.field == TraktField.watched,
    );
    final watchedEpisode = conflicts.singleWhere(
      (c) => c.identity == episode && c.field == TraktField.watched,
    );
    final listOther = conflicts.singleWhere(
      (c) => c.identity == other && c.field == TraktField.watchlist,
    );
    final listShow = conflicts.singleWhere(
      (c) => c.identity == series && c.field == TraktField.watchlist,
    );

    await controller.resolve(watchedMovie, TraktResolution.useRemote);
    expect((await playback.read(movie)).watched, isTrue);
    expect(fixture.writes, isEmpty);
    await controller.resolve(watchedEpisode, TraktResolution.keepLocal);
    final payload = fixture.writes.single;
    expect(payload.path, '/sync/history');
    expect(payload.body, {
      'shows': [
        {
          'ids': {'tmdb': 300},
          'seasons': [
            {
              'number': 0,
              'episodes': [
                {'number': 1},
              ],
            },
          ],
        },
      ],
    });

    await controller.resolve(listOther, TraktResolution.ignore);
    expect((await prefs.read(other)).watchlist, isFalse);
    await controller.resolve(listShow, TraktResolution.useRemote);
    expect((await prefs.read(series)).watchlist, isTrue);
    expect(await controller.conflicts(), isEmpty);
    expect(await controller.importState(), 0);
  });

  test('manual ReelNest edits send only public matched state and protect a stale conflict', () async {
    await connect();
    await controller.importState();
    final obsolete = (await controller.conflicts()).firstWhere(
      (c) => c.identity == movie,
    );
    final records = PlaybackRepository(sources.database);
    await records.markWatched([movie], true);
    await expectLater(
      controller.resolve(obsolete, TraktResolution.useRemote),
      throwsA(isA<SourceFailure>()),
    );
    // Trakt already marked this movie watched, so no duplicate play is added.
    controller.requestDrain();
    await _until(
      () async =>
          (await library.pending((await library.activeSession())!)).isEmpty,
    );
    expect(fixture.writes, isEmpty);

    await records.markWatched([episode], true);
    controller.requestDrain();
    await _until(() => fixture.writes.length == 1);
    expect(fixture.writes.single.path, '/sync/history');
    await VideoPreferencesRepository(sources).setWatchlist(series, true);
    controller.requestDrain();
    await _until(() => fixture.writes.length == 2);
    expect(fixture.writes.last.path, '/sync/watchlist');
    expect(fixture.writes.last.body, {
      'shows': [
        {
          'ids': {'tmdb': 300},
        },
      ],
    });

    await sources.database.customStatement(
      "UPDATE sources SET media_type='privateCollection' WHERE id=?",
      [movie.sourceId],
    );
    expect(await controller.conflicts(), isEmpty);
    await records.markWatched([other], true);
    expect(await library.pending((await library.activeSession())!), isEmpty);
    await controller.disconnect();
    expect(await library.activeSession(), isNull);
    expect(jsonDecode(secrets.value!)['access'], isNull);
    expect(await controller.conflicts(), isEmpty);
  });

  test(
    'a Trakt catalog rejection does not hold later changes in the queue',
    () async {
      await connect();
      fixture.rejectOtherMovie = true;
      await PlaybackRepository(sources.database).markWatched([other], true);
      await VideoPreferencesRepository(sources).setWatchlist(series, true);
      controller.requestDrain();

      await _until(
        () async =>
            fixture.writes.length >= 2 &&
            (await library.pending((await library.activeSession())!)).isEmpty,
      );
      expect(fixture.writes.map((write) => write.path), [
        '/sync/history',
        '/sync/watchlist',
      ]);
      expect(
        container.read(traktProvider).requireValue.syncError,
        contains('未找到'),
      );
      expect(
        (await PlaybackRepository(sources.database).read(other)).watched,
        isTrue,
      );
    },
  );

  test('cancelled device authorization cannot store a session', () async {
    await controller.configure('fixture-client');
    final work = controller.connect();
    await _until(
      () => container.read(traktProvider).requireValue.device != null,
    );
    controller.cancelConnect();
    await work;
    expect(container.read(traktProvider).requireValue.connected, isFalse);
    expect(await library.activeSession(), isNull);
    expect(fixture.authRequests, ['/oauth/device/code']);
  });
}

Future<void> _until(FutureOr<bool> Function() check) async {
  final watch = Stopwatch()..start();
  while (!await check()) {
    if (watch.elapsed > const Duration(seconds: 4)) {
      fail('Trakt fixture did not settle.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

class _Credentials implements CredentialStore {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String next) async => value = next;
  @override
  Future<void> clear() async => value = null;
}

class _Fixture {
  _Fixture(this._auth, this._api);
  final HttpServer _auth, _api;
  Uri get auth => Uri.parse('http://127.0.0.1:${_auth.port}');
  Uri get api => Uri.parse('http://127.0.0.1:${_api.port}');
  final authRequests = <String>[];
  final watchlistMoviePages = <int>[];
  final writes = <({String path, Object? body})>[];
  var _polls = 0, _rotations = 0;
  bool _episodeWatched = false;
  bool rejectOtherMovie = false;

  static Future<_Fixture> start() async {
    final fixture = _Fixture(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
    fixture._auth.listen(fixture.authorize);
    fixture._api.listen(fixture.request);
    return fixture;
  }

  Future<void> authorize(HttpRequest request) async {
    final path = request.uri.path;
    authRequests.add(path);
    final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
    expect(request.headers.value('authorization'), isNull);
    expect(body['client_id'], 'fixture-client');
    expect(body.containsKey('client_secret'), isFalse);
    switch (path) {
      case '/oauth/device/code':
        await reply(request, {
          'device_code': 'fixture-code',
          'user_code': 'FIXTURE1',
          'verification_url': 'https://auth.trakt.tv/activate',
          'interval': 1,
          'expires_in': 45,
        });
      case '/oauth/device/token':
        expect(body['code'], 'fixture-code');
        await reply(
          request,
          _polls++ == 0
              ? null
              : {
                  'access_token': 'first-access',
                  'refresh_token': 'first-refresh',
                },
          status: _polls == 1 ? 400 : 200,
        );
      case '/oauth/token':
        expect(body['refresh_token'], 'first-refresh');
        expect(_rotations++, 0);
        await reply(request, {
          'access_token': 'rotated-access',
          'refresh_token': 'rotated-refresh',
        });
      default:
        await reply(request, null, status: 404);
    }
  }

  Future<void> request(HttpRequest request) async {
    final path = request.uri.path;
    expect(request.headers.value('trakt-api-key'), 'fixture-client');
    expect(request.headers.value('trakt-api-version'), '2');
    if (request.headers.value('authorization') == 'Bearer first-access') {
      await reply(request, null, status: 401);
      return;
    }
    expect(request.headers.value('authorization'), 'Bearer rotated-access');
    if (request.method == 'POST') {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      writes.add((path: path, body: body));
      if (path == '/sync/history' && (body as Map).containsKey('shows')) {
        _episodeWatched = true;
      }
      await reply(request, {
        'not_found': {
          'movies': [
            if (rejectOtherMovie && path == '/sync/history')
              {
                'ids': {'tmdb': 200},
              },
          ],
          'shows': [],
          'episodes': [],
        },
      });
      return;
    }
    Map<String, Object?> ids(int id) => {
      'ids': {'tmdb': id},
    };
    switch (path) {
      case '/sync/watched/movies':
        await reply(request, [
          {'movie': ids(100)},
        ]);
      case '/sync/watched/shows':
        await reply(request, [
          if (_episodeWatched)
            {
              'show': ids(300),
              'seasons': [
                {
                  'number': 0,
                  'episodes': [
                    {'number': 1},
                  ],
                },
              ],
            },
        ]);
      case '/sync/watchlist/movies/rank/asc':
        final page = int.parse(request.uri.queryParameters['page']!);
        watchlistMoviePages.add(page);
        request.response.headers.set('x-pagination-page', page);
        request.response.headers.set('x-pagination-page-count', 2);
        await reply(request, [
          {'type': 'movie', 'movie': ids(page == 1 ? 999 : 200)},
        ]);
      case '/sync/watchlist/shows/rank/asc':
        await reply(request, [
          {'type': 'show', 'show': ids(300)},
        ]);
      default:
        await reply(request, null, status: 404);
    }
  }

  static Future<void> reply(
    HttpRequest request,
    Object? data, {
    int status = 200,
  }) async {
    request.response.statusCode = status;
    if (data != null) {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(data));
    }
    await request.response.close();
  }

  Future<void> close() async {
    await _auth.close(force: true);
    await _api.close(force: true);
  }
}
