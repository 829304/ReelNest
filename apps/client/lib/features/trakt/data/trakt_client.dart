import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../application/async_tasks.dart';

import '../../../domain/media_source.dart';
import '../domain/trakt_models.dart';

typedef TraktTokens = ({String access, String refresh});

class TraktHttpFailure extends SourceFailure {
  TraktHttpFailure(this.status, {this.retryAfter})
    : super(switch (status) {
        401 => 'Trakt 登录已失效，请重新连接。',
        403 => 'Trakt 未授权此操作，请检查账号和应用权限。',
        429 => 'Trakt 请求过于频繁，请稍后重试。',
        _ => 'Trakt 请求失败（HTTP $status），请稍后重试。',
      });

  final int status;
  final Duration? retryAfter;
}

class TraktItemsNotFound extends SourceFailure {
  const TraktItemsNotFound() : super('Trakt 未找到部分条目，请核对 TMDB 匹配。');
}

class TraktClient {
  TraktClient({HttpClient? http, Uri? api, Uri? auth})
    : _http =
          http ??
          (HttpClient()..connectionTimeout = const Duration(seconds: 12)),
      _api = api ?? Uri.https('api.trakt.tv'),
      _auth = auth ?? Uri.https('auth.trakt.tv');

  final HttpClient _http;
  final Uri _api, _auth;

  static const _invalid = SourceFailure('Trakt 返回了无效数据，已有状态未更新。');

  Future<TraktDeviceCode> deviceCode(
    String clientId,
    ScanCancellation cancel,
  ) async {
    final reply = await _request(
      '/oauth/device/code',
      clientId,
      cancel,
      auth: true,
      body: {'client_id': clientId},
    );
    _check(reply);
    final value = _object(reply.body);
    final url = Uri.tryParse(_text(value['verification_url']));
    if (url == null ||
        url.scheme != 'https' ||
        url.userInfo.isNotEmpty ||
        (url.hasPort && url.port != 443) ||
        !const {
          'auth.trakt.tv',
          'trakt.tv',
          'www.trakt.tv',
          'app.trakt.tv',
        }.contains(url.host)) {
      throw _invalid;
    }
    final expires = _number(value['expires_in']);
    final interval = _number(value['interval']);
    if (expires <= 0 || expires > 3600 || interval <= 0 || interval > expires) {
      throw _invalid;
    }
    return TraktDeviceCode(
      userCode: _text(value['user_code']),
      verificationUrl: url,
      deviceCode: _text(value['device_code']),
      interval: Duration(seconds: interval),
      expiresIn: Duration(seconds: expires),
    );
  }

  Future<TraktTokens?> poll(
    String clientId,
    String code,
    ScanCancellation cancel,
  ) async {
    final reply = await _request(
      '/oauth/device/token',
      clientId,
      cancel,
      auth: true,
      body: {'client_id': clientId, 'code': code},
    );
    final error = reply.body is Map ? (reply.body as Map)['error'] : null;
    if (reply.status == 400 &&
        (error == null || error == 'authorization_pending')) {
      return null;
    }
    if (reply.status == 410 || error == 'expired_token') {
      throw const SourceFailure('Trakt 授权验证码已过期，请重新连接。');
    }
    if (reply.status == 418 || error == 'access_denied') {
      throw const SourceFailure('Trakt 授权已被拒绝。');
    }
    if (reply.status == 409) throw const SourceFailure('Trakt 授权码已使用，请重新连接。');
    if (error == 'slow_down') {
      throw TraktHttpFailure(429, retryAfter: reply.retryAfter);
    }
    _check(reply);
    return _tokens(reply.body);
  }

  Future<TraktTokens> refresh(
    String clientId,
    String refreshToken,
    ScanCancellation cancel,
  ) async {
    final reply = await _request(
      '/oauth/token',
      clientId,
      cancel,
      auth: true,
      body: {
        'grant_type': 'refresh_token',
        'refresh_token': refreshToken,
        'client_id': clientId,
        'redirect_uri': 'urn:ietf:wg:oauth:2.0:oob',
      },
    );
    if (reply.status == 400 &&
        (reply.body is Map &&
            (reply.body as Map)['error'] == 'invalid_grant')) {
      throw TraktHttpFailure(401);
    }
    _check(reply);
    return _tokens(reply.body);
  }

