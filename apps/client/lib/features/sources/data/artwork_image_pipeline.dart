import 'dart:async';
import 'dart:math' as math;

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../domain/media_source.dart';
import 'artwork_decode_queue.dart';

typedef ArtworkImageKey = ({
  String sourceId,
  String itemId,
  bool backdrop,
  int index,
  int width,
  int height,
  int revision,
});

typedef _ArtworkIdentity = ({
  String sourceId,
  String itemId,
  bool backdrop,
  int index,
  int revision,
});

/// MediaLib's poster wall decodes its 256x384 point target into a 2x pixel
/// bucket. Keeping the same floor prevents a card from becoming soft when it
/// is enlarged by hover, moved to a denser display, or rendered between DPI
/// changes. Smaller non-grid artwork can continue to use its measured size.
const posterGridDecodeWidth = 512;
const wallPosterFloor = 384;
const posterHoverScale = 1.018;

/// MediaLib gives its 158x236 home poster card an explicit 2x target before
/// the shared artwork cache applies its own 2x pixel scale. The 64px bucket
/// resolves that path to roughly 640 physical pixels wide.
const homePosterDecodeWidth = 640;

/// The 236x138 continue-watching card resolves to the original cache's 960px
/// maximum bucket. Backdrops remain bounded by the same shared image cache.
const homeBackdropDecodeWidth = 960;

/// Compact 40x60 search rows still need a small 2x reserve on a 1x desktop,
/// without forcing them through the much larger poster-wall bucket.
const searchPosterDecodeWidth = 128;

/// A 320pt landscape detail hero resolves to a 640px-wide source in MediaLib.
const detailBackdropDecodeWidth = 640;

/// MediaLib renders its 120x68 episode thumbnail at a 2x pixel target. The
/// 64px bucket therefore resolves to 256 physical pixels wide.
const episodeThumbnailDecodeWidth = 256;

/// The URL source manager's 64x40 row uses an explicit 128x80 point cache
/// target before the original cache applies its 2x pixel scale.
const sourceRowThumbnailDecodeWidth = 256;
_ArtworkIdentity _identity(ArtworkImageKey key) => (
  sourceId: key.sourceId,
  itemId: key.itemId,
  backdrop: key.backdrop,
  index: key.index,
  revision: key.revision,
);

/// Physical pixels, bucketed to reuse nearby window sizes without undersampling
/// high-DPI displays. Visible posters and their warmup must use the same key.
({int width, int height}) posterDecodeSize(
  double logicalWidth,
  double pixelRatio, {
  int minimumWidth = 64,
}) {
  final pixels = logicalWidth.isFinite && logicalWidth > 0
      ? logicalWidth *
            pixelRatio *
            (minimumWidth == wallPosterFloor ? posterHoverScale : 1.0)
      : 512.0;
  final floor = minimumWidth.clamp(64, 2048);
  final width = ((pixels / 64).ceil() * 64).clamp(floor, 2048);
  return (width: width, height: width * 3 ~/ 2);
}

