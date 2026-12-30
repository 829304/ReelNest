import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/painting.dart' show Color, HSLColor;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:path/path.dart' as p;

import '../../../api/emby/emby_detail.dart';
import '../../../domain/media_source.dart';
import '../../../domain/remote_media_metadata.dart';
import '../../../storage/runtime_storage_paths.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';

/// Artwork-derived palette for the single movie detail page.
///
/// The palette only describes ambient color choices; widgets remain
/// responsible for contrast checks and fallback when `isDark` changes.
class IosAmbientPalette {
  const IosAmbientPalette({
    required this.background,
    required this.average,
    required this.isDark,
    required this.topIsDark,
  });

  final Color background, average;
  final bool isDark, topIsDark;

  @override
  bool operator ==(Object other) =>
      other is IosAmbientPalette &&
      other.background == background &&
      other.average == average &&
      other.isDark == isDark &&
      other.topIsDark == topIsDark;

  @override
  int get hashCode => Object.hash(background, average, isDark, topIsDark);
}

/// Home-page ambient palette published by [IosHomePage] so the shell dock can
/// tint its glass alongside the currently displayed hero artwork.
class IosHomeAmbient extends Notifier<IosAmbientPalette?> {
  @override
  IosAmbientPalette? build() => null;

  void update(IosAmbientPalette? value) {
    if (state != value) state = value;
  }
}

final iosHomeAmbientProvider =
    NotifierProvider<IosHomeAmbient, IosAmbientPalette?>(IosHomeAmbient.new);

const double iosTitleLogoMaxWidth = 160;
const double iosTitleLogoMaxHeight = 72;

enum IosDetailPosterSource { embyTextless, tmdbTextless, cover, placeholder }

class IosMovieArtwork {
  const IosMovieArtwork({
    required this.bytes,
    required this.palette,
    this.remote = false,
    this.source = IosDetailPosterSource.cover,
  });

  final Uint8List bytes;
  final IosAmbientPalette palette;
  final bool remote;
  final IosDetailPosterSource source;
}

typedef IosMovieArtworkKey = ({
  MediaIdentity identity,
  int revision,
  bool hasPoster,
});

/// Shared detail-poster candidate. Emby RemoteImages maps into this now;
/// a future user-key TMDB source can reuse the exact same selection rules.
class IosDetailPosterCandidate {
  const IosDetailPosterCandidate({
    required this.url,
    required this.type,
    this.language,
    this.width,
    this.height,
    this.score,
    this.votes,
    this.provider,
    this.source = IosDetailPosterSource.embyTextless,
  });

  final String url, type;
  final String? language, provider;
  final int? width, height, votes;
  final double? score;
  final IosDetailPosterSource source;
}

double _candidateScore(IosDetailPosterCandidate candidate) {
  final value = candidate.score;
  if (value == null || !value.isFinite || value <= 0 || value > 100) return 0;
  return value;
}

int _candidateArea(IosDetailPosterCandidate candidate) =>
    (candidate.width ?? 0) * (candidate.height ?? 0);

bool _isBetterCandidate(
  IosDetailPosterCandidate a,
  IosDetailPosterCandidate b,
) {
  final score = _candidateScore(a).compareTo(_candidateScore(b));
  if (score != 0) return score > 0;
  final votes = (a.votes ?? 0).compareTo(b.votes ?? 0);
  if (votes != 0) return votes > 0;
  final area = _candidateArea(a).compareTo(_candidateArea(b));
  if (area != 0) return area > 0;
  return a.url.compareTo(b.url) < 0;
}

/// Selects a textless portrait Primary poster:
/// language null/empty/xx, portrait dimensions when present, deduplicated by
/// URL, sorted by sanitized score -> votes -> pixel area -> stable URL.
IosDetailPosterCandidate? selectTextlessPoster(
  Iterable<IosDetailPosterCandidate> candidates,
) {
  final byUrl = <String, IosDetailPosterCandidate>{};
  for (final candidate in candidates) {
    if (candidate.type.trim().toLowerCase() != 'primary') continue;
    final language = candidate.language?.trim().toLowerCase();
    if (language != null &&
        language.isNotEmpty &&
        language != 'xx' &&
        language != 'null') {
      continue;
    }
    final width = candidate.width ?? 0;
    final height = candidate.height ?? 0;
    if (width > 0 && height > 0 && height <= width) continue;
    final existing = byUrl[candidate.url];
    if (existing == null || _isBetterCandidate(candidate, existing)) {
      byUrl[candidate.url] = candidate;
    }
  }
  if (byUrl.isEmpty) return null;
  final values = byUrl.values.toList();
  values.sort((a, b) {
    if (_isBetterCandidate(a, b)) return -1;
    if (_isBetterCandidate(b, a)) return 1;
    return 0;
  });
  return values.first;
}

