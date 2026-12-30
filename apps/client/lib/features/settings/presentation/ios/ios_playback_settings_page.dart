import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/subtitle_font_catalog.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../playback/application/online_subtitle_providers.dart';
import '../../../playback/data/player_preferences_repository.dart';
import '../../../playback/domain/online_subtitle.dart';
import '../../../playback/domain/playback_marker.dart';
import '../../../playback/domain/playback_options.dart';
import '../../../playback/domain/video_display_settings.dart';
import '../../../playback/domain/video_equalizer_settings.dart';
import '../../../playback/domain/video_queue.dart';
import '../../../playback/domain/video_screenshot.dart';
import '../../../playback/domain/video_subtitle_settings.dart';
import '../../../sources/application/source_providers.dart';

const _ratePresets = <double>[.5, .75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3];
const _watchedThresholds = <double>[.7, .8, .9, .95];
const _subtitleLanguages = <({String code, String label})>[
  (code: 'zh-CN', label: '简体中文'),
  (code: 'zh-TW', label: '繁体中文'),
  (code: 'en', label: 'English'),
  (code: 'ja', label: '日本語'),
  (code: 'ko', label: '한국어'),
];

String _formatRate(double rate) {
  final hundredths = (rate * 100).round();
  return hundredths % 10 == 0
      ? '${(hundredths / 100).toStringAsFixed(1)}x'
      : '${(hundredths / 100).toStringAsFixed(2)}x';
}

String _endActionDetail(VideoEndAction? action) => switch (action) {
  VideoEndAction.nextEpisode => '自动播放下一集',
  VideoEndAction.holdLastFrame => '停在最后一帧',
  VideoEndAction.closeWindow => '关闭播放器',
  null => '',
};

String _markerSkipDetail(VideoMarkerSkipBehavior? behavior) =>
    switch (behavior) {
      VideoMarkerSkipBehavior.off => '不显示入口',
      VideoMarkerSkipBehavior.prompt => '进入时提示跳过',
      VideoMarkerSkipBehavior.automatic => '进入时自动跳过',
      null => '',
    };

String _delayLabel(double value) =>
    '${value.abs() < .001 ? '0.0' : '${value > 0 ? '+' : ''}${value.toStringAsFixed(1)}'} 秒';

/// iOS "我的" → 播放设置. Owns long-lived playback defaults that are read when
/// a new playback session opens, separate from in-player session adjustments.
class IosPlaybackSettingsPage extends ConsumerStatefulWidget {
  const IosPlaybackSettingsPage({super.key});

  @override
  ConsumerState<IosPlaybackSettingsPage> createState() =>
      _IosPlaybackSettingsPageState();
}

