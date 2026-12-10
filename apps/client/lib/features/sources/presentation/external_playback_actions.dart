import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/context_menu_shortcut.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../library/application/video_preferences_provider.dart';
import '../../collections/presentation/manual_video_collection_menu.dart';
import '../../collections/domain/manual_video_collection.dart';
import '../../playback/application/playback_providers.dart';
import '../../playback/presentation/quick_preview_dialog.dart';
import '../../playback/application/external_playback_providers.dart';
import '../application/emby_providers.dart';
import '../application/source_providers.dart';
import 'marker_analysis_menu.dart';

Future<MediaIdentity> externalPlaybackIdentity(
  WidgetRef ref,
  IndexedMedia item,
) async {
  if (!item.isSeries) return item.identity;
  if (item.remote != null) await prepareEmbySeries(ref, [item.identity]);
  final sources = ref.read(sourceRepositoryProvider);
  final seasons = await sources.seasons(item.identity);
  if (seasons.isEmpty) throw const SourceFailure('此媒体没有可播放文件。');
  final episodes = await sources.episodes(
    item.identity,
    seasonNumber: seasons.first.number,
    limit: 1,
  );
  if (episodes.items.isEmpty) throw const SourceFailure('此媒体没有可播放文件。');
  return episodes.items.first.identity;
}

Future<void> openLibraryExternally(WidgetRef ref, IndexedMedia item) async {
  final identity = await externalPlaybackIdentity(ref, item);
  await ref.read(externalPlaybackServiceProvider).openLibrary(identity);
}

class ExternalPlaybackButton extends ConsumerStatefulWidget {
  const ExternalPlaybackButton({required this.item, super.key});

  final IndexedMedia item;

  @override
  ConsumerState<ExternalPlaybackButton> createState() =>
      _ExternalPlaybackButtonState();
}

class _ExternalPlaybackButtonState
    extends ConsumerState<ExternalPlaybackButton> {
  bool _busy = false;

  Future<void> _open() async {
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

  @override
  Widget build(BuildContext context) => SourceSheetButton(
    key: const ValueKey('open-library-item-externally'),
    label: _busy ? '正在打开…' : '外部打开',
    icon: const Icon(Icons.open_in_new_rounded, size: 15),
    height: 34,
    horizontalPadding: 13,
    outlined: true,
    onPressed: _busy ? null : _open,
  );
}

/// Local cards previously only exposed marker analysis. Keep that action and
/// add the original explicit external-player command to the same menu.
class LocalVideoContextMenu extends ConsumerStatefulWidget {
  const LocalVideoContextMenu({
    required this.item,
    required this.child,
    this.currentCollectionId,
    super.key,
  });

  final IndexedMedia item;
  final Widget child;
  final String? currentCollectionId;

  @override
  ConsumerState<LocalVideoContextMenu> createState() =>
      _LocalVideoContextMenuState();
}

class _LocalVideoContextMenuState extends ConsumerState<LocalVideoContextMenu> {
  final _controller = MenuController();
  bool _busy = false;

  Future<void> _open() async {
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

  Future<List<MediaIdentity>> _targets() async {
    final id = widget.item.identity;
    return (await ref.read(sourceRepositoryProvider).indexedSelection(
      id.sourceId,
      [id.localId],
      descendants: true,
    )).map((item) => item.identity).toList();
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
    final ftp = source?.kind == MediaSourceKind.ftp;
    Widget action(
      String title,
      Future<void> Function() work, {
      IconData? icon,
    }) => MenuItemButton(
      onPressed: _busy ? null : () => unawaited(_run(work)),
      leadingIcon: icon == null ? null : Icon(icon, size: 16),
      child: Text(title),
    );
    return MenuAnchor(
      controller: _controller,
      menuChildren: [
        action('播放', () => launcher.open(id), icon: Icons.play_arrow_rounded),
        QuickPreviewMenuItem(
          onPreview: () =>
              unawaited(openQuickPreview(context, ref, widget.item)),
        ),
        MenuItemButton(
          key: const ValueKey('open-local-video-externally'),
          leadingIcon: const Icon(Icons.open_in_new_rounded, size: 16),
          onPressed: _busy ? null : () => unawaited(_open()),
          child: const Text('外部打开'),
        ),
        if (!ftp) MarkerAnalysisMenuItem(identity: widget.item.identity),
        const Divider(),
        action(record?.watched == true ? '清除已观看' : '标记为已观看', () async {
          final targets = await _targets();
          await ref
              .read(playbackRepositoryProvider)
              .markWatched(targets, record?.watched != true);
          ref
              .read(sourceRepositoryProvider)
              .traceChanged(sourceIds: [id.sourceId]);
        }),
        if ((record?.lastPlayedAt != null) ||
            (record?.position ?? Duration.zero) > Duration.zero)
          action('删除播放记录', () async {
            await ref
                .read(playbackRepositoryProvider)
                .clearHistory(await _targets());
            ref
                .read(sourceRepositoryProvider)
                .traceChanged(sourceIds: [id.sourceId]);
          }),
        action(
          preferences?.watchlist == true ? '移出想看' : '加入想看',
          () => repository.setWatchlist(id, preferences?.watchlist != true),
        ),
        if (!ftp)
          action(
            preferences?.favorite == true ? '取消喜欢' : '喜欢',
            () =>
                repository.setLocalFavorite(id, preferences?.favorite != true),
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
