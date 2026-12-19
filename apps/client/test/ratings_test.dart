import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/ratings/data/mdblist_client.dart';
import 'package:reelnest/features/ratings/data/ratings_cache_repository.dart';
import 'package:reelnest/features/ratings/data/ratings_service.dart';
import 'package:reelnest/features/ratings/data/ratings_settings_repository.dart';
import 'package:reelnest/features/ratings/domain/media_rating.dart';

import 'support/fixture_http_client.dart';
import 'support/memory_credential_store.dart';
import 'support/test_database.dart';

class _FakeRatingsClient implements RatingsClient {
  int fetches = 0;
  bool fail = false;
  List<MediaRating> items = const [
    MediaRating(source: 'imdb', value: 7.3, votes: 10),
    MediaRating(source: 'trakt', value: 7.5),
  ];

  @override
  Future<List<MediaRating>> fetchRatings({
    required String mediaType,
    String? tmdbId,
    String? imdbId,
    required String apiKey,
    ScanCancellation? cancellation,
  }) async {
    fetches++;
    if (fail) throw const RatingsFailure('boom');
    return items;
  }

  @override
  Future<void> validateKey(
    String apiKey, {
    ScanCancellation? cancellation,
  }) async {
    if (apiKey != 'valid') throw const RatingsFailure('invalid');
  }
}

void main() {
  test('MdblistClient parses four platform ratings and validates keys', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    Map<String, String>? lastQuery;
    server.listen((request) async {
      lastQuery = request.uri.queryParameters;
      if (request.uri.path == '/user') {
        if (request.uri.queryParameters['apikey'] == 'valid') {
          request.response.headers.contentType = ContentType.json;
          request.response.write('{}');
        } else {
          request.response.statusCode = 401;
        }
        await request.response.close();
        return;
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'id': 12230,
          'ratings': [
            {'source': 'imdb', 'value': 7.3, 'score': 73, 'votes': 500},
            {'source': 'trakt', 'value': 7.5, 'score': 75, 'votes': 20},
            {'source': 'tomatoes', 'value': 98, 'score': 98},
            {'source': 'popcorn', 'value': 76, 'score': 76},
            {'source': 'metacritic', 'value': 88, 'score': 88},
          ],
        }),
      );
      await request.response.close();
    });
    final client = MdblistClient(
      baseUri: Uri.parse('http://127.0.0.1:${server.port}/'),
      allowInsecureForTesting: true,
      createHttpClient: fixtureHttpClient,
    );
    final ratings = await client.fetchRatings(
      mediaType: 'movie',
      tmdbId: '12230',
      apiKey: 'valid',
    );
    expect(ratings.map((r) => r.source), [
      'imdb',
      'trakt',
      'rottentomatoesCritics',
      'rottentomatoesAudience',
    ]);
    expect(ratings[0].value, 7.3);
    expect(ratings[0].percent, isFalse);
    expect(ratings[0].votes, 500);
    expect(ratings[2].value, 98);
    expect(ratings[2].percent, isTrue);
    expect(ratings[3].value, 76);
    expect(lastQuery?['apikey'], 'valid');
    await client.validateKey('valid');
    await expectLater(
      client.validateKey('bad'),
      throwsA(isA<RatingsFailure>()),
    );
  });

  test(
    'RatingsService requires key, caches with TTL and falls back to stale',
    () async {
      final sources = memorySources();
      addTearDown(sources.close);
      final settings = RatingsSettingsRepository(store: MemoryCredentialStore());
      final client = _FakeRatingsClient();
      final cache = RatingsCacheRepository(sources);
      var now = DateTime.utc(2026, 1, 2, 12);
      final service = RatingsService(
        settings: settings,
        client: client,
        cache: cache,
        now: () => now,
      );
      const query = (mediaType: 'movie', tmdbId: '149', imdbId: 'tt0094625');
      expect(await service.ratingsFor(query), isNull);
      expect(client.fetches, 0);
      await settings.saveCredential('valid');
      final first = await service.ratingsFor(query);
      expect(first?.items.map((r) => r.source), ['imdb', 'trakt']);
      expect(client.fetches, 1);
      await service.ratingsFor(query);
      expect(client.fetches, 1);
      now = now.add(const Duration(hours: 25));
      client.fail = true;
      final stale = await service.ratingsFor(query);
      expect(stale?.items.length, 2);
      expect(client.fetches, 2);
      client.fail = false;
      await service.ratingsFor(query);
      expect(client.fetches, 3);
      await settings.clearCredential();
      expect(await service.ratingsFor(query), isNull);
    },
  );
}