IosDetailPosterCandidate _fromEmbyRemoteImage(EmbyRemoteImage image) =>
    IosDetailPosterCandidate(
      url: image.url,
      type: image.type,
      language: image.language,
      width: image.width,
      height: image.height,
      score: image.communityRating,
      votes: image.voteCount,
      provider: image.provider,
    );

typedef IosMovieRemoteArtworkKey = ({MediaIdentity identity, int revision});

IndexedMedia _artworkItem(String sourceId, String itemId) => IndexedMedia(
  identity: (sourceId: sourceId, localId: itemId),
  title: '',
  type: 'movie',
  bytes: 0,
  modified: DateTime.fromMillisecondsSinceEpoch(0),
  remote: RemoteMediaMetadata(externalId: itemId),
);

Future<IosMovieArtwork?> _resolveRemoteArtwork(
  Future<List<EmbyRemoteImage>> Function(IndexedMedia item) load,
  String sourceId,
  String itemId,
) async {
  try {
    final images = await load(_artworkItem(sourceId, itemId));
    final selected = selectTextlessPoster(
      images
          .where((image) => _safeRemoteArtworkUrl(image.url))
          .map(_fromEmbyRemoteImage),
    );
    if (selected == null) return null;
    final bytes = await _downloadRemoteImage(selected.url);
    if (bytes == null || bytes.isEmpty) return null;
    final palette = await _extractPalette(bytes);
    if (palette == null) return null;
    return IosMovieArtwork(
      bytes: bytes,
      palette: palette,
      remote: true,
      source: selected.source,
    );
  } catch (_) {
    return null;
  }
}

/// Resolves a textless hero poster from the user's Emby server RemoteImages
/// endpoint. Returns null on any failure/absence so the page keeps the poster
/// wall cover fallback.
final iosMovieRemoteArtworkProvider = FutureProvider.autoDispose
    .family<IosMovieArtwork?, IosMovieRemoteArtworkKey>((ref, key) async {
      try {
        final item = await ref
            .watch(sourceRepositoryProvider)
            .media(key.identity);
        final externalId = item.remote?.externalId ?? item.identity.localId;
        return await _resolveRemoteArtwork(
          (candidate) =>
              ref.watch(embyConnectionProvider).remoteImages(candidate),
          key.identity.sourceId,
          externalId,
        );
      } catch (_) {
        return null;
      }
    }, retry: (_, _) => null);

typedef IosSeasonArtworkKey = ({
  String sourceId,
  String seasonId,
  int revision,
});

/// Season-specific textless poster from the same RemoteImages selector.
/// Failure/absence returns null so the detail page falls back to the series.
final iosSeasonRemoteArtworkProvider = FutureProvider.autoDispose
    .family<IosMovieArtwork?, IosSeasonArtworkKey>((ref, key) async {
      return _resolveRemoteArtwork(
        (candidate) =>
            ref.watch(embyConnectionProvider).remoteImages(candidate),
        key.sourceId,
        key.seasonId,
      );
    }, retry: (_, _) => null);

typedef IosSeasonCoverArtworkKey = ({
  String sourceId,
  String seasonId,
  int revision,
  bool hasPoster,
});

final iosSeasonCoverArtworkProvider = FutureProvider.autoDispose
    .family<IosMovieArtwork?, IosSeasonCoverArtworkKey>((ref, key) async {
      if (!key.hasPoster) return null;
      try {
        final bytes = await ref.watch(
          embyDetailImageProvider((
            sourceId: key.sourceId,
            itemId: key.seasonId,
            backdrop: false,
            index: 0,
            width: 720,
            revision: key.revision,
          )).future,
        );
        if (bytes.isEmpty) return null;
        final palette = await _extractPalette(bytes);
        if (palette == null) return null;
        return IosMovieArtwork(
          bytes: bytes,
          palette: palette,
          source: IosDetailPosterSource.cover,
        );
      } catch (_) {
        return null;
      }
    }, retry: (_, _) => null);

