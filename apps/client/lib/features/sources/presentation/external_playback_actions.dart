import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../library/application/video_preferences_provider.dart';
import '../../collections/presentation/manual_video_collection_menu.dart';
import '../../collections/domain/manual_video_collection.dart';
import '../../playback/application/playback_providers.dart';
import '../../playback/presentation/quick_preview_dialog.dart';
import '../../playback/application/external_playback_providers.dart';
import '../../playback/application/external_playback_service.dart';
import '../application/emby_providers.dart';
import '../application/source_providers.dart';
import '../application/url_video_providers.dart';
import 'marker_analysis_menu.dart';
import 'video_menu_state.dart';
import 'url_video_cache_actions.dart';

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
  const ExternalPlaybackButton({required this.item, this.version, super.key});
  final String? version;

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
      if (widget.version case final id?) {
        await launchVersion(
          ref.read(externalPlaybackServiceProvider),
          widget.item.identity,
          id,
        );
      } else {
        await openLibraryExternally(ref, widget.item);
      }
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

class LocalVideoContextMenu extends VideoContextMenu {
  const LocalVideoContextMenu({
    required super.item,
    required super.child,
    super.currentCollectionId,
    super.key,
  });
}

class UrlVideoContextMenu extends VideoContextMenu {
  const UrlVideoContextMenu({
    required super.item,
    required super.child,
    super.currentCollectionId,
    super.key,
  });
}

sealed class VideoContextMenu extends ConsumerStatefulWidget {
  const VideoContextMenu({
    required this.item,
    required this.child,
    this.currentCollectionId,
    super.key,
  });
  final IndexedMedia item;
  final Widget child;
  final String? currentCollectionId;

  @override
  ConsumerState<VideoContextMenu> createState() => _VideoContextMenuState();
}

class _VideoContextMenuState extends VideoMenuState<VideoContextMenu> {
  bool get _url => widget is UrlVideoContextMenu;

  // Only the URL repository knows the address behind an opaque identity.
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

  Future<List<MediaIdentity>> _targets() async {
    final id = widget.item.identity;
    if (_url) return [id];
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
      onPressed: busy ? null : () => unawaited(runAction(work)),
      leadingIcon: icon == null ? null : Icon(icon, size: 16),
      child: Text(title),
    );
    return MenuAnchor(
      controller: menuController,
      menuChildren: [
        action(
          '播放',
          () => launcher.open(id),
          icon: _url ? null : Icons.play_arrow_rounded,
        ),
        QuickPreviewMenuItem(
          onPreview: () =>
              unawaited(openQuickPreview(context, ref, widget.item)),
        ),
        MenuItemButton(
          key: _url
              ? const ValueKey('open-url-video-externally')
              : const ValueKey('open-local-video-externally'),
          leadingIcon: const Icon(Icons.open_in_new_rounded, size: 16),
          onPressed: busy
              ? null
              : () => unawaited(
                  runAction(() => openLibraryExternally(ref, widget.item)),
                ),
          child: const Text('外部打开'),
        ),
        if (_url) UrlVideoCacheActions(item: widget.item, menuOnly: true),
        if (_url || !ftp)
          MarkerAnalysisMenuItem(identity: widget.item.identity),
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
        if (!_url && !ftp)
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
        if (_url)
          MenuItemButton(
            key: const ValueKey('copy-url-video-link'),
            leadingIcon: const Icon(Icons.link_rounded, size: 16),
            onPressed: busy ? null : () => unawaited(_copy()),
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
      builder: (_, _, _) => menuTarget(widget.child),
    );
  }
}
