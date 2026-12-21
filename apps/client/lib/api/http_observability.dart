import 'dart:async';
import 'dart:io';

import '../domain/media_source.dart';

/// A small in-process network observation surface. It deliberately keeps
/// aggregates only. It never stores credentials, query strings, response
/// bodies or complete request URLs.
class HttpRequestTelemetry {
  final _connections = <String>{};
  final _statusCodes = <int, int>{};
  int _requests = 0;
  int _responses = 0;
  int _newConnections = 0;
  int _reusedConnections = 0;
  int _estimatedTlsHandshakes = 0;
  int _retries = 0;
  int _cancelled = 0;
  int _timeouts = 0;
  int _socketFailures = 0;
  int _decodeFailures = 0;
  int _http4xxFailures = 0;
  int _http5xxFailures = 0;
  int _otherFailures = 0;
  int _conditionalRequests = 0;
  int _notModified = 0;
  int _bytesReceived = 0;
  int _connectWaitMicros = 0;
  int _connectSamples = 0;
  int _headerWaitMicros = 0;
  int _headerSamples = 0;
  int _firstByteWaitMicros = 0;
  int _firstByteSamples = 0;

  HttpRequestTrace start(Uri uri, {bool conditional = false}) {
    _requests++;
    if (conditional) _conditionalRequests++;
    return HttpRequestTrace._(this, uri, conditional);
  }

  HttpTelemetrySnapshot snapshot() => HttpTelemetrySnapshot(
    requests: _requests,
    responses: _responses,
    newConnections: _newConnections,
    reusedConnections: _reusedConnections,
    estimatedTlsHandshakes: _estimatedTlsHandshakes,
    retries: _retries,
    cancelled: _cancelled,
    timeouts: _timeouts,
    socketFailures: _socketFailures,
    decodeFailures: _decodeFailures,
    http4xxFailures: _http4xxFailures,
    http5xxFailures: _http5xxFailures,
    otherFailures: _otherFailures,
    conditionalRequests: _conditionalRequests,
    notModified: _notModified,
    bytesReceived: _bytesReceived,
    averageConnectWaitMs: _average(_connectWaitMicros, _connectSamples),
    averageHeaderWaitMs: _average(_headerWaitMicros, _headerSamples),
    averageFirstByteWaitMs: _average(_firstByteWaitMicros, _firstByteSamples),
    statusCodes: Map.unmodifiable(_statusCodes),
  );

  void recordFailure(Object error) => _failureFrom(error);
  void recordRetry() => _retry();

  double? _average(int micros, int samples) =>
      samples == 0 ? null : micros / samples / 1000;

