import 'dart:math' as math;

import '../../../../api/emby/emby_detail.dart';
import '../../../playback/domain/playback_media_source.dart';

String _iosVersionResolution(int? width, int? height) {
  if (width == null || height == null || width <= 0 || height <= 0) return '';
  final short = math.min(width, height);
  final long = math.max(width, height);
  return long >= 3800 ? '4K' : '${short}p';
}

String iosMediaSourceTitle(EmbyMediaSource source, int index) {
  final name = source.name?.trim();
  if (name != null && name.isNotEmpty) return name;
  final resolution = _iosVersionResolution(source.width, source.height);
  return resolution.isEmpty ? '版本 ${index + 1}' : resolution;
}

String iosMediaSourceDetail(EmbyMediaSource source) {
  final resolution = _iosVersionResolution(source.width, source.height);
  return [
    if (resolution.isNotEmpty) resolution,
    if (source.videoCodec?.isNotEmpty == true) source.videoCodec!.toUpperCase(),
    if (source.container?.isNotEmpty == true) source.container!.toUpperCase(),
  ].join(' · ');
}

PlaybackMediaSourceSelection iosPlaybackSourceFor(EmbyMediaSource source) =>
    PlaybackMediaSourceSelection(
      mediaSourceId: source.id,
      container: source.container,
      resolution: source.width != null && source.height != null
          ? '${source.width}x${source.height}'
          : null,
      videoCodec: source.videoCodec,
      audioCodec: source.audioCodec,
      bitrate: source.bitrate,
    );
