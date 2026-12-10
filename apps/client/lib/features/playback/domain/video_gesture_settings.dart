enum VideoTrackpadGestureSensitivity {
  gentle('轻柔', .035, .0016),
  standard('标准', .055, .0023),
  fast('灵敏', .08, .0032);

  const VideoTrackpadGestureSensitivity(
    this.displayName,
    this.seekSecondsPerPoint,
    this.volumePerPoint,
  );

  final String displayName;
  final double seekSecondsPerPoint, volumePerPoint;
}

class VideoGestureSettings {
  const VideoGestureSettings({
    this.doubleClickFullscreen = true,
    this.mouseWheelVolumeEnabled = false,
    this.trackpadGesturesEnabled = true,
    this.trackpadHorizontalSeekEnabled = true,
    this.trackpadVerticalVolumeEnabled = true,
    this.trackpadPinchFullscreenEnabled = false,
    this.sensitivity = VideoTrackpadGestureSensitivity.standard,
  });

  final bool doubleClickFullscreen,
      mouseWheelVolumeEnabled,
      trackpadGesturesEnabled,
      trackpadHorizontalSeekEnabled,
      trackpadVerticalVolumeEnabled,
      trackpadPinchFullscreenEnabled;
  final VideoTrackpadGestureSensitivity sensitivity;

  VideoGestureSettings copyWith({
    bool? doubleClickFullscreen,
    bool? mouseWheelVolumeEnabled,
    bool? trackpadGesturesEnabled,
    bool? trackpadHorizontalSeekEnabled,
    bool? trackpadVerticalVolumeEnabled,
    bool? trackpadPinchFullscreenEnabled,
    VideoTrackpadGestureSensitivity? sensitivity,
  }) => VideoGestureSettings(
    doubleClickFullscreen: doubleClickFullscreen ?? this.doubleClickFullscreen,
    mouseWheelVolumeEnabled:
        mouseWheelVolumeEnabled ?? this.mouseWheelVolumeEnabled,
    trackpadGesturesEnabled:
        trackpadGesturesEnabled ?? this.trackpadGesturesEnabled,
    trackpadHorizontalSeekEnabled:
        trackpadHorizontalSeekEnabled ?? this.trackpadHorizontalSeekEnabled,
    trackpadVerticalVolumeEnabled:
        trackpadVerticalVolumeEnabled ?? this.trackpadVerticalVolumeEnabled,
    trackpadPinchFullscreenEnabled:
        trackpadPinchFullscreenEnabled ?? this.trackpadPinchFullscreenEnabled,
    sensitivity: sensitivity ?? this.sensitivity,
  );

  Map<String, Object> toJson() => {
    'doubleClickFullscreen': doubleClickFullscreen,
    'mouseWheelVolumeEnabled': mouseWheelVolumeEnabled,
    'trackpadGesturesEnabled': trackpadGesturesEnabled,
    'trackpadHorizontalSeekEnabled': trackpadHorizontalSeekEnabled,
    'trackpadVerticalVolumeEnabled': trackpadVerticalVolumeEnabled,
    'trackpadPinchFullscreenEnabled': trackpadPinchFullscreenEnabled,
    'sensitivity': sensitivity.name,
  };

  factory VideoGestureSettings.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return const VideoGestureSettings();
    bool? flag(String key) {
      final result = value[key];
      return result is bool ? result : null;
    }

    return const VideoGestureSettings().copyWith(
      doubleClickFullscreen: flag('doubleClickFullscreen'),
      mouseWheelVolumeEnabled: flag('mouseWheelVolumeEnabled'),
      trackpadGesturesEnabled: flag('trackpadGesturesEnabled'),
      trackpadHorizontalSeekEnabled: flag('trackpadHorizontalSeekEnabled'),
      trackpadVerticalVolumeEnabled: flag('trackpadVerticalVolumeEnabled'),
      trackpadPinchFullscreenEnabled: flag('trackpadPinchFullscreenEnabled'),
      sensitivity: VideoTrackpadGestureSensitivity.values
          .where((item) => item.name == value['sensitivity'])
          .firstOrNull,
    );
  }
}
