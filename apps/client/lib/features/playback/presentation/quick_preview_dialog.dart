import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../application/playback_providers.dart';
import '../application/external_playback_service.dart';
import '../application/quick_preview_provider.dart';

Future<IndexedMedia> resolveQuickPreviewTarget(
  WidgetRef ref,
  IndexedMedia item,
) async {
  if (!item.isSeries) return item;
  if (item.remote != null) await prepareEmbySeries(ref, [item.identity]);
  final repository = ref.read(sourceRepositoryProvider);
  final seasons = await repository.seasons(item.identity);
  if (seasons.isEmpty) throw const SourceFailure('此媒体没有可预览的剧集。');
  final page = await repository.episodes(
    item.identity,
    seasonNumber: seasons.first.number,
    limit: 1,
  );
  if (page.items.isEmpty) throw const SourceFailure('此媒体没有可预览的剧集。');
  return page.items.first;
}

Future<void> openQuickPreview(
  BuildContext context,
  WidgetRef ref,
  IndexedMedia item, {
  String? version,
}) async {
  try {
    final target = await resolveQuickPreviewTarget(ref, item);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: .74),
      builder: (_) => QuickPreviewDialog(item: target, version: version),
    );
  } catch (error) {
    if (context.mounted) {
      showAppToast(
        context,
        sourceErrorMessage(error),
        kind: AppFeedbackKind.error,
      );
    }
  }
}

class QuickPreviewButton extends ConsumerStatefulWidget {
  const QuickPreviewButton({
    required this.item,
    this.version,
    this.enabled = true,
    super.key,
  });

  final IndexedMedia item;
  final String? version;
  final bool enabled;

  @override
  ConsumerState<QuickPreviewButton> createState() => _QuickPreviewButtonState();
}

class _QuickPreviewButtonState extends ConsumerState<QuickPreviewButton> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening || !widget.enabled) return;
    setState(() => _opening = true);
    try {
      await openQuickPreview(
        context,
        ref,
        widget.item,
        version: widget.version,
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) => SourceSheetButton(
    key: const ValueKey('open-quick-preview'),
    label: _opening ? '正在打开…' : '快速预览',
    icon: const Icon(Icons.visibility_outlined, size: 15),
    outlined: true,
    height: 34,
    horizontalPadding: 13,
    onPressed: !widget.enabled || _opening ? null : () => unawaited(_open()),
  );
}

class QuickPreviewMenuItem extends StatelessWidget {
  const QuickPreviewMenuItem({required this.onPreview, super.key});

  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) => MenuItemButton(
    key: const ValueKey('quick-preview-menu-item'),
    leadingIcon: const Icon(Icons.visibility_outlined, size: 16),
    onPressed: onPreview,
    child: const Text('快速预览'),
  );
}

class QuickPreviewDialog extends ConsumerStatefulWidget {
  const QuickPreviewDialog({required this.item, this.version, super.key});
  final String? version;

  final IndexedMedia item;

  @override
  ConsumerState<QuickPreviewDialog> createState() => _QuickPreviewDialogState();
}

class _QuickPreviewDialogState extends ConsumerState<QuickPreviewDialog> {
  Provider<QuickPreviewSession> get _provider => widget.version == null
      ? quickPreviewProvider(widget.item.identity)
      : versionPreviewProvider((widget.item.identity, widget.version!));
  bool _continuing = false;
  String? _actionError;

  void _dismiss() {
    if (_continuing || !mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _continuePlayback(QuickPreviewSession session) async {
    if (_continuing) return;
    setState(() {
      _continuing = true;
      _actionError = null;
    });
    try {
      await session.close();
      if (!mounted) return;
      final launcher = ref.read(playbackLauncherProvider);
      if (widget.version case final version?) {
        await launchVersion(launcher, widget.item.identity, version);
      } else {
        await launcher.open(widget.item.identity);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _continuing = false;
          _actionError = sourceErrorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(_provider);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _dismiss,
        const SingleActivator(LogicalKeyboardKey.space): _dismiss,
      },
      child: Focus(
        autofocus: true,
        child: Dialog(
          backgroundColor: Colors.black,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: const BorderSide(color: Color(0x3DFFFFFF)),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            key: const ValueKey('quick-preview-dialog'),
            constraints: const BoxConstraints(
              minWidth: 560,
              maxWidth: 820,
              maxHeight: 620,
            ),
            child: ListenableBuilder(
              listenable: session,
              builder: (context, _) {
                if (session.revoked) {
                  final route = ModalRoute.of(context);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (context.mounted && route?.isCurrent == true) {
                      Navigator.of(context).pop();
                    }
                  });
                  return const SizedBox.shrink();
                }
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: ColoredBox(
                          color: Colors.black,
                          child: AnimatedSwitcher(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 160),
                            child: _previewBody(session),
                          ),
                        ),
                      ),
                    ),
                    _QuickPreviewFooter(
                      item: widget.item,
                      continuing: _continuing,
                      error: _actionError,
                      onContinue: session.loading || session.error != null
                          ? null
                          : () => unawaited(_continuePlayback(session)),
                      onClose: _continuing ? null : _dismiss,
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewBody(QuickPreviewSession session) {
    if (session.loading) {
      return const Center(
        key: ValueKey('quick-preview-loading'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 34,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.white,
              ),
            ),
            SizedBox(height: 12),
            Text('正在准备快速预览…', style: TextStyle(color: Colors.white70)),
          ],
        ),
      );
    }
    if (session.error case final error?) {
      return Center(
        key: const ValueKey('quick-preview-error'),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.visibility_off_outlined,
                size: 40,
                color: Colors.white70,
              ),
              const SizedBox(height: 12),
              const Text(
                '无法快速预览',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                error,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60, height: 1.4),
              ),
              const SizedBox(height: 15),
              SourceSheetButton(
                key: const ValueKey('quick-preview-retry'),
                label: '重试',
                prominent: true,
                onPressed: () => ref.invalidate(_provider),
              ),
            ],
          ),
        ),
      );
    }
    return KeyedSubtree(
      key: const ValueKey('quick-preview-surface'),
      child: session.surface() ?? const ColoredBox(color: Colors.black),
    );
  }
}

class _QuickPreviewFooter extends StatelessWidget {
  const _QuickPreviewFooter({
    required this.item,
    required this.continuing,
    required this.error,
    required this.onContinue,
    required this.onClose,
  });

  final IndexedMedia item;
  final bool continuing;
  final String? error;
  final VoidCallback? onContinue;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(18, 13, 14, 13),
    decoration: const BoxDecoration(
      color: Color(0xFF15171C),
      border: Border(top: BorderSide(color: Color(0x29FFFFFF))),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                item.type == 'episode' ? item.episodeLabel : item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (item.type == 'episode') ...[
                const SizedBox(height: 3),
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 4),
                Text(
                  error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFFF9C9C),
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 14),
        SourceSheetButton(
          key: const ValueKey('quick-preview-continue'),
          label: continuing ? '正在打开…' : '继续播放',
          icon: const Icon(Icons.play_arrow_rounded, size: 15),
          prominent: true,
          onPressed: continuing ? null : onContinue,
        ),
        const SizedBox(width: 8),
        SourceSheetButton(
          key: const ValueKey('quick-preview-close'),
          label: '关闭',
          outlined: true,
          onPressed: onClose,
        ),
      ],
    ),
  );
}