/// ArtworkImageCache's decoded LRU, independent of Flutter's unrelated images.
/// Stable identities reuse pixels even when a byte-provider has auto-disposed.
class ArtworkImagePipeline with WidgetsBindingObserver {
  ArtworkImagePipeline({
    required this.decodes,
    int? maximumBytes,
    int? initialBytes,
    int maximumImages = 1800,
    this.backgroundBytes = _backgroundBytes,
    this.hiddenBytes = 32 * 1024 * 1024,
  }) : assert(hiddenBytes > 0 && backgroundBytes > 0) {
    _desktop = switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.linux ||
      TargetPlatform.macOS => true,
      _ => false,
    };
    _ceiling = maximumBytes ?? (_desktop ? 256 : 512) * 1024 * 1024;
    _base = math.min(
      _ceiling,
      initialBytes ?? (_desktop ? desktopBase : _ceiling),
    );
    cache.maximumSizeBytes = _base;
    cache.maximumSize = maximumImages;
    WidgetsBinding.instance.addObserver(this);
  }
  static const desktopBase = 176 * 1024 * 1024;
  late final bool _desktop;
  late final int _base, _ceiling;
  // Metal allocations measured on macOS can be ~1.5x the decoded LRU.
  // Keep the first adaptive step on a wall, without growing a second time
  // merely to hold two large libraries. No widget or provider is retained.
  Object? _wallOwner;
  int get _growthLimit =>
      _wallOwner == null ? _ceiling : math.min(_ceiling, _base + _base ~/ 5);

  int get wallDecodeFloor =>
      _wallOwner == null ? posterGridDecodeWidth : wallPosterFloor;

  void enterWall(Object owner) {
    if (_disposed ||
        defaultTargetPlatform != TargetPlatform.macOS ||
        identical(owner, _wallOwner)) {
      return;
    }
    _wallOwner = owner;
    _warmGeneration++;
    _wakeWorkers();
    // ImageCache only retires keep-alive handles. Visible listeners and
    // requests shared with the incoming page keep their own references.
    final limit = _growthLimit;
    if (cache.maximumSizeBytes > limit) cache.maximumSizeBytes = limit;
    if ((_foregroundLimit ?? 0) > limit) _foregroundLimit = limit;
  }

  void leaveWall(Object owner) {
    if (identical(owner, _wallOwner)) _wallOwner = null;
  }

  final ArtworkDecodeQueue decodes;
  // Keep roughly one home screen of recently decoded artwork. Live image
  // listeners retain their pixels independently of the LRU.
  static const _backgroundBytes = 96 * 1024 * 1024;
  static const _idleBytes = 2 * _backgroundBytes;
  final int hiddenBytes, backgroundBytes;
  Timer? _idleTrim, _hiddenTrim;
  bool _hiddenEviction = false;
  int? _foregroundLimit;
  int get _trimTarget =>
      _background ? backgroundBytes : math.min(_base, _idleBytes);
  final _loads = <ArtworkImageKey, Object>{};
  final _warming = <ArtworkImageKey, VoidCallback?>{};
  Completer<void>? _warmSlot;
  void _wakeWorkers() {
    _warmSlot?.complete();
    _warmSlot = null;
  }

  AppLifecycleState _state = AppLifecycleState.resumed;
  bool get _background => _state != AppLifecycleState.resumed;
  bool get _hidden => _background && _state != AppLifecycleState.inactive;
  final cache = ImageCache();
  final _variants = <_ArtworkIdentity, Set<ArtworkImageKey>>{};
  // Reuse the bounded variant index as a history of completed decodes.
  // Distances are decoded bytes, not item counts or encoded file sizes.
  final _knownKeys = <ArtworkImageKey, int>{};
  int _decodedBytes = 0;
  bool _disposed = false;
  int _warmGeneration = 0;
  ImageProvider<ArtworkImageKey> image(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) => _ArtworkImage(this, key, bytes);

  // Only defer repeat misses. First visits, in-flight requests and resident
  // pixels must still be bound immediately, even during a fast fling.
  bool deferRevisit(ArtworkImageKey key) =>
      _desktop &&
      _knownKeys.containsKey(key) &&
      cache.statusForKey(key).untracked;

  /// A route may need a different decode size for the same poster. Display
  /// existing pixels while decoding that size, without retaining extra images
  /// outside the bounded ImageCache or mixing accounts/image generations.
  ImageProvider<ArtworkImageKey>? preview(ArtworkImageKey key) {
    final candidates = _variants[_identity(key)];
    if (candidates == null) return null;
    ArtworkImageKey? best;
    for (final candidate in candidates.toList()) {
      final status = cache.statusForKey(candidate);
      if (!status.keepAlive && !status.live) {
        if (candidate != key) _forget(candidate);
      } else if (best == null || candidate.width > best.width) {
        best = candidate;
      }
    }
    return best == null
        ? null
        : _ArtworkImage(
            this,
            best,
            () => Future.error(StateError('Artwork preview was evicted')),
          );
  }

  void _forget(ArtworkImageKey key) {
    _knownKeys.remove(key);
    final identity = _identity(key);
    final variants = _variants[identity];
    variants?.remove(key);
    if (variants?.isEmpty == true) _variants.remove(identity);
  }

  void _scheduleTrim(int incoming) {
    // An unfocused desktop window can still be scrolling. Keep the working
    // set across quick switches, but trim to the same budget once idle.
    if (!_hidden) _idleTrim?.cancel();
    final target = _trimTarget;
    if (_idleTrim?.isActive != true &&
        cache.maximumSizeBytes > target &&
        (cache.currentSizeBytes + incoming > target ||
            cache.maximumSizeBytes > _base)) {
      _idleTrim = Timer(
        Duration(seconds: _hidden ? 1 : 15),
        () => trimIdleArtwork(targetBytes: _trimTarget),
      );
    }
  }

  // Reaching a still-resident poster near the eviction boundary signals a
  // return traversal. Allow 20% headroom before the first miss.
  void _onRevisit(ArtworkImageKey key) {
    if (_hidden ||
        _base >= _ceiling ||
        cache.maximumSizeBytes != _base ||
        cache.currentSizeBytes * 8 < _base * 7) {
      return;
    }
    final previous = _knownKeys[key];
    if (previous == null ||
        (_decodedBytes - previous) * 8 < _base * 7 ||
        !cache.statusForKey(key).keepAlive) {
      return;
    }
    cache.maximumSizeBytes = math.min(_ceiling, _base + _base ~/ 5);
    _scheduleTrim(0);
  }

  void _remember(ArtworkImageKey key, int decodedBytes) {
    final previous = _knownKeys.remove(key);
    final limit = cache.maximumSizeBytes;
    final ceiling = _growthLimit;
    if (previous != null &&
        !_hidden &&
        limit < ceiling &&
        cache.currentSizeBytes + decodedBytes > limit) {
      // A recent eviction followed by a miss indicates a looping working
      // set. A long one-way scan or distant revisit must not raise the cap.
      final distance = _decodedBytes - previous + decodedBytes;
      if (distance > limit && distance <= ceiling) {
        cache.maximumSizeBytes = math.min(ceiling, distance + distance ~/ 10);
      }
    }
    _scheduleTrim(decodedBytes);
    _decodedBytes += decodedBytes;
    _knownKeys[key] = _decodedBytes;
    (_variants[_identity(key)] ??= {}).add(key);
    while (_knownKeys.length > cache.maximumSize) {
      _forget(_knownKeys.keys.first);
    }
  }

  // ImageCache only retires pending entries on a successful frame. A failed
  // load must release its own entry, never a replacement after eviction.
  Future<ImageInfo> _load(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) async {
    final token = Object();
    _loads[key] = token;
    try {
      return await _decode(key, bytes);
    } catch (_) {
      if (identical(_loads[key], token)) cache.evict(key);
      rethrow;
    } finally {
      if (identical(_loads[key], token)) _loads.remove(key);
    }
  }

  // Native concurrency alone doesn't bound how many large frames can be
  // uploaded in a single burst. Pace only backlogged desktop poster work.
  final _burstClock = Stopwatch();
  int _burstBytes = 0;
  static const _burstWindow = Duration(milliseconds: 16);
  static const _burstLimit = 4 * 1024 * 1024;

  Future<ImageInfo> _decode(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) async {
    if (_disposed) throw ArtworkDecoderClosed();
    final data = await bytes();
    return decodes.run(() async {
      if (_disposed) throw ArtworkDecoderClosed();
      final poster =
          _desktop &&
          !key.backdrop &&
          key.width >= wallDecodeFloor &&
          key.width <= posterGridDecodeWidth;
      if (poster &&
          cache.pendingImageCount > decodes.maximum &&
          _burstBytes >= _burstLimit) {
        final remaining = _burstWindow - _burstClock.elapsed;
        if (remaining > Duration.zero) {
          await Future<void>.delayed(remaining);
          if (_disposed) throw ArtworkDecoderClosed();
        }
      }
      final buffer = await ui.ImmutableBuffer.fromUint8List(data);
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final ratio = math.min(
            1.0,
            math.min(key.width / width, key.height / height),
          );
          return ui.TargetImageSize(
            width: math.max(1, (width * ratio).round()),
            height: math.max(1, (height * ratio).round()),
          );
        },
      );
      try {
        final frame = await codec.getNextFrame();
        if (_disposed) {
          frame.image.dispose();
          throw ArtworkDecoderClosed();
        }
        final info = ImageInfo(image: frame.image);
        if (poster) {
          if (!_burstClock.isRunning || _burstClock.elapsed >= _burstWindow) {
            _burstBytes = 0;
            _burstClock
              ..reset()
              ..start();
          }
          _burstBytes += info.sizeBytes;
        }
        decodes.counters?.decoded++;
        _remember(key, info.sizeBytes);
        return info;
      } finally {
        codec.dispose();
      }
    });
  }

  /// Only start speculative reads for the current visible window. Never
  /// cancel in-flight frames that may also have visible listeners.
  Future<void> prewarm(
    List<({ArtworkImageKey key, Future<Uint8List> Function() bytes})>
    requests, {
    bool Function()? canContinue,
    void Function(ArtworkImageKey)? promote,
  }) async {
    if (_disposed ||
        _background ||
        requests.isEmpty ||
        canContinue?.call() == false) {
      return;
    }
    final generation = ++_warmGeneration;
    _wakeWorkers();
    var cursor = 0;
    Future<void> worker() async {
      while (!_disposed &&
          generation == _warmGeneration &&
          !_background &&
          cursor < requests.length &&
          canContinue?.call() != false) {
        // Share four speculative slots across rapid changes of viewport.
        if (_warming.length >= 4) {
          await (_warmSlot ??= Completer<void>()).future;
          continue;
        }
        final request = requests[cursor++];
        final status = cache.statusForKey(request.key);
        if (status.keepAlive || status.live || status.pending) continue;
        if (_warming.containsKey(request.key)) continue;
        // Reserve headroom for visible posters. A speculative miss must
        // not evict the returning rows or expand the adaptive budget.
        if (_desktop &&
            (cache.pendingImageCount - _warming.length >= decodes.maximum ||
                cache.currentSizeBytes * 8 >= cache.maximumSizeBytes * 7)) {
          return;
        }
        decodes.counters?.prewarmed++;
        final stream = image(
          request.key,
          request.bytes,
        ).resolve(ImageConfiguration.empty);
        final done = Completer<void>();
        final listener = ImageStreamListener(
          (info, _) {
            info.dispose();
            if (!done.isCompleted) done.complete();
          },
          onError: (Object error, StackTrace? stack) {
            if (!done.isCompleted) done.complete();
          },
        );
        _warming[request.key] = promote == null
            ? null
            : () => promote(request.key);
        stream.addListener(listener);
        try {
          await done.future;
        } finally {
          stream.removeListener(listener);
          _warming.remove(request.key);
          _wakeWorkers();
        }
      }
    }

    await Future.wait(
      List.generate(requests.length.clamp(0, 4), (_) => worker()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    _state = state;
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _hiddenTrim ??= Timer(const Duration(seconds: 5), () {
        // Keep late arrivals bounded until the window becomes visible again.
        _idleTrim?.cancel();
        final limit = cache.maximumSizeBytes;
        if (limit > hiddenBytes) {
          _foregroundLimit = limit;
          _hiddenEviction |= cache.currentSizeBytes > hiddenBytes;
          cache.maximumSizeBytes = hiddenBytes;
        }
        // ImageCache defers disposing evicted handles to post-frame. macOS
        // stops vsync while occluded. Drain once after the grace period,
        // never on each image or while paused, and never enable a frame loop.
        final binding = WidgetsBinding.instance;
        if (_hiddenEviction &&
            defaultTargetPlatform == TargetPlatform.macOS &&
            binding.lifecycleState == AppLifecycleState.hidden &&
            !binding.framesEnabled) {
          binding.scheduleWarmUpFrame();
        } else {
          binding.scheduleFrame();
        }
        _hiddenEviction = false;
      });
    } else {
      _hiddenTrim?.cancel();
      _hiddenTrim = null;
      _hiddenEviction = false;
      if (_foregroundLimit case final limit?) {
        cache.maximumSizeBytes = limit;
        _foregroundLimit = null;
      }
    }
    if (_background) {
      _warmGeneration++;
      _wakeWorkers();
    }
    if (_hidden) {
      _hiddenEviction |= cache.currentSizeBytes > backgroundBytes;
      trimIdleArtwork(targetBytes: backgroundBytes);
    } else {
      _scheduleTrim(0);
    }
  }

  void trimIdleArtwork({int targetBytes = _backgroundBytes}) {
    if (_disposed) return;
    _idleTrim?.cancel();
    _idleTrim = null;
    if (_foregroundLimit == null && cache.maximumSizeBytes > _base) {
      cache.maximumSizeBytes = _base;
      WidgetsBinding.instance.scheduleFrame();
    }
    if (cache.currentSizeBytes <= targetBytes) return;
    _warmGeneration++;
    // A player can reuse its window without a lifecycle change. Trim once
    // without leaving a reduced budget behind on return or failed launch.
    final limit = cache.maximumSizeBytes;
    cache.maximumSizeBytes = targetBytes;
    cache.maximumSizeBytes = limit;
    // ImageCache releases keep-alive handles after the next frame.
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  void didHaveMemoryPressure() {
    _idleTrim?.cancel();
    _warmGeneration++;
    _wakeWorkers();
    final hadImages = cache.currentSize > 0;
    if (_foregroundLimit == null) cache.maximumSizeBytes = _base;
    cache.clear();
    // Eviction only queues handle disposal. An idle visible window may
    // otherwise not produce another frame until the next interaction.
    if (hadImages) WidgetsBinding.instance.scheduleFrame();
    _variants.clear();
    _knownKeys.clear();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _hiddenTrim?.cancel();
    _wakeWorkers();
    _loads.clear();
    _idleTrim?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    cache.clear();
    cache.clearLiveImages();
    _variants.clear();
    _knownKeys.clear();
  }
}

class _ArtworkImage extends ImageProvider<ArtworkImageKey> {
  const _ArtworkImage(this.owner, this.key, this.bytes);
  final ArtworkImagePipeline owner;
  final ArtworkImageKey key;
  final Future<Uint8List> Function() bytes;
  @override
  Future<ArtworkImageKey> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(key);
  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    ArtworkImageKey key,
    ImageErrorListener handleError,
  ) {
    // A real tile joined an existing speculative stream. Promote its queued
    // download without starting a second byte read.
    owner._onRevisit(key);
    final counters = owner.decodes.counters;
    if (counters != null) {
      final status = owner.cache.statusForKey(key);
      if (status.pending) {
        counters.joined++;
      } else if (status.live || status.keepAlive) {
        counters.memory++;
      }
    }
    owner._warming[key]?.call();
    final completer = owner.cache.putIfAbsent(
      key,
      () =>
          stream.completer ??
          loadImage(
            key,
            PaintingBinding.instance.instantiateImageCodecWithSize,
          ),
      // Provider scopes can close the artwork cache while a remote byte
      // request is still being cancelled. That cancellation is an expected
      // lifecycle event, and must stay on the placeholder path instead of
      // surfacing as an uncaught Flutter image-resource error. Real failures
      // while the cache is alive still use Flutter's normal error handler.
      onError: (error, stackTrace) {
        if (!owner._disposed) handleError(error, stackTrace);
      },
    );
    if (completer != null && stream.completer == null) {
      stream.setCompleter(completer);
    }
  }

  @override
  ImageStreamCompleter loadImage(
    ArtworkImageKey key,
    ImageDecoderCallback decode,
  ) => _ArtworkImageStreamCompleter(owner, owner._load(key, bytes));
  @override
  Future<ImageCacheStatus?> obtainCacheStatus({
    required ImageConfiguration configuration,
    ImageErrorListener? handleError,
  }) async => owner.cache.statusForKey(key);
  @override
  Future<bool> evict({
    ImageCache? cache,
    ImageConfiguration configuration = ImageConfiguration.empty,
  }) async => (cache ?? owner.cache).evict(key);
  @override
  bool operator ==(Object other) =>
      other is _ArtworkImage &&
      identical(other.owner, owner) &&
      other.key == key;
  @override
  int get hashCode => Object.hash(owner, key);
}

