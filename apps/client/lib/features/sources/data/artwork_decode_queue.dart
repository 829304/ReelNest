import 'dart:async';
import 'dart:collection';

import '../../../domain/media_source.dart';

class ArtworkDecoderClosed extends StateError {
  ArtworkDecoderClosed() : super('Artwork decoder closed');
}

/// Optional aggregate counters for isolated artwork checks. No identities or URLs.
class ArtworkCounters {
  int peakActive = 0, peakWaiting = 0;
  int prewarmed = 0;
  int disk = 0, network = 0, decoded = 0, memory = 0, joined = 0, streams = 0;
}

/// Original ArtworkDecodeCoordinator: FIFO permits, three native decodes.
class ArtworkDecodeQueue {
  ArtworkDecodeQueue({this.maximum = 3, this.counters}) : assert(maximum > 0);
  final ArtworkCounters? counters;
  final int maximum;
  int _active = 0;
  bool _closed = false;
  final _waiting = Queue<Completer<void>>();
  Future<T> run<T>(
    Future<T> Function() work, {
    ScanCancellation? cancellation,
  }) async {
    cancellation?.check();
    if (_closed) throw ArtworkDecoderClosed();
    if (_active < maximum) {
      _active++;
      if (counters != null && _active > counters!.peakActive) {
        counters!.peakActive = _active;
      }
    } else {
      final waiter = Completer<void>();
      _waiting.add(waiter);
      if (counters != null && _waiting.length > counters!.peakWaiting) {
        counters!.peakWaiting = _waiting.length;
      }
      final unlisten = cancellation?.listen(() {
        if (_waiting.remove(waiter)) {
          waiter.completeError(const ScanCancelled());
        }
      });
      try {
        await waiter.future;
      } finally {
        unlisten?.call();
      }
    }
    try {
      cancellation?.check();
      if (_closed) throw ArtworkDecoderClosed();
      return await work();
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  void dispose() {
    _closed = true;
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().completeError(ArtworkDecoderClosed());
    }
  }
}
