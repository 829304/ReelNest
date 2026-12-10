import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/context_menu_shortcut.dart';
import '../../library/application/video_preferences_provider.dart';
import '../../collections/presentation/manual_video_collection_menu.dart';
import '../../collections/domain/manual_video_collection.dart';
import '../../playback/application/playback_providers.dart';
import '../../playback/presentation/quick_preview_dialog.dart';
import '../application/source_providers.dart';
import '../application/url_video_providers.dart';
import 'external_playback_actions.dart';
import 'marker_analysis_menu.dart';
import 'url_video_cache_actions.dart';

/// VideoItemContextMenuItems URL branch: normal video actions plus the stored
/// address command. The URL stays repository-owned and is never reconstructed
/// from the opaque media identity.
class UrlVideoContextMenu extends ConsumerStatefulWidget {
  const UrlVideoContextMenu({
    required this.item,
    required this.child,
    this.currentCollectionId,
    super.key,
  });

  final IndexedMedia item;
  final Widget child;
  final String? currentCollectionId;

  @override
  ConsumerState<UrlVideoContextMenu> createState() =>
      _UrlVideoContextMenuState();
}

class _UrlVideoContextMenuState extends ConsumerState<UrlVideoContextMenu> {
  final _controller = MenuController();
  bool _busy = false;

  Future<void> _external() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await openLibraryExternally(ref, widget.item);
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          sourceErrorMessage(error),
          kind: AppFeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    try {
      final url = await ref
          .read(urlVideoRepositoryProvider)
          .location(widget.item.identity);
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        showAppToast(context, '已复制链接', kind: AppFeedbackKind.success);
      }
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          sourceErrorMessage(error),
          kind: AppFeedbackKind.error,
        );
      }
    }
  }

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          sourceErrorMessage(error),
          kind: AppFeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.item.identity;
    final preferences = ref.watch(videoPreferencesProvider(id)).value;
    final record = ref.watch(playbackRecordProvider(id)).value;
    final repository = ref.watch(videoPreferencesRepositoryProvider);
    final launcher = ref.watch(playbackLauncherProvider);
    final source = ref
        .watch(sourcesProvider)
        .value
        ?.where((value) => value.id == id.sourceId)
        .firstOrNull;
    final collectionEligible =
        source != null && canAddToManualVideoCollection(source, widget.item);
    Widget action(String title, Future<void> Function() work) => MenuItemButton(
      onPressed: _busy ? null : () => unawaited(_run(work)),
      child: Text(title),
    );
    return MenuAnchor(
      controller: _controller,
      menuChildren: [
        action('播放', () => launcher.open(id)),
        QuickPreviewMenuItem(
          onPreview: () =>
              unawaited(openQuickPreview(context, ref, widget.item)),
        ),
        MenuItemButton(
          key: const ValueKey('open-url-video-externally'),
          leadingIcon: const Icon(Icons.open_in_new_rounded, size: 16),
          onPressed: _busy ? null : () => unawaited(_external()),
          child: const Text('外部打开'),
        ),
        UrlVideoCacheActions(item: widget.item, menuOnly: true),
        MarkerAnalysisMenuItem(identity: widget.item.identity),
        const Divider(),
        action(record?.watched == true ? '清除已观看' : '标记为已观看', () async {
          await ref.read(playbackRepositoryProvider).markWatched([
            id,
          ], record?.watched != true);
          ref
              .read(sourceRepositoryProvider)
              .traceChanged(sourceIds: [id.sourceId]);
        }),
        if ((record?.lastPlayedAt != null) ||
            (record?.position ?? Duration.zero) > Duration.zero)
          action('删除播放记录', () async {
            await ref.read(playbackRepositoryProvider).clearHistory([id]);
            ref
                .read(sourceRepositoryProvider)
                .traceChanged(sourceIds: [id.sourceId]);
          }),
        action(
          preferences?.watchlist == true ? '移出想看' : '加入想看',
          () => repository.setWatchlist(id, preferences?.watchlist != true),
        ),
        SubmenuButton(
          menuChildren: [
            action('清除评级', () => repository.setRatingMany([id], null)),
            const Divider(),
            for (var stars = 1; stars <= 5; stars++)
              action(
                '★' * stars,
                () => repository.setRatingMany([id], stars.toDouble()),
              ),
          ],
          child: const Text('评级'),
        ),
        MenuItemButton(
          key: const ValueKey('copy-url-video-link'),
          leadingIcon: const Icon(Icons.link_rounded, size: 16),
          onPressed: _busy ? null : () => unawaited(_copy()),
          child: const Text('复制链接'),
        ),
        if (collectionEligible) ...[
          const Divider(),
          if (widget.currentCollectionId case final collectionId?) ...[
            ManualVideoCollectionOrderMenuItem(
              collectionId: collectionId,
              items: [id],
              actionContext: context,
            ),
            ManualVideoCollectionRemoveMenuItem(
              collectionId: collectionId,
              items: [id],
              actionContext: context,
            ),
          ],
          ManualVideoCollectionAddMenuItem(
            items: [id],
            currentCollectionId: widget.currentCollectionId,
            actionContext: context,
          ),
        ],
      ],
      builder: (context, controller, _) => ContextMenuShortcut(
        controller: controller,
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onSecondaryTapDown: (event) =>
              controller.open(position: event.localPosition),
          child: widget.child,
        ),
      ),
    );
  }
}
