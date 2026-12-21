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
      ? logicalWidth * pixelRatio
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
    int maximumBytes = 512 * 1024 * 1024,
    int maximumImages = 1800,
  }) {
    cache.maximumSizeBytes = maximumBytes;
    cache.maximumSize = maximumImages;
    WidgetsBinding.instance.addObserver(this);
  }
  final ArtworkDecodeQueue decodes;
  // Keep roughly one home screen of recently decoded artwork. Live image
  // listeners retain their pixels independently of the LRU.
  static const _backgroundBytes = 96 * 1024 * 1024;
  static const _idleBytes = 2 * _backgroundBytes;
  Timer? _idleTrim;
  bool _background = false;
  final cache = ImageCache();
  final _variants = <_ArtworkIdentity, Set<ArtworkImageKey>>{};
  final _knownKeys = <ArtworkImageKey>{};
  bool _disposed = false;
  int _warmGeneration = 0;
  ImageProvider<ArtworkImageKey> image(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) => _ArtworkImage(this, key, bytes);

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
        _forget(candidate);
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

  void _remember(ArtworkImageKey key, int decodedBytes) {
    // Let active scrolling use the full cache. Retire older pages once new
    // decodes stop, including work that finished after the window lost focus.
    _idleTrim?.cancel();
    final target = _background ? _backgroundBytes : _idleBytes;
    if (cache.maximumSizeBytes > target &&
        cache.currentSizeBytes + decodedBytes > target) {
      _idleTrim = Timer(
        Duration(seconds: _background ? 1 : 15),
        () => trimIdleArtwork(
          targetBytes: _background ? _backgroundBytes : _idleBytes,
        ),
      );
    }
    _knownKeys.remove(key);
    _knownKeys.add(key);
    (_variants[_identity(key)] ??= {}).add(key);
    while (_knownKeys.length > cache.maximumSize) {
      _forget(_knownKeys.first);
    }
  }

  Future<ImageInfo> _decode(
    ArtworkImageKey key,
    Future<Uint8List> Function() bytes,
  ) async {
    if (_disposed) throw StateError('Artwork cache closed');
    final data = await bytes();
    return decodes.run(() async {
      if (_disposed) throw StateError('Artwork cache closed');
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
          throw StateError('Artwork cache closed');
        }
        final info = ImageInfo(image: frame.image);
        _remember(key, info.sizeBytes);
        return info;
      } finally {
        codec.dispose();
      }
    });
  }

  /// Only the upcoming poster window is decoded; no listener outlives warmup.
  Future<void> prewarm(
    List<({ArtworkImageKey key, Future<Uint8List> Function() bytes})> requests,
  ) async {
    final generation = ++_warmGeneration;
    var cursor = 0;
    Future<void> worker() async {
      while (!_disposed &&
          generation == _warmGeneration &&
          cursor < requests.length) {
        final request = requests[cursor++];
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
        stream.addListener(listener);
        try {
          await done.future;
        } finally {
          stream.removeListener(listener);
        }
      }
    }

    await Future.wait(
      List.generate(requests.length.clamp(0, 4), (_) => worker()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _background = state != AppLifecycleState.resumed;
    if (_background) trimIdleArtwork();
  }

  void trimIdleArtwork({int targetBytes = _backgroundBytes}) {
    if (_disposed) return;
    _idleTrim?.cancel();
    _idleTrim = null;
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
    cache.clear();
    _variants.clear();
    _knownKeys.clear();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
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
  ) => _ArtworkImageStreamCompleter(owner, owner._decode(key, bytes));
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
    : super(image);

  final ArtworkImagePipeline owner;

  @override
  void reportError({
    DiagnosticsNode? context,
    required Object exception,
    StackTrace? stack,
    InformationCollector? informationCollector,
    bool silent = false,
  }) {
    if (owner._disposed && exception is ScanCancelled) return;
    super.reportError(
      context: context,
      exception: exception,
      stack: stack,
      informationCollector: informationCollector,
      silent: silent,
    );
  }
}
