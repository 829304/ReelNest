import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../application/playback_session.dart';
import '../../domain/video_subtitle_settings.dart';

Future<void> showIosSubtitleStyleSheet({
  required BuildContext context,
  required PlaybackSession session,
}) => showCupertinoModalPopup<void>(
  context: context,
  barrierColor: const Color(0x8C000000),
  builder: (_) => _IosSubtitleStyleSheet(session: session),
);

class _IosSubtitleStyleSheet extends StatefulWidget {
  const _IosSubtitleStyleSheet({required this.session});

  final PlaybackSession session;

  @override
  State<_IosSubtitleStyleSheet> createState() => _IosSubtitleStyleSheetState();
}

class _IosSubtitleStyleSheetState extends State<_IosSubtitleStyleSheet> {
  List<String> _fonts = const [];
  bool _loadingFonts = true;

  PlaybackSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFonts());
  }

  Future<void> _loadFonts() async {
    try {
      final families = await _session.subtitleFontFamilies;
      if (mounted) setState(() => _fonts = families);
    } catch (_) {
      if (mounted) setState(() => _fonts = const []);
    } finally {
      if (mounted) setState(() => _loadingFonts = false);
    }
  }

  void _update(VideoSubtitleStyle Function(VideoSubtitleStyle current) change) {
    unawaited(_session.updateSubtitleStyle(change));
  }

  Color _swatch(VideoSubtitleColorPreset preset) =>
      Color(int.parse(preset.mpvColor.replaceFirst('#', 'FF'), radix: 16));

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        final style = _session.subtitleStyle;
        return IosBottomSheetPanel(
          key: const ValueKey('ios-subtitle-style-sheet'),
          title: '字幕样式',
          subtitle: '仅作用于本次播放的字幕外观',
          maxHeightFactor: .8,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('字体', style: IosText.caption(p)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _StyleChoice(
                    key: const ValueKey('ios-subtitle-style-font-default'),
                    label: '系统默认',
                    selected: style.fontName == null,
                    onTap: () =>
                        _update((current) => current.copyWith(fontName: null)),
                  ),
                  for (final family in _fonts)
                    _StyleChoice(
                      key: ValueKey('ios-subtitle-style-font-$family'),
                      label: family,
                      selected: style.fontName == family,
                      onTap: () => _update(
                        (current) => current.copyWith(fontName: family),
                      ),
                    ),
                  if (_loadingFonts)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('正在读取系统字体…', style: IosText.caption(p)),
                    )
                  else if (_fonts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('字体列表不可用', style: IosText.caption(p)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('颜色', style: IosText.caption(p)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in VideoSubtitleColorPreset.values)
                    _StyleColorChoice(
                      key: ValueKey('ios-subtitle-style-color-${preset.name}'),
                      label: preset.displayName,
                      color: _swatch(preset),
                      selected: style.colorPreset == preset,
                      onTap: () => _update(
                        (current) => current.copyWith(colorPreset: preset),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: Text('加粗', style: IosText.callout(p))),
                  CupertinoSwitch(
                    key: const ValueKey('ios-subtitle-style-bold'),
                    value: style.bold,
                    onChanged: (value) =>
                        _update((current) => current.copyWith(bold: value)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              _StyleStepper(
                label: '描边',
                value: style.borderSize.toStringAsFixed(1),
                valueKey: const ValueKey('ios-subtitle-style-border-value'),
                minusKey: const ValueKey('ios-subtitle-style-border-minus'),
                plusKey: const ValueKey('ios-subtitle-style-border-plus'),
                onMinus: () => _update(
                  (current) => current.copyWith(
                    borderSize: (current.borderSize - .5)
                        .clamp(0, 6)
                        .toDouble(),
                  ),
                ),
                onPlus: () => _update(
                  (current) => current.copyWith(
                    borderSize: (current.borderSize + .5)
                        .clamp(0, 6)
                        .toDouble(),
                  ),
                ),
              ),
              _StyleStepper(
                label: '背景',
                value: '${(style.backgroundOpacity * 100).round()}%',
                valueKey: const ValueKey('ios-subtitle-style-background-value'),
                minusKey: const ValueKey('ios-subtitle-style-background-minus'),
                plusKey: const ValueKey('ios-subtitle-style-background-plus'),
                onMinus: () => _update(
                  (current) => current.copyWith(
                    backgroundOpacity: (current.backgroundOpacity - .05)
                        .clamp(0, .8)
                        .toDouble(),
                  ),
                ),
                onPlus: () => _update(
                  (current) => current.copyWith(
                    backgroundOpacity: (current.backgroundOpacity + .05)
                        .clamp(0, .8)
                        .toDouble(),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: CupertinoButton(
                  key: const ValueKey('ios-subtitle-style-reset'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(44, 36),
                  onPressed: () => unawaited(
                    _session.setSubtitleStyle(VideoSubtitleStyle.standard),
                  ),
                  child: Text(
                    '恢复默认',
                    style: IosText.footnote(p)
                        .copyWith(color: p.accent, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _StyleChoice extends StatelessWidget {
  const _StyleChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.fill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? p.accent.withValues(alpha: .5) : p.separator,
            width: .6,
          ),
        ),
        child: Text(
          label,
          style: IosText.footnote(p).copyWith(
            color: selected ? p.accent : p.label,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _StyleColorChoice extends StatelessWidget {
  const _StyleColorChoice({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : p.fill,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? p.accent : p.separator,
            width: selected ? 1.2 : .6,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0x33000000), width: .6),
              ),
            ),
            const SizedBox(width: 6),
            Text(label, style: IosText.caption(p).copyWith(color: p.label)),
          ],
        ),
      ),
    );
  }
}

class _StyleStepper extends StatelessWidget {
  const _StyleStepper({
    required this.label,
    required this.value,
    required this.valueKey,
    required this.minusKey,
    required this.plusKey,
    required this.onMinus,
    required this.onPlus,
  });

  final String label, value;
  final Key valueKey, minusKey, plusKey;
  final VoidCallback onMinus, onPlus;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    Widget button(Key key, IconData icon, VoidCallback onTap) =>
        CupertinoButton(
          key: key,
          padding: EdgeInsets.zero,
          minimumSize: const Size(36, 36),
          onPressed: onTap,
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: p.fill, shape: BoxShape.circle),
            child: Icon(icon, size: 15, color: p.label),
          ),
        );
    return SizedBox(
      height: 44,
      child: Row(
        children: [
          Expanded(child: Text(label, style: IosText.callout(p))),
          button(minusKey, CupertinoIcons.minus, onMinus),
          SizedBox(
            width: 52,
            child: Text(
              value,
              key: valueKey,
              textAlign: TextAlign.center,
              style: IosText.footnote(p).copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          button(plusKey, CupertinoIcons.plus, onPlus),
        ],
      ),
    );
  }
}
