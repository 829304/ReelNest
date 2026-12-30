import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
import 'package:reelnest/features/home/domain/home_search.dart';
import 'package:reelnest/features/sources/data/emby_browse_repository.dart';
import 'package:reelnest/features/sources/data/emby_detail_repository.dart';

// Fail before socket reuse so the outage also covers pooled connections.
class SwitchableHttp implements HttpClient {
  SwitchableHttp(this._client);
  final HttpClient _client;
  bool offline = false;
  int blocked = 0;
  int sent = 0;

  @override
  set connectionTimeout(Duration? value) => _client.connectionTimeout = value;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    if (offline) {
      blocked++;
      throw const SocketException('Simulated offline');
    }
    sent++;
    return _client.openUrl(method, url);
  }

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<int> verifyBrowseRecovery(
  SwitchableHttp http,
  EmbyBrowseRepository browse,
  EmbyDetailRepository details,
  IndexedMedia item,
) async {
  final sources = browse.sources;
  final sourceId = item.identity.sourceId;
  final original = await details.load(item.identity);
  final home = HomeRepository(sources);
  Future<bool> searchable() async {
    final results = await home.search(
      sourceId,
      item.title,
      scope: homeSearchScope(await sources.source(sourceId)),
      cancellation: ScanCancellation(),
    );
    return results.any((video) => video.item.identity == item.identity);
  }

  final before = http.sent;
  http.offline = true;
  final fallback = await details.load(item.identity, force: true);
  expect(fallback.refreshError, isNotNull);
  expect(
    fallback.fetchedAt.millisecondsSinceEpoch,
    original.fetchedAt.millisecondsSinceEpoch,
  );
  expect(await searchable(), isTrue);
  // Idempotent Emby GETs retry twice after a transport outage before
  // returning the existing offline snapshot.
  expect(http.blocked, 3);
  expect(http.sent, before);
  http.offline = false;
  final refreshed = await details.load(item.identity, force: true);
  expect(refreshed.refreshError, isNull);
  expect(http.sent, greaterThan(before));
  final reopened = await browse.open(
    sourceId,
    cancellation: ScanCancellation(),
  );
  expect(await reopened.next(), isNotEmpty);
  expect(await searchable(), isTrue);
  expect((await sources.source(sourceId)).lastScan, isNull);
  return http.sent - before;
}
