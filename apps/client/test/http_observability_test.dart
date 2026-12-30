import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/http_observability.dart';
import 'package:reelnest/domain/media_source.dart';

void main() {
  late HttpServer server;
  late HttpClient client;

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      if (request.uri.path == '/cached') {
        request.response.statusCode = HttpStatus.notModified;
      } else {
        request.response.write('ok');
      }
      await request.response.close();
    });
    client = HttpClient()..idleTimeout = const Duration(seconds: 10);
  });

  tearDown(() async {
    client.close(force: true);
    await server.close(force: true);
  });

  test(
    'records a reused real loopback connection and response timings',
    () async {
      final telemetry = HttpRequestTelemetry();
      final uri = Uri.http('127.0.0.1:${server.port}', '/ok');
      for (var i = 0; i < 2; i++) {
        final trace = telemetry.start(uri);
        final request = await client.getUrl(uri);
        trace.requestReady();
        final response = await request.close();
        trace.response(response);
        await for (final chunk in response) {
          trace.bytes(chunk.length);
        }
      }
      final snapshot = telemetry.snapshot();
      expect(snapshot.requests, 2);
      expect(snapshot.responses, 2);
      expect(snapshot.newConnections, 1);
      expect(snapshot.reusedConnections, 1);
      expect(snapshot.bytesReceived, 4);
      expect(snapshot.averageConnectWaitMs, isNotNull);
      expect(snapshot.averageFirstByteWaitMs, isNotNull);
    },
  );

  test(
    'records conditional requests and 304 without treating it as failure',
    () async {
      final telemetry = HttpRequestTelemetry();
      final uri = Uri.http('127.0.0.1:${server.port}', '/cached');
      final trace = telemetry.start(uri, conditional: true);
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.ifNoneMatchHeader, '"fixture"');
      trace.requestReady();
      final response = await request.close();
      trace.response(response);
      await response.drain<void>();
      final snapshot = telemetry.snapshot();
      expect(snapshot.conditionalRequests, 1);
      expect(snapshot.notModified, 1);
      expect(snapshot.http4xxFailures, 0);
      expect(snapshot.http5xxFailures, 0);
    },
  );

  test('classifies cancellation, timeout, socket and decode failures', () {
    final telemetry = HttpRequestTelemetry();
    telemetry.recordFailure(const ScanCancelled());
    telemetry.recordFailure(TimeoutException('timeout'));
    telemetry.recordFailure(const SocketException('offline'));
    telemetry.recordFailure(const FormatException('bad json'));
    final snapshot = telemetry.snapshot();
    expect(snapshot.cancelled, 1);
    expect(snapshot.timeouts, 1);
    expect(snapshot.socketFailures, 1);
    expect(snapshot.decodeFailures, 1);
  });
}
