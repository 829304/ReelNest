import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart'
    show Brightness, Colors, LinearGradient, Theme;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../api/emby/emby_detail.dart';
import '../../../../domain/media_source.dart';
import '../../../../domain/playback_record.dart';
import '../../../../domain/video_library.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../playback/application/playback_providers.dart';
import '../../../recent/application/ios_recent_providers.dart';
import '../../../sources/application/emby_providers.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/data/artwork_image_pipeline.dart';
import '../../../sources/presentation/emby_detail_extras.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../../sources/presentation/media_server_brand_mark.dart';
import '../../application/ios_detail_providers.dart';
import '../../domain/home_snapshot.dart';
import 'ios_home_widgets.dart';
import 'ios_movie_detail_page.dart';

/// Shown when the media route is opened without a valid in-memory item, for
/// example from an unsupported deep link.
class IosMediaPreviewInvalidPage extends StatelessWidget {
  const IosMediaPreviewInvalidPage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return IosPageScaffold(
      child: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: IosCircleIconButton(
                  key: const ValueKey('ios-detail-back'),
                  icon: CupertinoIcons.chevron_back,
                  semanticLabel: '返回',
                  onPressed: () =>
                      context.canPop() ? context.pop() : context.go('/'),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        CupertinoIcons.exclamationmark_triangle,
                        size: 36,
                        color: p.warning,
                      ),
                      const SizedBox(height: 14),
                      Text('媒体地址无效', style: IosText.title(p)),
                      const SizedBox(height: 8),
                      Text(
                        '请从首页重新选择要查看的内容。',
                        textAlign: TextAlign.center,
                        style: IosText.subhead(p),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS full detail page for remote video items.
///
/// Reuses the shared detail, seasons, episodes and playback-record providers.
/// The play button is staged for the next player batch and shows a pending
/// explanation while still exposing the selected resume target.
class IosMediaDetailPage extends ConsumerStatefulWidget {
  const IosMediaDetailPage({required this.video, super.key});

  final HomeVideo video;

  @override
  ConsumerState<IosMediaDetailPage> createState() => _IosMediaDetailPageState();
}

class _IosMediaDetailPageState extends ConsumerState<IosMediaDetailPage> {
  final ScrollController _scrollController = ScrollController();
  int _detailRefresh = 0;
  String? _selectedSeasonKey;
  String? _selectedEpisodeId;
  bool _scrolledPastHero = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_syncStatusBar);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(iosRecentBrowsingProvider.notifier).record(widget.video);
    });
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_syncStatusBar)
      ..dispose();
    super.dispose();
  }

  void _syncStatusBar() {
    if (!mounted || !_scrollController.hasClients) return;
    final media = MediaQuery.of(context);
    final heroBodyHeight = media.size.width * 9 / 16;
    final passed = _scrollController.position.pixels > heroBodyHeight - 24;
    if (passed != _scrolledPastHero) {
      setState(() => _scrolledPastHero = passed);
    }
  }

  bool _isSeries(IndexedMedia item) =>
      item.isSeries || item.type == 'tvShow' || item.type == 'episode';

  IndexedSeason? _pickSeason(
    List<IndexedSeason> seasons,
    IndexedMedia root,
  ) {
    if (seasons.isEmpty) return null;
    if (_selectedSeasonKey != null) {
      for (final season in seasons) {
        if (season.key == _selectedSeasonKey) return season;
      }
    }
    final original = widget.video.item;
    if (original.type == 'episode' && original.seasonNumber != null) {
      for (final season in seasons) {
        if (season.number == original.seasonNumber) return season;
      }
    }
    return seasons.first;
  }

  IndexedMedia? _pickEpisode(
    List<IndexedMedia> episodes,
    IndexedMedia root,
    IndexedSeason? season,
  ) {
    if (episodes.isEmpty) return null;
    if (_selectedEpisodeId != null) {
      for (final episode in episodes) {
        if (episode.identity.localId == _selectedEpisodeId) return episode;
      }
    }
    final original = widget.video.item;
    if (original.type == 'episode' &&
        original.parentId == root.identity.localId &&
        (season == null || original.seasonNumber == season.number)) {
      for (final episode in episodes) {
        if (episode.identity.localId == original.identity.localId) {
          return episode;
        }
      }
    }
    final playbacks = <String, PlaybackRecord>{
      for (final record in widget.video.entry.episodePlayback)
        record.identity.localId: record,
    };
    IndexedMedia? latest;
    DateTime? latestAt;
    for (final episode in episodes) {
      final record = playbacks[episode.identity.localId];
      final at = record?.lastPlayedAt;
      if (record == null ||
          (record.position <= Duration.zero &&
              !record.watched &&
              at == null)) {
        continue;
      }
      final stamp = at ?? DateTime.fromMillisecondsSinceEpoch(0);
      if (latest == null ||
          (latestAt != null && stamp.isAfter(latestAt)) ||
          latestAt == null) {
        latest = episode;
        latestAt = stamp;
      }
    }
    return latest ?? episodes.first;
  }

  PlaybackRecord _effectiveRecord(
    PlaybackRecord? current,
    PlaybackRecord fallback,
  ) {
    if (current != null &&
        (current.position > Duration.zero ||
            current.duration > Duration.zero ||
            current.watched ||
            current.lastPlayedAt != null)) {
      return current;
    }
    return fallback;
  }

  Future<void> _showPlaybackPending(String targetTitle) async {
    if (!mounted) return;
    await showCupertinoDialog<void>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        key: const ValueKey('ios-detail-play-pending'),
        title: const Text('iOS 播放页即将接入'),
        content: Text('已定位到「$targetTitle」。播放器与手势控制将在下一批实现。'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  void _openStills(
    EmbyDetail detail,
    String title,
    int revision,
    int initialIndex,
  ) {
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        CupertinoPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => _IosStillViewer(
            sourceId: widget.video.source.id,
            itemId: detail.itemId,
            title: title,
            count: detail.backdropCount,
            initialIndex: initialIndex,
            revision: revision,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final p = IosPalette.of(context);
    final rootAsync = ref.watch(iosDetailRootProvider(video));
    final root = rootAsync.value ?? video.item;
    final isSeries = _isSeries(root);
    if (!isSeries) {
      return IosMovieDetailPage(video: video, root: root);
    }
    final detailIdentity = root.identity;
    final detailAsync = video.source.kind.isRemoteVideoSource
        ? ref.watch(
            embyDetailProvider((
              identity: detailIdentity,
              refresh: _detailRefresh,
            )),
          )
        : null;
    final snapshot = detailAsync?.value;
    final detail = snapshot?.detail;
    final revision = math.max(
      snapshot?.fetchedAt.millisecondsSinceEpoch ?? 0,
      video.source.lastScan?.millisecondsSinceEpoch ?? 0,
    );

    final seasonsAsync = isSeries
        ? ref.watch(sourceSeasonsProvider(root.identity))
        : null;
    final seasons = seasonsAsync?.value ?? const <IndexedSeason>[];
    final season = _pickSeason(seasons, root);
    final episodesAsync = isSeries && season != null
        ? ref.watch(
            iosSeasonEpisodesProvider((
              series: root.identity,
              season: season.number,
            )),
          )
        : null;
    final episodes = episodesAsync?.value ?? const <IndexedMedia>[];
    final episode = _pickEpisode(episodes, root, season);

    final target = isSeries ? episode : root;
    final targetId = target?.identity ?? root.identity;
    final recordAsync = ref.watch(playbackRecordProvider(targetId));
    final fallbackRecord = isSeries && episode != null
        ? _episodeFallbackRecord(video, episode.identity)
        : video.entry.record;
    final record = _effectiveRecord(recordAsync.value, fallbackRecord);
    final progress = record.duration.inMilliseconds > 0
        ? record.progress
        : 0.0;
    final hasProgress =
        record.position > Duration.zero ||
        record.duration > Duration.zero ||
        record.watched;
    final playLabel = record.watched
        ? '重新播放'
        : progress > .02 && record.position > Duration.zero
        ? '继续播放'
        : '播放';
    final targetTitle = isSeries && episode != null
        ? '${root.title} · ${episode.cardTitle}'
        : root.title;

    final original = video.item;
    final overview =
        (original.overview?.trim().isNotEmpty == true
            ? original.overview!.trim()
            : root.overview?.trim().isNotEmpty == true
            ? root.overview!.trim()
            : detail?.overview?.trim()) ??
        '';
    final genres = detail != null && detail.genres.isNotEmpty
        ? detail.genres
        : root.remote?.genres.isNotEmpty == true
        ? root.remote!.genres
        : video.genres;
    final rating = video.providerRating;
    final meta = [
      if (rating != null && rating > 0) '★ ${rating.toStringAsFixed(1)}',
      if (root.year != null) '${root.year}',
      if (genres.isNotEmpty) genres.take(3).join(' / '),
    ].join('  ·  ');
    final runtime = _formatRuntime(
      detail?.technical.durationMs,
      fallback: record.duration,
    );
    final resolution = _formatResolution(detail?.technical);
    final top = MediaQuery.paddingOf(context).top;
    final heroHeight = (MediaQuery.sizeOf(context).width * 9 / 16) + top + 72;
    final placeholderVideo = HomeVideo(
      source: video.source,
      entry: VideoLibraryEntry(
        item: root,
        record: video.entry.record,
        createdAt: video.entry.createdAt,
      ),
    );
    final title = root.title;

    final lightIcons =
        !_scrolledPastHero || Theme.of(context).brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: lightIcons
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: IosPageScaffold(
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomScrollView(
              controller: _scrollController,
              key: const PageStorageKey<String>('ios-detail-scroll'),
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: heroHeight,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LocalMediaArtwork(
                          source: video.source,
                          item: root,
                          backdrop: true,
                          minimumDecodeWidth: homeBackdropDecodeWidth,
                          placeholder: IosHomeArtworkPlaceholder(
                            video: placeholderVideo,
                            landscape: true,
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, .32, .62, 1],
                              colors: [
                                Colors.black.withValues(alpha: .48),
                                Colors.black.withValues(alpha: .06),
                                Colors.black.withValues(alpha: .22),
                                p.background,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 2, 20, 0),
                  sliver: SliverList.list(
                    children: [
                      Text(
                        title,
                        style: IosText.largeTitle(p).copyWith(fontSize: 29),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(meta, style: IosText.subhead(p)),
                      ],
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          MediaServerBrandMark(
                            kind: video.source.kind,
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              video.source.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: IosText.footnote(p),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 7,
                        runSpacing: 7,
                        children: [
                          if (detail?.contentRating != null)
                            _IosInfoChip(label: detail!.contentRating!),
                          if (runtime != null) _IosInfoChip(label: runtime),
                          if (resolution != null)
                            _IosInfoChip(label: resolution),
                          if (detail?.technical.videoCodec != null)
                            _IosInfoChip(
                              label: detail!.technical.videoCodec!.toUpperCase(),
                            ),
                          if (detail?.countries.isNotEmpty == true)
                            _IosInfoChip(
                              label: detail!.countries.first,
                            ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: IosPrimaryButton(
                          key: const ValueKey('ios-detail-play'),
                          label: playLabel,
                          icon: CupertinoIcons.play_fill,
                          onPressed: () => _showPlaybackPending(targetTitle),
                        ),
                      ),
                      if (hasProgress) ...[
                        const SizedBox(height: 12),
                        _IosProgressCard(
                          record: record,
                          prefix: isSeries && episode != null
                              ? episode.episodeLabel
                              : null,
                        ),
                      ],
                      if (detailAsync?.hasError == true && snapshot == null) ...[
                        const SizedBox(height: 14),
                        IosNotice(
                          kind: IosNoticeKind.info,
                          message: '扩展详情暂时无法读取，已显示本机基础信息。',
                          actionLabel: '重试',
                          onAction: () =>
                              setState(() => _detailRefresh++),
                        ),
                      ],
                      if (snapshot?.refreshError != null) ...[
                        const SizedBox(height: 14),
                        IosNotice(message: snapshot!.refreshError!),
                      ],
                      const SizedBox(height: 20),
                      Text('简介', style: IosText.title(p)),
                      const SizedBox(height: 8),
                      Text(
                        overview.isEmpty ? '暂无简介。' : overview,
                        style: IosText.body(
                          p,
                          color: overview.isEmpty ? p.secondaryLabel : null,
                        ),
                      ),
                      const SizedBox(height: 22),
                    ],
                  ),
                ),
                if (isSeries)
                  SliverToBoxAdapter(
                    child: _IosSeriesSection(
                      root: root,
                      season: season,
                      seasons: seasons,
                      seasonsLoading:
                          seasonsAsync?.isLoading == true &&
                          !seasonsAsync!.hasValue,
                      seasonsError: seasonsAsync?.hasError == true,
                      onRetrySeasons: () =>
                          ref.invalidate(sourceSeasonsProvider(root.identity)),
                      onSelectSeason: (value) => setState(() {
                        _selectedSeasonKey = value.key;
                        _selectedEpisodeId = null;
                      }),
                      episodes: episodes,
                      episodesLoading:
                          episodesAsync?.isLoading == true &&
                          !episodesAsync!.hasValue,
                      episodesError: episodesAsync?.hasError == true,
                      onRetryEpisodes: season == null
                          ? null
                          : () => ref.invalidate(
                              iosSeasonEpisodesProvider((
                                series: root.identity,
                                season: season.number,
                              )),
                            ),
                      selectedEpisodeId: episode?.identity.localId,
                      onSelectEpisode: (item) =>
                          setState(() => _selectedEpisodeId = item.identity.localId),
                      source: video.source,
                      fallbackRecords: video.entry.episodePlayback,
                    ),
                  ),
                if (detail != null && detail.backdropCount > 0)
                  SliverToBoxAdapter(
                    child: _IosStillStrip(
                      sourceId: video.source.id,
                      itemId: detail.itemId,
                      count: detail.backdropCount,
                      revision: revision,
                      onOpen: (index) =>
                          _openStills(detail, title, revision, index),
                    ),
                  ),
                if (detail != null && detail.cast.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _IosCastStrip(people: detail.cast),
                  ),
                SliverToBoxAdapter(
                  child: SizedBox(height: iosBottomContentPadding(context) + 16),
                ),
              ],
            ),
            Positioned(
              top: top + 8,
              left: 14,
              child: IosGlassIconButton(
                key: const ValueKey('ios-detail-back'),
                icon: CupertinoIcons.chevron_back,
                semanticLabel: '返回',
                onPressed: () =>
                    context.canPop() ? context.pop() : context.go('/'),
                foregroundColor: Colors.white,
                tint: const Color(0x4D000000),
                borderColor: const Color(0x40FFFFFF),
                size: 40,
                iconSize: 20,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

PlaybackRecord _episodeFallbackRecord(
  HomeVideo video,
  MediaIdentity identity,
) {
  for (final record in video.entry.episodePlayback) {
    if (record.identity == identity) return record;
  }
  return PlaybackRecord(identity: identity);
}

String? _formatRuntime(int? ms, {Duration? fallback}) {
  var value = ms ?? 0;
  if (value <= 0 && fallback != null) value = fallback.inMilliseconds;
  if (value <= 0) return null;
  final minutes = (value / 60000).round();
  if (minutes <= 0) return null;
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours == 0) return '$minutes 分钟';
  return rest == 0 ? '$hours 小时' : '$hours 小时 $rest 分钟';
}

String? _formatResolution(EmbyTechnicalInfo? technical) {
  final width = technical?.width;
  final height = technical?.height;
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  final short = math.min(width, height);
  final long = math.max(width, height);
  return long >= 3800 ? '4K' : '${short}p';
}

String _clock(Duration value) {
  final total = value.inSeconds.clamp(0, 359999);
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

class _IosInfoChip extends StatelessWidget {
  const _IosInfoChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: p.fill,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: IosText.caption(p).copyWith(color: p.secondaryLabel),
      ),
    );
  }
}

class _IosProgressCard extends StatelessWidget {
  const _IosProgressCard({required this.record, this.prefix});

  final PlaybackRecord record;
  final String? prefix;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final progress = record.watched
        ? 1.0
        : record.duration.inMilliseconds > 0
        ? record.progress
        : 0.0;
    final status = record.watched
        ? '已看完'
        : record.position > Duration.zero
        ? '已观看 ${_clock(record.position)} / ${record.duration > Duration.zero ? _clock(record.duration) : '--:--'}'
        : record.duration > Duration.zero
        ? '尚未开始 · ${_clock(record.duration)}'
        : '尚未开始';
    return IosCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (prefix != null) ...[
                Text(
                  prefix!,
                  style: IosText.footnote(p).copyWith(
                    color: p.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Text(
                  status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.footnote(p),
                ),
              ),
              if (progress > 0)
                Text(
                  '${(progress * 100).round()}%',
                  style: IosText.footnote(
                    p,
                    color: p.accent,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
            ],
          ),
          const SizedBox(height: 9),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 5,
              child: DecoratedBox(
                decoration: BoxDecoration(color: p.fill),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: progress.clamp(0, 1),
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: p.accent),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IosSeriesSection extends StatelessWidget {
  const _IosSeriesSection({
    required this.root,
    required this.season,
    required this.seasons,
    required this.seasonsLoading,
    required this.seasonsError,
    required this.onRetrySeasons,
    required this.onSelectSeason,
    required this.episodes,
    required this.episodesLoading,
    required this.episodesError,
    required this.onRetryEpisodes,
    required this.selectedEpisodeId,
    required this.onSelectEpisode,
    required this.source,
    required this.fallbackRecords,
  });

  final IndexedMedia root;
  final IndexedSeason? season;
  final List<IndexedSeason> seasons;
  final bool seasonsLoading, seasonsError;
  final VoidCallback onRetrySeasons;
  final ValueChanged<IndexedSeason> onSelectSeason;
  final List<IndexedMedia> episodes;
  final bool episodesLoading, episodesError;
  final VoidCallback? onRetryEpisodes;
  final String? selectedEpisodeId;
  final ValueChanged<IndexedMedia> onSelectEpisode;
  final MediaSource source;
  final List<PlaybackRecord> fallbackRecords;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    if (seasonsLoading) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Row(
          children: [
            const CupertinoActivityIndicator(radius: 9),
            const SizedBox(width: 10),
            Text('正在读取剧集…', style: IosText.footnote(p)),
          ],
        ),
      );
    }
    if (seasonsError) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: IosNotice(
          kind: IosNoticeKind.error,
          message: '剧集列表读取失败。',
          actionLabel: '重试',
          onAction: onRetrySeasons,
        ),
      );
    }
    if (seasons.isEmpty || season == null) {
      return const SizedBox.shrink();
    }
    final total = seasons.fold<int>(0, (sum, item) => sum + item.episodeCount);
    final grouped = seasons.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('剧集', style: IosText.title(p)),
                ),
              ),
              Text('$total 集', style: IosText.footnote(p)),
            ],
          ),
        ),
        if (grouped)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Row(
              children: [
                for (var i = 0; i < seasons.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _IosSeasonChip(
                    key: ValueKey('ios-detail-season-${seasons[i].key}'),
                    season: seasons[i],
                    selected: seasons[i].key == season!.key,
                    onTap: () => onSelectSeason(seasons[i]),
                  ),
                ],
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: episodesError
              ? IosNotice(
                  kind: IosNoticeKind.error,
                  message: '本季剧集读取失败。',
                  actionLabel: onRetryEpisodes == null ? null : '重试',
                  onAction: onRetryEpisodes,
                )
              : episodesLoading && episodes.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Row(
                    children: [
                      const CupertinoActivityIndicator(radius: 9),
                      const SizedBox(width: 10),
                      Text('正在读取本季剧集…', style: IosText.footnote(p)),
                    ],
                  ),
                )
              : episodes.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text('本季暂无剧集。', style: IosText.subhead(p)),
                )
              : Column(
                  children: [
                    for (final item in episodes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 9),
                        child: _IosEpisodeRow(
                          key: ValueKey(
                            'ios-detail-episode-${season!.key}-${item.identity.localId}',
                          ),
                          source: source,
                          item: item,
                          selected: item.identity.localId == selectedEpisodeId,
                          fallbackRecord: _fallbackFor(item.identity),
                          onTap: () => onSelectEpisode(item),
                        ),
                      ),
                  ],
                ),
        ),
        const SizedBox(height: 14),
      ],
    );
  }

  PlaybackRecord _fallbackFor(MediaIdentity identity) {
    for (final record in fallbackRecords) {
      if (record.identity == identity) return record;
    }
    return PlaybackRecord(identity: identity);
  }
}

