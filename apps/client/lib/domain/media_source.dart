import 'source_media_type.dart';
import 'remote_media_metadata.dart';
import 'remote_media_policy.dart';
import 'source_options.dart';

enum MediaSourceKind {
  localFolder('本地文件夹'),
  removableDrive('移动硬盘'),
  mountedNas('已挂载 NAS'),
  networkDevice('网络设备'),
  ftp('FTP / FTPS'),
  emby('Emby'),
  jellyfin('Jellyfin'),
  plex('Plex'),
  url('URL 媒体源');

  const MediaSourceKind(this.label);
  final String label;

  /// Shared MediaBrowser protocol; provider identity and branding stay distinct.
  bool get isEmbyCompatible => this == emby || this == jellyfin;
  bool get isRemoteVideoSource => isEmbyCompatible || this == plex;
  bool get isDirectorySource => isFileSource || this == ftp;
  bool get isFileSource => switch (this) {
    localFolder || removableDrive || mountedNas || networkDevice => true,
    _ => false,
  };
}

class MediaSource {
  const MediaSource({
    required this.id,
    required this.kind,
    required this.name,
    required this.location,
    this.recursive = true,
    this.ignoreHidden = true,
    this.mediaType = SourceMediaType.auto,
    this.minimumFileSize = 50 * 1024 * 1024,
    this.options = const SourceOptions.defaults(),
    required this.createdAt,
    required this.updatedAt,
    this.lastScan,
    this.itemCount = 0,
    this.missingCount = 0,
    this.accessIdentity,
  });

  final String id;
  final MediaSourceKind kind;
  final String name;
  final String location;
  final bool recursive;
  final bool ignoreHidden;
  final SourceMediaType mediaType;
  final int minimumFileSize;
  final SourceOptions options;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Successful scan/snapshot for the current scope. Emby scope expansion
  /// invalidates this marker without deleting the previously indexed media.
  final DateTime? lastScan;

  /// File sources count media files; Emby counts all indexed entries including
  /// series, matching the complete-sync summary shown on the source card.
  final int itemCount;
  final int missingCount;
  final String? accessIdentity;
}

/// A source-scoped identity. A path/remote ID alone is not globally unique.
typedef MediaIdentity = ({String sourceId, String localId});

class IndexedMedia {
  const IndexedMedia({
    required this.identity,
    required this.title,
    required this.type,
    required this.bytes,
    required this.modified,
    this.missing = false,
    this.year,
    this.seasonNumber,
    this.episodeNumber,
    this.seriesDirectory,
    this.isSeries = false,
    this.parentId,
    this.originalTitle,
    this.overview,
    this.posterPath,
    this.backdropPath,
    this.updatedAt,
    this.remote,
    this.explicitVersion = false,
  });

  final MediaIdentity identity;
  final String title;
  final String type;
  final int bytes;
  final DateTime modified;
  final bool missing;
  final int? year;
  final int? seasonNumber;
  final int? episodeNumber;

  /// Portable paths relative to the source root, so remounts preserve artwork.
  final String? seriesDirectory;
  final bool isSeries;
  final String? parentId;
  final String? originalTitle;
  final String? overview;
  final String? posterPath;
  final String? backdropPath;
  final DateTime? updatedAt;
  final RemoteMediaMetadata? remote;

  /// Session-only. An explicit selection must never fall back to another file.
  final bool explicitVersion;

  IndexedMedia withPlaybackResource(RemoteMediaMetadata resource, int size) =>
      IndexedMedia(
        identity: identity,
        title: title,
        type: type,
        bytes: size,
        modified: modified,
        missing: missing,
        year: year,
        seasonNumber: seasonNumber,
        episodeNumber: episodeNumber,
        seriesDirectory: seriesDirectory,
        isSeries: isSeries,
        parentId: parentId,
        originalTitle: originalTitle,
        overview: overview,
        posterPath: posterPath,
        backdropPath: backdropPath,
        updatedAt: updatedAt,
        remote: resource,
        explicitVersion: true,
      );

  /// AppState.classifiedEmbyTopLevelItem: display classification only.
  /// Stored type, episode hierarchy and playback identity stay unchanged.
  String get displayType {
    final metadata = remote;
    if (metadata == null || parentId != null || type == 'music') return type;
    return RemoteLibraryClassificationPolicy.inferredMediaType(
      type: type,
      libraryName: metadata.libraryName,
      genres: metadata.genres,
      collectionType: metadata.collectionType,
    );
  }

  String? get filePath => isSeries ? null : identity.localId;

  String get episodeLabel => formatEpisodeLabel(seasonNumber, episodeNumber);

  static String formatEpisodeLabel(int? seasonNumber, int? episodeNumber) {
    if (seasonNumber != null && episodeNumber != null) {
      return 'S${seasonNumber.toString().padLeft(2, '0')}E${episodeNumber.toString().padLeft(2, '0')}';
    }
    if (episodeNumber != null) {
      return '第 ${episodeNumber.toString().padLeft(2, '0')} 集';
    }
    return '剧集';
  }

  String get cardTitle => type == 'episode' ? '$episodeLabel  $title' : title;
}

class IndexedSeason {
  const IndexedSeason({required this.number, required this.episodeCount});
  final int? number;
  final int episodeCount;
  String get key => number?.toString() ?? 'unspecified';
  String get title => number == null
      ? '未分季'
      : number == 0
      ? '特别篇'
      : '第 $number 季';
}

class IndexedMediaPage {
  const IndexedMediaPage({required this.items, required this.total});
  final List<IndexedMedia> items;
  final int total;
}

class MediaLibraryClosed extends SourceFailure {
  const MediaLibraryClosed() : super('媒体库已关闭。');
}

class SourceFailure implements Exception {
  const SourceFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class ScanCancelled implements Exception {
  const ScanCancelled();
}

class ScanCancellation {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  final _listeners = <void Function()>{};
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in _listeners.toList()) {
      listener();
    }
    _listeners.clear();
  }

  void Function() listen(void Function() listener) {
    check();
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  void check() {
    if (_cancelled) throw const ScanCancelled();
  }
}
