import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../domain/media_source.dart';

/// One reader per in-flight request. The client owns cancellation and timeout
/// policy, and can stop the body even after the HTTP headers arrived.
class RemoteResponseReader {
  StreamIterator<List<int>>? _body;

  Future<void>? cancel() => _body?.cancel();

  Future<Uint8List> read(
    HttpClientResponse response, {
    required int limit,
    required SourceFailure tooLarge,
    required ScanCancellation? cancellation,
    void Function()? abort,
    bool truncateErrorBody = false,
  }) async {
    if (!truncateErrorBody && response.contentLength > limit) {
      abort?.call();
      // Aborting the request alone cannot close an already returned body.
      await response.take(0).drain<void>();
      throw tooLarge;
    }
    final bytes = BytesBuilder(copy: false);
    final reader = _body = StreamIterator<List<int>>(response);
    while (await reader.moveNext()) {
      cancellation?.check();
      final chunk = reader.current;
      final remaining = limit - bytes.length;
      if (chunk.length > remaining) {
        abort?.call();
        if (!truncateErrorBody) throw tooLarge;
        bytes.add(chunk.take(remaining).toList());
        break;
      }
      bytes.add(chunk);
    }
    cancellation?.check();
    return bytes.takeBytes();
  }
}
