part of 'playback_session.dart';

/// The session owns engine lifetime and serializes every edit via _controls.
/// Only read the prior setting inside that queue, after any earlier rollback.
mixin _PlaybackSessionSettings {
  VideoEngine? get engine;
  PlaybackTrace? get _trace;
  PlayerPreferencesRepository get preferences;
  bool get persistPlaybackAdjustments;
  ValueNotifier<VideoTrackState> get tracks;
  Future<void> _controls(
    Future<void> Function() action, {
    required String failureMessage,
  });

  T _require<T>(String message) {
    final current = engine!;
    if (current is! T) throw UnsupportedError(message);
    return current as T;
  }

  VideoSubtitleStyle subtitleStyle = VideoSubtitleStyle.standard;
  VideoTimingSettings timing = const VideoTimingSettings();
  VideoDisplaySettings displaySettings = const VideoDisplaySettings();
  VideoColorAdjustments colorAdjustments = VideoColorAdjustments.neutral;
  VideoSharpenMode sharpenMode = VideoSharpenMode.off;
  VideoDenoiseMode denoiseMode = VideoDenoiseMode.off;
  VideoEqualizerSettings equalizerSettings = const VideoEqualizerSettings();
  VideoPerformanceSettings performanceSettings =
      const VideoPerformanceSettings();
  VideoRenderSettings renderSettings = const VideoRenderSettings();

  void _readEngineSettings(VideoEngine current) {
    displaySettings = current is VideoDisplayEngine
        ? (current as VideoDisplayEngine).displaySettings
        : const VideoDisplaySettings();
    colorAdjustments = current is VideoColorEngine
        ? (current as VideoColorEngine).colorAdjustments
        : VideoColorAdjustments.neutral;
    sharpenMode = current is VideoSharpenEngine
        ? (current as VideoSharpenEngine).sharpenMode
        : VideoSharpenMode.off;
    denoiseMode = current is VideoDenoiseEngine
        ? (current as VideoDenoiseEngine).denoiseMode
        : VideoDenoiseMode.off;
    equalizerSettings = current is VideoEqualizerEngine
        ? (current as VideoEqualizerEngine).equalizerSettings
        : const VideoEqualizerSettings();
    performanceSettings = current is VideoPerformanceEngine
        ? (current as VideoPerformanceEngine).performanceSettings
        : const VideoPerformanceSettings();
    renderSettings = current is VideoRenderEngine
        ? (current as VideoRenderEngine).renderSettings
        : const VideoRenderSettings();
    _readSubtitleSettings(current);
  }

  String _settingsError(Object error, String fallback) {
    if (error is VideoRenderUnavailable) return VideoRenderUnavailable.message;
    final label = switch (error) {
      SubtitleSettingsRollbackFailure() => '',
      VideoDisplayRollbackFailure() => '画面',
      VideoColorRollbackFailure() => '色彩',
      VideoSharpenRollbackFailure() => '锐化',
      VideoDenoiseRollbackFailure() => '降噪',
      VideoEqualizerRollbackFailure() => '均衡器',
      VideoPerformanceRollbackFailure() => '播放性能',
      VideoRenderRollbackFailure() => '去色带或 HDR 映射',
      _ => null,
    };
    return label == null ? fallback : '$label设置未能完全恢复，视频仍可播放，请重新应用设置。';
  }

  void _readSubtitleSettings(VideoEngine current) {
    if (current is VideoSubtitleSettingsEngine) {
      final settings = current as VideoSubtitleSettingsEngine;
      subtitleStyle = settings.subtitleStyle;
      timing = settings.timing;
    } else {
      subtitleStyle = VideoSubtitleStyle.standard;
      timing = VideoTimingSettings(subtitleDelay: current.tracks.subtitleDelay);
    }
    tracks.value = current.tracks;
  }

  Future<void> setSubtitleStyle(VideoSubtitleStyle style) =>
      updateSubtitleStyle((_) => style);

  /// Share persistence rollback, while each caller retains normalization,
  /// capability checks and the exact point at which engine state is refreshed.
  Future<void> _changeSetting<T>(
    T before,
    T next,
    Future<void> Function(T) apply,
    Future<void> Function(T) remember, {
    required void Function() refresh,
    required String rollbackScope,
    required Object rollbackFailure,
    bool refreshAfterApplyFailure = true,
  }) async {
    // Subtitle/timing setters originally apply before their refresh guard.
    if (!refreshAfterApplyFailure) await apply(next);
    try {
      if (refreshAfterApplyFailure) await apply(next);
      try {
        await remember(next);
      } catch (error, stack) {
        try {
          await apply(before);
        } catch (rollback, rollbackStack) {
          _trace?.failure(
            '${rollbackScope}_settings_rollback_failed',
            rollback,
            rollbackStack,
          );
          throw rollbackFailure;
        }
        Error.throwWithStackTrace(error, stack);
      }
    } finally {
      refresh();
    }
  }

  Future<void> updateRenderSettings({
    VideoDebandMode? debandMode,
    VideoToneMappingMode? toneMappingMode,
  }) => _controls(() async {
    final render = _require<VideoRenderEngine>('Render settings unavailable');
    final before = render.renderSettings;
    final next = before.copyWith(
      debandMode: debandMode,
      toneMappingMode: toneMappingMode,
    );
    await _changeSetting(
      before,
      next,
      render.setRenderSettings,
      preferences.rememberRenderSettings,
      refresh: () => renderSettings = render.renderSettings,
      rollbackScope: 'render',
      rollbackFailure: const VideoRenderRollbackFailure(),
    );
  }, failureMessage: '去色带或 HDR 映射设置未能应用或保存，视频仍可播放，请重试。');

  Future<void> updatePerformanceSettings({
    VideoHardwareDecodingMode? hardwareDecodingMode,
    bool? memoryBufferingEnabled,
  }) => _controls(() async {
    final performance = _require<VideoPerformanceEngine>(
      'Playback performance settings are unavailable',
    );
    // Merge only when this queued operation runs, after preceding edits/save
    // rollbacks, so a buffer toggle cannot overwrite a just-selected hwdec.
    final before = performance.performanceSettings;
    final next = before.copyWith(
      hardwareDecodingMode: hardwareDecodingMode,
      memoryBufferingEnabled: memoryBufferingEnabled,
    );
    await _changeSetting(
      before,
      next,
      performance.setPerformanceSettings,
      preferences.rememberPerformanceSettings,
      refresh: () => performanceSettings = performance.performanceSettings,
      rollbackScope: 'performance',
      rollbackFailure: const VideoPerformanceRollbackFailure(),
    );
  }, failureMessage: '播放性能设置未能应用或保存，视频仍可播放，请重试。');

  Future<void> updateEqualizerSettings({
    bool? enabled,
    VideoEqualizerPreset? preset,
  }) => _controls(() async {
    final equalizer = _require<VideoEqualizerEngine>(
      'Audio equalizer is unavailable',
    );
    // Merge inside the serial operation, after prior edits or their rollback.
    final before = equalizer.equalizerSettings;
    final next = before.copyWith(enabled: enabled, preset: preset);
    await _changeSetting(
      before,
      next,
      equalizer.setEqualizerSettings,
      persistPlaybackAdjustments
          ? preferences.rememberEqualizerSettings
          : (_) async {},
      refresh: () => equalizerSettings = equalizer.equalizerSettings,
      rollbackScope: 'equalizer',
      rollbackFailure: const VideoEqualizerRollbackFailure(),
    );
  }, failureMessage: '均衡器设置未能应用或保存，视频仍可播放，请重试。');

  Future<void> setSharpenMode(VideoSharpenMode mode) => _controls(() async {
    final sharpen = _require<VideoSharpenEngine>('Sharpen is unavailable');
    final before = sharpen.sharpenMode;
    await _changeSetting(
      before,
      mode,
      sharpen.setSharpenMode,
      preferences.rememberSharpenMode,
      refresh: () => sharpenMode = sharpen.sharpenMode,
      rollbackScope: 'sharpen',
      rollbackFailure: const VideoSharpenRollbackFailure(),
    );
  }, failureMessage: '锐化设置未能应用或保存，视频仍可播放，请重试。');

  Future<void> setDenoiseMode(VideoDenoiseMode mode) => _controls(() async {
    final denoise = _require<VideoDenoiseEngine>('Denoise is unavailable');
    await _changeSetting(
      denoise.denoiseMode,
      mode,
      denoise.setDenoiseMode,
      preferences.rememberDenoiseMode,
      refresh: () => denoiseMode = denoise.denoiseMode,
      rollbackScope: 'denoise',
      rollbackFailure: const VideoDenoiseRollbackFailure(),
    );
  }, failureMessage: '降噪设置未能应用或保存，视频仍可播放，请重试。');

  Future<void> updateColorAdjustments(
    VideoColorAdjustments Function(VideoColorAdjustments current) update,
  ) => _controls(() async {
    final colors = _require<VideoColorEngine>(
      'Video color adjustments are unavailable',
    );
    final before = colors.colorAdjustments;
    final next = update(before).normalized;
    await _changeSetting(
      before,
      next,
      colors.setColorAdjustments,
      preferences.rememberColorAdjustments,
      refresh: () => colorAdjustments = colors.colorAdjustments,
      rollbackScope: 'color',
      rollbackFailure: const VideoColorRollbackFailure(),
    );
  }, failureMessage: '色彩设置未能应用或保存，视频仍可播放，请重试。');

  Future<void> updateDisplaySettings(
    VideoDisplaySettings Function(VideoDisplaySettings current) update,
  ) => _controls(() async {
    final display = _require<VideoDisplayEngine>(
      'Video display settings are unavailable',
    );
    final before = display.displaySettings;
    final next = update(before);
    await _changeSetting(
      before,
      next,
      display.setDisplaySettings,
      persistPlaybackAdjustments
          ? preferences.rememberDisplaySettings
          : (_) async {},
      refresh: () => displaySettings = display.displaySettings,
      rollbackScope: 'display',
      rollbackFailure: const VideoDisplayRollbackFailure(),
    );
  }, failureMessage: '画面设置未能应用或保存，视频仍可播放，请重试。');

  /// Evaluate a user's field edit only when its serialized operation runs.
  /// Earlier edits may still be applying or rolling back when this is queued.
  Future<void> updateSubtitleStyle(
    VideoSubtitleStyle Function(VideoSubtitleStyle current) update,
  ) => _controls(() async {
    final current = engine!;
    final settings = _require<VideoSubtitleSettingsEngine>(
      'Subtitle style is unavailable',
    );
    final before = settings.subtitleStyle;
    final next = update(before).normalized;
    await _changeSetting(
      before,
      next,
      settings.setSubtitleStyle,
      persistPlaybackAdjustments
          ? preferences.rememberSubtitleStyle
          : (_) async {},
      refresh: () => _readSubtitleSettings(current),
      rollbackScope: 'subtitle',
      rollbackFailure: const SubtitleSettingsRollbackFailure(),
      refreshAfterApplyFailure: false,
    );
  }, failureMessage: '字幕样式未能应用或保存，视频仍可播放，请重试。');

  Future<void> _timingSetting(
    String key,
    double value,
    double Function(VideoTimingSettings) previous,
    Future<void> Function(VideoEngine, double) apply,
  ) => _controls(() async {
    final current = engine!;
    _readSubtitleSettings(current);
    final before = previous(timing);
    await _changeSetting(
      before,
      value,
      (next) => apply(current, next),
      (next) => persistPlaybackAdjustments
          ? preferences.rememberNumber(key, next)
          : Future<void>.value(),
      refresh: () => _readSubtitleSettings(current),
      rollbackScope: 'subtitle',
      rollbackFailure: const SubtitleSettingsRollbackFailure(),
      refreshAfterApplyFailure: false,
    );
  }, failureMessage: '音画同步设置未能应用或保存，视频仍可播放，请重试。');

  VideoSubtitleSettingsEngine _subtitleSettings(VideoEngine current) {
    if (current is VideoSubtitleSettingsEngine) {
      return current as VideoSubtitleSettingsEngine;
    }
    throw UnsupportedError('Subtitle settings are unavailable');
  }

  Future<void> audioDelay(double seconds) => _timingSetting(
    'videoDefaultAudioDelay',
    VideoTimingSettings.syncDelay(seconds),
    (s) => s.audioDelay,
    (e, v) => _subtitleSettings(e).setAudioDelay(v),
  );
  Future<void> subtitleDelay(double seconds) => _timingSetting(
    'videoDefaultSubtitleDelay',
    VideoTimingSettings.syncDelay(seconds),
    (s) => s.subtitleDelay,
    (e, v) => e.setSubtitleDelay(v),
  );
  Future<void> subtitleScale(double scale) => _timingSetting(
    'videoDefaultSubtitleScale',
    VideoTimingSettings.scale(scale),
    (s) => s.subtitleScale,
    (e, v) => _subtitleSettings(e).setSubtitleScale(v),
  );
  Future<void> subtitlePosition(double position) => _timingSetting(
    'videoDefaultSubtitlePosition',
    VideoTimingSettings.position(position),
    (s) => s.subtitlePosition,
    (e, v) => _subtitleSettings(e).setSubtitlePosition(v),
  );
}
