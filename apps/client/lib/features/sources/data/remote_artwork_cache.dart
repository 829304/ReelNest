import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import 'artwork_decode_queue.dart';
import 'emby_connection_repository.dart';

enum ArtworkPriority { background, visible, detail }

/// Owns the artwork manifest, scheduling and disk budget for remote sources.
class RemoteArtworkCache {
  RemoteArtworkCache({
    required this.database,
    required this.connections,
    required this.decodes,
    required this.imageRoot,
    required this.writeLock,
    required this.validFilename,
    required this.maxImageBytes,
    required this.maxImageFiles,
  });

  final LibraryDatabase database;
  final EmbyConnectionRepository connections;
  final ArtworkDecodeQueue decodes;
  final Future<Directory> Function() imageRoot;
  // Shared with video cache maintenance and empty-directory cleanup.
  final Future<void> Function() writeLock;
  final bool Function(String) validFilename;
  final int maxImageBytes, maxImageFiles;
  final _shutdown = ScanCancellation();
  final _imageStages = <String, String>{};
  bool _disposed = false;
  void Function(String phase, int milliseconds)? _shutdownProgress;

  void _checkOpen() {
    if (_disposed) throw const ScanCancelled();
  }

  Future<T> _imageStage<T>(
    String key,
    String phase,
    Future<T> Function() work,
  ) async {
    final previous = _imageStages[key];
    _imageStages[key] = phase;
    final watch = Stopwatch()..start();
    try {
      return await work();
    } finally {
      if (previous == null) {
        _imageStages.remove(key);
      } else {
        _imageStages[key] = previous;
      }
      if (_disposed) {
        _shutdownProgress?.call('artwork_$phase', watch.elapsedMilliseconds);
      }
    }
  }

  final _images = <String, Future<Uint8List>>{};
  final _imageWaiters = <({String key, Completer<void> ready})>[];
  int get queuedCount => _imageWaiters.length;
  final _imagePriorities = <String, ArtworkPriority>{};
  int? _lastImageSweep;
  final _active = <String>{};

  // One speculative network slot across all sources and viewport generations.
  // Foreground work can use all four. Equal priorities remain FIFO.
  void _dispatch() {
    while (!_disposed && _active.length < 4 && _imageWaiters.isNotEmpty) {
      final busy = _active.any(
        (key) => _imagePriorities[key] == ArtworkPriority.background,
      );
      var next = -1;
      var best = busy ? ArtworkPriority.background.index : -1;
      for (var i = 0; i < _imageWaiters.length; i++) {
        final rank = _imagePriorities[_imageWaiters[i].key]!.index;
        if (rank > best) {
          next = i;
          best = rank;
          if (rank == ArtworkPriority.detail.index) break;
        }
      }
      if (next < 0) return;
      final waiter = _imageWaiters.removeAt(next);
      _active.add(waiter.key);
      waiter.ready.complete();
    }
  }

  void _prioritize(String key, ArtworkPriority priority) {
    final previous = _imagePriorities[key];
    if (previous != null && previous.index >= priority.index) return;
    _imagePriorities[key] = priority;
    if (previous != null) _dispatch();
  }

  String _key(
    String sourceId,
    String itemId,
    bool backdrop,
    int index,
    int? width,
    int revision,
  ) => jsonEncode([
    sourceId,
    itemId,
    backdrop,
    index,
    width ?? (backdrop ? 1280 : 700),
    revision,
  ]);

  void promotePoster(String sourceId, String itemId, int revision) {
    final key = _key(sourceId, itemId, false, 0, null, revision);
    if (_images.containsKey(key)) _prioritize(key, ArtworkPriority.visible);
  }

  final _imageCancellations = <ScanCancellation>{};
  final _imageFailures = <String, ({int until, int attempts})>{};
  int _now() => DateTime.now().toUtc().millisecondsSinceEpoch;

  Future<Uint8List> artwork(
    String sourceId,
    String itemId, {
    bool backdrop = false,
    int index = 0,
    int? width,
    int revision = 0,
    ArtworkPriority priority = ArtworkPriority.visible,
  }) {
    if (_disposed) return Future.error(const ScanCancelled());
    // Successful source sync/detail refresh supplies a persisted timestamp.
    // Separate generations also prevent a late old request replacing new art;
    // old generations remain subject to the same global LRU budget.
    final key = _key(sourceId, itemId, backdrop, index, width, revision);
    _prioritize(key, priority);
    return _images.putIfAbsent(
      key,
      () => _artwork(key, sourceId, itemId, backdrop, index, width)
          .whenComplete(() {
            _images.remove(key);
            _imagePriorities.remove(key);
          }),
    );
  }