typedef IosMovieCoverArtworkKey = ({
  MediaIdentity identity,
  int revision,
  bool hasPoster,
});

/// Poster-wall cover fallback: the same local Emby Primary poster the wall
/// uses. No local backdrop fallback is used for the detail hero.
final iosMovieCoverArtworkProvider = FutureProvider.autoDispose
    .family<IosMovieArtwork?, IosMovieCoverArtworkKey>((ref, key) async {
      if (!key.hasPoster) return null;
      try {
        final bytes = await ref.watch(
          embyDetailImageProvider((
            sourceId: key.identity.sourceId,
            itemId: key.identity.localId,
            backdrop: false,
            index: 0,
            width: 720,
            revision: key.revision,
          )).future,
        );
        if (bytes.isEmpty) return null;
        final palette = await _extractPalette(bytes);
        if (palette == null) return null;
        return IosMovieArtwork(
          bytes: bytes,
          palette: palette,
          source: IosDetailPosterSource.cover,
        );
      } catch (_) {
        return null;
      }
    }, retry: (_, _) => null);

class IosMovieLogo {
  const IosMovieLogo({required this.bytes, required this.luminance});

  final Uint8List bytes;
  final double luminance;
}

double _relativeLuminance(Color color) {
  double channel(double value) => value <= .03928
      ? value / 12.92
      : math.pow((value + .055) / 1.055, 2.4).toDouble();
  return .2126 * channel(color.r) +
      .7152 * channel(color.g) +
      .0722 * channel(color.b);
}

/// A bright logo over a bright ambient background (or dark over dark) loses
/// contrast; in that case the page falls back to the neutral text title.
bool iosLogoContrasts(IosMovieLogo logo, IosAmbientPalette? palette) {
  if (palette == null) return true;
  final background = _relativeLuminance(palette.background);
  final a = math.max(logo.luminance, background);
  final b = math.min(logo.luminance, background);
  return (a + .05) / (b + .05) >= 2.0;
}

typedef IosMovieLogoKey = ({MediaIdentity identity, int revision});

final _logoMemory = <String, IosMovieLogo>{};
final _logoMisses = <String>{};

/// Emby-local transparent Logo artwork (for example the Akira brush logo).
/// Only used when the detail's ImageTags has Logo; failures fall back to text.
Future<IosMovieLogo?> _resolveLogo(
  Future<Uint8List?> Function(IndexedMedia item) load,
  String sourceId,
  String itemId,
  int revision,
) async {
  final cacheKey = '$sourceId|$itemId|$revision';
  final cached = _logoMemory[cacheKey];
  if (cached != null) return cached;
  if (_logoMisses.contains(cacheKey)) return null;
  try {
    final bytes = await load(_artworkItem(sourceId, itemId));
    if (bytes == null || bytes.isEmpty || bytes.length > 4 * 1024 * 1024) {
      if (_logoMisses.length >= 16) _logoMisses.remove(_logoMisses.first);
      _logoMisses.add(cacheKey);
      return null;
    }
    final average = (await _extractPalette(bytes))?.average;
    final ch = average == null ? 1.0 : _relativeLuminance(average);
    final logo = IosMovieLogo(bytes: bytes, luminance: ch);
    if (_logoMemory.length >= 8 && !_logoMemory.containsKey(cacheKey)) {
      _logoMemory.remove(_logoMemory.keys.first);
    }
    _logoMemory[cacheKey] = logo;
    return logo;
  } catch (_) {
    if (_logoMisses.length >= 16) _logoMisses.remove(_logoMisses.first);
    _logoMisses.add(cacheKey);
    return null;
  }
}

final iosMovieLogoProvider = FutureProvider.autoDispose
    .family<IosMovieLogo?, IosMovieLogoKey>((ref, key) async {
      try {
        final item = await ref
            .watch(sourceRepositoryProvider)
            .media(key.identity);
        return await _resolveLogo(
          (candidate) =>
              ref.watch(embyConnectionProvider).logo(candidate, maxWidth: 900),
          key.identity.sourceId,
          item.remote?.externalId ?? item.identity.localId,
          key.revision,
        );
      } catch (_) {
        return null;
      }
    }, retry: (_, _) => null);

