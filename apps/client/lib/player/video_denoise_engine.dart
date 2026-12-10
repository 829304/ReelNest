import '../features/playback/domain/video_denoise_mode.dart';
import 'mpv_owned_video_filters.dart';

abstract interface class VideoDenoiseEngine {
  VideoDenoiseMode get denoiseMode;
  Future<void> setDenoiseMode(VideoDenoiseMode mode);
}

class VideoDenoiseRollbackFailure implements Exception {
  const VideoDenoiseRollbackFailure();
}

class MpvDenoiseCommands {
  MpvDenoiseCommands(this.filters);
  final MpvOwnedVideoFilters filters;
  static const label = 'reelnest-denoise';

  static String? graph(VideoDenoiseMode mode) {
    final threshold = switch (mode) {
      VideoDenoiseMode.off => null,
      VideoDenoiseMode.light => ('.018', '.036', '.014', '.028'),
      VideoDenoiseMode.medium => ('.032', '.064', '.025', '.050'),
      VideoDenoiseMode.strong => ('.055', '.110', '.040', '.080'),
    };
    if (threshold == null) return null;
    final (lumaA, lumaB, chromaA, chromaB) = threshold;
    // Five frames are the filter's minimum window. Keep the window fixed
    // across modes and adjust only the thresholds that preserve motion.
    return 'atadenoise=s=5:p=7:0a=$lumaA:0b=$lumaB:'
        '1a=$chromaA:1b=$chromaB:2a=$chromaA:2b=$chromaB';
  }

  Future<VideoDenoiseMode> current() async {
    final owned = (await filters.snapshot())
        .where((filter) => filter.label == label)
        .singleOrNull;
    if (owned == null) return VideoDenoiseMode.off;
    return VideoDenoiseMode.values.firstWhere(
      (mode) =>
          mode != VideoDenoiseMode.off &&
          graph(mode) == owned.parameters['graph'],
    );
  }

  Future<void> apply(VideoDenoiseMode mode) async {
    final setting = graph(mode);
    try {
      await filters.update({
        label: setting == null
            ? null
            : MpvVideoFilter(label, 'lavfi', {'graph': setting}),
      });
    } on VideoFilterRollbackFailure {
      throw const VideoDenoiseRollbackFailure();
    }
  }
}