  void _response(
    Uri uri,
    HttpClientResponse response,
    Duration headerWait, {
    required bool conditional,
  }) {
    _responses++;
    _statusCodes.update(
      response.statusCode,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    if (conditional && response.statusCode == HttpStatus.notModified) {
      _notModified++;
    }
    final info = response.connectionInfo;
    if (info != null) {
      final key =
          '${uri.scheme}|${info.remoteAddress.address}|${info.remotePort}|${info.localPort}';
      if (_connections.add(key)) {
        _newConnections++;
        if (uri.scheme == 'https') _estimatedTlsHandshakes++;
      } else {
        _reusedConnections++;
      }
    }
    _headerWaitMicros += headerWait.inMicroseconds;
    _headerSamples++;
    if (response.statusCode >= 400 && response.statusCode < 500) {
      _recordFailure(HttpFailureClass.http4xx);
    } else if (response.statusCode >= 500) {
      _recordFailure(HttpFailureClass.http5xx);
    }
  }

  void _retry() => _retries++;

  void _bytes(int length) {
    if (length > 0) _bytesReceived += length;
  }

  void _firstByte(Duration wait) {
    _firstByteWaitMicros += wait.inMicroseconds;
    _firstByteSamples++;
  }

  void _recordFailure(HttpFailureClass kind) {
    switch (kind) {
      case HttpFailureClass.cancelled:
        _cancelled++;
      case HttpFailureClass.timeout:
        _timeouts++;
      case HttpFailureClass.socket:
      case HttpFailureClass.tls:
        _socketFailures++;
      case HttpFailureClass.decode:
        _decodeFailures++;
      case HttpFailureClass.http4xx:
        _http4xxFailures++;
      case HttpFailureClass.http5xx:
        _http5xxFailures++;
      case HttpFailureClass.other:
        _otherFailures++;
    }
  }

  void _failureFrom(Object error) {
    if (error is ScanCancelled) {
      _recordFailure(HttpFailureClass.cancelled);
    } else if (error is TimeoutException) {
      _recordFailure(HttpFailureClass.timeout);
    } else if (error is HandshakeException) {
      _recordFailure(HttpFailureClass.tls);
    } else if (error is SocketException || error is HttpException) {
      _recordFailure(HttpFailureClass.socket);
    } else if (error is FormatException) {
      _recordFailure(HttpFailureClass.decode);
    } else {
      _recordFailure(HttpFailureClass.other);
    }
  }
}

enum HttpFailureClass {
  cancelled,
  timeout,
  tls,
  socket,
  decode,
  http4xx,
  http5xx,
  other,
}

class HttpRequestTrace {
  HttpRequestTrace._(this._owner, this.uri, this.conditional)
    : _started = Stopwatch()..start();

  final HttpRequestTelemetry _owner;
  final Uri uri;
  final bool conditional;
  final Stopwatch _started;
  Duration? _requestReady;
  Duration? _responseReady;
  bool _failed = false;
  bool _responseFailure = false;

  void requestReady() {
    if (_requestReady != null) return;
    _requestReady = _started.elapsed;
    _owner._connectWaitMicros += _requestReady!.inMicroseconds;
    _owner._connectSamples++;
  }

  void response(HttpClientResponse response) {
    requestReady();
    final ready = _started.elapsed;
    _responseReady = ready;
    _owner._response(
      uri,
      response,
      ready - _requestReady!,
      conditional: conditional,
    );
    _responseFailure = response.statusCode >= 400;
  }

  void bytes(int length) {
    if (_responseReady != null) {
      _owner._firstByte(_started.elapsed - _responseReady!);
      _responseReady = null;
    }
    _owner._bytes(length);
  }

  void retry() => _owner._retry();

  void failure(Object error) {
    if (_failed || _responseFailure) return;
    _failed = true;
    _owner._failureFrom(error);
  }
}

class HttpTelemetrySnapshot {
  const HttpTelemetrySnapshot({
    required this.requests,
    required this.responses,
    required this.newConnections,
    required this.reusedConnections,
    required this.estimatedTlsHandshakes,
    required this.retries,
    required this.cancelled,
    required this.timeouts,
    required this.socketFailures,
    required this.decodeFailures,
    required this.http4xxFailures,
    required this.http5xxFailures,
    required this.otherFailures,
    required this.conditionalRequests,
    required this.notModified,
    required this.bytesReceived,
    required this.averageConnectWaitMs,
    required this.averageHeaderWaitMs,
    required this.averageFirstByteWaitMs,
    required this.statusCodes,
  });

  final int requests, responses, newConnections, reusedConnections;
  final int estimatedTlsHandshakes, retries, cancelled, timeouts;
  final int socketFailures, decodeFailures, http4xxFailures, http5xxFailures;
  final int otherFailures;
  final int conditionalRequests, notModified, bytesReceived;
  final double? averageConnectWaitMs,
      averageHeaderWaitMs,
      averageFirstByteWaitMs;
  final Map<int, int> statusCodes;

  bool get hasData => requests != 0 || responses != 0;
}

abstract interface class HttpTelemetryClient {
  HttpRequestTelemetry get httpTelemetry;
}
