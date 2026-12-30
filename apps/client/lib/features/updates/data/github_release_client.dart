import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../application/async_tasks.dart';
import '../../../api/http_observability.dart';
import '../../../player/playback_diagnostics.dart';
import '../../../domain/media_source.dart';
import '../domain/app_update.dart';

class GitHubReleaseClient implements HttpTelemetryClient {
  GitHubReleaseClient({HttpClient? client, Uri? endpoint})
    : _http =
          client ??
          (HttpClient()..connectionTimeout = const Duration(seconds: 8)),
      _endpoint =
          endpoint ??
          Uri.https('api.github.com', '/repos/829304/ReelNest/releases', {
            'per_page': '30',
          });

  final HttpClient _http;
  final Uri _endpoint;
  @override
  final httpTelemetry = HttpRequestTelemetry();
  String? _etag, _lastModified;
  Uint8List? _cachedResponse;
  static const _maxBytes = 2 * 1024 * 1024;

  Future<AppRelease?> latest(
    AppVersion current,
    ScanCancellation cancel, {
    required String platform,
  }) async {
    try {
      final raw = await _readWithRetry(cancel);
      final result = jsonDecode(utf8.decode(raw));
      if (result is! List) {
        throw const FormatException('Expected a release list');
      }
      AppRelease? latest;
      AppVersion? latestVersion;
      for (final data in result) {
        if (data is! Map) throw const FormatException('Invalid release');
        if (data['draft'] == true) continue;
        final tag = data['tag_name'];
        if (tag is! String) throw const FormatException('Missing release tag');
        final version = AppVersion.parse(tag);
        if (version == null ||
            (!current.prerelease &&
                (version.prerelease || data['prerelease'] == true))) {
          continue;
        }
        if (latestVersion != null && version.compareTo(latestVersion) <= 0) {
          continue;
        }
        final title = data['name'];
        final notes = data['body'];
        final date = data['published_at'];
        latestVersion = version;
        latest = AppRelease(
          tag: tag,
          version: version.display,
          title: title is String && title.trim().isNotEmpty
              ? _limit(title.trim(), 200)
              : tag,
          notes: notes is String ? _limit(notes.trim(), 24000) : '',
          publishedAt: date is String ? DateTime.tryParse(date) : null,
          pageUrl: Uri(
            scheme: 'https',
            host: 'github.com',
            pathSegments: ['829304', 'ReelNest', 'releases', 'tag', tag],
          ),
          download: _findAsset(data['assets'], platform, tag),
        );
      }
      return latest;
    } on ScanCancelled {
      httpTelemetry.recordFailure(const ScanCancelled());
      rethrow;
    } on SourceFailure {
      rethrow;
    } on TimeoutException {
      httpTelemetry.recordFailure(TimeoutException('GitHub request timeout'));
      throw const SourceFailure('无法连接 GitHub 检查更新，请检查网络后重试。');
    } on FormatException {
      httpTelemetry.recordFailure(const FormatException());
      throw const SourceFailure('GitHub 返回的版本信息无法识别，请稍后重试。');
    } catch (_) {
      cancel.check();
      httpTelemetry.recordFailure(
        const SocketException('GitHub request failed'),
      );
      throw const SourceFailure('无法连接 GitHub 检查更新，请检查网络后重试。');
    }
  }