  Future<TraktRemoteState> readState(
    String clientId,
    String access,
    ScanCancellation cancel,
  ) async {
    final watched = await readWatched(clientId, access, cancel);
    final watchlist = <TraktMediaRef>{};
    for (final kind in [TraktKind.movie, TraktKind.show]) {
      final type = kind == TraktKind.movie ? 'movies' : 'shows';
      for (final row in await _readPages(
        '/sync/watchlist/$type/rank/asc',
        clientId,
        access,
        cancel,
        paginate: true,
      )) {
        final id = _tmdb(row[kind.name]);
        if (id != null) {
          watchlist.add((kind: kind, tmdbId: id, season: null, episode: null));
        }
      }
    }
    return {TraktField.watched: watched, TraktField.watchlist: watchlist};
  }

  Future<Set<TraktMediaRef>> readWatched(
    String clientId,
    String access,
    ScanCancellation cancel, {
    bool movies = true,
    bool episodes = true,
  }) async {
    final watched = <TraktMediaRef>{};
    final watchedMovies = movies
        ? await _readPages('/sync/watched/movies', clientId, access, cancel)
        : const <Map<String, Object?>>[];
    for (final row in watchedMovies) {
      final id = _tmdb(row['movie']);
      if (id != null) {
        watched.add((
          kind: TraktKind.movie,
          tmdbId: id,
          season: null,
          episode: null,
        ));
      }
    }
    final watchedShows = episodes
        ? await _readPages('/sync/watched/shows', clientId, access, cancel)
        : const <Map<String, Object?>>[];
    for (final row in watchedShows) {
      final id = _tmdb(row['show']);
      if (id == null) continue;
      final reset = DateTime.tryParse(row['reset_at']?.toString() ?? '');
      for (final season in _objects(row['seasons'])) {
        final seasonNumber = _number(season['number']);
        for (final episode in _objects(season['episodes'])) {
          final number = _number(episode['number']);
          final date = DateTime.tryParse(
            episode['last_watched_at']?.toString() ?? '',
          );
          if (seasonNumber < 0 || number <= 0) throw _invalid;
          if (reset != null && date != null && date.isBefore(reset)) continue;
          watched.add((
            kind: TraktKind.episode,
            tmdbId: id,
            season: seasonNumber,
            episode: number,
          ));
        }
      }
    }
    return watched;
  }

  Future<List<Map<String, Object?>>> _readPages(
    String path,
    String clientId,
    String access,
    ScanCancellation cancel, {
    bool paginate = false,
  }) async {
    const limit = 100;
    final result = <Map<String, Object?>>[];
    for (var page = 1; page <= 250; page++) {
      final reply = await _request(
        path,
        clientId,
        cancel,
        access: access,
        query: {
          if (paginate || page > 1) 'page': '$page',
          if (paginate || page > 1) 'limit': '$limit',
        },
      );
      _check(reply);
      final rows = _objects(reply.body);
      result.addAll(rows);
      final current = int.tryParse(
        reply.headers.value('x-pagination-page') ?? '',
      );
      final pages = int.tryParse(
        reply.headers.value('x-pagination-page-count') ?? '',
      );
      if (current != null && current != page) throw _invalid;
      if (pages != null ? page >= pages : !paginate || rows.length < limit) {
        return result;
      }
    }
    throw const SourceFailure('Trakt 返回的分页过多，已有冲突记录未更新。');
  }

  Future<void> push(
    String clientId,
    String access,
    TraktField field,
    bool value,
    Iterable<TraktMediaRef> items,
    ScanCancellation cancel,
  ) async {
    final refs = items.toSet();
    if (refs.isEmpty) return;
    final movieIds = <int>{};
    final showIds = <int>{};
    final seasons = <int, Map<int, Set<int>>>{};
    for (final ref in refs) {
      switch (ref.kind) {
        case TraktKind.movie:
          movieIds.add(ref.tmdbId);
        case TraktKind.show:
          showIds.add(ref.tmdbId);
        case TraktKind.episode:
          (seasons
                  .putIfAbsent(ref.tmdbId, () => {})
                  .putIfAbsent(ref.season!, () => {}))
              .add(ref.episode!);
      }
    }
    Map<String, int> ids(int id) => {'tmdb': id};
    final path = field == TraktField.watched ? 'history' : 'watchlist';
    final reply = await _request(
      '/sync/$path${value ? '' : '/remove'}',
      clientId,
      cancel,
      access: access,
      body: {
        if (movieIds.isNotEmpty)
          'movies': [
            for (final id in movieIds) {'ids': ids(id)},
          ],
        if (showIds.isNotEmpty || seasons.isNotEmpty)
          'shows': [
            for (final id in showIds) {'ids': ids(id)},
            for (final entry in seasons.entries)
              {
                'ids': ids(entry.key),
                'seasons': [
                  for (final season in entry.value.entries)
                    {
                      'number': season.key,
                      'episodes': [
                        for (final number in season.value) {'number': number},
                      ],
                    },
                ],
              },
          ],
      },
    );
    _check(reply);
    final report = _object(reply.body);
    if (value &&
        _object(report['not_found']).values
            .whereType<List>()
            .any((items) => items.isNotEmpty)) {
      throw const TraktItemsNotFound();
    }
  }

