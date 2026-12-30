import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../../ui/theme/design_tokens.dart';
import '../../../domain/media_source.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/library_state_panel.dart';
import '../../../ui/widgets/app_focus_frame.dart';
import '../../../ui/widgets/pointer_inspect_tilt.dart';
import '../../../ui/widgets/source_icons.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../metadata/application/metadata_history_providers.dart';
import '../../metadata/application/tmdb_providers.dart';
import '../../metadata/domain/tmdb_models.dart';
import '../../metadata/presentation/metadata_history_sheet.dart';
import '../../metadata/presentation/tmdb_movie_detail_extras.dart';
import '../../metadata/presentation/tmdb_movie_search_dialog.dart';
import '../../playback/application/playback_providers.dart';
import '../../playback/application/external_playback_service.dart';
import '../../playback/presentation/quick_preview_dialog.dart';
import '../../playback/presentation/video_player_page.dart'
    show formatVideoTime;
import '../application/source_providers.dart';
import '../../vault/presentation/vault_page.dart';
import '../data/artwork_image_pipeline.dart';
import 'local_media_artwork.dart';
import 'emby_media_actions.dart';
import 'emby_video_context_menu.dart';
import 'external_playback_actions.dart';
import 'marker_analysis_menu.dart';
import 'url_video_cache_actions.dart';
import '../../../api/emby/emby_detail.dart';
import '../application/emby_providers.dart';
import 'emby_detail_extras.dart';
import 'emby_cache_actions.dart';
import '../../library/presentation/local_video_actions.dart';

/// Local-data counterpart of DetailView.swift / EpisodeListView.swift.
/// Playback delegates to the independent window; extras and native material
/// remain separate ports.
class LocalMediaDetailPage extends ConsumerStatefulWidget {
  const LocalMediaDetailPage({
    required this.identity,
    this.seriesTarget,
    this.manualCollectionId,
    super.key,
  });
  final MediaIdentity identity;
  final Future<MediaIdentity> Function()? seriesTarget;
  final String? manualCollectionId;
  @override
  ConsumerState<LocalMediaDetailPage> createState() =>
      _LocalMediaDetailPageState();
}

class _LocalMediaDetailPageState extends ConsumerState<LocalMediaDetailPage> {
  final _episodeScroll = ScrollController();
  @override
  void dispose() {
    _episodeScroll.dispose();
    super.dispose();
  }

