import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../domain/media_source.dart';
import '../domain/media_rating.dart';

class RatingsFailure implements Exception {
  const RatingsFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract interface class RatingsClient {
  Future<List<MediaRating>> fetchRatings({
    required String mediaType,
    String? tmdbId,
    String? imdbId,
    required String apiKey,
    ScanCancellation? cancellation,
  });

  Future<void> validateKey(String apiKey, {ScanCancellation? cancellation});
}

/// Minimal MDBList HTTP client. The API key is only sent as the `apikey` query
/// parameter to api.mdblist.com and never logged or persisted by this client.
class MdblistClient implements RatingsClient {
  MdblistClient({
    Uri? baseUri,
    this.timeout = const Duration(seconds: 12),
    this.allowInsecureForTesting = false,
    HttpClient Function()? createHttpClient,
  }) : baseUri = baseUri ?? Uri.parse('https://api.mdblist.com/'),
       _createClient = createHttpClient ?? HttpClient.new;

  final Uri baseUri;
  final Duration timeout;
  final bool allowInsecureForTesting;
  final HttpClient Function() _createClient;
  static const int _maxBytes = 512 * 1024;

  String _cleanKey(String key) {
    final value = key.trim();
    if (value.isEmpty) throw const RatingsFailure('请先填写 MDBList API Key。');
    if (value.length > 4096 || value.contains(RegExp(r'[^\x21-\x7e]'))) {
      throw const RatingsFailure('MDBList API Key 格式不正确。');
    }
    return value;
  }

  Uri _uri(String path, String key, [Map<String, String>? query]) {
    final base = baseUri.resolve(path);
    return base.replace(
      queryParameters: {...base.queryParameters, ...?query, 'apikey': key},
    );
  }

  @override
  Future<void> validateKey(
    String apiKey, {
    ScanCancellation? cancellation,
  }) async {
    final key = _cleanKey(apiKey);
    await _getJson(_uri('user', key), cancellation: cancellation, allow404: false);
  }

  @override
  Future<List<MediaRating>> fetchRatings({
    required String mediaType,
    String? tmdbId,
    String? imdbId,
    required String apiKey,
    ScanCancellation? cancellation,
  }) async {
    final key = _cleanKey(apiKey);
    final type = mediaType == 'show' ? 'show' : 'movie';
    final tmdb = tmdbId?.trim();
    final imdb = imdbId?.trim();
    String provider;
    String id;
    if (tmdb != null && RegExp(r'^\d+$').hasMatch(tmdb)) {
      provider = 'tmdb';
      id = tmdb;
    } else if (imdb != null && RegExp(r'^tt\d+$').hasMatch(imdb)) {
      provider = 'imdb';
      id = imdb;
    } else {
      return const [];
    }
    final json = await _getJson(
      _uri('$provider/$type/${Uri.encodeComponent(id)}/', key),
      cancellation: cancellation,
      allow404: true,
    );
    if (json == null) return const [];
    return _parseRatings(json['ratings']);
  }

  List<MediaRating> _parseRatings(Object? raw) {
    if (raw is! List) return const [];
    final bySource = <String, MediaRating>{};
    for (final item in raw.whereType<Map>()) {
      final source = (item['source']?.toString() ?? '')
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]'), '');
      final votes = _asInt(item['votes']);
      final value = _number(item['value']);
      final score = _number(item['score']);
      switch (source) {
        case 'imdb':
          final normalized = _score10(value, score);
          if (normalized != null) {
            bySource['imdb'] = MediaRating(
              source: 'imdb',
              value: normalized,
              votes: votes,
            );
          }
        case 'trakt':
          final normalized = _score10(value, score);
          if (normalized != null) {
            bySource['trakt'] = MediaRating(
              source: 'trakt',
              value: normalized,
              votes: votes,
            );
          }
        case 'tomatoes' || 'rottentomatoes':
          final normalized = _percent(value, score);
          if (normalized != null) {
            bySource['rottentomatoesCritics'] = MediaRating(
              source: 'rottentomatoesCritics',
              value: normalized,
              percent: true,
              votes: votes,
            );
          }
        case 'popcorn' || 'rtaudience' || 'rottentomatoesaudience':
          final normalized = _percent(value, score);
          if (normalized != null) {
            bySource['rottentomatoesAudience'] = MediaRating(
              source: 'rottentomatoesAudience',
              value: normalized,
              percent: true,
              votes: votes,
            );
          }
      }
    }
    const order = [
      'imdb',
      'trakt',
      'rottentomatoesCritics',
      'rottentomatoesAudience',
    ];
    return [
      for (final key in order) ?bySource[key],
    ];
  }

