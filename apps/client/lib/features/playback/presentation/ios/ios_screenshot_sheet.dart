import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../platform/ios_screenshot_saver.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../application/playback_session.dart';
import '../../domain/video_screenshot.dart';

final iosScreenshotSaverProvider = Provider<IosScreenshotSaver>(
  (_) => const PlatformIosScreenshotSaver(),
);

Future<String> saveIosScreenshotToPhotos(
  PlaybackSession session,
  IosScreenshotSaver saver,
) async {
  final path = await session.captureCurrentFrame();
  Uint8List bytes;
  try {
    bytes = await File(path).readAsBytes();
  } catch (_) {
    throw const IosScreenshotFailure('未能读取截图文件，请重试。');
  }

  try {
    await saver.saveToPhotos(bytes);
  } finally {
    try {
      await File(path).delete();
    } catch (_) {
      // Best-effort cleanup of the temporary in-app capture.
    }
  }
  return '截图已保存到相册';
}

Future<String?> showIosScreenshotSheet({
  required BuildContext context,
  required PlaybackSession session,
}) => showCupertinoModalPopup<String>(
  context: context,
  barrierColor: const Color(0x8C000000),
  builder: (_) => _IosScreenshotSheet(session: session),
);

class _IosScreenshotSheet extends ConsumerStatefulWidget {
  const _IosScreenshotSheet({required this.session});

  final PlaybackSession session;

  @override
  ConsumerState<_IosScreenshotSheet> createState() =>
      _IosScreenshotSheetState();
}

class _IosScreenshotSheetState extends ConsumerState<_IosScreenshotSheet> {
  bool _busy = false;
  String? _error;

  PlaybackSession get _session => widget.session;

  Future<void> _capture() async {
    if (_busy || !_session.canCaptureFrame) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await saveIosScreenshotToPhotos(
        _session,
        ref.read(iosScreenshotSaverProvider),
      );
      if (mounted) Navigator.of(context).pop(message);
    } on VideoScreenshotFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } on IosScreenshotFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '保存截图失败，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return AnimatedBuilder(
      animation: _session,
      builder: (context, _) {
        final canCapture = _session.canCaptureFrame;
        return IosBottomSheetPanel(
          key: const ValueKey('ios-screenshot-sheet'),
          title: '截图',
          subtitle: '保存当前播放画面到相册',
          maxHeightFactor: .62,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('截图内容', style: IosText.caption(p)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mode in VideoScreenshotMode.values)
                    _ScreenshotModeChoice(
                      key: ValueKey('ios-screenshot-mode-${mode.name}'),
                      label: mode.label,
                      selected: _session.screenshotMode == mode,
                      enabled: !_busy,
                      onTap: () => unawaited(_session.setScreenshotMode(mode)),
                    ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  key: const ValueKey('ios-screenshot-error'),
                  style: IosText.footnote(p, color: p.destructive),
                ),
              ] else if (!canCapture && !_busy) ...[
                const SizedBox(height: 12),
                Text(
                  '当前画面暂不可截图，请等待视频开始播放。',
                  key: const ValueKey('ios-screenshot-unavailable'),
                  style: IosText.footnote(p),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: IosSecondaryButton(
                      key: const ValueKey('ios-screenshot-cancel'),
                      label: '取消',
                      onPressed: _busy
                          ? null
                          : () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: IosPrimaryButton(
                      key: const ValueKey('ios-screenshot-capture'),
                      label: _busy ? '正在保存…' : '保存到相册',
                      icon: CupertinoIcons.camera_fill,
                      onPressed: _busy || !canCapture
                          ? null
                          : () => unawaited(_capture()),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ScreenshotModeChoice extends StatelessWidget {
  const _ScreenshotModeChoice({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? p.accentSoft : p.fill,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? p.accent : p.separator.withValues(alpha: .5),
              width: selected ? 1.2 : .6,
            ),
          ),
          child: Text(
            label,
            style: IosText.footnote(p).copyWith(
              color: selected ? p.accent : p.label,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