  void _pageEpisodes(int direction) {
    if (!_episodeScroll.hasClients) return;
    final p = _episodeScroll.position;
    final target = (p.pixels + p.viewportDimension * direction * .9).clamp(
      0.0,
      p.maxScrollExtent,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _episodeScroll.jumpTo(target);
    } else {
      _episodeScroll.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  String? _season;
  IndexedMedia? _episode;
  String? _version;
  MediaIdentity? get _selectedEpisodeIdentity => _episode?.identity;
  int _detailRefresh = 0;

  Widget _inset(Widget child, {double top = 8, double bottom = 8}) =>
      SliverToBoxAdapter(
        key: child.key == null ? null : ValueKey(('detail-inset', child.key)),
        child: LayoutBuilder(
          builder: (_, box) {
            final inset = DesignTokens.contentInset(box.maxWidth);
            return Padding(
              padding: EdgeInsets.fromLTRB(inset, top, inset, bottom),
              child: child,
            );
          },
        ),
      );

  @override
  void didUpdateWidget(LocalMediaDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity) {
      _season = null;
      _episode = null;
      _version = null;
      _detailRefresh = 0;
    }
  }

  void _back() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/sources/${Uri.encodeComponent(widget.identity.sourceId)}');
    }
  }

  Future<void> _previewCurrent() async {
    try {
      final current = _selectedEpisodeIdentity == null
          ? ref.read(sourceMediaDetailProvider(widget.identity)).asData?.value
          : await ref
                .read(sourceRepositoryProvider)
                .media(_selectedEpisodeIdentity!);
      if (current != null && mounted) {
        await openQuickPreview(context, ref, current, version: _version);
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

  @override
  Widget build(BuildContext context) {
    final private = ref.watch(vaultMediaClassProvider(widget.identity));
    if (private.value == true && !vaultRouteVisible(context, ref)) {
      return const VaultReturnPanel();
    }
    final detail = ref.watch(sourceMediaDetailProvider(widget.identity));
    final sources = ref.watch(sidebarSourcesProvider);
    final source = sources.value
        ?.where((s) => s.id == widget.identity.sourceId)
        .firstOrNull;
    final palette = SourceSheetPalette.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _back,
        const SingleActivator(LogicalKeyboardKey.space): () =>
            _previewCurrent(),
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: palette.page,
          child: CustomScrollView(
            slivers: [
              _inset(
                _DetailPageHeader(
                  key: const ValueKey('media-detail-header'),
                  title: source?.name ?? '媒体库',
                  remote: source?.kind.isRemoteVideoSource == true,
                  onBack: _back,
                  palette: palette,
                ),
                top: 6,
              ),
              if (sources.hasError && source == null)
                _inset(
                  LibraryStatusPanel(
                    minHeight: 250,
                    kind: AppFeedbackKind.error,
                    palette: palette,
                    icon: Icons.cloud_off_rounded,
                    title: sourceErrorMessage(sources.error!),
                    message: '媒体源状态读取失败，现有媒体数据不会被删除。',
                  ),
                )
              else if (!sources.isLoading && sources.hasValue && source == null)
                _inset(
                  LibraryStatusPanel(
                    minHeight: 250,
                    kind: AppFeedbackKind.error,
                    palette: palette,
                    icon: Icons.folder_off_outlined,
                    title: '此媒体源已移除。',
                    message: '可以返回媒体库，选择其他仍然可用的内容。',
                  ),
                )
              else
                ...detail.when(
                  skipLoadingOnReload: true,
                  loading: () => [
                    _inset(
                      _DetailLoadingCard(
                        key: const ValueKey('media-detail-loading'),
                        palette: palette,
                      ),
                    ),
                  ],
                  error: (error, stack) => [
                    _inset(
                      LibraryStatusPanel(
                        minHeight: 250,
                        kind: AppFeedbackKind.error,
                        palette: palette,
                        icon: Icons.error_outline_rounded,
                        title: sourceErrorMessage(error),
                        message: '详情读取失败，可以返回媒体库或重新尝试。',
                        actionLabel: '重试',
                        onAction: () => ref.invalidate(
                          sourceMediaDetailProvider(widget.identity),
                        ),
                      ),
                    ),
                  ],
                  data: (item) {
                    if (source == null) {
                      return [
                        _inset(
                          _DetailLoadingCard(
                            key: const ValueKey('media-detail-loading'),
                            palette: palette,
                          ),
                        ),
                      ];
                    }
                    final extras = source.kind.isRemoteVideoSource
                        ? ref.watch(
                            embyDetailProvider((
                              identity: item.identity,
                              refresh: _detailRefresh,
                            )),
                          )
                        : null;
                    final isLocalMovie =
                        source.kind.isDirectorySource &&
                        item.type == 'movie' &&
                        !item.isSeries &&
                        item.parentId == null;
                    final isLocalSeries =
                        source.kind.isDirectorySource &&
                        item.isSeries &&
                        item.parentId == null;
                    final tmdbKind = isLocalMovie
                        ? TmdbMediaKind.movie
                        : isLocalSeries &&
                              const {'tvShow', 'anime'}.contains(item.type)
                        ? TmdbMediaKind.tv
                        : null;
                    final localTmdb = isLocalMovie
                        ? ref.watch(tmdbMovieMetadataProvider(item.identity))
                        : isLocalSeries
                        ? ref.watch(tmdbSeriesMetadataProvider(item.identity))
                        : null;
                    final tmdbValue = localTmdb?.value;
                    final detailSupplementKey =
                        tmdbKind != null &&
                            source.options.includeInMetadataFetch &&
                            tmdbValue != null
                        ? (
                            identity: item.identity,
                            kind: tmdbKind,
                            tmdbId: tmdbValue.candidate.id,
                          )
                        : null;
                    final detailSupplement = detailSupplementKey == null
                        ? null
                        : ref.watch(
                            tmdbDetailSupplementProvider(detailSupplementKey),
                          );
                    final currentDetailGaps =
                        tmdbValue?.detailGaps ?? const <String>[];
                    final reportedDetailGaps =
                        detailSupplement?.asData?.value ?? const <String>[];
                    final visibleDetailGaps = reportedDetailGaps
                        .where(currentDetailGaps.contains)
                        .toList(growable: false);
                    final playable = _episode ?? item;
                    final detail = extras?.value?.detail;
                    final resourceDetail =
                        _episode != null && source.kind.isRemoteVideoSource
                        ? ref
                              .watch(
                                embyDetailProvider((
                                  identity: playable.identity,
                                  refresh: _detailRefresh,
                                )),
                              )
                              .value
                              ?.detail
                        : item.isSeries
                        ? null
                        : detail;
                    final versions =
                        resourceDetail?.versions ??
                        const <String, EmbyTechnicalInfo>{};
                    final version = versions.containsKey(_version)
                        ? _version
                        : null;
                    final technical =
                        versions[version] ?? resourceDetail?.technical;
                    return [
                      SliverToBoxAdapter(
                        child: _DetailHero(
                          playable: playable,
                          version: version,
                          technical: technical,
                          source: source,
                          seriesTarget: widget.seriesTarget,
                          item: item,
                          detail: extras?.asData?.value.detail,
                          tmdb: tmdbValue,
                          // Reading metadata is not an artwork invalidation.
                          // Explicit refresh still fetches a new generation.
                          artworkRevision: _detailRefresh == 0
                              ? null
                              : extras
                                    ?.asData
                                    ?.value
                                    .fetchedAt
                                    .millisecondsSinceEpoch,
                          manualCollectionId: widget.manualCollectionId,
                        ),
                      ),
                      if (item.isSeries) ..._series(source, item),
                      if (item.type != 'music' &&
                          (!item.isSeries || _episode != null))
                        _inset(
                          _MediaFacts(
                            source: source,
                            item: playable,
                            technical: technical,
                            versions: versions,
                            onRefresh: source.kind.isRemoteVideoSource
                                ? () => setState(() => _detailRefresh++)
                                : null,
                            version: version,
                            onChange: (value) =>
                                setState(() => _version = value),
                          ),
                        ),
                      if (extras != null)
                        _inset(
                          extras.when(
                            loading: () => AppInlineNotice(
                              kind: AppFeedbackKind.information,
                              icon: Icons.auto_awesome_motion_outlined,
                              message: '正在整理演职人员、艺术照和相关作品…',
                              loading: true,
                            ),
                            error: (_, _) => AppInlineNotice(
                              kind: AppFeedbackKind.error,
                              icon: Icons.cloud_off_rounded,
                              message:
                                  '${source.kind.label} 详情读取失败，基础信息和播放仍可使用。',
                              actionLabel: '重试',
                              onAction: () => setState(() => _detailRefresh++),
                            ),
                            data: (snapshot) => EmbyDetailExtras(
                              key: ValueKey(item.identity),
                              source: source,
                              item: item,
                              snapshot: snapshot,
                              onRefresh: () => setState(() => _detailRefresh++),
                            ),
                          ),
                        ),
                      if (localTmdb?.hasError == true && tmdbValue == null)
                        _inset(
                          AppInlineNotice(
                            kind: AppFeedbackKind.error,
                            icon: Icons.error_outline_rounded,
                            message: localTmdb!.error is SourceFailure
                                ? (localTmdb.error! as SourceFailure).message
                                : isLocalSeries
                                ? '本地剧集资料读取失败，请重新匹配。'
                                : '本地电影资料读取失败，请重新匹配。',
                            actionLabel: '重试',
                            onAction: () {
                              if (isLocalSeries) {
                                ref.invalidate(
                                  tmdbSeriesMetadataProvider(item.identity),
                                );
                              } else {
                                ref.invalidate(
                                  tmdbMovieMetadataProvider(item.identity),
                                );
                              }
                            },
                          ),
                        ),
                      if (detailSupplement != null &&
                          detailSupplement.isLoading &&
                          currentDetailGaps.isNotEmpty &&
                          tmdbValue?.detailChecked != true)
                        _inset(
                          AppInlineNotice(
                            key: const ValueKey(
                              'tmdb-detail-supplement-loading',
                            ),
                            kind: AppFeedbackKind.information,
                            icon: Icons.auto_awesome_motion_outlined,
                            message: '正在补齐人物、艺术照和相关作品…',
                            loading: true,
                          ),
                        ),
                      if (detailSupplement?.hasError == true &&
                          currentDetailGaps.isNotEmpty)
                        _inset(
                          AppInlineNotice(
                            key: const ValueKey('tmdb-detail-supplement-error'),
                            kind: AppFeedbackKind.error,
                            icon: Icons.cloud_off_rounded,
                            message: '影视详情资料补充失败，已缓存的详情仍可使用。',
                            actionLabel: '重试',
                            onAction: () => ref.invalidate(
                              tmdbDetailSupplementProvider(
                                detailSupplementKey!,
                              ),
                            ),
                          ),
                        ),
                      if (visibleDetailGaps.isNotEmpty)
                        _inset(
                          AppInlineNotice(
                            key: const ValueKey(
                              'tmdb-detail-supplement-missing',
                            ),
                            kind: AppFeedbackKind.information,
                            icon: Icons.info_outline_rounded,
                            message:
                                'TMDB 暂无相应资料：${visibleDetailGaps.join('、')}。已缓存的其他详情仍可使用。',
                          ),
                        ),
                      if (tmdbValue case final tmdb?)
                        _inset(
                          TmdbDetailExtras(
                            key: ValueKey((item.identity, tmdb.candidate.id)),
                            metadata: tmdb,
                          ),
                        ),
                      if (!item.isSeries)
                        _inset(
                          source.kind.isFileSource
                              ? _LocalFileStatus(source: source, item: item)
                              : _RemoteFileStatus(
                                  source: source,
                                  item: item,
                                  technical: technical,
                                  version: version,
                                ),
                          top: 12,
                          bottom: 28,
                        ),
                    ];
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _series(MediaSource source, IndexedMedia item) {
    final foreground =
        source.kind.isRemoteVideoSource && source.lastScan == null
        ? ref.watch(embySeriesEpisodesProvider(item.identity))
        : null;
    final result = ref.watch(sourceSeasonsProvider(item.identity));
    return result.when(
      skipLoadingOnReload: true,
      loading: () => [
        _inset(
          AppInlineNotice(
            kind: AppFeedbackKind.information,
            icon: Icons.list_rounded,
            message: '正在读取剧集…',
            loading: true,
          ),
        ),
      ],
      error: (error, stack) => [
        _inset(
          AppInlineNotice(
            kind: AppFeedbackKind.error,
            icon: Icons.error_outline_rounded,
            message: sourceErrorMessage(error),
            actionLabel: '重试',
            onAction: () =>
                ref.invalidate(sourceSeasonsProvider(item.identity)),
          ),
        ),
      ],
      data: (seasons) {
        final count = seasons.fold<int>(0, (n, s) => n + s.episodeCount);
        final season =
            seasons.where((s) => s.key == _season).firstOrNull ??
            seasons.firstOrNull;
        final scale = MediaQuery.textScalerOf(context);
        final cardWidth = (MediaQuery.sizeOf(context).width * .19).clamp(
          220.0,
          310.0,
        );
        return [
          if (foreground?.isLoading == true)
            _inset(
              AppInlineNotice(
                kind: AppFeedbackKind.information,
                icon: Icons.cloud_sync_outlined,
                message: '正在读取服务端剧集…',
                loading: true,
              ),
            ),
          if (foreground?.hasError == true)
            _inset(
              AppInlineNotice(
                kind: AppFeedbackKind.error,
                icon: Icons.cloud_off_rounded,
                message: '剧集读取失败',
                actionLabel: '重试',
                onAction: () =>
                    ref.invalidate(embySeriesEpisodesProvider(item.identity)),
              ),
            ),
          _inset(
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('剧集', style: Theme.of(context).textTheme.titleLarge),
                Text('$count 集'),
                if (source.kind.isRemoteVideoSource)
                  EmbyBatchWatchedButton(series: item.identity),
              ],
            ),
          ),
          if (season != null) ...[
            _inset(
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (season.episodeCount > 1) ...[
                    IconButton(
                      tooltip: '向前浏览剧集',
                      onPressed: () => _pageEpisodes(-1),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    IconButton(
                      tooltip: '向后浏览剧集',
                      onPressed: () => _pageEpisodes(1),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                  for (final tab in seasons)
                    ChoiceChip(
                      key: ValueKey('media-season-header-${tab.key}'),
                      label: Text(tab.title),
                      selected: season.key == tab.key,
                      showCheckmark: false,
                      onSelected: (_) {
                        if (tab.key != season.key) {
                          setState(() {
                            _season = tab.key;
                            _episode = null;
                            _version = null;
                          });
                        }
                      },
                    ),
                  if (source.kind.isRemoteVideoSource && seasons.length > 1)
                    EmbyBatchWatchedButton(
                      key: ValueKey(season.key),
                      series: item.identity,
                      oneSeason: true,
                      season: season.number,
                    ),
                ],
              ),
            ),
            _inset(
              SizedBox(
                height:
                    cardWidth * 9 / 16 +
                    scale.scale(15) * 1.5 +
                    scale.scale(13) * 1.5 +
                    36,
                child: ListView.builder(
                  key: PageStorageKey((item.identity, season.key)),
                  controller: _episodeScroll,
                  scrollDirection: Axis.horizontal,
                  itemExtent: cardWidth + 16,
                  itemCount: season.episodeCount,
                  itemBuilder: (context, index) => Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: _EpisodeAtIndex(
                      key: ValueKey((item.identity, season.key, index)),
                      source: source,
                      series: item.identity,
                      season: season.number,
                      index: index,
                      selectedId: _episode?.identity.localId,
                      selectedVersion: _version,
                      onSelect: (episode) => setState(() {
                        if (_episode?.identity != episode.identity) {
                          _version = null;
                        }
                        _episode = episode;
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ];
      },
    );
  }
}

class _DetailPageHeader extends StatelessWidget {
  const _DetailPageHeader({
    required this.title,
    required this.remote,
    required this.onBack,
    required this.palette,
    super.key,
  });

  final String title;
  final bool remote;
  final VoidCallback onBack;
  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      TextButton.icon(
        key: const ValueKey('media-detail-back'),
        label: const Text('返回'),
        onPressed: onBack,
        icon: const Icon(Icons.chevron_left_rounded),
      ),
      Icon(
        remote ? Icons.video_library_outlined : Icons.folder_outlined,
        size: 16,
        color: palette.secondary,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Tooltip(
          message: title,
          excludeFromSemantics: true,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: palette.secondary, fontSize: 13),
          ),
        ),
      ),
    ],
  );
}

class _MediaFacts extends StatelessWidget {
  const _MediaFacts({
    required this.source,
    required this.item,
    required this.technical,
    required this.versions,
    required this.onRefresh,
    required this.version,
    required this.onChange,
  });
  final MediaSource source;
  final IndexedMedia item;
  final EmbyTechnicalInfo? technical;
  final Map<String, EmbyTechnicalInfo> versions;
  final VoidCallback? onRefresh;
  final String? version;
  final ValueChanged<String?> onChange;
  @override
  Widget build(BuildContext context) {
    final info = technical;
    final remote = item.remote;
    final selected = version ?? remote?.mediaSourceId;
    final video = info == null ? remote?.videoCodec : info.videoCodec;
    final audio = info == null ? remote?.audioCodec : info.audioCodec;
    String label(String id) {
      final v = versions[id]!;
      return [
        '版本 ${versions.keys.toList().indexOf(id) + 1}',
        ?v.resolution,
        ?v.videoCodec?.toUpperCase(),
        ?v.container?.toUpperCase(),
        if (v.size != null) '${(v.size! / 1048576).round()} MiB',
      ].join(' · ');
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 18,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              item.type == 'episode' ? item.episodeLabel : '影片信息',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (onRefresh != null)
              IconButton(
                tooltip: '刷新媒体详情',
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh_rounded, size: 18),
              ),
            if (versions.length > 1)
              PopupMenuButton<String>(
                key: const ValueKey('detail-version'),
                tooltip: '选择媒体版本',
                initialValue: selected,
                onSelected: (id) =>
                    onChange(id == remote?.mediaSourceId ? null : id),
                itemBuilder: (_) => [
                  for (final id in versions.keys)
                    CheckedPopupMenuItem(
                      value: id,
                      checked: selected == id,
                      child: Text(label(id)),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          versions.containsKey(selected)
                              ? label(selected!)
                              : '媒体版本',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                      const Icon(Icons.expand_more_rounded, size: 18),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 24,
          runSpacing: 8,
          children: [
            Text('媒体来源  ${source.name}'),
            if (video != null) Text('视频  ${video.toUpperCase()}'),
            if (audio != null) Text('音频  ${audio.toUpperCase()}'),
          ],
        ),
        const SizedBox(height: 12),
        const Divider(height: 1),
      ],
    );
  }
}

class _DetailLoadingCard extends StatelessWidget {
  const _DetailLoadingCard({required this.palette, super.key});

  final SourceSheetPalette palette;

  @override
  Widget build(BuildContext context) => AppSkeleton(
    label: '正在加载媒体详情',
    builder: (context, shimmer, _) => Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(DesignTokens.heroRadius),
        border: Border.all(color: palette.border, width: .8),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final poster = AppSkeletonBlock(
            palette: palette,
            shimmer: shimmer,
            radius: 12,
            width: constraints.maxWidth < 620 ? 150 : 210,
            height: constraints.maxWidth < 620 ? 225 : 315,
          );
          final information = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppSkeletonBlock(
                palette: palette,
                shimmer: shimmer,
                radius: 6,
                height: 30,
                widthFactor: .72,
              ),
              const SizedBox(height: 18),
              AppSkeletonBlock(
                palette: palette,
                shimmer: shimmer,
                radius: 12,
                height: 28,
                widthFactor: .58,
              ),
              const SizedBox(height: 20),
              for (final width in [.96, .88, .74]) ...[
                AppSkeletonBlock(
                  palette: palette,
                  shimmer: shimmer,
                  radius: 4,
                  height: 10,
                  widthFactor: width,
                ),
                const SizedBox(height: 9),
              ],
              const SizedBox(height: 18),
              AppSkeletonBlock(
                palette: palette,
                shimmer: shimmer,
                radius: 12,
                height: 34,
                width: 104,
              ),
            ],
          );
          if (constraints.maxWidth < 620) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [poster, const SizedBox(height: 22), information],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              poster,
              const SizedBox(width: 24),
              Expanded(child: information),
            ],
          );
        },
      ),
    ),
  );
}

class _DetailHero extends ConsumerWidget {
  const _DetailHero({
    required this.source,
    required this.playable,
    required this.version,
    required this.technical,
    this.seriesTarget,
    required this.item,
    this.detail,
    this.tmdb,
    this.artworkRevision,
    this.manualCollectionId,
  });
  final MediaSource source;
  final IndexedMedia playable;
  final String? version;
  final EmbyTechnicalInfo? technical;
  final Future<MediaIdentity> Function()? seriesTarget;
  final IndexedMedia item;
  final EmbyDetail? detail;
  final TmdbMetadata? tmdb;
  final int? artworkRevision;
  final String? manualCollectionId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasVideoActions = item.type != 'music' && item.type != 'photo';
    final latest = hasVideoActions
        ? ref.watch(latestMetadataCorrectionProvider(item.identity))
        : null;
    final correction = latest?.isLoading == false
        ? latest?.asData?.value
        : null;
    final palette = SourceSheetPalette.of(context);
    final landscape = item.type == 'episode';
    final remote = item.remote;
    final metadata = <({IconData icon, String label})>[
      (
        icon: Icons.calendar_today_outlined,
        label: item.year?.toString() ?? '未知年份',
      ),
      if ((remote?.rating ?? tmdb?.candidate.rating) case final rating?)
        (icon: Icons.star_rounded, label: rating.toStringAsFixed(1)),
      if ((technical?.durationMs ?? remote?.durationMs) case final duration?)
        (icon: Icons.schedule_rounded, label: '${duration ~/ 60000} 分钟')
      else if (!item.isSeries && tmdb?.runtimeMinutes != null)
        (icon: Icons.schedule_rounded, label: '${tmdb!.runtimeMinutes!} 分钟'),
      if ((technical?.resolution ??
              (version == null ? remote?.resolution : null))
          case final resolution?)
        (icon: Icons.aspect_ratio_rounded, label: resolution),
      if ((detail?.status ?? tmdb?.status) case final status?)
        (icon: Icons.podcasts_rounded, label: status),
      if ((detail?.contentRating ?? tmdb?.contentRating)
          case final contentRating?)
        (icon: Icons.person_outline_rounded, label: contentRating),
      if (tmdb?.numberOfSeasons case final seasons? when seasons > 0)
        (icon: Icons.layers_outlined, label: '$seasons 季'),
      if (tmdb?.numberOfEpisodes case final episodes? when episodes > 0)
        (icon: Icons.format_list_numbered_rounded, label: '$episodes 集'),
    ];
    final titleActions = source.kind.isRemoteVideoSource
        ? EmbyMediaActions(item: item, favoriteOnly: true)
        : source.kind.isFileSource || source.kind == MediaSourceKind.url
        ? LocalVideoActions(identity: item.identity)
        : null;
    final artworkSurface = PointerInspectTilt(
      key: const ValueKey('media-detail-artwork-surface'),
      enabled: item.type != 'music',
      cornerRadius: 12,
      child: AspectRatio(
        aspectRatio: landscape ? 16 / 9 : 2 / 3,
        child: ClipRRect(
          key: const ValueKey('media-detail-artwork-clip'),
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            fit: StackFit.expand,
            children: [
              LocalMediaArtwork(
                source: source,
                item: item,
                fit: BoxFit.cover,
                featured: true,
                revision: artworkRevision,
                minimumDecodeWidth: landscape
                    ? detailBackdropDecodeWidth
                    : posterGridDecodeWidth,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0x1AFFFFFF),
                      Color(0x00000000),
                      Color(0x092C7CE0),
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .34),
                    width: .85,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final artwork = source.kind == MediaSourceKind.url
        ? UrlVideoContextMenu(
            item: item,
            currentCollectionId: manualCollectionId,
            child: artworkSurface,
          )
        : source.kind.isDirectorySource
        ? LocalVideoContextMenu(
            item: item,
            currentCollectionId: manualCollectionId,
            child: artworkSurface,
          )
        : MarkerAnalysisContextMenu(
            identity: item.identity,
            child: artworkSurface,
          );
    final information = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.originalTitle case final original?
            when original.trim().isNotEmpty && original != item.title) ...[
          Text(
            original,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: palette.selectedTint,
              letterSpacing: 2,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          item.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 38,
            height: 1.12,
            letterSpacing: -.6,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: metadata
              .map(
                (entry) => _DetailMetadataChip(
                  icon: entry.icon,
                  label: entry.label,
                  palette: palette,
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 15),
        Text(
          detail?.overview ??
              tmdb?.candidate.overview ??
              item.overview ??
              '暂无简介。',
          maxLines: 6,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.secondary,
            fontSize: 13,
            height: 1.48,
          ),
        ),
        if ((detail?.genres ??
                tmdb?.genres ??
                remote?.genres ??
                const <String>[])
            .isNotEmpty) ...[
          const SizedBox(height: 13),
          Wrap(
            spacing: 8,
            runSpacing: 7,
            children:
                (detail?.genres ??
                        tmdb?.genres ??
                        remote?.genres ??
                        const <String>[])
                    .map(
                      (genre) =>
                          _DetailGenreChip(label: genre, palette: palette),
                    )
                    .toList(),
          ),
        ],
        if (detail?.companies.isNotEmpty == true) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.business_outlined, size: 15, color: palette.secondary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  detail!.companies.take(4).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.secondary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (tmdb?.productionCompanies.isNotEmpty == true) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.business_outlined, size: 15, color: palette.secondary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  tmdb!.productionCompanies.take(4).join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.secondary,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (hasVideoActions) ...[
          const SizedBox(height: 18),
          _DetailActionBar(
            key: const ValueKey('media-detail-actions'),
            palette: palette,
            children: [
              _PlaybackButton(
                item: playable,
                version: version,
                seriesTarget: seriesTarget,
                enabled:
                    source.kind.isDirectorySource ||
                    source.kind.isRemoteVideoSource ||
                    source.kind == MediaSourceKind.url,
              ),
              if (titleActions != null)
                _DetailTitleActions(palette: palette, child: titleActions),
              QuickPreviewButton(
                item: playable,
                version: version,
                enabled:
                    source.kind.isDirectorySource ||
                    source.kind.isRemoteVideoSource ||
                    source.kind == MediaSourceKind.url,
              ),
              if (source.kind.isDirectorySource ||
                  source.kind.isRemoteVideoSource ||
                  source.kind == MediaSourceKind.url)
                ExternalPlaybackButton(item: playable, version: version),
              if (source.kind.isDirectorySource &&
                  item.type == 'movie' &&
                  !item.isSeries &&
                  item.parentId == null)
                TmdbMovieMatchButton(identity: item.identity, title: item.title)
              else if (source.kind.isDirectorySource &&
                  item.isSeries &&
                  item.parentId == null)
                TmdbSeriesMatchButton(
                  identity: item.identity,
                  title: item.title,
                ),
              if (correction != null && correction.canUndo)
                UndoMetadataCorrectionButton(
                  key: ValueKey(correction.id),
                  batch: correction,
                ),
              if (source.kind.isRemoteVideoSource && !item.isSeries)
                EmbyMediaActions(item: item),
              if (source.kind.isRemoteVideoSource)
                EmbyCacheActions(item: item)
              else if (source.kind == MediaSourceKind.url)
                UrlVideoCacheActions(item: item),
            ],
          ),
        ],
      ],
    );
    return KeyedSubtree(
      key: const ValueKey('media-detail-hero'),
      child: Stack(
        children: [
          if (item.backdropPath != null || item.posterPath != null)
            Positioned.fill(
              child: ExcludeSemantics(
                child: LocalMediaArtwork(
                  source: source,
                  item: item,
                  backdrop: true,
                  featured: true,
                  revision: artworkRevision,
                  minimumDecodeWidth: detailBackdropDecodeWidth,
                  placeholder: ColoredBox(color: palette.page),
                ),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    palette.page.withValues(alpha: .97),
                    palette.page.withValues(alpha: palette.dark ? .83 : .9),
                    palette.page.withValues(alpha: palette.dark ? .59 : .74),
                  ],
                  stops: const [0, .57, 1],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    palette.page.withValues(alpha: .3),
                    palette.page.withValues(alpha: .04),
                    palette.page,
                  ],
                  stops: const [0, .55, 1],
                ),
              ),
            ),
          ),
          LayoutBuilder(
            builder: (_, box) {
              final inset = DesignTokens.contentInset(box.maxWidth);
              return Padding(
                padding: EdgeInsets.fromLTRB(inset, 32, inset, 38),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final compact =
                        c.maxWidth < 570 ||
                        MediaQuery.textScalerOf(context).scale(14) > 23;
                    final poster = SizedBox(
                      width: landscape
                          ? (compact ? 238 : 284)
                          : compact
                          ? 132
                          : (c.maxWidth * .22).clamp(154.0, 236.0),
                      child: artwork,
                    );
                    if (compact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          poster,
                          const SizedBox(height: 16),
                          information,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        poster,
                        const SizedBox(width: 28),
                        Expanded(child: information),
                      ],
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DetailTitleActions extends StatelessWidget {
  const _DetailTitleActions({required this.palette, required this.child});

  final SourceSheetPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) => IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: palette.menuText,
        backgroundColor: palette.card,
        minimumSize: const Size(40, 30),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        hoverColor: palette.hoverPill,
        focusColor: palette.selectedTint.withValues(alpha: .10),
        side: BorderSide(color: palette.border, width: .8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    child: child,
  );
}

class _DetailActionBar extends StatelessWidget {
  const _DetailActionBar({
    required this.palette,
    required this.children,
    super.key,
  });

  final SourceSheetPalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0) const SizedBox(width: 10),
          if (index == 0)
            children[index]
          else
            _DetailSecondaryActionSurface(
              palette: palette,
              child: children[index],
            ),
        ],
      ],
    ),
  );
}

class _DetailSecondaryActionSurface extends StatelessWidget {
  const _DetailSecondaryActionSurface({
    required this.palette,
    required this.child,
  });

  final SourceSheetPalette palette;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: palette.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: palette.border, width: .9),
    ),
    clipBehavior: Clip.antiAlias,
    child: TextButtonTheme(
      data: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: palette.menuText,
          minimumSize: const Size(0, 34),
          padding: const EdgeInsets.symmetric(horizontal: 11),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            foregroundColor: palette.menuText,
            minimumSize: const Size(32, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            hoverColor: palette.hoverPill,
          ),
        ),
        child: child,
      ),
    ),
  );
}