  Future<_Reply> _request(
    String path,
    String clientId,
    ScanCancellation cancel, {
    bool auth = false,
    String? access,
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) async {
    final uri = (auth ? _auth : _api).replace(
      path: path,
      queryParameters: query,
    );
    try {
      final request = await _http
          .openUrl(body == null ? 'GET' : 'POST', uri)
          .timeout(const Duration(seconds: 12));
      final unlink = cancel.listen(() => request.abort(const ScanCancelled()));
      try {
        request.followRedirects = false;
        request.headers.contentType = ContentType.json;
        request.headers.set('trakt-api-version', '2');
        request.headers.set('trakt-api-key', clientId);
        if (access != null) {
          request.headers.set(
            HttpHeaders.authorizationHeader,
            'Bearer $access',
          );
        }
        if (body != null) request.write(jsonEncode(body));
        final response = await request.close().timeout(
          const Duration(seconds: 20),
        );
        return await _readReply(response, cancel, small: auth || body != null);
      } finally {
        unlink();
      }
    } on SourceFailure {
      rethrow;
    } on ScanCancelled {
      rethrow;
    } catch (_) {
      cancel.check();
      throw const SourceFailure('无法连接 Trakt，请检查网络后重试。');
    }
  }

  Future<_Reply> _readReply(
    HttpClientResponse response,
    ScanCancellation cancel, {
    required bool small,
  }) async {
    final status = response.statusCode;
    final headers = response.headers;
    final seconds = int.tryParse(headers.value('retry-after') ?? '');
    final bytes = BytesBuilder(copy: false);
    final max = small || status != 200 ? 1024 * 1024 : 32 * 1024 * 1024;
    final iterator = StreamIterator(
      response.timeout(const Duration(seconds: 20)),
    );
    try {
      await awaitWithCancellation(cancel, () async {
        while (await iterator.moveNext()) {
          final block = iterator.current;
          if (bytes.length + block.length > max) {
            throw const SourceFailure('Trakt 响应过大，已有状态未更新。');
          }
          bytes.add(block);
        }
      });
    } finally {
      await iterator.cancel();
    }
    Object? decoded;
    if (bytes.isNotEmpty) {
      try {
        decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
      } on FormatException {
        if (status >= 200 && status < 300) throw _invalid;
      }
    }
    return (
      status: status,
      headers: headers,
      body: decoded,
      retryAfter: seconds == null || seconds < 0
          ? null
          : Duration(seconds: seconds),
    );
  }

  static void _check(_Reply reply) {
    if (reply.status != 200 && reply.status != 201) {
      throw TraktHttpFailure(reply.status, retryAfter: reply.retryAfter);
    }
  }

  static List<Map<String, Object?>> _objects(Object? value) {
    if (value is! List) throw _invalid;
    return value.map(_object).toList(growable: false);
  }

  static Map<String, Object?> _object(Object? value) {
    if (value is! Map<String, dynamic>) throw _invalid;
    return value;
  }

  static int _number(Object? value) => value is int ? value : -1;
  static int? _tmdb(Object? value) {
    final number = _number(_object(_object(value)['ids'])['tmdb']);
    return number > 0 ? number : null;
  }

  static String _text(Object? value) {
    if (value is! String || value.trim().isEmpty || value.length > 4096) {
      throw _invalid;
    }
    return value;
  }

  static TraktTokens _tokens(Object? value) {
    final data = _object(value);
    return (
      access: _text(data['access_token']),
      refresh: _text(data['refresh_token']),
    );
  }

  void dispose() => _http.close(force: true);
}

typedef _Reply = ({
  int status,
  HttpHeaders headers,
  Object? body,
  Duration? retryAfter,
});
