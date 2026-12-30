import '../../../../domain/media_source.dart';
import '../../domain/playback_media_source.dart';

/// Route payload for the single iOS full-screen player.
class IosPlaybackRequest {
  const IosPlaybackRequest({
    required this.identity,
    required this.title,
    this.subtitle,
    this.startAt,
    this.remoteMedia = false,
    this.source,
  });

  final MediaIdentity identity;
  final String title;
  final String? subtitle;

  /// Selected Emby/Jellyfin/Plex media version for this item, when multiple
  /// MediaSources were returned by the detail page.
  final PlaybackMediaSourceSelection? source;

  /// Explicit playback start position. Used by "重新播放" for watched items,
  /// whose saved progress sits at the end of the media.
  final Duration? startAt;

  /// Lets the player identify remote HTTP(S) media before the session exposes
  /// the item, so loading/error states can show the `-- KB/s` HUD placeholder.
  final bool remoteMedia;
}
