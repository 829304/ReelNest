import 'dart:math' as math;

enum MusicLoudnessNormalization {
  off('关闭'),
  track('单曲均衡'),
  album('专辑均衡');

  const MusicLoudnessNormalization(this.displayName);
  final String displayName;
}

enum MusicTransitionMode {
  immediate('即时衔接'),
  softFade('柔和淡入');

  const MusicTransitionMode(this.displayName);
  final String displayName;
}

enum MusicEqualizerPreset {
  flat('纯平', [0, 0, 0, 0, 0]),
  pop('流行', [-1, 2, 4, 2, -1]),
  rock('摇滚', [4, 2, -1, 2, 4]),
  jazz('爵士', [3, 1, 1, 2, 3]),
  classical('古典', [4, 2, -1, 2, 3]),
  bassBoost('低音增强', [6, 4, 1, 0, 0]),
  vocal('人声', [-2, 0, 4, 3, 0]),
  trebleBoost('高音增强', [0, 0, 1, 4, 6]);

  const MusicEqualizerPreset(this.displayName, this.gainsDB);
  final String displayName;
  final List<int> gainsDB;
  static const frequencies = [60, 230, 910, 3600, 14000];
  static const q = .9;

  /// Same RBJ peaking coefficients and transposed direct form II as the
  /// original music DSP. Video uses a separate frequency-response filter.
  String? filterGraph(int sampleRate) {
    if (this == flat || sampleRate <= 0) return null;
    final filters = <String>[];
    for (var i = 0; i < frequencies.length; i++) {
      final gain = gainsDB[i];
      if (gain == 0) continue;
      final a = math.pow(10, gain / 40);
      final w = 2 * math.pi * frequencies[i] / sampleRate;
      final cosine = math.cos(w);
      final alpha = math.sin(w) / (2 * q);
      final a0 = 1 + alpha / a;
      final middle = -2 * cosine / a0;
      filters.add(
        'biquad=b0=${(1 + alpha * a) / a0}:b1=$middle:'
        'b2=${(1 - alpha * a) / a0}:a0=1:a1=$middle:'
        'a2=${(1 - alpha / a) / a0}:transform=tdii:precision=f64',
      );
    }
    return filters.join(',');
  }
}

class MusicOutputSettings {
  const MusicOutputSettings({
    this.normalization = MusicLoudnessNormalization.track,
    this.transition = MusicTransitionMode.immediate,
    this.fadeDuration = .8,
    this.equalizerEnabled = false,
    this.equalizerPreset = MusicEqualizerPreset.flat,
  });

  final MusicLoudnessNormalization normalization;
  final MusicTransitionMode transition;
  final double fadeDuration;
  final bool equalizerEnabled;
  final MusicEqualizerPreset equalizerPreset;

  static double clampedFade(double seconds) =>
      seconds.isFinite ? seconds.clamp(.3, 2).toDouble() : .8;

  MusicOutputSettings copyWith({
    MusicLoudnessNormalization? normalization,
    MusicTransitionMode? transition,
    double? fadeDuration,
    bool? equalizerEnabled,
    MusicEqualizerPreset? equalizerPreset,
  }) => MusicOutputSettings(
    normalization: normalization ?? this.normalization,
    transition: transition ?? this.transition,
    fadeDuration: clampedFade(fadeDuration ?? this.fadeDuration),
    equalizerEnabled: equalizerEnabled ?? this.equalizerEnabled,
    equalizerPreset: equalizerPreset ?? this.equalizerPreset,
  );

  factory MusicOutputSettings.fromJson(Map<String, Object?> json) =>
      const MusicOutputSettings().copyWith(
        normalization: MusicLoudnessNormalization.values
            .where((mode) => mode.name == json['normalization'])
            .firstOrNull,
        transition: MusicTransitionMode.values
            .where((mode) => mode.name == json['transition'])
            .firstOrNull,
        fadeDuration: switch (json['fadeDuration']) {
          num seconds => seconds.toDouble(),
          _ => null,
        },
        equalizerEnabled: json['equalizerEnabled'] == true,
        equalizerPreset: MusicEqualizerPreset.values
            .where((preset) => preset.name == json['equalizerPreset'])
            .firstOrNull,
      );

  Map<String, Object?> toJson() => {
    'normalization': normalization.name,
    'transition': transition.name,
    'fadeDuration': fadeDuration,
    'equalizerEnabled': equalizerEnabled,
    'equalizerPreset': equalizerPreset.name,
  };
}

class MusicLoudnessTags {
  const MusicLoudnessTags({
    this.trackGain,
    this.albumGain,
    this.trackPeak,
    this.albumPeak,
  });

  final double? trackGain, albumGain, trackPeak, albumPeak;

  factory MusicLoudnessTags.fromMetadata(Map<String, Object?> tags) {
    final normalized = {
      for (final entry in tags.entries)
        entry.key.trim().toLowerCase().replaceAll(' ', '_'): entry.value,
    };
    double? number(String key) {
      final value = normalized[key];
      final result = switch (value) {
        num n => n.toDouble(),
        String s => double.tryParse(
          s.trim().replaceFirst(RegExp(r'\s*dB$', caseSensitive: false), ''),
        ),
        _ => null,
      };
      return result?.isFinite == true ? result : null;
    }

    double? gain(String target) {
      final replayGain = number('replaygain_${target}_gain');
      if (replayGain != null) return replayGain;
      final r128 = number('r128_${target}_gain');
      return r128 != null && r128.abs() > 24 ? r128 / 256 : r128;
    }

    return MusicLoudnessTags(
      trackGain: gain('track'),
      albumGain: gain('album'),
      trackPeak: number('replaygain_track_peak'),
      albumPeak: number('replaygain_album_peak'),
    );
  }

  double linearGain(MusicLoudnessNormalization mode) {
    if (mode == MusicLoudnessNormalization.off) return 1;
    final track = mode == MusicLoudnessNormalization.track;
    final gain = track ? trackGain ?? albumGain : albumGain ?? trackGain;
    if (gain == null || !gain.isFinite) return 1;
    final peak = track ? trackPeak ?? albumPeak : albumPeak ?? trackPeak;
    final requested = math.pow(10, gain / 20).toDouble();
    final peakLimit = peak != null && peak.isFinite && peak > 0
        ? 1 / peak
        : math.min(requested, 1.0);
    return math.min(math.min(requested, peakLimit), 4.0);
  }
}

double musicFadeScale(double fraction) {
  final t = fraction.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}