  Future<Uint8List> _readWithRetry(ScanCancellation cancel) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await _read(cancel);
      } on ScanCancelled {
        rethrow;
      } catch (error) {
        final retryable =
            error is _RetryableGitHubFailure ||
            error is SocketException ||
            error is TimeoutException;
        if (!retryable || attempt >= 2) rethrow;
        final delay = error is _RetryableGitHubFailure
            ? error.delay(attempt + 1)
            : Duration(milliseconds: 500 * (attempt + 1));
        httpTelemetry.recordRetry();
        await Future<void>.delayed(delay);
        cancel.check();
      }
    }
  }

  Future<Uint8List> _read(ScanCancellation cancel) async {
    cancel.check();
    final trace = httpTelemetry.start(
      _endpoint,
      conditional: _etag != null || _lastModified != null,
    );
    final request = await _http
        .getUrl(_endpoint)
        .timeout(const Duration(seconds: 8));
    trace.requestReady();
    final unlisten = cancel.listen(() => request.abort(const ScanCancelled()));
    try {
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'ReelNest');
      request.headers.set('X-GitHub-Api-Version', '2026-03-10');
      if (_etag case final value?) {
        request.headers.set(HttpHeaders.ifNoneMatchHeader, value);
      }
      if (_lastModified case final value?) {
        request.headers.set(HttpHeaders.ifModifiedSinceHeader, value);
      }
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      trace.response(response);
      if (response.statusCode == HttpStatus.notModified) {
        await response.drain<void>();
        final cached = _cachedResponse;
        if (cached == null) {
          throw const SourceFailure('GitHub 返回了无缓存的 304 响应，请稍后重试。');
        }
        return cached;
      }
      if (response.statusCode != HttpStatus.ok) {
        await response.listen((_) {}).cancel();
        if (response.statusCode == 429 || response.statusCode >= 500) {
          throw _RetryableGitHubFailure(
            response.statusCode,
            response.headers.value(HttpHeaders.retryAfterHeader),
          );
        }
        throw SourceFailure(switch (response.statusCode) {
          403 || 429 => 'GitHub 暂时限制了更新请求，请稍后重试。',
          404 => '暂时无法访问 ReelNest 的 GitHub Releases。',
          final status => 'GitHub 检查更新失败（HTTP $status），请稍后重试。',
        });
      }
      if (response.contentLength > _maxBytes) {
        await response.listen((_) {}).cancel();
        throw const SourceFailure('GitHub 返回的版本信息过大，请稍后重试。');
      }
      final chunks = StreamIterator(response);
      try {
        return await awaitWithCancellation(cancel, () async {
          final bytes = BytesBuilder(copy: false);
          while (await chunks.moveNext().timeout(const Duration(seconds: 12))) {
            final block = chunks.current;
            trace.bytes(block.length);
            if (bytes.length + block.length > _maxBytes) {
              throw const SourceFailure('GitHub 返回的版本信息过大，请稍后重试。');
            }
            bytes.add(block);
          }
          final value = bytes.takeBytes();
          _cachedResponse = value;
          _etag = response.headers.value(HttpHeaders.etagHeader);
          _lastModified = response.headers.value(
            HttpHeaders.lastModifiedHeader,
          );
          return value;
        });
      } finally {
        await chunks.cancel();
      }
    } finally {
      unlisten();
    }
  }

  static AppUpdateAsset? _findAsset(
    Object? assets,
    String platform,
    String tag,
  ) {
    final name = switch (platform) {
      'windows' => 'reelnest-windows-x64.zip',
      'macos' => 'reelnest-macos.tar.gz',
      'linux' => 'reelnest-linux.tar.gz',
      _ => null,
    };
    if (name == null || assets is! List) return null;
    for (final item in assets.whereType<Map>()) {
      final size = item['size'];
      final raw = item['browser_download_url'];
      if (item['name'] != name ||
          item['state'] != 'uploaded' ||
          size is! int ||
          size <= 0 ||
          raw is! String) {
        continue;
      }
      final expected = Uri(
        scheme: 'https',
        host: 'github.com',
        pathSegments: ['829304', 'ReelNest', 'releases', 'download', tag, name],
      );
      if (Uri.tryParse(raw) != expected) continue;
      return AppUpdateAsset(name: name, size: size, url: expected);
    }
    return null;
  }

  static String _limit(String value, int limit) =>
      value.length <= limit ? value : '${value.substring(0, limit)}…';

  void close() {
    PlaybackDiagnostics().recordHttpTelemetry(
      'github_release',
      httpTelemetry.snapshot(),
    );
    _http.close(force: true);
  }
}

class _RetryableGitHubFailure implements Exception {
  const _RetryableGitHubFailure(this.status, this.retryAfter);
  final int status;
  final String? retryAfter;

  Duration delay(int attempt) {
    final seconds = double.tryParse(retryAfter ?? '');
    final value = seconds != null && seconds.isFinite
        ? seconds
        : attempt.toDouble();
    return Duration(milliseconds: (value.clamp(.5, 4) * 1000).round());
  }
}