class _DetailMetadataChip extends StatelessWidget {
  const _DetailMetadataChip({
    required this.icon,
    required this.label,
    required this.palette,
  });
  final IconData icon;
  final String label;
  final SourceSheetPalette palette;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.control.withValues(alpha: .88),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: palette.border, width: .75),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: palette.secondary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.secondary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _DetailGenreChip extends StatelessWidget {
  const _DetailGenreChip({required this.label, required this.palette});
  final String label;
  final SourceSheetPalette palette;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.selectedTint.withValues(alpha: .11),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(
        color: palette.selectedTint.withValues(alpha: .20),
        width: .7,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          color: palette.selectedTint,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class _EpisodeAtIndex extends ConsumerWidget {
  const _EpisodeAtIndex({
    required this.source,
    required this.series,
    required this.season,
    required this.index,
    required this.selectedId,
    required this.selectedVersion,
    required this.onSelect,
    super.key,
  });
  final MediaSource source;
  final MediaIdentity series;
  final int? season;
  final int index;
  final String? selectedId, selectedVersion;
  final ValueChanged<IndexedMedia> onSelect;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (series: series, season: season, offset: (index ~/ 60) * 60);
    final result = ref.watch(sourceEpisodesProvider(key));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: result.when(
        loading: () => const SizedBox(
          height: 88,
          child: Center(
            child: SizedBox(width: 120, child: LinearProgressIndicator()),
          ),
        ),
        error: (error, stack) => SizedBox(
          height: 88,
          child: TextButton(
            onPressed: () => ref.invalidate(sourceEpisodesProvider(key)),
            child: Text('${sourceErrorMessage(error)} 重试'),
          ),
        ),
        data: (page) {
          final position = index % 60;
          if (position >= page.items.length) return const SizedBox.shrink();
          final item = page.items[position];
          return _EpisodeRow(
            source: source,
            item: item,
            selected: selectedId == item.identity.localId,
            version: selectedId == item.identity.localId
                ? selectedVersion
                : null,
            onSelect: () => onSelect(item),
          );
        },
      ),
    );
  }
}