/// A provider can be disposed while a remote poster request is in flight.
/// Cancellation is expected during route teardown and must not be reported as
/// a failed image resource after the cache has already been closed.
class _ArtworkImageStreamCompleter extends OneFrameImageStreamCompleter {
  _ArtworkImageStreamCompleter(this.owner, Future<ImageInfo> image)
    : super(image) {
    owner.decodes.counters?.streams++;
  }

  @override
  void onDisposed() {
    owner.decodes.counters?.streams--;
    super.onDisposed();
  }

  final ArtworkImagePipeline owner;

  @override
  void reportError({
    DiagnosticsNode? context,
    required Object exception,
    StackTrace? stack,
    InformationCollector? informationCollector,
    bool silent = false,
  }) {
    if (!hasListeners) return;
    // The byte source can shut down before the image cache. Its pending
    // listener has no error callback. Still deliver the failure to live
    // subscribers so awaiting preloads can finish.
    if (exception is MediaLibraryClosed ||
        (owner._disposed &&
            (exception is ScanCancelled ||
                exception is ArtworkDecoderClosed))) {
      addEphemeralErrorListener((_, _) {});
    }
    super.reportError(
      context: context,
      exception: exception,
      stack: stack,
      informationCollector: informationCollector,
      silent: silent,
    );
  }
}
