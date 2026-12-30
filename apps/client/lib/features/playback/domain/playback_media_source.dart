/// Explicit media-source selection for one indexed item (for example an Emby
/// version, edition or bitrate variant). Values are display/playback metadata;
/// no server URL or credential is stored here.
class PlaybackMediaSourceSelection {
  const PlaybackMediaSourceSelection({
    required this.mediaSourceId,
    this.container,
    this.resolution,
    this.videoCodec,
    this.audioCodec,
    this.bitrate,
  });

  final String mediaSourceId;
  final String? container, resolution, videoCodec, audioCodec;
  final int? bitrate;
}