  Future<Uint8List> _artwork(
    String key,
    String sourceId,
    String itemId,
    bool backdrop,
    int index,
    int? width,
  ) async {
    _checkOpen();
    Directory? root;
    var replacing = false;
    try {
      root = await _imageStage(key, "disk_root", imageRoot);
      _checkOpen();
      final row = await database
          .customSelect(
            'SELECT * FROM artwork_disk_cache WHERE cache_key = ?',
            variables: [Variable(key)],
          )
          .getSingleOrNull();
      _checkOpen();
      if (row != null && validFilename(row.read<String>('filename'))) {
        replacing = true;
        final file = File(p.join(root!.path, row.read<String>('filename')));
        if (await FileSystemEntity.type(file.path, followLinks: false) ==
                FileSystemEntityType.file &&
            await file.length() <= 24 * 1024 * 1024) {
          _checkOpen();
          final bytes = await _imageStage(key, "disk_read", file.readAsBytes);
          _checkOpen();
          await _imageStage(key, "disk_validate", () => _validateImage(bytes));
          _checkOpen();
          await database.customStatement(
            'UPDATE artwork_disk_cache SET accessed_at = ? WHERE cache_key = ?',
            [_now(), key],
          );
          decodes.counters?.disk++;
          return bytes;
        }
      }
    } on ScanCancelled {
      rethrow;
    } catch (_) {
      /* A corrupt/missing disk copy can be fetched again. */
    }
    _checkOpen();
    if ((_imageFailures[key]?.until ?? 0) > _now()) {
      throw const SourceFailure('封面暂不可用，请稍后重试。');
    }
    final waiter = Completer<void>();
    _imageWaiters.add((key: key, ready: waiter));
    _dispatch();
    await waiter.future;
    final cancellation = ScanCancellation();
    _imageCancellations.add(cancellation);
    try {
      if (_disposed) throw const ScanCancelled();
      final bytes = await _imageStage(
        key,
        "network",
        () => connections
            .artwork(
              sourceId,
              itemId,
              backdrop: backdrop,
              index: index,
              maxWidth: width,
              cancellation: cancellation,
            )
            .timeout(
              const Duration(seconds: 14),
              onTimeout: () {
                cancellation.cancel();
                throw const SourceFailure('封面读取超时。');
              },
            ),
      );
      _checkOpen();
      await _imageStage(key, "network_validate", () => _validateImage(bytes));
      _checkOpen();
      decodes.counters?.network++;
      _imageFailures.remove(key);
      if (root != null) {
        // UUID paths and a manifest replace avoid authenticated URLs on disk.
        final filename = newEmbyIdentity();
        final file = File(p.join(root.path, filename));
        final temporary = File('${file.path}.part');
        try {
          await _imageStage(key, "file_write", () async {
            // Allocate the temporary file under the same lock as empty-folder
            // cleanup, then release the lock before writing the image bytes.
            final output = await database.transaction(() async {
              await writeLock();
              _checkOpen();
              await imageRoot();
              return temporary.open(mode: FileMode.write);
            });
            try {
              await output.writeFrom(bytes);
              await output.flush();
            } finally {
              await output.close();
            }
          });
          _checkOpen();
          await _imageStage(
            key,
            "publish",
            () => database.transaction(() async {
              await writeLock();
              _checkOpen();
              await temporary.rename(file.path);
              await database.customStatement(
                '''
              INSERT INTO artwork_disk_cache(cache_key,source_id,filename,bytes,accessed_at)
              VALUES(?,?,?,?,?) ON CONFLICT(cache_key) DO UPDATE SET
                filename=excluded.filename,bytes=excluded.bytes,accessed_at=excluded.accessed_at
            ''',
                [key, sourceId, filename, bytes.length, _now()],
              );
              await _imageStage(
                key,
                "prune",
                () => _pruneImages(root!, force: replacing),
              );
            }),
          );
        } catch (_) {
          if (await temporary.exists()) await temporary.delete();
          if (await file.exists()) await file.delete();
        }
      }
      return bytes;
    } catch (_) {
      if (!_disposed) {
        final attempts = ((_imageFailures[key]?.attempts ?? 0) + 1).clamp(1, 6);
        if (_imageFailures.length >= 6000) _imageFailures.clear();
        _imageFailures[key] = (
          until: _now() + (30000 * (1 << (attempts - 1))).clamp(30000, 600000),
          attempts: attempts,
        );
      }
      rethrow;
    } finally {
      _imageCancellations.remove(cancellation);
      _active.remove(key);
      _dispatch();
    }
  }

