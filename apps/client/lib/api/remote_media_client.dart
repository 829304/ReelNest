import 'dart:io';
import 'dart:typed_data';

import '../domain/media_source.dart';
import '../domain/remote_media_metadata.dart';
import 'emby/emby_detail.dart';
import 'remote_download.dart';
import 'emby/emby_item.dart';
import 'emby/emby_season.dart';
import 'emby/emby_playback.dart';
import 'emby/emby_quality.dart';
import 'emby/emby_subtitle.dart';
import 'remote_media_models.dart';

/// Operations consumed by the shared remote library pipeline. The existing
/// model names and stored session encoding are shared with Emby for compatibility.
abstract interface class RemoteMediaClient {
  Future<EmbySession> authenticate(
    String server,
    String username,
    String password, {
    ScanCancellation? cancellation,
    required MediaSourceKind kind,
  });

  Future<List<EmbyLibrary>> libraries(
    EmbySession session, {
    ScanCancellation? cancellation,
  });

  Future<RemoteMediaPolicy> validate(
    EmbySession session, {
    ScanCancellation? cancellation,
  });

  Future<EmbyPlaybackResource> preparePlayback(
    EmbySession session,
    RemoteMediaMetadata item, {
    bool audio = false,
    EmbyVideoQuality quality = EmbyVideoQuality.source,
    Duration start = Duration.zero,
    String? playSessionId,
    ScanCancellation? cancellation,
  });

  Future<void> reportPlayback(
    EmbySession session, {
    required String itemId,
    required String playSessionId,
    required EmbyPlaybackPhase phase,
    required Duration position,
    required Duration duration,
    required bool paused,
    bool transcoding = false,
    String? mediaSourceId,
    ScanCancellation? cancellation,
  });

  Future<void> setUserFlag(
    EmbySession session,
    String itemId, {
    required bool favorite,
    required bool value,
    ScanCancellation? cancellation,
  });

  /// Server-ordered in-progress episodes for a series (Emby/Jellyfin Resume).
  Future<List<String>> resumeItemIds(
    EmbySession session, {
    String? parentId,
    int limit = 20,
    ScanCancellation? cancellation,
  });

  Future<EmbyDetail> detail(
    EmbySession session,
    String itemId, {
    String? mediaSourceId,
    ScanCancellation? cancellation,
  });

  /// Remote image candidates when the server has no local artwork.
  Future<List<EmbyRemoteImage>> remoteImages(
    EmbySession session,
    String itemId, {
    ScanCancellation? cancellation,
  });

  /// Season metadata (including image identities) for one series.
  Future<List<EmbySeason>> seasons(
    EmbySession session,
    String seriesId, {
    ScanCancellation? cancellation,
  });

  /// Similar movies/series for one work; empty when unsupported.
  Future<List<EmbySimilarItem>> similar(
    EmbySession session,
    String itemId, {
    ScanCancellation? cancellation,
  });

  Future<List<EmbySubtitle>> subtitles(
    EmbySession session,
    String itemId,
    String? mediaSourceId, {
    ScanCancellation? cancellation,
  });

  Future<Uint8List> subtitle(
    EmbySession session,
    EmbySubtitle stream, {
    ScanCancellation? cancellation,
  });

  Future<EmbyItemPage> itemPage(
    EmbySession session, {
    String? parentId,
    required int start,
    int limit = 300,
    bool videosOnly = false,
    bool episodesOnly = false,
    String? personKey,
    ScanCancellation? cancellation,
  });

  Future<EmbyItemPage> musicPage(
    EmbySession session, {
    required String? parentId,
    required int start,
    ScanCancellation? cancellation,
  });

  Future<Uint8List> artwork(
    EmbySession session,
    String itemId, {
    bool backdrop = false,
    int index = 0,
    int? maxWidth,
    ScanCancellation? cancellation,
  });

  /// Server-stored transparent title logo when the item has one.
  Future<Uint8List?> logo(
    EmbySession session,
    String itemId, {
    int? maxWidth,
    ScanCancellation? cancellation,
  });

  void close();

  Future<RemoteDownloadProgress> download(
    EmbyPlaybackResource resource,
    File destination,
    ScanCancellation cancellation, {
    String? etag,
    void Function(RemoteDownloadProgress)? onProgress,
  });
}
