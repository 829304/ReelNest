enum LocalCoverMode {
  videoFrame('截取视频帧', '从视频中截取一帧，并保留原始画面比例。'),
  generatedDefault('绘制默认封面', '使用统一风格的默认封面，不展示视频画面。'),
  none('不生成', '找不到本地封面时，不自动生成封面。');

  const LocalCoverMode(this.title, this.description);
  final String title, description;
}

class LocalCoverSettings {
  const LocalCoverSettings({
    this.mode = LocalCoverMode.videoFrame,
    this.avoidBlackFrames = true,
    this.capturePercent = 10,
    this.concurrency = 2,
  });

  final LocalCoverMode mode;
  final bool avoidBlackFrames;
  final int capturePercent, concurrency;

  LocalCoverSettings copyWith({
    LocalCoverMode? mode,
    bool? avoidBlackFrames,
    int? capturePercent,
    int? concurrency,
  }) => LocalCoverSettings(
    mode: mode ?? this.mode,
    avoidBlackFrames: avoidBlackFrames ?? this.avoidBlackFrames,
    capturePercent: capturePercent == null
        ? this.capturePercent
        : (capturePercent / 5).round().clamp(1, 6) * 5,
    concurrency: concurrency?.clamp(1, 4) ?? this.concurrency,
  );

  Map<String, Object> toJson() => {
    'mode': mode.name,
    'avoidBlackFrames': avoidBlackFrames,
    'capturePercent': capturePercent,
    'concurrency': concurrency,
  };

  factory LocalCoverSettings.fromJson(Map<String, dynamic> json) =>
      const LocalCoverSettings().copyWith(
        mode: LocalCoverMode.values
            .where((m) => m.name == json['mode'])
            .firstOrNull,
        avoidBlackFrames: json['avoidBlackFrames'] is bool
            ? json['avoidBlackFrames'] as bool
            : null,
        capturePercent: json['capturePercent'] is int
            ? json['capturePercent'] as int
            : null,
        concurrency: json['concurrency'] is int
            ? json['concurrency'] as int
            : null,
      );
}