  Future<void> _validateImage(Uint8List bytes) => decodes.run(() async {
    _checkOpen();
    if (bytes.length > 24 * 1024 * 1024) throw const SourceFailure('封面过大。');
    final codec = await ui.instantiateImageCodec(
      bytes,
      // Validate the encoded frame without allocating a second poster-sized
      // bitmap. The display pipeline performs the actual sized decode.
      targetWidth: 1,
      targetHeight: 1,
    );
    try {
      _checkOpen();
      final frame = await codec.getNextFrame();
      frame.image.dispose();
    } finally {
      codec.dispose();
    }
  }, cancellation: _shutdown);

  Future<void> _pruneImages(Directory root, {bool force = false}) async {
    if (_disposed) return;
    // Keep the exact budget, but don't enumerate thousands of files while
    // holding the database write lock after every downloaded thumbnail.
    final size = await database
        .customSelect(
          'SELECT COUNT(*) AS count, COALESCE(SUM(bytes), 0) AS bytes FROM artwork_disk_cache',
        )
        .getSingle();
    if (!force &&
        size.read<int>('count') <= maxImageFiles &&
        size.read<int>('bytes') <= maxImageBytes &&
        _lastImageSweep != null &&
        _now() - _lastImageSweep! < 60000) {
      return;
    }
    final rows = await database
        .customSelect(
          'SELECT * FROM artwork_disk_cache ORDER BY accessed_at DESC',
        )
        .get();
    var bytes = 0, count = 0;
    for (final row in rows) {
      if (_disposed) return;
      bytes += row.read<int>('bytes');
      count++;
      if (bytes <= maxImageBytes && count <= maxImageFiles) continue;
      await database.customStatement(
        'DELETE FROM artwork_disk_cache WHERE cache_key = ?',
        [row.read<String>('cache_key')],
      );
    }
    final kept =
        (await database
                .customSelect('SELECT filename FROM artwork_disk_cache')
                .get())
            .map((r) => r.read<String>('filename'))
            .toSet();
    if (_disposed) return;
    await for (final file in root.list(followLinks: false)) {
      if (_disposed) return;
      if (file is File &&
          validFilename(p.basename(file.path)) &&
          !kept.contains(p.basename(file.path))) {
        try {
          await file.delete();
        } on FileSystemException {
          /* Retry later. */
        }
      }
    }
    _lastImageSweep = _now();
  }

  Future<void> prewarm(Iterable<IndexedMedia> items, {int revision = 0}) async {
    // One background worker leaves three download slots for current pages.
    // Same key/size as visible posters, so foreground requests can reuse work.
    final iterator = items.where((i) => i.posterPath != null).iterator;
    await Future.wait(
      List.generate(1, (_) async {
        while (!_disposed && iterator.moveNext()) {
          final item = iterator.current;
          try {
            await artwork(
              item.identity.sourceId,
              item.posterPath!,
              revision: revision,
              priority: ArtworkPriority.background,
            );
          } catch (_) {}
        }
      }),
    );
  }

  void beginShutdown(void Function(String, int)? onProgress) {
    _disposed = true;
    _shutdownProgress = onProgress;
    for (final phase in _imageStages.values.toList()) {
      onProgress?.call('pending_$phase', 0);
    }
    _shutdown.cancel();
  }

  void cancelDownloads() {
    for (final token in _imageCancellations) {
      token.cancel();
    }
  }

  void releaseWaiters() {
    for (final waiter in _imageWaiters) {
      if (!waiter.ready.isCompleted) waiter.ready.complete();
    }
    _imageWaiters.clear();
  }

  Future<void> waitForDownloads() => Future.wait(
    _images.values.map((request) async {
      try {
        await request;
      } catch (_) {}
    }),
  );
}