class _IosPlaybackSettingsPageState
    extends ConsumerState<IosPlaybackSettingsPage> {
  PlaybackOptions? _options;
  VideoEndAction? _endAction;
  VideoMarkerSkipBehavior? _markerSkip;
  bool? _loopCurrent;
  VideoSubtitleStyle? _style;
  VideoDisplaySettings? _display;
  VideoTimingSettings? _timing;
  VideoEqualizerSettings? _equalizer;
  VideoScreenshotMode? _screenshotMode;
  String? _language;
  String _onlineKey = '';
  List<String> _fontFamilies = const [];
  bool _fontLoading = false;
  bool _busy = false;
  String? _error;

  PlayerPreferencesRepository get _preferences =>
      PlayerPreferencesRepository(ref.read(sourceRepositoryProvider).database);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadFonts());
  }

  Future<void> _loadFonts() async {
    if (_fontLoading) return;
    setState(() => _fontLoading = true);
    try {
      final families = await SubtitleFontCatalog().families();
      if (mounted) setState(() => _fontFamilies = families);
    } catch (_) {
      if (mounted) setState(() => _fontFamilies = const []);
    } finally {
      if (mounted) setState(() => _fontLoading = false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final preferences = _preferences;
      final options = await preferences.options;
      final endAction = await preferences.endAction;
      final markerSkip = await preferences.markerSkipBehavior;
      final loopCurrent = await preferences.loopCurrentItem;
      final style = await preferences.subtitleStyle;
      final display = await preferences.displaySettings;
      final timing = await preferences.timing;
      final equalizer = await preferences.equalizerSettings;
      final screenshotMode = await preferences.screenshotMode;
      final language = await preferences.subtitleLanguage;
      String onlineKey;
      try {
        onlineKey =
            (await ref.read(onlineSubtitleSettingsRepositoryProvider).read())
                .apiKey;
      } catch (_) {
        onlineKey = '';
      }
      if (!mounted) return;
      setState(() {
        _options = options;
        _endAction = endAction;
        _markerSkip = markerSkip;
        _loopCurrent = loopCurrent;
        _style = style.normalized;
        _display = display;
        _timing = timing;
        _equalizer = equalizer;
        _screenshotMode = screenshotMode;
        _language = language;
        _onlineKey = onlineKey;
      });
    } catch (_) {
      if (mounted) setState(() => _error = '播放设置读取失败，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(
    Future<void> Function(PlayerPreferencesRepository preferences) write,
    VoidCallback apply,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await write(_preferences);
      if (mounted) setState(apply);
    } catch (_) {
      if (mounted) setState(() => _error = '播放设置保存失败，已保留原设置，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveOptions(
    PlaybackOptions Function(PlaybackOptions current) update,
  ) {
    final current = _options!;
    final next = update(current);
    return _save(
      (preferences) => preferences.rememberOptions(next),
      () => _options = next,
    );
  }

  Future<void> _editOnlineKey() async {
    if (_busy) return;
    final next = await showCupertinoModalPopup<String>(
      context: context,
      barrierColor: const Color(0x8C000000),
      builder: (_) => _IosOnlineKeySheet(initial: _onlineKey),
    );
    if (next == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(onlineSubtitleSettingsRepositoryProvider)
          .save(language: _language ?? 'zh-CN', apiKey: next);
      if (mounted) {
        setState(() {
          _onlineKey = next.trim();
          _busy = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error is OnlineSubtitleFailure
              ? error.message
              : 'OpenSubtitles 设置保存失败，请重试。';
        });
      }
    }
  }

  Future<void> _saveThreshold(double value) => _save((preferences) async {
    await preferences.rememberWatchedThreshold(value);
    ref.read(sourceRepositoryProvider).traceChanged();
  }, () => _options = _options!.copyWith(watchedThreshold: value));

  Future<void> _saveStyle(
    VideoSubtitleStyle Function(VideoSubtitleStyle current) update,
  ) {
    final next = update(_style!).normalized;
    return _save(
      (preferences) => preferences.rememberSubtitleStyle(next),
      () => _style = next,
    );
  }

  Future<void> _saveDisplay(
    VideoDisplaySettings Function(VideoDisplaySettings current) update,
  ) {
    final next = update(_display!);
    return _save(
      (preferences) => preferences.rememberDisplaySettings(next),
      () => _display = next,
    );
  }

  Future<void> _saveTiming(
    VideoTimingSettings Function(VideoTimingSettings current) update,
  ) {
    final next = update(_timing!).normalized;
    return _save(
      (preferences) => preferences.rememberTiming(next),
      () => _timing = next,
    );
  }

  Future<void> _saveEqualizer(
    VideoEqualizerSettings Function(VideoEqualizerSettings current) update,
  ) {
    final next = update(_equalizer!);
    return _save(
      (preferences) => preferences.rememberEqualizerSettings(next),
      () => _equalizer = next,
    );
  }

  Future<void> _showPicker<T>({
    required String field,
    required String title,
    required String currentId,
    required List<({String id, String label, T value})> options,
    required Future<void> Function(T value) onSelected,
  }) {
    return showCupertinoModalPopup<void>(
      context: context,
      builder: (sheetContext) {
        final p = IosPalette.of(sheetContext);
        final bottom = MediaQuery.paddingOf(sheetContext).bottom;
        return Align(
          alignment: Alignment.bottomCenter,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: EdgeInsets.only(bottom: bottom + 6),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: p.separator.withValues(alpha: .7),
                width: .6,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 6, 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: IosText.headline(p).copyWith(fontSize: 17),
                        ),
                      ),
                      CupertinoButton(
                        key: const ValueKey('ios-playback-choice-cancel'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        minimumSize: const Size(44, 36),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text(
                          '取消',
                          style: IosText.callout(
                            p,
                            color: p.accent,
                          ).copyWith(fontSize: 14.5),
                        ),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final option in options)
                          GestureDetector(
                            key: ValueKey(
                              'ios-playback-choice-$field-${option.id}',
                            ),
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              if (option.id != currentId) {
                                unawaited(onSelected(option.value));
                              }
                            },
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 44),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(
                                    color: p.separator.withValues(alpha: .55),
                                    width: .5,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      option.label,
                                      style: IosText.callout(
                                        p,
                                        color: option.id == currentId
                                            ? p.accent
                                            : p.label,
                                      ).copyWith(fontSize: 14.5),
                                    ),
                                  ),
                                  if (option.id == currentId)
                                    Icon(
                                      CupertinoIcons.checkmark_alt,
                                      size: 16,
                                      color: p.accent,
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickSubtitleFont() async {
    final style = _style;
    if (style == null || _fontLoading) return;
    if (_fontFamilies.isEmpty) unawaited(_loadFonts());
    await _showPicker<String?>(
      field: 'subtitle-font',
      title: '字幕字体',
      currentId: style.fontName ?? '',
      options: [
        (id: '', label: '系统默认', value: null),
        for (final family in _fontFamilies)
          (id: family, label: family, value: family),
      ],
      onSelected: (value) =>
          _saveStyle((current) => current.copyWith(fontName: value)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final sectionDecoration = BoxDecoration(
      color: p.card,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: p.separator.withValues(alpha: .55), width: .5),
    );
    final options = _options;
    final style = _style;
    final display = _display;
    final timing = _timing;
    final equalizer = _equalizer;
    final screenshotMode = _screenshotMode;
    return CupertinoPageScaffold(
      backgroundColor: p.background,
      navigationBar: CupertinoNavigationBar(
        backgroundColor: p.chrome,
        border: Border(
          bottom: BorderSide(
            color: p.separator.withValues(alpha: .6),
            width: .5,
          ),
        ),
        automaticallyImplyLeading: false,
        leading: CupertinoButton(
          key: const ValueKey('ios-playback-settings-back'),
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).maybePop(),
          child: Icon(CupertinoIcons.chevron_back, size: 24, color: p.accent),
        ),
        middle: Text('播放设置', style: IosText.headline(p)),
      ),
      child: SafeArea(
        top: false,
        child: CustomScrollView(
          key: const PageStorageKey<String>('ios-playback-settings-scroll'),
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            if (options == null ||
                style == null ||
                display == null ||
                timing == null ||
                equalizer == null ||
                screenshotMode == null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: _error != null
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              key: const ValueKey(
                                'ios-playback-settings-error',
                              ),
                              style: IosText.footnote(p, color: p.destructive),
                            ),
                            const SizedBox(height: 10),
                            IosSecondaryButton(
                              key: const ValueKey(
                                'ios-playback-settings-retry',
                              ),
                              label: _busy ? '正在读取…' : '重新读取',
                              onPressed: _busy
                                  ? null
                                  : () => unawaited(_load()),
                            ),
                          ],
                        )
                      : Column(
                          key: const ValueKey('ios-playback-settings-loading'),
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CupertinoActivityIndicator(),
                            const SizedBox(height: 10),
                            Text('正在读取播放设置…', style: IosText.footnote(p)),
                          ],
                        ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.only(top: 8, bottom: 22),
                sliver: SliverList.list(
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(
                          _error!,
                          key: const ValueKey('ios-playback-settings-error'),
                          style: IosText.footnote(p, color: p.destructive),
                        ),
                      ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('播放与音频', style: IosText.caption(p)),
                      children: [
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-end-action'),
                          title: '播放结束',
                          subtitle: _endActionDetail(_endAction),
                          value: _endAction?.label ?? '--',
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoEndAction>(
                              field: 'end-action',
                              title: '播放结束',
                              currentId: _endAction!.name,
                              options: [
                                for (final action in const [
                                  VideoEndAction.nextEpisode,
                                  VideoEndAction.holdLastFrame,
                                ])
                                  (
                                    id: action.name,
                                    label: action.label,
                                    value: action,
                                  ),
                              ],
                              onSelected: (value) => _save(
                                (preferences) =>
                                    preferences.rememberEndAction(value),
                                () => _endAction = value,
                              ),
                            ),
                          ),
                        ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-auto-mark-watched'),
                          title: '自动标记已看',
                          value: options.autoMarkWatched,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveOptions(
                              (current) =>
                                  current.copyWith(autoMarkWatched: value),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-watched-threshold'),
                          title: '已看判定',
                          subtitle: '达到该比例视为已看',
                          value: '${(options.watchedThreshold * 100).round()}%',
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<double>(
                              field: 'watched-threshold',
                              title: '已看判定',
                              currentId:
                                  '${(options.watchedThreshold * 100).round()}',
                              options: [
                                for (final value in _watchedThresholds)
                                  (
                                    id: '${(value * 100).round()}',
                                    label: '播放 ${(value * 100).round()}%',
                                    value: value,
                                  ),
                              ],
                              onSelected: _saveThreshold,
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-skip-seconds'),
                          title: '快进/快退',
                          value: '${options.skipSeconds.round()}秒',
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<double>(
                              field: 'skip-seconds',
                              title: '快进/快退',
                              currentId: options.skipSeconds.toStringAsFixed(0),
                              options: [
                                for (final seconds in const [
                                  5.0,
                                  10.0,
                                  15.0,
                                  30.0,
                                ])
                                  (
                                    id: seconds.toStringAsFixed(0),
                                    label: '${seconds.round()}秒',
                                    value: seconds,
                                  ),
                              ],
                              onSelected: (value) => _saveOptions(
                                (current) =>
                                    current.copyWith(skipSeconds: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-rewind-seconds'),
                          title: '恢复回退',
                          value: options.rewindSeconds == 0
                              ? '关闭'
                              : '${options.rewindSeconds.round()}秒',
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<double>(
                              field: 'rewind-seconds',
                              title: '恢复回退',
                              currentId: options.rewindSeconds.toStringAsFixed(
                                0,
                              ),
                              options: [
                                for (final seconds in const [
                                  0.0,
                                  5.0,
                                  10.0,
                                  15.0,
                                  30.0,
                                ])
                                  (
                                    id: seconds.toStringAsFixed(0),
                                    label: seconds == 0
                                        ? '关闭'
                                        : '${seconds.round()}秒',
                                    value: seconds,
                                  ),
                              ],
                              onSelected: (value) => _saveOptions(
                                (current) =>
                                    current.copyWith(rewindSeconds: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-show-remaining'),
                          title: '显示剩余时间',
                          value: options.showRemainingTime,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveOptions(
                              (current) =>
                                  current.copyWith(showRemainingTime: value),
                            ),
                          ),
                        ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-launch-volume'),
                          title: '启动音量',
                          value: options.useLaunchVolume,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveOptions(
                              (current) =>
                                  current.copyWith(useLaunchVolume: value),
                            ),
                          ),
                        ),
                        if (options.useLaunchVolume)
                          _IosSettingStepperTile(
                            key: const ValueKey(
                              'ios-playback-launch-volume-level',
                            ),
                            title: '音量设定',
                            value: '${options.launchVolume.round()}%',
                            enabled: !_busy,
                            minusKey: const ValueKey(
                              'ios-playback-launch-volume-minus',
                            ),
                            plusKey: const ValueKey(
                              'ios-playback-launch-volume-plus',
                            ),
                            onMinus: () => unawaited(
                              _saveOptions(
                                (current) => current.copyWith(
                                  launchVolume: (current.launchVolume - 5)
                                      .clamp(0, 100)
                                      .toDouble(),
                                ),
                              ),
                            ),
                            onPlus: () => unawaited(
                              _saveOptions(
                                (current) => current.copyWith(
                                  launchVolume: (current.launchVolume + 5)
                                      .clamp(0, 100)
                                      .toDouble(),
                                ),
                              ),
                            ),
                          ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-remember-position'),
                          title: '记住播放进度',
                          value: options.rememberPosition,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveOptions(
                              (current) =>
                                  current.copyWith(rememberPosition: value),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-default-rate'),
                          title: '默认倍速',
                          value: _formatRate(options.defaultRate),
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<double>(
                              field: 'default-rate',
                              title: '默认倍速',
                              currentId: options.defaultRate.toStringAsFixed(2),
                              options: [
                                for (final rate in _ratePresets)
                                  (
                                    id: rate.toStringAsFixed(2),
                                    label: _formatRate(rate),
                                    value: rate,
                                  ),
                              ],
                              onSelected: (value) => _saveOptions(
                                (current) =>
                                    current.copyWith(defaultRate: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-remember-rate'),
                          title: '记住倍速',
                          subtitle: '按影片记忆',
                          value: options.rememberRate,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveOptions(
                              (current) =>
                                  current.copyWith(rememberRate: value),
                            ),
                          ),
                        ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-loop-current'),
                          title: '循环当前视频',
                          value: _loopCurrent ?? false,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _save(
                              (preferences) =>
                                  preferences.rememberLoopCurrentItem(value),
                              () => _loopCurrent = value,
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-marker-skip'),
                          title: '片头片尾跳过',
                          subtitle: _markerSkipDetail(_markerSkip),
                          value: _markerSkip?.title ?? '--',
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoMarkerSkipBehavior>(
                              field: 'marker-skip',
                              title: '片头片尾跳过',
                              currentId: _markerSkip!.name,
                              options: [
                                for (final behavior
                                    in VideoMarkerSkipBehavior.values)
                                  (
                                    id: behavior.name,
                                    label: behavior.title,
                                    value: behavior,
                                  ),
                              ],
                              onSelected: (value) => _save(
                                (preferences) => preferences
                                    .rememberMarkerSkipBehavior(value),
                                () => _markerSkip = value,
                              ),
                            ),
                          ),
                        ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-pitch-correction'),
                          title: '音调校正',
                          value: options.pitchCorrection,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveOptions(
                              (current) =>
                                  current.copyWith(pitchCorrection: value),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('字幕', style: IosText.caption(p)),
                      children: [
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-subtitle-color'),
                          title: '字幕颜色',
                          value: style.colorPreset.displayName,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoSubtitleColorPreset>(
                              field: 'subtitle-color',
                              title: '字幕颜色',
                              currentId: style.colorPreset.name,
                              options: [
                                for (final preset
                                    in VideoSubtitleColorPreset.values)
                                  (
                                    id: preset.name,
                                    label: preset.displayName,
                                    value: preset,
                                  ),
                              ],
                              onSelected: (value) => _saveStyle(
                                (current) =>
                                    current.copyWith(colorPreset: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-subtitle-font'),
                          title: '字幕字体',
                          subtitle: _fontLoading ? '正在读取系统字体…' : '',
                          value: style.fontName ?? '系统默认',
                          enabled: !_busy,
                          onTap: () => unawaited(_pickSubtitleFont()),
                        ),
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-subtitle-bold'),
                          title: '字幕加粗',
                          value: style.bold,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveStyle(
                              (current) => current.copyWith(bold: value),
                            ),
                          ),
                        ),
                        _IosSettingStepperTile(
                          key: const ValueKey('ios-playback-subtitle-border'),
                          title: '字幕描边',
                          value: style.borderSize.toStringAsFixed(1),
                          enabled: !_busy,
                          minusKey: const ValueKey(
                            'ios-playback-subtitle-border-minus',
                          ),
                          plusKey: const ValueKey(
                            'ios-playback-subtitle-border-plus',
                          ),
                          onMinus: () => unawaited(
                            _saveStyle(
                              (current) => current.copyWith(
                                borderSize: current.borderSize - .5,
                              ),
                            ),
                          ),
                          onPlus: () => unawaited(
                            _saveStyle(
                              (current) => current.copyWith(
                                borderSize: current.borderSize + .5,
                              ),
                            ),
                          ),
                        ),
                        _IosSettingStepperTile(
                          key: const ValueKey(
                            'ios-playback-subtitle-background',
                          ),
                          title: '字幕背景',
                          value: '${(style.backgroundOpacity * 100).round()}%',
                          enabled: !_busy,
                          minusKey: const ValueKey(
                            'ios-playback-subtitle-background-minus',
                          ),
                          plusKey: const ValueKey(
                            'ios-playback-subtitle-background-plus',
                          ),
                          onMinus: () => unawaited(
                            _saveStyle(
                              (current) => current.copyWith(
                                backgroundOpacity:
                                    current.backgroundOpacity - .05,
                              ),
                            ),
                          ),
                          onPlus: () => unawaited(
                            _saveStyle(
                              (current) => current.copyWith(
                                backgroundOpacity:
                                    current.backgroundOpacity + .05,
                              ),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-subtitle-language'),
                          title: '默认字幕语言',
                          value: _subtitleLanguages
                              .firstWhere(
                                (item) => item.code == _language,
                                orElse: () => (
                                  code: _language ?? '',
                                  label: _language ?? '',
                                ),
                              )
                              .label,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<String>(
                              field: 'subtitle-language',
                              title: '默认字幕语言',
                              currentId: _language ?? '',
                              options: [
                                for (final item in _subtitleLanguages)
                                  (
                                    id: item.code,
                                    label: item.label,
                                    value: item.code,
                                  ),
                              ],
                              onSelected: (value) => _save(
                                (preferences) =>
                                    preferences.rememberSubtitleLanguage(value),
                                () => _language = value,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('音画同步默认', style: IosText.caption(p)),
                      children: [
                        _IosSettingStepperTile(
                          key: const ValueKey('ios-playback-audio-delay'),
                          title: '音频延迟',
                          value: _delayLabel(timing.audioDelay),
                          enabled: !_busy,
                          minusKey: const ValueKey(
                            'ios-playback-audio-delay-minus',
                          ),
                          plusKey: const ValueKey(
                            'ios-playback-audio-delay-plus',
                          ),
                          onMinus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                audioDelay: current.audioDelay - .1,
                              ),
                            ),
                          ),
                          onPlus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                audioDelay: current.audioDelay + .1,
                              ),
                            ),
                          ),
                        ),
                        _IosSettingStepperTile(
                          key: const ValueKey('ios-playback-subtitle-delay'),
                          title: '字幕延迟',
                          value: _delayLabel(timing.subtitleDelay),
                          enabled: !_busy,
                          minusKey: const ValueKey(
                            'ios-playback-subtitle-delay-minus',
                          ),
                          plusKey: const ValueKey(
                            'ios-playback-subtitle-delay-plus',
                          ),
                          onMinus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                subtitleDelay: current.subtitleDelay - .1,
                              ),
                            ),
                          ),
                          onPlus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                subtitleDelay: current.subtitleDelay + .1,
                              ),
                            ),
                          ),
                        ),
                        _IosSettingStepperTile(
                          key: const ValueKey('ios-playback-subtitle-scale'),
                          title: '字幕大小',
                          value: '${(timing.subtitleScale * 100).round()}%',
                          enabled: !_busy,
                          minusKey: const ValueKey(
                            'ios-playback-subtitle-scale-minus',
                          ),
                          plusKey: const ValueKey(
                            'ios-playback-subtitle-scale-plus',
                          ),
                          onMinus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                subtitleScale: current.subtitleScale - .05,
                              ),
                            ),
                          ),
                          onPlus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                subtitleScale: current.subtitleScale + .05,
                              ),
                            ),
                          ),
                        ),
                        _IosSettingStepperTile(
                          key: const ValueKey('ios-playback-subtitle-position'),
                          title: '字幕位置',
                          value: '${timing.subtitlePosition.round()}%',
                          enabled: !_busy,
                          minusKey: const ValueKey(
                            'ios-playback-subtitle-position-minus',
                          ),
                          plusKey: const ValueKey(
                            'ios-playback-subtitle-position-plus',
                          ),
                          onMinus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                subtitlePosition: current.subtitlePosition - 5,
                              ),
                            ),
                          ),
                          onPlus: () => unawaited(
                            _saveTiming(
                              (current) => current.copyWith(
                                subtitlePosition: current.subtitlePosition + 5,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('画面显示默认', style: IosText.caption(p)),
                      children: [
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-display-aspect'),
                          title: '画面比例',
                          value: display.aspectOverride.displayName,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoAspectOverride>(
                              field: 'display-aspect',
                              title: '画面比例',
                              currentId: display.aspectOverride.name,
                              options: [
                                for (final value in VideoAspectOverride.values)
                                  (
                                    id: value.name,
                                    label: value.displayName,
                                    value: value,
                                  ),
                              ],
                              onSelected: (value) => _saveDisplay(
                                (current) =>
                                    current.copyWith(aspectOverride: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-display-crop'),
                          title: '黑边裁切',
                          value: display.cropMode.displayName,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoCropMode>(
                              field: 'display-crop',
                              title: '黑边裁切',
                              currentId: display.cropMode.name,
                              options: [
                                for (final value in VideoCropMode.values)
                                  (
                                    id: value.name,
                                    label: value.displayName,
                                    value: value,
                                  ),
                              ],
                              onSelected: (value) => _saveDisplay(
                                (current) => current.copyWith(cropMode: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey(
                            'ios-playback-display-deinterlace',
                          ),
                          title: '去隔行',
                          value: display.deinterlaceMode.displayName,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoDeinterlaceMode>(
                              field: 'display-deinterlace',
                              title: '去隔行',
                              currentId: display.deinterlaceMode.name,
                              options: [
                                for (final value in VideoDeinterlaceMode.values)
                                  (
                                    id: value.name,
                                    label: value.displayName,
                                    value: value,
                                  ),
                              ],
                              onSelected: (value) => _saveDisplay(
                                (current) =>
                                    current.copyWith(deinterlaceMode: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-display-rotation'),
                          title: '画面旋转',
                          value: display.rotationMode.displayName,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoRotationMode>(
                              field: 'display-rotation',
                              title: '画面旋转',
                              currentId: display.rotationMode.name,
                              options: [
                                for (final value in VideoRotationMode.values)
                                  (
                                    id: value.name,
                                    label: value.displayName,
                                    value: value,
                                  ),
                              ],
                              onSelected: (value) => _saveDisplay(
                                (current) =>
                                    current.copyWith(rotationMode: value),
                              ),
                            ),
                          ),
                        ),
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-display-flip'),
                          title: '镜像翻转',
                          value: display.flipMode.displayName,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoFlipMode>(
                              field: 'display-flip',
                              title: '镜像翻转',
                              currentId: display.flipMode.name,
                              options: [
                                for (final value in VideoFlipMode.values)
                                  (
                                    id: value.name,
                                    label: value.displayName,
                                    value: value,
                                  ),
                              ],
                              onSelected: (value) => _saveDisplay(
                                (current) => current.copyWith(flipMode: value),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('音频均衡器', style: IosText.caption(p)),
                      children: [
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-equalizer-enabled'),
                          title: '启用均衡器',
                          subtitle: '仅作用于视频音频',
                          value: equalizer.enabled,
                          enabled: !_busy,
                          onChanged: (value) => unawaited(
                            _saveEqualizer(
                              (current) => current.copyWith(enabled: value),
                            ),
                          ),
                        ),
                        if (equalizer.enabled)
                          _IosSettingPickerTile(
                            key: const ValueKey(
                              'ios-playback-equalizer-preset',
                            ),
                            title: '均衡器预设',
                            value: equalizer.preset.displayName,
                            enabled: !_busy,
                            onTap: () => unawaited(
                              _showPicker<VideoEqualizerPreset>(
                                field: 'equalizer-preset',
                                title: '均衡器预设',
                                currentId: equalizer.preset.name,
                                options: [
                                  for (final preset
                                      in VideoEqualizerPreset.values)
                                    (
                                      id: preset.name,
                                      label: preset.displayName,
                                      value: preset,
                                    ),
                                ],
                                onSelected: (value) => _saveEqualizer(
                                  (current) => current.copyWith(preset: value),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('截图', style: IosText.caption(p)),
                      children: [
                        _IosSettingPickerTile(
                          key: const ValueKey('ios-playback-screenshot-mode'),
                          title: '截图内容',
                          value: screenshotMode.label,
                          enabled: !_busy,
                          onTap: () => unawaited(
                            _showPicker<VideoScreenshotMode>(
                              field: 'screenshot-mode',
                              title: '截图内容',
                              currentId: screenshotMode.name,
                              options: [
                                for (final mode in VideoScreenshotMode.values)
                                  (
                                    id: mode.name,
                                    label: mode.label,
                                    value: mode,
                                  ),
                              ],
                              onSelected: (value) => _save(
                                (preferences) =>
                                    preferences.rememberScreenshotMode(value),
                                () => _screenshotMode = value,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('字幕下载', style: IosText.caption(p)),
                      footer: Text(
                        '在线字幕搜索使用默认字幕语言；留空时只使用 Podnapisi。',
                        style: IosText.caption(p).copyWith(fontSize: 11.5),
                      ),
                      children: [
                        _IosSettingPickerTile(
                          key: const ValueKey(
                            'ios-playback-online-subtitle-key',
                          ),
                          title: 'OpenSubtitles API Key',
                          subtitle: '可选；留空时只使用 Podnapisi',
                          value: _onlineKey.trim().isEmpty ? '未配置' : '已配置',
                          enabled: !_busy,
                          onTap: () => unawaited(_editOnlineKey()),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Text(
                        '全局默认在打开新视频时生效；播放器内调整只作用于本次播放。',
                        style: IosText.caption(p).copyWith(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _IosSettingPickerTile extends StatelessWidget {
  const _IosSettingPickerTile({
    required this.title,
    this.subtitle = '',
    required this.value,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String title, subtitle, value;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoListTile(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
      title: Text(
        title,
        style: IosText.callout(p).copyWith(fontSize: 14.5, height: 1.2),
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(
              subtitle,
              style: IosText.caption(p).copyWith(fontSize: 11.5, height: 1.25),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: IosText.caption(
              p,
              color: p.secondaryLabel,
            ).copyWith(fontSize: 12.5),
          ),
          const SizedBox(width: 3),
          Icon(CupertinoIcons.chevron_right, size: 13, color: p.tertiaryLabel),
        ],
      ),
      onTap: enabled ? onTap : null,
    );
  }
}

class _IosSettingSwitchTile extends StatelessWidget {
  const _IosSettingSwitchTile({
    required this.title,
    this.subtitle = '',
    required this.value,
    required this.enabled,
    required this.onChanged,
    super.key,
  });

  final String title, subtitle;
  final bool value, enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoListTile(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 1),
      title: Text(
        title,
        style: IosText.callout(p).copyWith(fontSize: 14.5, height: 1.2),
      ),
      subtitle: subtitle.isEmpty
          ? null
          : Text(
              subtitle,
              style: IosText.caption(p).copyWith(fontSize: 11.5, height: 1.25),
            ),
      trailing: Transform.scale(
        scale: .86,
        child: CupertinoSwitch(
          value: value,
          activeTrackColor: p.accent,
          onChanged: enabled ? onChanged : null,
        ),
      ),
    );
  }
}

class _IosSettingStepperTile extends StatelessWidget {
  const _IosSettingStepperTile({
    required this.title,
    required this.value,
    required this.enabled,
    required this.minusKey,
    required this.plusKey,
    required this.onMinus,
    required this.onPlus,
    super.key,
  });

  final String title, value;
  final bool enabled;
  final Key minusKey, plusKey;
  final VoidCallback onMinus, onPlus;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 3, 8, 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: IosText.callout(p).copyWith(fontSize: 14.5, height: 1.2),
            ),
          ),
          _IosStepButton(
            key: minusKey,
            icon: CupertinoIcons.minus,
            label: '$title减小',
            enabled: enabled,
            onTap: onMinus,
          ),
          SizedBox(
            width: 42,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: IosText.caption(
                p,
                color: p.label,
              ).copyWith(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
          _IosStepButton(
            key: plusKey,
            icon: CupertinoIcons.plus,
            label: '$title增大',
            enabled: enabled,
            onTap: onPlus,
          ),
        ],
      ),
    );
  }
}

class _IosStepButton extends StatelessWidget {
  const _IosStepButton({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      label: label,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(34, 34),
        onPressed: enabled ? onTap : null,
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: p.fill,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 13, color: p.label),
        ),
      ),
    );
  }
}

class _IosOnlineKeySheet extends StatefulWidget {
  const _IosOnlineKeySheet({required this.initial});

  final String initial;

  @override
  State<_IosOnlineKeySheet> createState() => _IosOnlineKeySheetState();
}

class _IosOnlineKeySheetState extends State<_IosOnlineKeySheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: IosBottomSheetPanel(
        title: 'OpenSubtitles API Key',
        subtitle: '可选；留空时只使用 Podnapisi',
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoTextField(
                key: const ValueKey('ios-online-key-input'),
                controller: _controller,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                placeholder: '输入 API Key',
                style: IosText.callout(p).copyWith(fontSize: 14.5),
                placeholderStyle: IosText.callout(
                  p,
                  color: p.tertiaryLabel,
                ).copyWith(fontSize: 14.5),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: p.fill,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: p.separator.withValues(alpha: .55),
                    width: .5,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: IosSecondaryButton(
                      key: const ValueKey('ios-online-key-cancel'),
                      label: '取消',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: IosSecondaryButton(
                      key: const ValueKey('ios-online-key-clear'),
                      label: '清除',
                      onPressed: () => Navigator.of(context).pop(''),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: IosPrimaryButton(
                      key: const ValueKey('ios-online-key-save'),
                      label: '保存',
                      onPressed: () =>
                          Navigator.of(context).pop(_controller.text.trim()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
