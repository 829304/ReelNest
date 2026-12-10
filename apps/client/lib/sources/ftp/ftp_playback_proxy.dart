import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../../domain/ftp_location.dart';
import '../../domain/media_source.dart';
import 'ftp_client.dart';

/// A playback lease. The player sees a one-time loopback URL and never receives
/// the FTP credentials or a URL that may outlive the playback engine.
class FtpPlaybackProxy {
  FtpPlaybackProxy._(
    this._server,
    this._file,
    this._credentials,
    this._client,
    this._bytes,
    this.uri,
  );

  final HttpServer _server;
  final FtpLocation _file;
  final FtpCredentials _credentials;
  final FtpClient _client;
  final int _bytes;
  final Uri uri;
  final _requests = <ScanCancellation>{};
  bool _closed = false;

  static Future<FtpPlaybackProxy> open(
    FtpLocation file,
    FtpCredentials credentials,
    int bytes, {
    FtpClient client = const FtpClient(),
  }) async {
    if (bytes <= 0) throw const SourceFailure('FTP 视频大小无效，请重新扫描来源。');
    final random = Random.secure();
    final token = base64Url
        .encode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final host = InternetAddress.loopbackIPv4;
    final server = await HttpServer.bind(host, 0);
    final uri = Uri(
      scheme: 'http',
      host: host.address,
      port: server.port,
      pathSegments: [token, file.segments.last],
    );
    final proxy = FtpPlaybackProxy._(
      server,
      file,
      credentials,
      client,
      bytes,
      uri,
    );
    server.listen((request) => unawaited(proxy._respond(request)));
    return proxy;
  }

  Future<void> _respond(HttpRequest request) async {
    final response = request.response;
    final cancellation = ScanCancellation();
    try {
      if (_closed || request.uri.path != uri.path || request.uri.hasQuery) {
        response.statusCode = HttpStatus.notFound;
        return;
      }
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        return;
      }
      final value = request.headers[HttpHeaders.rangeHeader];
      final range = value == null
          ? (start: 0, end: _bytes - 1)
          : value.length == 1
          ? _range(value.single)
          : null;
      if (range == null) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$_bytes');
        return;
      }
      if (_requests.length >= 4) {
        response.statusCode = HttpStatus.serviceUnavailable;
        return;
      }
      final start = range.start;
      final end = range.end;
      final length = end - start + 1;
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.contentType = ContentType.binary;
      response.contentLength = length;
      if (value != null) {
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$_bytes',
        );
      }
      if (request.method == 'HEAD') return;
      _requests.add(cancellation);
      unawaited(
        response.done.then<void>(
          (_) => cancellation.cancel(),
          onError: (Object _) => cancellation.cancel(),
        ),
      );
      await response.addStream(_read(start, end, length, cancellation));
    } catch (_) {
      // Once bytes have reached the decoder, a broken FTP response is a
      // truncated stream. Never substitute bytes or leak upstream errors.
    } finally {
      cancellation.cancel();
      _requests.remove(cancellation);
      try {
        await response.close();
      } catch (_) {
        // The decoder or the source disconnected the stream.
      }
    }
  }

  Stream<List<int>> _read(
    int start,
    int end,
    int length,
    ScanCancellation cancellation,
  ) async* {
    var remaining = length;
    await for (final block in _client.read(
      _file,
      _credentials,
      offset: start,
      end: end,
      cancellation: cancellation,
    )) {
      remaining -= block.length;
      if (remaining < 0) throw const SourceFailure('FTP 响应超过请求范围。');
      yield block;
    }
    if (remaining != 0) throw const SourceFailure('FTP 文件长度已变化，请重新扫描。');
  }

  static final _bytesRange = RegExp(r'^bytes=(\d*)-(\d*)$');
  ({int start, int end})? _range(String value) {
    final match = _bytesRange.firstMatch(value);
    if (match == null) return null;
    final start = int.tryParse(match[1]!);
    final end = int.tryParse(match[2]!);
    if (match[1]!.isNotEmpty && start == null ||
        match[2]!.isNotEmpty && end == null) {
      return null;
    }
    if (start == null) {
      if (end == null || end <= 0) return null;
      return (start: max(0, _bytes - end), end: _bytes - 1);
    }
    if (start >= _bytes || (end != null && end < start)) return null;
    return (start: start, end: min(_bytes - 1, end ?? _bytes - 1));
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    for (final request in _requests.toList()) {
      request.cancel();
    }
    await _server.close(force: true);
  }
}
