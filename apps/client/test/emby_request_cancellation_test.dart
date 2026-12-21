import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/domain/media_source.dart';

import 'support/fixture_http_client.dart';

class _ConnectingHttp implements HttpClient {
  final opened = Completer<HttpClientRequest>();
  bool started = false;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    started = true;
    return opened.future;
  }

  @override
  set connectionTimeout(Duration? value) {}
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LateRequest implements HttpClientRequest {
  bool aborted = false;
  @override
  void abort([Object? exception, StackTrace? stackTrace]) {
    aborted = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Injects transport failures before delegating to a real loopback client.
/// This keeps TLS and timeout failure tests deterministic without weakening
/// certificate validation or requiring an external server.
class _InjectingHttp implements HttpClient {
  _InjectingHttp(
    this.delegate, {
    this.timeoutFailures = 0,
    this.tlsFailures = 0,
  });

  final HttpClient delegate;
  int timeoutFailures;
  int tlsFailures;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) {
    if (timeoutFailures > 0) {
      timeoutFailures--;
      return Future<HttpClientRequest>.error(
        TimeoutException('injected connection timeout'),
      );
    }
    if (tlsFailures > 0) {
      tlsFailures--;
      return Future<HttpClientRequest>.error(
        HandshakeException('injected TLS handshake failure'),
      );
    }
    return delegate.openUrl(method, url);
  }

  @override
  set connectionTimeout(Duration? value) => delegate.connectionTimeout = value;

  @override
  void close({bool force = false}) => delegate.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const credential = 'fixture-only';
  EmbySession session(Uri server) => EmbySession(
    server: server,
    username: 'fixture',
    userId: 'user',
    token: credential,
  );
  test('error classification reads only the first 8192 bytes', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final prefix = request.uri.path.contains('inside') ? 8183 : 8184;
      final body = 'x' * prefix + 'forbidden';
      request.response
        ..statusCode = HttpStatus.badRequest
        ..contentLength = body.length
        ..write(body);
      await request.response.close();
    });
    final client = EmbyClient(deviceId: 'fixture', http: fixtureHttpClient());
    addTearDown(client.close);
    final local = session(Uri.parse('http://127.0.0.1:${server.port}'));
    for (final (id, expected) in [
      ('inside', EmbyError.restricted),
      ('outside', EmbyError.response),
    ]) {
      await expectLater(
        client.artwork(local, id),
        throwsA(isA<EmbyFailure>().having((e) => e.kind, 'kind', expected)),
      );
    }
  });

  test('cancel during connection setup returns promptly and aborts a late request before headers', () async {
    final http = _ConnectingHttp();
    final client = EmbyClient(deviceId: 'fixture', http: http);
    final token = ScanCancellation();
    final pending = client.artwork(
      session(Uri.parse('http://127.0.0.1:1')),
      'film',
      cancellation: token,
    );
    final failed = expectLater(
      pending.timeout(const Duration(seconds: 1)),
      throwsA(isA<ScanCancelled>()),
    );
    expect(http.started, isTrue);
    token.cancel();
    await failed;
    final request = _LateRequest();
    http.opened.complete(request);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(request.aborted, isTrue);
    final telemetry = client.httpTelemetry.snapshot();
    expect(telemetry.requests, 1);
    expect(telemetry.responses, 0);
    expect(telemetry.retries, 0);
    expect(telemetry.cancelled, 1);
    client.close();
  });
  test('deadline also aborts connection setup that finishes after the caller returned', () async {
    final http = _ConnectingHttp();
    final client = EmbyClient(
      deviceId: 'fixture',
      http: http,
      timeout: const Duration(milliseconds: 25),
    );
    await expectLater(
      client.artwork(session(Uri.parse('http://127.0.0.1:1')), 'film'),
      throwsA(isA<EmbyFailure>()),
    );
    final request = _LateRequest();
    http.opened.complete(request);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(request.aborted, isTrue);
    final telemetry = client.httpTelemetry.snapshot();
    expect(telemetry.requests, 1);
    expect(telemetry.responses, 0);
    expect(telemetry.retries, 0);
    expect(telemetry.timeouts, 1);
    client.close();
  });
  test('cancellation while reading an idle chunked body returns without the next chunk', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final started = Completer<void>(), release = Completer<void>();
    server.listen((request) async {
      try {
        request.response.add([1]);
        await request.response.flush();
        started.complete();
        await release.future;
        await request.response.close();
      } catch (_) {}
    });
    final client = EmbyClient(deviceId: 'fixture', http: fixtureHttpClient());
    final token = ScanCancellation();
    final pending = client.artwork(
      session(Uri.parse('http://127.0.0.1:${server.port}')),
      'film',
      cancellation: token,
    );
    final failed = expectLater(
      pending.timeout(const Duration(seconds: 1)),
      throwsA(isA<ScanCancelled>()),
    );
    try {
      await started.future;
      token.cancel();
      await failed;
    } finally {
      release.complete();
      client.close();
      await server.close(force: true);
    }
  });

  test('injects a dropped GET connection and retries exactly once', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var attempts = 0;
    server.listen((request) async {
      attempts++;
      if (attempts == 1) {
        (await request.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
      request.response
        ..headers.contentType = ContentType.json
        ..write('{"Items":[]}');
      await request.response.close();
    });
    final client = EmbyClient(deviceId: 'fixture', http: fixtureHttpClient());
    addTearDown(() {
      client.close();
      return server.close(force: true);
    });
    final result = await client.libraries(
      session(Uri.parse('http://127.0.0.1:${server.port}')),
    );
    expect(result, isEmpty);
    expect(attempts, 2);
    final telemetry = client.httpTelemetry.snapshot();
    expect(telemetry.requests, 2);
    expect(telemetry.responses, 1);
    expect(telemetry.retries, 1);
    expect(telemetry.socketFailures, 1);
  });

  test(
    'retries a GET after an injected connection timeout and recovers',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var attempts = 0;
      server.listen((request) async {
        attempts++;
        request.response
          ..headers.contentType = ContentType.json
          ..write('{"Items":[]}');
        await request.response.close();
      });
      final http = _InjectingHttp(fixtureHttpClient(), timeoutFailures: 1);
      final client = EmbyClient(deviceId: 'fixture', http: http);
      addTearDown(() {
        client.close();
        return server.close(force: true);
      });
      final result = await client.libraries(
        session(Uri.parse('http://127.0.0.1:${server.port}')),
      );
      expect(result, isEmpty);
      expect(attempts, 1);
      final telemetry = client.httpTelemetry.snapshot();
      expect(telemetry.requests, 2);
      expect(telemetry.responses, 1);
      expect(telemetry.retries, 1);
      expect(telemetry.timeouts, 1);
    },
  );

  test('retries a GET after an injected TLS failure and recovers', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var attempts = 0;
    server.listen((request) async {
      attempts++;
      request.response
        ..headers.contentType = ContentType.json
        ..write('{"Items":[]}');
      await request.response.close();
    });
    final http = _InjectingHttp(fixtureHttpClient(), tlsFailures: 1);
    final client = EmbyClient(deviceId: 'fixture', http: http);
    addTearDown(() {
      client.close();
      return server.close(force: true);
    });
    final result = await client.libraries(
      session(Uri.parse('http://127.0.0.1:${server.port}')),
    );
    expect(result, isEmpty);
    expect(attempts, 1);
    final telemetry = client.httpTelemetry.snapshot();
    expect(telemetry.requests, 2);
    expect(telemetry.responses, 1);
    expect(telemetry.retries, 1);
    // TLS is kept in the transport-failure aggregate for privacy-safe output.
    expect(telemetry.socketFailures, 1);
  });

  test('does not retry an Emby GET after a server 5xx response', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var attempts = 0;
    server.listen((request) async {
      attempts++;
      request.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..headers.contentType = ContentType.json
        ..write('{"error":"temporarily unavailable"}');
      await request.response.close();
    });
    final client = EmbyClient(deviceId: 'fixture', http: fixtureHttpClient());
    addTearDown(() {
      client.close();
      return server.close(force: true);
    });
    await expectLater(
      client.libraries(session(Uri.parse('http://127.0.0.1:${server.port}'))),
      throwsA(
        isA<EmbyFailure>()
            .having((error) => error.kind, 'kind', EmbyError.response)
            .having(
              (error) => error.status,
              'status',
              HttpStatus.serviceUnavailable,
            ),
      ),
    );
    expect(attempts, 1);
    final telemetry = client.httpTelemetry.snapshot();
    expect(telemetry.requests, 1);
    expect(telemetry.responses, 1);
    expect(telemetry.retries, 0);
    expect(telemetry.http5xxFailures, 1);
    expect(telemetry.statusCodes[HttpStatus.serviceUnavailable], 1);
  });

  test('cancellation during retry backoff prevents a second GET', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var attempts = 0;
    server.listen((request) async {
      attempts++;
      (await request.response.detachSocket(writeHeaders: false)).destroy();
    });
    final client = EmbyClient(deviceId: 'fixture', http: fixtureHttpClient());
    final token = ScanCancellation();
    addTearDown(() {
      client.close();
      return server.close(force: true);
    });
    final pending = client.libraries(
      session(Uri.parse('http://127.0.0.1:${server.port}')),
      cancellation: token,
    );
    await Future<void>.delayed(const Duration(milliseconds: 40));
    token.cancel();
    await expectLater(pending, throwsA(isA<ScanCancelled>()));
    expect(attempts, 1);
    final telemetry = client.httpTelemetry.snapshot();
    expect(telemetry.requests, 1);
    expect(telemetry.responses, 0);
    expect(telemetry.retries, 1);
    expect(telemetry.cancelled, 1);
    expect(telemetry.socketFailures, 1);
  });

  test(
    'stops after two GET retries when every injected connection drops',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var attempts = 0;
      server.listen((request) async {
        attempts++;
        (await request.response.detachSocket(writeHeaders: false)).destroy();
      });
      final client = EmbyClient(deviceId: 'fixture', http: fixtureHttpClient());
      addTearDown(() {
        client.close();
        return server.close(force: true);
      });
      await expectLater(
        client.libraries(session(Uri.parse('http://127.0.0.1:${server.port}'))),
        throwsA(isA<EmbyFailure>()),
      );
      expect(attempts, 3);
      final telemetry = client.httpTelemetry.snapshot();
      expect(telemetry.requests, 3);
      expect(telemetry.responses, 0);
      expect(telemetry.retries, 2);
      expect(telemetry.socketFailures, 3);
    },
  );

  test(
    'POST authentication does not retry after an injected disconnect',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      var attempts = 0;
      server.listen((request) async {
        attempts++;
        (await request.response.detachSocket(writeHeaders: false)).destroy();
      });
      final client = EmbyClient(deviceId: 'fixture', http: fixtureHttpClient());
      addTearDown(() {
        client.close();
        return server.close(force: true);
      });
      await expectLater(
        client.authenticate('http://127.0.0.1:${server.port}', 'user', 'pass'),
        throwsA(isA<EmbyFailure>()),
      );
      expect(attempts, 1);
      final telemetry = client.httpTelemetry.snapshot();
      expect(telemetry.requests, 1);
      expect(telemetry.responses, 0);
      expect(telemetry.retries, 0);
      expect(telemetry.socketFailures, 1);
    },
  );
}