class _IosSeasonChip extends StatelessWidget {
  const _IosSeasonChip({
    super.key,
    required this.season,
    required this.selected,
    required this.onTap,
  });

  final IndexedSeason season;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: '${season.title}，${season.episodeCount} 集',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? p.accentSoft : p.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected
                  ? p.accent.withValues(alpha: .5)
                  : p.separator.withValues(alpha: .7),
              width: .7,
            ),
          ),
          child: Text(
            season.title,
            style: IosText.footnote(p).copyWith(
              color: selected ? p.accent : p.secondaryLabel,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _IosEpisodeRow extends ConsumerWidget {
  const _IosEpisodeRow({
    super.key,
    required this.source,
    required this.item,
    required this.selected,
    required this.fallbackRecord,
    required this.onTap,
  });

  final MediaSource source;
  final IndexedMedia item;
  final bool selected;
  final PlaybackRecord fallbackRecord;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = IosPalette.of(context);
    final recordAsync = ref.watch(playbackRecordProvider(item.identity));
    final current = recordAsync.value;
    final record =
        current != null &&
            (current.position > Duration.zero ||
                current.duration > Duration.zero ||
                current.watched ||
                current.lastPlayedAt != null)
        ? current
        : fallbackRecord;
    final watched = record.watched;
    final progress = watched
        ? 1.0
        : record.duration.inMilliseconds > 0
        ? record.progress
        : 0.0;
    final inProgress = !watched && record.position > Duration.zero;
    final placeholder = IosHomeArtworkPlaceholder(
      video: HomeVideo(
        source: source,
        entry: VideoLibraryEntry(
          item: item,
          record: record,
          createdAt: DateTime(2000),
        ),
      ),
      landscape: true,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '${item.episodeLabel} ${item.title}${watched ? '，已看完' : inProgress ? '，看到 ${(progress * 100).round()}%' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: selected ? p.accentSoft.withValues(alpha: .72) : p.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? p.accent.withValues(alpha: .55)
                  : p.separator.withValues(alpha: .55),
              width: selected ? 1 : .6,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 112,
                  height: 63,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LocalMediaArtwork(
                        source: source,
                        item: item,
                        minimumDecodeWidth: 224,
                        placeholder: placeholder,
                      ),
                      if (progress > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: SizedBox(
                            height: 3,
                            child: ColoredBox(
                              color: Colors.black.withValues(alpha: .35),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FractionallySizedBox(
                                  widthFactor: progress.clamp(0, 1),
                                  child: ColoredBox(color: p.accent),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.episodeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: IosText.caption(p).copyWith(
                              color: selected ? p.accent : p.secondaryLabel,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (watched)
                          Icon(
                            CupertinoIcons.check_mark_circled_solid,
                            size: 16,
                            color: p.success,
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosText.headline(p).copyWith(fontSize: 15),
                    ),
                    if (item.overview?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.overview!.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.caption(p),
                      ),
                    ],
                    if (inProgress) ...[
                      const SizedBox(height: 4),
                      Text(
                        '看到 ${(progress * 100).round()}%',
                        style: IosText.caption(p).copyWith(color: p.accent),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosStillStrip extends StatelessWidget {
  const _IosStillStrip({
    required this.sourceId,
    required this.itemId,
    required this.count,
    required this.revision,
    required this.onOpen,
  });

  final String sourceId, itemId;
  final int count, revision;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text('剧照', style: IosText.title(p)),
                ),
              ),
              Text('$count 张', style: IosText.footnote(p)),
            ],
          ),
        ),
        SizedBox(
          height: 118,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: count,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, index) => Semantics(
              button: true,
              label: '剧照 ${index + 1}',
              child: GestureDetector(
                key: ValueKey('ios-detail-still-$index'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onOpen(index),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13),
                  child: SizedBox(
                    width: 204,
                    height: 115,
                    child: EmbyDetailImage(
                      sourceId: sourceId,
                      itemId: itemId,
                      backdrop: true,
                      index: index,
                      width: 480,
                      revision: revision,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 22),
      ],
    );
  }
}

class _IosStillViewer extends StatefulWidget {
  const _IosStillViewer({
    required this.sourceId,
    required this.itemId,
    required this.title,
    required this.count,
    required this.initialIndex,
    required this.revision,
  });

  final String sourceId, itemId, title;
  final int count, initialIndex, revision;

  @override
  State<_IosStillViewer> createState() => _IosStillViewerState();
}

class _IosStillViewerState extends State<_IosStillViewer> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex.clamp(0, math.max(0, widget.count - 1));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        key: const ValueKey('ios-detail-still-viewer'),
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.count,
              onPageChanged: (value) => setState(() => _index = value),
              itemBuilder: (_, index) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 96),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: EmbyDetailImage(
                      sourceId: widget.sourceId,
                      itemId: widget.itemId,
                      backdrop: true,
                      index: index,
                      width: 1280,
                      revision: widget.revision,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.paddingOf(context).top + 8,
              left: 14,
              right: 16,
              child: Row(
                children: [
                  IosGlassIconButton(
                    key: const ValueKey('ios-still-viewer-close'),
                    icon: CupertinoIcons.xmark,
                    semanticLabel: '关闭剧照',
                    onPressed: () => Navigator.of(context).pop(),
                    foregroundColor: Colors.white,
                    tint: const Color(0x73000000),
                    borderColor: const Color(0x40FFFFFF),
                    size: 40,
                    iconSize: 17,
                  ),
                  const Spacer(),
                  Text(
                    '${_index + 1} / ${widget.count}',
                    style: IosText.callout(
                      IosPalette.of(context),
                    ).copyWith(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
            Positioned(
              left: 24,
              right: 24,
              bottom: MediaQuery.paddingOf(context).bottom + 22,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosText.callout(
                      IosPalette.of(context),
                    ).copyWith(color: Colors.white),
                  ),
                  if (widget.count > 1) ...[
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < widget.count; i++)
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == _index
                                  ? Colors.white
                                  : Colors.white.withValues(alpha: .35),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IosCastStrip extends StatelessWidget {
  const _IosCastStrip({required this.people});

  final List<EmbyPerson> people;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          child: Semantics(
            header: true,
            child: Text('演员', style: IosText.title(p)),
          ),
        ),
        SizedBox(
          height: 58,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: people.length,
            separatorBuilder: (_, _) => const SizedBox(width: 9),
            itemBuilder: (_, index) {
              final person = people[index];
              return Container(
                constraints: const BoxConstraints(minWidth: 104, maxWidth: 168),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: p.separator.withValues(alpha: .55),
                    width: .6,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      person.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosText.footnote(p).copyWith(
                        color: p.label,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (person.role.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        person.role,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.caption(p),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 22),
      ],
    );
  }
}