class _EpisodeRow extends ConsumerWidget {
  const _EpisodeRow({
    required this.source,
    required this.item,
    required this.selected,
    required this.version,
    required this.onSelect,
  });
  final MediaSource source;
  final IndexedMedia item;
  final bool selected;
  final String? version;
  final VoidCallback onSelect;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = SourceSheetPalette.of(context);
    Future<void> play() async {
      if (!source.kind.isDirectorySource && !source.kind.isRemoteVideoSource) {
        return;
      }
      try {
        final launcher = ref.read(playbackLauncherProvider);
        if (version case final id?) {
          await launchVersion(launcher, item.identity, id);
        } else {
          await launcher.open(item.identity);
        }
      } catch (_) {
        if (context.mounted) {
          showAppToast(context, '无法打开播放器，请重试。', kind: AppFeedbackKind.error);
        }
      }
    }

    final record = ref
        .watch(playbackRecordProvider(item.identity))
        .asData
        ?.value;
    final watched = record?.watched == true;
    final progress = record?.progress ?? 0;
    final inProgress = !watched && progress > .015;
    final enabled =
        source.kind.isDirectorySource || source.kind.isRemoteVideoSource;
    final row = AppFocusFrame(
      child: Semantics(
        button: true,
        selected: selected,
        child: Tooltip(
          message: item.overview ?? item.cardTitle,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey(('detail-episode', item.identity)),
              borderRadius: BorderRadius.circular(DesignTokens.posterRadius),
              onTap: onSelect,
              onDoubleTap: enabled
                  ? () {
                      onSelect();
                      play();
                    }
                  : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        DesignTokens.posterRadius,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          LocalMediaArtwork(
                            source: source,
                            item: item,
                            backdrop: true,
                            minimumDecodeWidth: posterGridDecodeWidth,
                          ),
                          if (selected)
                            DecoratedBox(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: palette.selectedTint,
                                  width: DesignTokens.focusWidth,
                                ),
                                borderRadius: BorderRadius.circular(
                                  DesignTokens.posterRadius,
                                ),
                              ),
                            ),
                          if (watched || selected)
                            Positioned(
                              left: 8,
                              top: 8,
                              child: CircleAvatar(
                                radius: 12,
                                backgroundColor: palette.selectedTint,
                                child: Icon(
                                  watched ? Icons.check : Icons.play_arrow,
                                  size: 16,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onPrimary,
                                ),
                              ),
                            ),
                          if (enabled)
                            Align(
                              alignment: Alignment.center,
                              child: IconButton.filled(
                                tooltip: '播放 ${item.episodeLabel}',
                                onPressed: () {
                                  onSelect();
                                  play();
                                },
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black54,
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.play_arrow_rounded),
                              ),
                            ),
                          if (source.kind.isRemoteVideoSource)
                            Positioned(
                              right: 4,
                              top: 4,
                              child: EmbyCacheActions(
                                item: item,
                                compact: true,
                              ),
                            ),
                          if (inProgress)
                            Positioned(
                              left: 8,
                              right: 8,
                              bottom: 8,
                              child: LinearProgressIndicator(
                                value: progress.clamp(0, 1),
                                backgroundColor: Colors.white30,
                                color: palette.selectedTint,
                                minHeight: 3,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: DesignTokens.space),
                  Text(
                    item.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      color: selected ? palette.selectedTint : palette.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (watched)
                        '已看'
                      else if (inProgress)
                        '继续观看 · ${(progress * 100).floor()}%',
                      if (item.remote?.durationMs case final duration?)
                        '${duration ~/ 60000} 分钟',
                      ?item.overview,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.3,
                      color: palette.secondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return source.kind.isRemoteVideoSource
        ? EmbyVideoContextMenu(item: item, child: row)
        : source.kind.isDirectorySource
        ? LocalVideoContextMenu(item: item, child: row)
        : row;
  }
}

class _PlaybackButton extends ConsumerStatefulWidget {
  const _PlaybackButton({
    required this.item,
    required this.version,
    required this.enabled,
    this.seriesTarget,
  });
  final Future<MediaIdentity> Function()? seriesTarget;
  final IndexedMedia item;
  final String? version;
  final bool enabled;
  @override
  ConsumerState<_PlaybackButton> createState() => _PlaybackButtonState();
}

class _PlaybackButtonState extends ConsumerState<_PlaybackButton> {
  bool _opening = false;
  Future<void> _play() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      var identity = widget.item.identity;
      if (widget.item.isSeries) {
        await prepareEmbySeries(ref, [identity]);
        if (!mounted) return;
        final resolve = widget.seriesTarget;
        if (resolve != null) {
          identity = await resolve();
        } else {
          final repository = ref.read(sourceRepositoryProvider);
          final seasons = await repository.seasons(identity);
          if (seasons.isEmpty) throw const SourceFailure('此媒体没有可播放文件。');
          final episodes = await repository.episodes(
            identity,
            seasonNumber: seasons.first.number,
            limit: 1,
          );
          if (episodes.items.isEmpty) throw const SourceFailure('此媒体没有可播放文件。');
          identity = episodes.items.first.identity;
        }
      }
      if (!mounted) return;
      final launcher = ref.read(playbackLauncherProvider);
      if (widget.version case final version?) {
        await launchVersion(launcher, identity, version);
      } else {
        await launcher.open(identity);
      }
    } catch (error) {
      if (mounted) {
        showAppToast(
          context,
          error is SourceFailure ? error.message : '无法打开播放器，请重试。',
          kind: AppFeedbackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.item.isSeries
        ? null
        : ref.watch(playbackRecordProvider(widget.item.identity)).asData?.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SourceSheetButton(
          label: record?.watched == true
              ? '重新播放'
              : (record?.progress ?? 0) > .015
              ? '继续播放'
              : '播放',
          icon: const Icon(Icons.play_arrow, size: 15),
          prominent: true,
          height: 42,
          horizontalPadding: 20,
          onPressed: _opening || !widget.enabled ? null : _play,
        ),
        if (record?.lastPlayedAt != null || record?.watched == true) ...[
          const SizedBox(height: 8),
          Text(
            record!.watched ? '已看' : '观看至 ${formatVideoTime(record.position)}',
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ],
    );
  }
}

class _RemoteFileStatus extends ConsumerWidget {
  const _RemoteFileStatus({
    required this.source,
    required this.item,
    this.technical,
    this.version,
  });
  final MediaSource source;
  final IndexedMedia item;
  final EmbyTechnicalInfo? technical;
  final String? version;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = SourceSheetPalette.of(context);
    final indexed = version == null ? item.remote : null;
    final video = technical?.videoCodec ?? indexed?.videoCodec;
    final audio = technical?.audioCodec ?? indexed?.audioCodec;
    final bitrate = technical?.bitrate ?? indexed?.bitrate;
    final size = technical?.size ?? (version == null ? item.bytes : 0);
    return _fileStatusCard(
      palette,
      icon: Icon(
        source.kind == MediaSourceKind.url
            ? Icons.link_rounded
            : Icons.cloud_outlined,
        size: 17,
        color: palette.selectedTint,
      ),
      label: Text(
        source.kind == MediaSourceKind.url
            ? '网络视频 · ${item.title}'
            : '${source.kind.label} 流媒体 · ${item.title}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      action: SourceSheetButton(
        label: '打开',
        icon: const Icon(Icons.play_arrow_rounded, size: 16),
        height: 32,
        horizontalPadding: 11,
        outlined: true,
        onPressed: () async {
          try {
            final launcher = ref.read(playbackLauncherProvider);
            if (version case final id?) {
              await launchVersion(launcher, item.identity, id);
            } else {
              await launcher.open(item.identity);
            }
          } catch (_) {
            if (context.mounted) {
              showAppToast(
                context,
                '无法打开播放器，请重试。',
                kind: AppFeedbackKind.error,
              );
            }
          }
        },
      ),
      details: video != null || audio != null || bitrate != null || size > 0
          ? Text(
              [
                if (video != null) video.toUpperCase(),
                if (audio != null) audio.toUpperCase(),
                if (bitrate != null)
                  '${(bitrate / 1000000).toStringAsFixed(1)} Mbps',
                if (size > 0) '${(size / 1024 / 1024).toStringAsFixed(1)} MiB',
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: palette.secondary),
            )
          : null,
    );
  }
}

class _LocalFileStatus extends StatefulWidget {
  const _LocalFileStatus({required this.source, required this.item});
  final MediaSource source;
  final IndexedMedia item;
  @override
  State<_LocalFileStatus> createState() => _LocalFileStatusState();
}

class _LocalFileStatusState extends State<_LocalFileStatus> {
  late Future<bool> _exists;
  String get _path => p.joinAll([
    widget.source.location,
    ...p.posix.split(widget.item.filePath!),
  ]);
  @override
  void initState() {
    super.initState();
    _exists = File(_path).exists();
  }