  double? _score10(double? value, double? score) {
    var candidate = value != null && value > 0 ? value : null;
    if (candidate == null && score != null && score > 0) {
      candidate = score / 10;
    }
    if (candidate == null) return null;
    if (candidate > 10 && score != null && score > 0 && score <= 100) {
      candidate = score / 10;
    }
    if (candidate <= 0) return null;
    return candidate.clamp(0, 10).toDouble();
  }

  double? _percent(double? value, double? score) {
    var candidate = value != null && value > 0 ? value : null;
    candidate ??= score != null && score > 0 ? score : null;
    if (candidate == null) return null;
    return candidate.clamp(0, 100).toDouble();
  }

  double? _number(Object? value) =>
      value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
  int? _asInt(Object? value) => value is num
      ? value.toInt()
      : int.tryParse(value?.toString() ?? '');

  Future<Map<String, dynamic>?> _getJson(
    Uri uri, {
    ScanCancellation? cancellation,
    required bool allow404,
  }) async {
    cancellation?.check();
    final origin = baseUri.origin;
    final insecureLocal =
        allowInsecureForTesting &&
        uri.scheme == 'http' &&
        const {'127.0.0.1', 'localhost', '::1'}.contains(uri.host);
    if (uri.origin != origin ||
        uri.userInfo.isNotEmpty ||
        (uri.scheme != 'https' && !insecureLocal)) {
      throw const RatingsFailure('评分服务请求地址无效。');
    }
    final client = _createClient()..connectionTimeout = timeout;
    final cancelled = Completer<Map<String, dynamic>?>();
    final unlisten = cancellation?.listen(() {
      client.close(force: true);
      if (!cancelled.isCompleted) {
        cancelled.completeError(const ScanCancelled());
      }
    });
    try {
      final request = await client.getUrl(uri).timeout(timeout);
      cancellation?.check();
      request.followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'ReelNest/0.1.0');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(timeout);
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        if (bytes.length + chunk.length > _maxBytes) {
          throw const RatingsFailure('评分服务返回的数据过大。');
        }
        bytes.add(chunk);
      }
      cancellation?.check();
      if (response.statusCode == 404 && allow404) return null;
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const RatingsFailure('MDBList API Key 无效或已过期。');
      }
      if (response.statusCode == 429) {
        final retry = _retryAfter(response.headers.value('retry-after'));
        if (retry != null && retry <= const Duration(seconds: 1)) {
          await Future<void>.delayed(retry);
          cancellation?.check();
          return await _getJson(
            uri,
            cancellation: cancellation,
            allow404: allow404,
          );
        }
        throw const RatingsFailure('评分服务请求过于频繁，请稍后重试。');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw RatingsFailure(
          response.statusCode >= 500
              ? '评分服务暂时不可用，请稍后重试。'
              : '评分服务请求失败（${response.statusCode}）。',
        );
      }
      final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
      if (decoded is! Map) throw const RatingsFailure('评分服务返回了无效数据。');
      return Map<String, dynamic>.from(decoded);
    } on RatingsFailure {
      rethrow;
    } on ScanCancelled {
      rethrow;
    } on TimeoutException {
      throw const RatingsFailure('评分服务请求超时，请稍后重试。');
    } catch (_) {
      throw const RatingsFailure('评分服务暂时无法连接，请稍后重试。');
    } finally {
      unlisten?.call();
      client.close(force: true);
      // Avoid an unhandled error if cancellation fired after completion.
      if (cancelled.isCompleted) {
        // ignore: unawaited_futures
      }
    }
  }

  Duration? _retryAfter(String? value) {
    final seconds = int.tryParse(value?.trim() ?? '');
    return seconds == null || seconds < 0 ? null : Duration(seconds: seconds);
  }
}