typedef IosSeasonLogoKey = ({String sourceId, String seasonId, int revision});

final iosSeasonLogoProvider = FutureProvider.autoDispose
    .family<IosMovieLogo?, IosSeasonLogoKey>((ref, key) async {
      return _resolveLogo(
        (candidate) =>
            ref.watch(embyConnectionProvider).logo(candidate, maxWidth: 900),
        key.sourceId,
        key.seasonId,
        key.revision,
      );
    }, retry: (_, _) => null);

/// Removes cached remote poster/backdrop files and clears the in-memory LRU.
Future<int> clearIosRemoteArtworkCache() async {
  _remoteArtworkMemory.clear();
  try {
    final root = RuntimeStoragePaths.current;
    final cache = await root.managedCache();
    final directory = Directory(p.join(cache.path, 'ios-remote-artwork'));
    if (!await directory.exists()) return 0;
    var removed = 0;
    await for (final entity in directory.list()) {
      if (entity is File) {
        await entity.delete();
        removed++;
      }
    }
    return removed;
  } catch (_) {
    return 0;
  }
}

final iosClearArtworkCacheProvider = Provider<Future<int> Function()>(
  (_) => clearIosRemoteArtworkCache,
);

Future<void> _pruneRemoteArtworkCache(
  Directory directory, {
  required String keepPath,
}) async {
  try {
    final files = <File>[];
    await for (final entity in directory.list()) {
      if (entity is File && entity.path.endsWith('.img')) files.add(entity);
    }
    if (files.length <= 120) return;
    final entries = <(File, DateTime, int)>[];
    for (final file in files) {
      try {
        final stat = await file.stat();
        entries.add((file, stat.modified, stat.size));
      } catch (_) {
        // Ignore files removed concurrently by another cache write.
      }
    }
    entries.sort((a, b) => b.$2.compareTo(a.$2));
    const maxFiles = 120;
    const maxBytes = 64 * 1024 * 1024;
    var kept = 0;
    var bytes = 0;
    for (final (file, _, size) in entries) {
      final keep = file.path == keepPath;
      final withinLimit = kept < maxFiles && bytes + size <= maxBytes;
      if (keep || withinLimit) {
        kept++;
        bytes += size;
      } else {
        try {
          await file.delete();
        } catch (_) {
          // Best-effort cache pruning.
        }
      }
    }
  } catch (_) {
    // Cache housekeeping must never fail a download.
  }
}

const _allowedRemoteArtworkHosts = {
  'image.tmdb.org',
  'image.themoviedb.org',
  'assets.fanart.tv',
  'fanart.tv',
};

bool _safeRemoteArtworkUrl(String value) {
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      !_allowedRemoteArtworkHosts.contains(uri.host.toLowerCase())) {
    return false;
  }
  return true;
}

final _remoteArtworkMemory = <String, Uint8List>{};

Future<Uint8List?> _downloadRemoteImage(String url) async {
  final memory = _remoteArtworkMemory[url];
  if (memory != null && memory.isNotEmpty) return memory;
  final digest = sha256.convert(url.codeUnits).toString();
  File? cacheFile;
  try {
    final root = RuntimeStoragePaths.current;
    final cache = await root.managedCache();
    final directory = Directory(p.join(cache.path, 'ios-remote-artwork'));
    if (!await directory.exists()) await directory.create(recursive: true);
    cacheFile = File(p.join(directory.path, '$digest.img'));
    if (await cacheFile.exists()) {
      final data = await cacheFile.readAsBytes();
      if (data.isNotEmpty && data.length <= 8 * 1024 * 1024) {
        _rememberRemoteBytes(url, data);
        return data;
      }
    }
  } catch (_) {
    cacheFile = null;
  }

  HttpClient? client;
  try {
    client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    final request = await client.getUrl(Uri.parse(url));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, 'ReelNest/0.1.0');
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      await response.drain<void>();
      return null;
    }
    final contentType = response.headers.contentType?.mimeType ?? '';
    if (!contentType.startsWith('image/')) {
      await response.drain<void>();
      return null;
    }
    final builder = BytesBuilder(copy: false);
    const limit = 8 * 1024 * 1024;
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      if (builder.length + chunk.length > limit) {
        return null;
      }
      builder.add(chunk);
    }
    final data = builder.takeBytes();
    if (data.isEmpty) return null;
    _rememberRemoteBytes(url, data);
    if (cacheFile != null) {
      try {
        final temp = File('${cacheFile.path}.tmp');
        await temp.writeAsBytes(data, flush: true);
        if (await cacheFile.exists()) await cacheFile.delete();
        await temp.rename(cacheFile.path);
        final directory = cacheFile.parent;
        await _pruneRemoteArtworkCache(directory, keepPath: cacheFile.path);
      } catch (_) {
        // Best effort cache; memory bytes are still valid for this session.
      }
    }
    return data;
  } catch (_) {
    return null;
  } finally {
    client?.close(force: true);
  }
}

