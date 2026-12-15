import '../features/playback/domain/video_color_adjustments.dart';
import 'mpv_property_transaction.dart';

abstract interface class VideoColorEngine {
  VideoColorAdjustments get colorAdjustments;
  Future<void> setColorAdjustments(VideoColorAdjustments value);
}

class VideoColorRollbackFailure implements Exception {
  const VideoColorRollbackFailure();
}

/// Original VideoColorAdjustmentPolicy property names/order. Read every value
/// back: a rejected native command must not appear as an applied UI setting.
class MpvColorAdjustmentCommands {
  MpvColorAdjustmentCommands({required this.command, required this.read});
  final Future<void> Function(List<String>) command;
  final Future<String> Function(String) read;

  Future<VideoColorAdjustments> current() async {
    final values = <String, double>{};
    for (final name in VideoColorAdjustments.neutral.toJson().keys) {
      final value = double.parse(await read(name));
      if (!value.isFinite) throw StateError('Invalid native color value');
      values[name] = value;
    }
    return VideoColorAdjustments.fromJson(values);
  }

  Future<void> apply(VideoColorAdjustments input) => applyMpvProperties(
    input.toJson(),
    command: command,
    read: read,
    matches: (_, actual, expected) => _matches(actual, expected),
    encode: (value) => '$value',
    matchesPrevious: (actual, previous) {
      final number = double.tryParse(previous);
      return number != null && _matches(actual, number);
    },
    rejectionMessage: (name) => 'Video color setting rejected: $name',
    rollbackFailure: const VideoColorRollbackFailure(),
  );

  bool _matches(String actual, double expected) {
    final number = double.tryParse(actual);
    return number != null &&
        number.isFinite &&
        (number - expected).abs() < .0001;
  }
}