  @override
  void didUpdateWidget(_LocalFileStatus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source.location != widget.source.location ||
        oldWidget.item != widget.item) {
      _exists = File(_path).exists();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return FutureBuilder<bool>(
      future: _exists,
      builder: (context, snapshot) => _fileStatusCard(
        palette,
        icon: Center(
          child: snapshot.connectionState != ConnectionState.done
              ? SizedBox.square(
                  dimension: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: palette.selectedTint,
                  ),
                )
              : SourceLineIcon(
                  snapshot.data == true
                      ? SourceGlyph.checkCircle
                      : SourceGlyph.warning,
                  size: 18,
                  color: snapshot.data == true
                      ? palette.selectedTint
                      : Colors.orange,
                ),
        ),
        label: SelectableText(_path, maxLines: 1),
      ),
    );
  }
}

Widget _fileStatusCard(
  SourceSheetPalette palette, {
  required Widget icon,
  required Widget label,
  Widget? action,
  Widget? details,
}) => Container(
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: palette.card,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: palette.border, width: .8),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        '文件',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 10),
      Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: palette.iconChip,
              borderRadius: BorderRadius.circular(10),
            ),
            child: icon,
          ),
          const SizedBox(width: 10),
          Expanded(child: label),
          ?action,
        ],
      ),
      ?details,
    ],
  ),
);
