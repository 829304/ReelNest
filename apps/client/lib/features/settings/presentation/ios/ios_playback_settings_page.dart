import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../playback/data/player_preferences_repository.dart';
import '../../../playback/domain/playback_marker.dart';
import '../../../playback/domain/playback_options.dart';
import '../../../playback/domain/video_queue.dart';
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
  VideoEndAction.nextEpisode => '剧集播完后自动下一集',
  VideoEndAction.holdLastFrame => '播放结束后停在最后一帧',
  VideoEndAction.closeWindow => '播放结束后关闭播放器',
  null => '',
};

String _markerSkipDetail(VideoMarkerSkipBehavior? behavior) =>
    switch (behavior) {
      VideoMarkerSkipBehavior.off => '不显示跳过入口',
      VideoMarkerSkipBehavior.prompt => '进入片头片尾时提示跳过',
      VideoMarkerSkipBehavior.automatic => '进入片头片尾时自动跳过',
      null => '',
    };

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
  String? _language;
  bool _busy = false;
  String? _error;

  PlayerPreferencesRepository get _preferences =>
      PlayerPreferencesRepository(ref.read(sourceRepositoryProvider).database);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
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
      final language = await preferences.subtitleLanguage;
      if (!mounted) return;
      setState(() {
        _options = options;
        _endAction = endAction;
        _markerSkip = markerSkip;
        _loopCurrent = loopCurrent;
        _style = style.normalized;
        _language = language;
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

  Future<void> _saveThreshold(double value) => _save(
    (preferences) => preferences.rememberWatchedThreshold(value),
    () => _options = _options!.copyWith(watchedThreshold: value),
  );

  Future<void> _saveStyle(
    VideoSubtitleStyle Function(VideoSubtitleStyle current) update,
  ) {
    final next = update(_style!).normalized;
    return _save(
      (preferences) => preferences.rememberSubtitleStyle(next),
      () => _style = next,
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
            margin: const EdgeInsets.symmetric(horizontal: 10),
            padding: EdgeInsets.only(bottom: bottom + 8),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: p.separator.withValues(alpha: .7),
                width: .6,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 10, 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(title, style: IosText.headline(p))),
                      CupertinoButton(
                        key: const ValueKey('ios-playback-choice-cancel'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: const Size(44, 40),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text(
                          '取消',
                          style: IosText.callout(p, color: p.accent),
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
                              constraints: const BoxConstraints(minHeight: 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 10,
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
                                      ),
                                    ),
                                  ),
                                  if (option.id == currentId)
                                    Icon(
                                      CupertinoIcons.checkmark_alt,
                                      size: 18,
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

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final sectionDecoration = BoxDecoration(
      color: p.card,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: p.separator.withValues(alpha: .6), width: .6),
    );
    final options = _options;
    final style = _style;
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
            if (options == null || style == null)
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
                padding: const EdgeInsets.only(top: 12, bottom: 28),
                sliver: SliverList.list(
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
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
                      header: Text('播放行为', style: IosText.caption(p)),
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
                          subtitle: '播放达到设定比例后标记为已看',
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
                          subtitle: '达到该播放比例即视为已看完',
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
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-remember-position'),
                          title: '记住播放进度',
                          subtitle: '再次打开视频时从上次位置继续',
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
                          subtitle: '新打开视频且没有已记住倍速时使用',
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
                          subtitle: '在播放器中手动切换的倍速按影片记住',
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
                          subtitle: '新打开视频时启用单片循环',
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
                      ],
                    ),
                    CupertinoListSection.insetGrouped(
                      backgroundColor: p.background,
                      decoration: sectionDecoration,
                      separatorColor: p.separator.withValues(alpha: .6),
                      header: Text('音频', style: IosText.caption(p)),
                      children: [
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-pitch-correction'),
                          title: '音调校正',
                          subtitle: '变速播放时保持原始音调',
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
                          subtitle: '应用于普通文本字幕',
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
                        _IosSettingSwitchTile(
                          key: const ValueKey('ios-playback-subtitle-bold'),
                          title: '字幕加粗',
                          subtitle: '加粗显示字幕文字',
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
                          subtitle: '增强字幕与画面的对比度',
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
                          subtitle: '字幕底色不透明度',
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
                          subtitle: '自动匹配字幕时的首选语言',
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
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
                      child: Text(
                        '这些设置作为之后新打开视频的默认值；播放器里的清晰度、画面、音频延迟/增益与字幕延迟/字号/位置只作用于本次播放；当前倍速按“记住倍速”决定是否按影片记忆。',
                        style: IosText.footnote(p),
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
    required this.subtitle,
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      title: Text(title, style: IosText.callout(p)),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, style: IosText.footnote(p)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: IosText.footnote(p, color: p.secondaryLabel)),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_right, size: 15, color: p.tertiaryLabel),
        ],
      ),
      onTap: enabled ? onTap : null,
    );
  }
}

class _IosSettingSwitchTile extends StatelessWidget {
  const _IosSettingSwitchTile({
    required this.title,
    required this.subtitle,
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      title: Text(title, style: IosText.callout(p)),
      subtitle: subtitle.isEmpty
          ? null
          : Text(subtitle, style: IosText.footnote(p)),
      trailing: CupertinoSwitch(
        value: value,
        activeTrackColor: p.accent,
        onChanged: enabled ? onChanged : null,
      ),
    );
  }
}

class _IosSettingStepperTile extends StatelessWidget {
  const _IosSettingStepperTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.enabled,
    required this.minusKey,
    required this.plusKey,
    required this.onMinus,
    required this.onPlus,
    super.key,
  });

  final String title, subtitle, value;
  final bool enabled;
  final Key minusKey, plusKey;
  final VoidCallback onMinus, onPlus;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 10, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: IosText.callout(p)),
                if (subtitle.isNotEmpty)
                  Text(subtitle, style: IosText.footnote(p)),
              ],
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
            width: 48,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: IosText.footnote(
                p,
                color: p.label,
              ).copyWith(fontWeight: FontWeight.w600),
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
        minimumSize: const Size(36, 36),
        onPressed: enabled ? onTap : null,
        child: Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: p.fill,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(icon, size: 15, color: p.label),
        ),
      ),
    );
  }
}