void _rememberRemoteBytes(String url, Uint8List data) {
  if (_remoteArtworkMemory.length >= 8 &&
      !_remoteArtworkMemory.containsKey(url)) {
    _remoteArtworkMemory.remove(_remoteArtworkMemory.keys.first);
  }
  _remoteArtworkMemory[url] = data;
}

Future<IosAmbientPalette?> _extractPalette(Uint8List bytes) async {
  ui.Codec? codec;
  ui.Image? image;
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (width, height) {
        final longest = math.max(width, height);
        final scale = longest > 48 ? 48 / longest : 1.0;
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    final frame = await codec.getNextFrame();
    image = frame.image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return null;
    final pixels = data.buffer.asUint8List();
    final width = image.width;
    final height = image.height;
    if (width <= 0 || height <= 0 || pixels.length < width * height * 4) {
      return null;
    }
    var sr = 0.0, sg = 0.0, sb = 0.0, sw = 0.0;
    var tr = 0.0, tg = 0.0, tb = 0.0, tw = 0.0;
    final topRows = math.max(1, (height * .3).ceil());
    for (var y = 0; y < height; y += 2) {
      for (var x = 0; x < width; x += 2) {
        final offset = (y * width + x) * 4;
        final alpha = pixels[offset + 3];
        if (alpha < 32) continue;
        final r = pixels[offset] / 255.0;
        final g = pixels[offset + 1] / 255.0;
        final b = pixels[offset + 2] / 255.0;
        final weight = alpha / 255.0;
        sr += r * weight;
        sg += g * weight;
        sb += b * weight;
        sw += weight;
        if (y < topRows) {
          tr += r * weight;
          tg += g * weight;
          tb += b * weight;
          tw += weight;
        }
      }
    }
    if (sw <= 0) return null;
    final avg = Color.fromARGB(
      255,
      (sr / sw * 255).round().clamp(0, 255),
      (sg / sw * 255).round().clamp(0, 255),
      (sb / sw * 255).round().clamp(0, 255),
    );
    final r = avg.r;
    final g = avg.g;
    final b = avg.b;
    final luminance = .299 * r + .587 * g + .114 * b;
    final isDark = luminance < .52;
    final hsl = HSLColor.fromColor(avg);
    final Color background;
    if (isDark) {
      // Keep the page closer to the poster's own color instead of turning a
      // saturated dark poster (for example red Akira) into near-black maroon.
      final lightness = (hsl.lightness + .06).clamp(.27, .44);
      background = HSLColor.fromAHSL(
        1,
        hsl.hue,
        hsl.saturation.clamp(.36, .68),
        lightness,
      ).toColor();
    } else {
      final lightness = (hsl.lightness + .26).clamp(.88, .94);
      background = HSLColor.fromAHSL(
        1,
        hsl.hue,
        (hsl.saturation * .34).clamp(.04, .18),
        lightness,
      ).toColor();
    }
    final topLum = tw > 0
        ? .299 * (tr / tw) + .587 * (tg / tw) + .114 * (tb / tw)
        : luminance;
    return IosAmbientPalette(
      background: background,
      average: avg,
      isDark: isDark,
      topIsDark: topLum < .56,
    );
  } catch (_) {
    return null;
  } finally {
    image?.dispose();
    codec?.dispose();
  }
}
