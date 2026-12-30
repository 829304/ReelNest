import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart'
    show Brightness, Colors, LinearGradient, Theme;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../api/emby/emby_detail.dart';
import '../../../../api/emby/emby_season.dart';
import '../../../../domain/media_source.dart';
import '../../../../domain/playback_record.dart';
import '../../../../domain/video_library.dart';
import '../../../../platform/external_links.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../library/application/video_preferences_provider.dart';
import '../../../metadata/application/tmdb_providers.dart';
import '../../../playback/application/playback_providers.dart';
import '../../../ratings/application/ratings_providers.dart';
import '../../../ratings/domain/media_rating.dart';
import '../../../sources/application/emby_providers.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../application/ios_detail_artwork_providers.dart';
import '../../application/ios_detail_providers.dart';
import '../../domain/home_snapshot.dart';
import '../../../playback/presentation/ios/ios_player_page.dart';
import 'ios_home_navigation.dart';
import 'ios_detail_links.dart';
import 'ios_detail_rating_sheet.dart';
import 'ios_detail_versions.dart';
import 'ios_home_widgets.dart';
import 'ios_movie_detail_page.dart';
import 'ios_person_page.dart';
import 'ios_rating_row.dart';

String _seasonName(int? number) => number == null
    ? '未分季'
    : number == 0
    ? '特别篇'
    : '第$number季';

String _episodeContextLabel(IndexedMedia episode, IosSeasonEntry? season) {
  final seasonNumber = episode.seasonNumber ?? season?.number;
  final number = episode.episodeNumber;
  if (seasonNumber != null && number != null) {
    return '${_seasonName(seasonNumber)} · 第$number集';
  }
  if (seasonNumber != null) return _seasonName(seasonNumber);
  return episode.title;
}

PlaybackRecord _effectiveEpisodeRecord(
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

PlaybackRecord _fallbackRecordFor(
  List<PlaybackRecord> records,
  MediaIdentity identity,
) {
  for (final record in records) {
    if (record.identity == identity) return record;
  }
  return PlaybackRecord(identity: identity);
}

class IosSeriesDetailPage extends ConsumerStatefulWidget {
  const IosSeriesDetailPage({
    required this.video,
    required this.root,
    this.initialSeasonNumber,
    this.initialEpisodeId,
    super.key,
  });

  final HomeVideo video;
  final IndexedMedia root;
  final int? initialSeasonNumber;
  final String? initialEpisodeId;

  @override
  ConsumerState<IosSeriesDetailPage> createState() =>
      _IosSeriesDetailPageState();
}

class _IosSeriesDetailPageState extends ConsumerState<IosSeriesDetailPage> {
  final ScrollController _scrollController = ScrollController();
  final ScrollController _episodeRailController = ScrollController();
  final GlobalKey _seasonAnchorKey = GlobalKey();
  int _detailRefresh = 0;
  String? _selectedSeasonKey;
  String? _selectedEpisodeId;
  String? _selectedMediaSourceId;
  String? _mediaSourceEpisodeId;
  String? _autoScrolledEpisode;
  bool _expandedOverview = false;
  bool _busy = false;
  ScanCancellation? _batchCancel;
  int _batchProcessed = 0;
  int _batchTotal = 0;
  bool _scrolled = false;
  bool _pastHero = false;
  OverlayEntry? _toastEntry;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _episodeRailController.dispose();
    _toastTimer?.cancel();
    final entry = _toastEntry;
    _toastEntry = null;
    if (entry != null && entry.mounted) entry.remove();
    super.dispose();
  }

  double _heroExtent(MediaQueryData media) =>
      math.min(media.size.width * 1.46, media.size.height * .70);

  void _onScroll() {
    if (!mounted || !_scrollController.hasClients) return;
    final media = MediaQuery.of(context);
    final hero = _heroExtent(media);
    final past =
        _scrollController.position.pixels > hero - media.padding.top - 64;
    final scrolled = _scrollController.position.pixels > 4;
    if (past != _pastHero || scrolled != _scrolled) {
      setState(() {
        _pastHero = past;
        _scrolled = scrolled;
      });
    }
  }

  void _showToast(String message, {bool error = false}) {
    if (!mounted) return;
    _toastTimer?.cancel();
    final previous = _toastEntry;
    if (previous != null && previous.mounted) previous.remove();
    final colors = IosDetailPalette.of(context);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        left: 24,
        right: 24,
        bottom: MediaQuery.paddingOf(context).bottom + 28,
        child: IgnorePointer(
          child: Center(
            child: Container(
              key: const ValueKey('ios-detail-toast'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: error
                    ? const Color(0xE6C43C3C)
                    : colors.dark
                    ? const Color(0xE61B1B1D)
                    : const Color(0xF2FFFFFF),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: error
                      ? const Color(0x33FFFFFF)
                      : colors.border.withValues(alpha: .9),
                  width: .6,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: error ? const Color(0xFFFFFFFF) : colors.label,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _toastEntry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
    _toastTimer = Timer(const Duration(seconds: 2), () {
      if (entry.mounted) entry.remove();
      if (_toastEntry == entry) _toastEntry = null;
    });
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) _showToast(_errorMessage(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runBatchWrite(
    Future<({String message, bool error})> Function(
      ScanCancellation cancellation,
      void Function(int processed, int total) onProgress,
    )
    action,
  ) async {
    if (_busy) return;
    final cancellation = ScanCancellation();
    setState(() {
      _busy = true;
      _batchCancel = cancellation;
      _batchProcessed = 0;
      _batchTotal = 0;
    });
    void onProgress(int processed, int total) {
      if (!mounted || !identical(_batchCancel, cancellation)) return;
      if (processed == _batchProcessed && total == _batchTotal) return;
      setState(() {
        _batchProcessed = processed;
        _batchTotal = total;
      });
    }

    try {
      final result = await action(cancellation, onProgress);
      if (mounted) _showToast(result.message, error: result.error);
    } on ScanCancelled {
      if (mounted) {
        final processed = _batchProcessed;
        final total = _batchTotal;
        _showToast(
          total > 0 ? '已取消批量操作，已写回 $processed / $total 集，本机状态已保存。' : '已取消批量操作。',
        );
      }
    } catch (error) {
      if (mounted) _showToast(_errorMessage(error), error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _batchCancel = null;
          _batchProcessed = 0;
          _batchTotal = 0;
        });
      }
    }
  }

  String _errorMessage(Object error) {
    final message = error.toString();
    return message.startsWith('SourceFailure: ')
        ? message.substring('SourceFailure: '.length)
        : message.startsWith('Exception: ')
        ? message.substring('Exception: '.length)
        : message;
  }

  Future<void> _toggleFavorite(bool favorite) => _runAction(() async {
    await ref
        .read(iosDetailActionsProvider)
        .setFavorite(widget.root.identity, !favorite);
    if (mounted) _showToast(favorite ? '已取消收藏' : '已收藏');
  });

  Future<void> _toggleWatchlist(bool watchlist) => _runAction(() async {
    await ref
        .read(iosDetailActionsProvider)
        .setWatchlist(widget.root.identity, !watchlist);
    if (mounted) _showToast(watchlist ? '已移出想看' : '已加入想看');
  });

  Future<void> _markWatched(IndexedMedia? episode, bool watched) =>
      _runAction(() async {
        final target = episode ?? widget.root;
        final failed = await ref
            .read(iosDetailActionsProvider)
            .markWatched(target.identity, watched);
        if (!mounted) return;
        _showToast(
          failed == 0
              ? (watched ? '已标记为已观看' : '已标记为未观看')
              : '有 $failed 个条目未能写回远程服务器，本机状态已保存，请检查连接后重新操作。',
          error: failed > 0,
        );
      });

  Future<void> _markBatchWatched({
    required bool wholeSeries,
    int? season,
    required bool watched,
  }) => _runBatchWrite((cancellation, onProgress) async {
    final batch = await ref.read(
      iosSeriesBatchWatchedProvider((
        series: widget.root.identity,
        season: wholeSeries ? null : season,
      )).future,
    );
    if (batch.ids.isEmpty) throw const SourceFailure('没有可操作的剧集');
    cancellation.check();
    final failed = await ref.read(iosMarkPlayedBatchProvider)(
      batch.ids,
      watched,
      cancellation: cancellation,
      onProgress: onProgress,
    );
    return (
      message: failed == 0
          ? '已${watched ? '标记' : '取消'} ${batch.ids.length} 集为${watched ? '已观看' : '未观看'}'
          : '有 $failed 集未能写回远程服务器，本机状态已保存，请检查连接后重新操作。',
      error: failed > 0,
    );
  });

  Future<void> _clearBatchHistory({required bool wholeSeries, int? season}) =>
      _runBatchWrite((cancellation, onProgress) async {
        final batch = await ref.read(
          iosSeriesBatchWatchedProvider((
            series: widget.root.identity,
            season: wholeSeries ? null : season,
          )).future,
        );
        if (batch.ids.isEmpty) throw const SourceFailure('没有可操作的剧集');
        cancellation.check();
        final targets = wholeSeries
            ? [widget.root.identity, ...batch.ids]
            : batch.ids;
        final failed = await ref.read(iosClearHistoryBatchProvider)(
          targets,
          cancellation: cancellation,
          onProgress: onProgress,
        );
        return (
          message: failed == 0
              ? '已清除 ${batch.ids.length} 集播放记录'
              : '有 $failed 项未能清除远程播放记录，本机播放记录已清除。',
          error: failed > 0,
        );
      });

  Future<void> _rate(IndexedMedia? episode, double? current) =>
      _runAction(() async {
        final target = episode ?? widget.root;
        final choice = await showIosRatingPicker(
          context: context,
          title: widget.root.title,
          current: current,
        );
        if (choice == null || !mounted) return;
        await ref.read(iosSetRatingProvider)([
          target.identity,
        ], choice.clear ? null : choice.rating);
        if (!mounted) return;
        _showToast(
          choice.clear ? '已清除评级' : '已设为 ${choice.rating!.toStringAsFixed(0)} 星',
        );
      });

  Future<void> _clearHistory(IndexedMedia? episode) => _runAction(() async {
    final target = episode ?? widget.root;
    final failed = await ref.read(iosClearHistoryProvider)([target.identity]);
    if (!mounted) return;
    _showToast(
      failed == 0 ? '已清除播放记录' : '该条目未能清除远程播放记录，本机播放记录已清除。',
      error: failed > 0,
    );
  });

  Future<void> _share(String title, String? episodeContext, String? overview) =>
      _runAction(() async {
        final year = widget.root.year;
        final heading = [
          '$title${year != null ? ' ($year)' : ''}',
          ?episodeContext,
        ].join(' · ');
        final text = [
          heading,
          if (overview != null && overview.trim().isNotEmpty) overview.trim(),
        ].join('\n');
        await ref
            .read(shareTextServiceProvider)
            .share(text: text, subject: taskSubject(title, episodeContext));
        if (mounted) _showToast('已打开分享');
      });

  String taskSubject(String title, String? context) =>
      context == null ? title : '$title · $context';

  void _openPlayer(IosPlaybackRequest request) {
    unawaited(context.push('/player', extra: request));
  }

  String? _resolveMediaSourceId(
    List<EmbyMediaSource> sources,
    IndexedMedia? episode,
  ) {
    if (sources.isEmpty || episode == null) return null;
    if (_mediaSourceEpisodeId == episode.identity.localId &&
        _selectedMediaSourceId != null &&
        sources.any((source) => source.id == _selectedMediaSourceId)) {
      return _selectedMediaSourceId;
    }
    final preferred = episode.remote?.mediaSourceId;
    if (preferred != null && sources.any((source) => source.id == preferred)) {
      return preferred;
    }
    return sources.first.id;
  }

  Future<void> _openLink(Uri uri) async {
    try {
      await ref.read(externalLinkOpenerProvider)(uri);
    } catch (_) {
      if (mounted) _showToast('无法打开浏览器，请重试。', error: true);
    }
  }

  void _openPerson(EmbyPerson person, int revision) {
    unawaited(
      Navigator.of(context, rootNavigator: true).push(
        CupertinoPageRoute<void>(
          builder: (_) => IosPersonPage(
            source: widget.video.source,
            person: person,
            revision: revision,
          ),
        ),
      ),
    );
  }

  Future<void> _openMoreMenu(
    IosDetailPalette colors,
    IndexedMedia? episode,
    String? overview, {
    IosSeasonEntry? season,
    double? userRating,
  }) async {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final action = await showGeneralDialog<IosDetailMenuAction>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭更多菜单',
      barrierColor: const Color(0x26000000),
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, _) => Stack(
        children: [
          Positioned(
            top: MediaQuery.paddingOf(context).top + 58,
            right: 14,
            child: IosDetailMoreMenu(
              colors: colors,
              showSeriesBatch: true,
              hasSeason: season != null,
              userRating: userRating,
              onSelected: (value) => Navigator.of(dialogContext).pop(value),
            ),
          ),
        ],
      ),
      transitionBuilder: (_, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: .92, end: 1).animate(curved),
            alignment: Alignment.topRight,
            child: child,
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    switch (action) {
      case IosDetailMenuAction.watched:
        await _markWatched(episode, true);
      case IosDetailMenuAction.unwatched:
        await _markWatched(episode, false);
      case IosDetailMenuAction.rating:
        await _rate(episode, userRating);
      case IosDetailMenuAction.clearHistory:
        await _clearHistory(episode);
      case IosDetailMenuAction.seasonWatched:
        await _markBatchWatched(
          wholeSeries: false,
          season: season?.number,
          watched: true,
        );
      case IosDetailMenuAction.seasonUnwatched:
        await _markBatchWatched(
          wholeSeries: false,
          season: season?.number,
          watched: false,
        );
      case IosDetailMenuAction.seasonClearHistory:
        await _clearBatchHistory(wholeSeries: false, season: season?.number);
      case IosDetailMenuAction.seriesWatched:
        await _markBatchWatched(wholeSeries: true, watched: true);
      case IosDetailMenuAction.seriesUnwatched:
        await _markBatchWatched(wholeSeries: true, watched: false);
      case IosDetailMenuAction.seriesClearHistory:
        await _clearBatchHistory(wholeSeries: true);
      case IosDetailMenuAction.share:
        await _share(widget.root.title, episode?.episodeLabel, overview);
    }
  }

  Future<void> _openSeasonMenu(
    BuildContext anchorContext,
    IosDetailPalette colors,
    List<IosSeasonEntry> seasons,
    IosSeasonEntry selected,
  ) async {
    final box =
        _seasonAnchorKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box?.localToGlobal(Offset.zero) ?? const Offset(20, 320);
    final size = box?.size ?? const Size(110, 36);
    final media = MediaQuery.of(context);
    const width = 210.0;
    final height = math.min(
      seasons.length * 52.0 + 12,
      media.size.height - 120,
    );
    final left = origin.dx.clamp(16.0, media.size.width - width - 16);
    final top = (origin.dy + size.height + 8).clamp(
      media.padding.top + 16,
      media.size.height - height - media.padding.bottom - 16,
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final picked = await showGeneralDialog<IosSeasonEntry>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '关闭季菜单',
      barrierColor: const Color(0x14000000),
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 160),
      pageBuilder: (dialogContext, _, _) => Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: width,
            child: _IosSeasonMenu(
              colors: colors,
              seasons: seasons,
              selected: selected,
              onSelected: (value) => Navigator.of(dialogContext).pop(value),
            ),
          ),
        ],
      ),
      transitionBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: ScaleTransition(
          scale: Tween<double>(begin: .94, end: 1).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          alignment: Alignment.topLeft,
          child: child,
        ),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedSeasonKey = picked.key;
      _selectedEpisodeId = null;
      _expandedOverview = false;
      _autoScrolledEpisode = null;
    });
  }

  void _selectEpisode(IndexedMedia episode) {
    setState(() {
      _selectedEpisodeId = episode.identity.localId;
      _expandedOverview = false;
    });
  }

  IosSeasonEntry? _pickSeason(
    List<IosSeasonEntry> seasons,
    IndexedMedia? resumeEpisode,
  ) {
    if (seasons.isEmpty) return null;
    if (_selectedSeasonKey != null) {
      for (final season in seasons) {
        if (season.key == _selectedSeasonKey) return season;
      }
    }
    final original = widget.video.item;
    final preferred =
        widget.initialSeasonNumber ??
        (original.type == 'episode' ? original.seasonNumber : null) ??
        resumeEpisode?.seasonNumber;
    if (preferred != null) {
      for (final season in seasons) {
        if (season.number == preferred) return season;
      }
    }
    return seasons.first;
  }

  IndexedMedia? _pickEpisode(
    List<IndexedMedia> episodes,
    IosSeasonEntry? season,
    IndexedMedia? resumeEpisode,
  ) {
    if (episodes.isEmpty) return null;
    if (_selectedEpisodeId != null) {
      for (final episode in episodes) {
        if (episode.identity.localId == _selectedEpisodeId) return episode;
      }
    }
    final requestedId = widget.initialEpisodeId;
    if (requestedId != null) {
      for (final episode in episodes) {
        if (episode.identity.localId == requestedId) return episode;
      }
    }
    final original = widget.video.item;
    if (original.type == 'episode' &&
        original.parentId == widget.root.identity.localId &&
        (season == null || original.seasonNumber == season.number)) {
      for (final episode in episodes) {
        if (episode.identity.localId == original.identity.localId) {
          return episode;
        }
      }
    }
    if (resumeEpisode != null &&
        (season == null || resumeEpisode.seasonNumber == season.number)) {
      for (final episode in episodes) {
        if (episode.identity == resumeEpisode.identity) return episode;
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
      if (record == null) continue;
      final at = record.lastPlayedAt;
      if (record.position <= Duration.zero && !record.watched && at == null) {
        continue;
      }
      final stamp = at ?? DateTime.fromMillisecondsSinceEpoch(0);
      if (latest == null || latestAt == null || stamp.isAfter(latestAt)) {
        latest = episode;
        latestAt = stamp;
      }
    }
    return latest ?? episodes.first;
  }

  void _openAllEpisodes(
    IosSeasonEntry season,
    List<IndexedMedia> episodes,
    IndexedMedia? selected,
    IosDetailPalette colors,
    int revision,
    Uint8List? fallbackArtwork,
  ) {
    if (episodes.isEmpty) return;
    unawaited(
      Navigator.of(context).push(
        CupertinoPageRoute<void>(
          builder: (routeContext) => _IosSeasonAllEpisodesPage(
            source: widget.video.source,
            root: widget.root,
            season: season,
            episodes: episodes,
            fallbackRecords: widget.video.entry.episodePlayback,
            selectedEpisodeId: selected?.identity.localId,
            revision: revision,
            colors: colors,
            fallbackArtwork: fallbackArtwork,
            onSelect: (episode) {
              Navigator.of(routeContext).pop();
              _selectEpisode(episode);
            },
            onMore: () {
              final overview =
                  episodeOverview(selected, null) ??
                  season.remote?.overview ??
                  widget.root.overview;
              return _share(
                widget.root.title,
                _seasonName(season.number),
                overview,
              );
            },
          ),
        ),
      ),
    );
  }

  String? episodeOverview(IndexedMedia? episode, EmbyDetail? episodeDetail) {
    final fromDetail = episodeDetail?.overview?.trim();
    if (fromDetail != null && fromDetail.isNotEmpty) return fromDetail;
    final fromIndex = episode?.overview?.trim();
    if (fromIndex != null && fromIndex.isNotEmpty) return fromIndex;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final root = widget.root;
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

    final seasonsAsync = ref.watch(
      iosSeriesSeasonsProvider((series: root.identity, revision: revision)),
    );
    final seasons = seasonsAsync.value ?? const <IosSeasonEntry>[];
    final currentSource =
        ref
            .watch(sourcesProvider)
            .value
            ?.where((source) => source.id == root.identity.sourceId)
            .firstOrNull ??
        video.source;
    final foregroundEpisodes =
        currentSource.kind.isRemoteVideoSource && currentSource.lastScan == null
        ? ref.watch(iosSeriesForegroundEpisodesProvider(root.identity))
        : null;
    final resumeEpisode = ref
        .watch(iosSeriesResumeProvider(root.identity))
        .value;
    final season = _pickSeason(seasons, resumeEpisode);
    final episodesAsync = season != null
        ? ref.watch(
            iosSeasonEpisodesProvider((
              series: root.identity,
              season: season.number,
            )),
          )
        : null;
    final episodes = episodesAsync?.value ?? const <IndexedMedia>[];
    final episode = _pickEpisode(episodes, season, resumeEpisode);
    final episodeSnapshot = episode != null
        ? ref
              .watch(
                embyDetailProvider((identity: episode.identity, refresh: 0)),
              )
              .value
        : null;
    final episodeDetail = episodeSnapshot?.detail;
    final episodeMediaSources =
        episodeDetail?.mediaSources ?? const <EmbyMediaSource>[];
    final selectedMediaSourceId = _resolveMediaSourceId(
      episodeMediaSources,
      episode,
    );
    final selectedMediaSource = episodeMediaSources
        .where((source) => source.id == selectedMediaSourceId)
        .firstOrNull;
    final episodeStills =
        episode != null &&
            episodeDetail != null &&
            episodeDetail.itemId == episode.identity.localId &&
            episodeDetail.backdropCount > 0
        ? episodeDetail
        : null;
    final seriesStills = detail != null && detail.backdropCount > 0
        ? detail
        : null;
    final posterOnlyDetail = episodeStills == null && seriesStills == null
        ? (episodeDetail?.hasPoster == true
              ? episodeDetail
              : detail?.hasPoster == true
              ? detail
              : null)
        : null;
    final stillDetail = episodeStills ?? seriesStills ?? posterOnlyDetail;
    final stillCount = stillDetail == null
        ? 0
        : stillDetail.backdropCount > 0
        ? stillDetail.backdropCount
        : (stillDetail.hasPoster ? 1 : 0);
    final facts = detail == null ? const <String>[] : iosDetailFacts(detail);
    final stillRevision = math.max(
      episodeStills != null
          ? episodeSnapshot?.fetchedAt.millisecondsSinceEpoch ?? 0
          : 0,
      revision,
    );

    final hasLocalPoster = detail?.hasPoster ?? root.posterPath != null;
    final detailLoading = detailAsync?.isLoading == true && snapshot == null;
    final seriesRemoteArtwork = detailLoading
        ? null
        : ref
              .watch(
                iosMovieRemoteArtworkProvider((
                  identity: detailIdentity,
                  revision: revision,
                )),
              )
              .value;
    final seriesCoverArtwork = ref
        .watch(
          iosMovieCoverArtworkProvider((
            identity: detailIdentity,
            revision: revision,
            hasPoster: hasLocalPoster,
          )),
        )
        .value;
    final remoteSeason = season?.remote;
    final seasonRemoteArtwork = remoteSeason == null
        ? null
        : ref
              .watch(
                iosSeasonRemoteArtworkProvider((
                  sourceId: root.identity.sourceId,
                  seasonId: remoteSeason.id,
                  revision: revision,
                )),
              )
              .value;
    final seasonCoverArtwork = remoteSeason == null
        ? null
        : ref
              .watch(
                iosSeasonCoverArtworkProvider((
                  sourceId: root.identity.sourceId,
                  seasonId: remoteSeason.id,
                  revision: revision,
                  hasPoster: remoteSeason.hasPoster,
                )),
              )
              .value;
    final artwork =
        seasonRemoteArtwork ??
        seasonCoverArtwork ??
        seriesRemoteArtwork ??
        seriesCoverArtwork;
    final colors = artwork != null
        ? IosDetailPalette.fromAmbient(artwork.palette)
        : IosDetailPalette.of(context);

    final seasonLogo = remoteSeason?.hasLogo == true
        ? ref
              .watch(
                iosSeasonLogoProvider((
                  sourceId: root.identity.sourceId,
                  seasonId: remoteSeason!.id,
                  revision: revision,
                )),
              )
              .value
        : null;
    final seriesLogo = detail?.hasLogo == true
        ? ref
              .watch(
                iosMovieLogoProvider((
                  identity: detailIdentity,
                  revision: revision,
                )),
              )
              .value
        : null;
    final rawLogo = seasonLogo ?? seriesLogo;
    final logoBytes =
        rawLogo != null && iosLogoContrasts(rawLogo, artwork?.palette)
        ? rawLogo.bytes
        : null;

    final recordAsync = ref.watch(
      playbackRecordProvider(episode?.identity ?? root.identity),
    );
    final fallbackRecord = episode != null
        ? _fallbackRecordFor(video.entry.episodePlayback, episode.identity)
        : video.entry.record;
    final record = _effectiveEpisodeRecord(recordAsync.value, fallbackRecord);
    final progress = record.duration.inMilliseconds > 0 ? record.progress : 0.0;
    final showResume = !record.watched && record.position > Duration.zero;
    final playLabel = record.watched
        ? '重新播放'
        : progress > .02 && record.position > Duration.zero
        ? '继续播放'
        : '播放';
    final progressFraction = record.watched
        ? 0.0
        : record.duration.inMilliseconds > 0
        ? record.progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final playHeight = showResume ? 60.0 : 52.0;

    final prefsAsync = ref.watch(videoPreferencesProvider(detailIdentity));
    final prefs = prefsAsync.value;
    final favorite = prefs?.favorite ?? root.remote?.favorite == true;
    final watchlist = prefs?.watchlist ?? video.entry.watchlist;
    final ratingIdentity = (episode ?? root).identity;
    final userRating = ratingIdentity == detailIdentity
        ? prefs?.rating
        : ref.watch(videoPreferencesProvider(ratingIdentity)).value?.rating;

    final genres = detail != null && detail.genres.isNotEmpty
        ? detail.genres
        : root.remote?.genres.isNotEmpty == true
        ? root.remote!.genres
        : video.genres;
    final metaLine = _seriesSecondMetaLine(
      seasonCount: seasons.length,
      episode: episode,
      episodeDetail: episodeDetail,
      record: record,
    );
    final overviewBody = episodeOverview(episode, episodeDetail);
    final seasonOverview = season?.remote?.overview?.trim();
    final seriesOverview = detail?.overview?.trim().isNotEmpty == true
        ? detail!.overview!.trim()
        : root.overview?.trim();
    String? overviewPrefix;
    String overviewText;
    if (episode != null && overviewBody != null) {
      overviewPrefix =
          '「${root.title} · ${_episodeContextLabel(episode, season)}」';
      overviewText = overviewBody;
    } else if (season != null &&
        seasonOverview != null &&
        seasonOverview.isNotEmpty) {
      overviewPrefix = '「${root.title} · ${_seasonName(season.number)}」';
      overviewText = seasonOverview;
    } else {
      overviewText = seriesOverview ?? '';
    }

    final rating = video.providerRating;
    final episodeDate = episodeDetail == null
        ? null
        : iosDateLabel(episodeDetail.firstAirDate, episode?.year);
    final seriesDate = _seriesDateLabel(
      detail?.firstAirDate,
      detail?.endDate,
      root.year,
    );
    final dateLabel = episodeDate ?? seriesDate;

    final tmdbRating = ref
        .watch(tmdbSeriesMetadataProvider(detailIdentity))
        .value
        ?.candidate
        .rating;
    final ratingTmdbId = detail?.tmdbId ?? root.remote?.tmdbId?.toString();
    final ratingImdbId = detail?.imdbId;
    MediaRatings? externalRatings;
    if ((ratingTmdbId?.isNotEmpty ?? false) ||
        (ratingImdbId?.isNotEmpty ?? false)) {
      externalRatings = ref
          .watch(
            mediaRatingsProvider((
              mediaType: 'show',
              tmdbId: ratingTmdbId,
              imdbId: ratingImdbId,
            )),
          )
          .value;
    }
    final ratings = iosMovieRatings(detail, tmdbRating, externalRatings?.items);
    final related =
        ref
            .watch(
              iosRelatedProvider((
                identity: detailIdentity,
                revision: revision,
              )),
            )
            .value ??
        const <EmbySimilarItem>[];

    final fileCard = episode == null
        ? null
        : (episodeDetail?.mediaFileName?.isNotEmpty == true ||
                  (episodeDetail?.technical.size ?? 0) > 0 ||
                  episodeDetail?.technical.durationMs != null
              ? iosFileCardInfo(
                  episode,
                  episodeDetail,
                  _episodeSecondLine(episode, episodeDetail),
                )
              : null);

    final media = MediaQuery.of(context);
    final screenWidth = media.size.width;
    final top = media.padding.top;
    final heroHeight = _heroExtent(media);
    final useLightStatusIcons = _scrolled
        ? colors.dark
        : (artwork?.palette.topIsDark ?? colors.dark);
    final titleColor = colors.label;

    Widget heroBackground() => Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: colors.heroBase),
        if (artwork != null)
          Image.memory(
            artwork.bytes,
            key: const ValueKey('ios-detail-hero-image'),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, _, _) => ColoredBox(color: colors.heroBase),
          ),
        if (artwork != null)
          Positioned.fill(
            child: IgnorePointer(
              child: ClipRect(
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [.80, .99],
                    colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                  ).createShader(bounds),
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                    child: Image.memory(
                      artwork.bytes,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, _, _) =>
                          ColoredBox(color: colors.heroBase),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: const [0, .08, .56, .66, .76, .86, .95, 1],
                  colors: [
                    colors.background.withValues(
                      alpha: colors.dark ? .16 : .08,
                    ),
                    const Color(0x00000000),
                    const Color(0x00000000),
                    colors.background.withValues(alpha: .45),
                    colors.background.withValues(alpha: .60),
                    colors.background.withValues(alpha: .78),
                    colors.background.withValues(alpha: .94),
                    colors.background,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    Widget playPill() => Center(
      child: SizedBox(
        width: math.min(330, screenWidth * .82),
        height: playHeight,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(playHeight / 2),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      key: const ValueKey('ios-detail-play-track'),
                      color: colors.playTrack,
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        key: const ValueKey('ios-detail-play-progress'),
                        widthFactor: progressFraction,
                        heightFactor: 1,
                        child: ColoredBox(color: colors.playFill),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned.fill(
              child: CupertinoButton(
                key: const ValueKey('ios-detail-play'),
                padding: EdgeInsets.zero,
                color: const Color(0x00000000),
                borderRadius: BorderRadius.circular(playHeight / 2),
                onPressed: () {
                  if (episode == null) {
                    _showToast('暂无可播放剧集', error: true);
                    return;
                  }
                  _openPlayer(
                    IosPlaybackRequest(
                      identity: episode.identity,
                      title: root.title,
                      subtitle: _episodeContextLabel(episode, season),
                      startAt: record.watched ? Duration.zero : null,
                      remoteMedia: widget.video.source.kind.isRemoteVideoSource,
                      source:
                          episodeMediaSources.length > 1 &&
                              selectedMediaSource != null
                          ? iosPlaybackSourceFor(selectedMediaSource)
                          : null,
                    ),
                  );
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.play_fill,
                          size: 17,
                          color: colors.buttonForeground,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          playLabel,
                          style: TextStyle(
                            color: colors.buttonForeground,
                            fontSize: 16.5,
                            height: 1.15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (showResume) ...[
                      const SizedBox(height: 2),
                      Text(
                        '上次播放到: ${iosClock(record.position)}',
                        style: TextStyle(
                          color: colors.buttonForeground.withValues(alpha: .86),
                          fontSize: 11.5,
                          height: 1.1,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    Widget actionButtons() => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IosDetailIconAction(
          key: const ValueKey('ios-detail-favorite'),
          icon: favorite ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
          color: favorite ? const Color(0xFFFF453A) : colors.label,
          semanticLabel: favorite ? '取消收藏' : '收藏',
          onTap: _busy ? null : () => _toggleFavorite(favorite),
        ),
        const SizedBox(width: 14),
        IosDetailIconAction(
          key: const ValueKey('ios-detail-watchlist'),
          icon: watchlist ? CupertinoIcons.flag_fill : CupertinoIcons.flag,
          color: colors.label,
          semanticLabel: watchlist ? '移出想看' : '加入想看',
          onTap: _busy ? null : () => _toggleWatchlist(watchlist),
        ),
      ],
    );

    final chips = episodes.isEmpty
        ? const <List<IndexedMedia>>[]
        : [
            for (var i = 0; i < episodes.length; i += 10)
              episodes.sublist(i, math.min(i + 10, episodes.length)),
          ];
    var activeChunk = 0;
    if (episode != null) {
      final selectedIndex = episodes.indexWhere(
        (item) => item.identity == episode.identity,
      );
      if (selectedIndex >= 0) activeChunk = selectedIndex ~/ 10;
    }
    activeChunk = activeChunk.clamp(0, math.max(0, chips.length - 1));
    final visibleChunk = chips.isEmpty
        ? const <IndexedMedia>[]
        : chips[activeChunk];
    final cardWidth = math.min(166.0, (screenWidth - 40 - 12) / 2);
    if (episode != null && visibleChunk.isNotEmpty) {
      final selectedIndex = visibleChunk.indexWhere(
        (item) => item.identity == episode.identity,
      );
      if (_autoScrolledEpisode != episode.identity.localId &&
          selectedIndex >= 0) {
        _autoScrolledEpisode = episode.identity.localId;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_episodeRailController.hasClients) return;
          final target = (selectedIndex * (cardWidth + 10))
              .clamp(0.0, _episodeRailController.position.maxScrollExtent)
              .toDouble();
          _episodeRailController.jumpTo(target);
        });
      }
    }

    Widget episodeRail() {
      if (seasonsAsync.hasValue && seasons.isEmpty) {
        if (foregroundEpisodes?.isLoading == true) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Row(
              children: [
                const CupertinoActivityIndicator(radius: 9),
                const SizedBox(width: 10),
                Text(
                  '正在读取服务端剧集…',
                  style: IosText.footnote(IosPalette.of(context)),
                ),
              ],
            ),
          );
        }
        if (foregroundEpisodes?.hasError == true) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: IosNotice(
              kind: IosNoticeKind.error,
              message: '服务端剧集读取失败，请检查连接后重试。',
              actionLabel: '重试',
              onAction: () => ref.invalidate(
                iosSeriesForegroundEpisodesProvider(root.identity),
              ),
            ),
          );
        }
      }
      if (seasonsAsync.isLoading && !seasonsAsync.hasValue) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Row(
            children: [
              const CupertinoActivityIndicator(radius: 9),
              const SizedBox(width: 10),
              Text('正在读取剧集…', style: IosText.footnote(IosPalette.of(context))),
            ],
          ),
        );
      }
      if (seasonsAsync.hasError && !seasonsAsync.hasValue) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: IosNotice(
            kind: IosNoticeKind.error,
            message: '剧集列表读取失败。',
            actionLabel: '重试',
            onAction: () {
              ref.invalidate(
                iosSeriesSeasonsProvider((
                  series: root.identity,
                  revision: revision,
                )),
              );
              ref.invalidate(sourceSeasonsProvider(root.identity));
            },
          ),
        );
      }
      if (episodesAsync?.isLoading == true && episodes.isEmpty) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Row(
            children: [
              const CupertinoActivityIndicator(radius: 9),
              const SizedBox(width: 10),
              Text(
                '正在读取本季剧集…',
                style: IosText.footnote(IosPalette.of(context)),
              ),
            ],
          ),
        );
      }
      if (episodesAsync?.hasError == true &&
          episodes.isEmpty &&
          season != null) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: IosNotice(
            kind: IosNoticeKind.error,
            message: '本季剧集读取失败。',
            actionLabel: '重试',
            onAction: () => ref.invalidate(
              iosSeasonEpisodesProvider((
                series: root.identity,
                season: season.number,
              )),
            ),
          ),
        );
      }
      if (season == null || visibleChunk.isEmpty) {
        return const SizedBox.shrink();
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 134,
            child: ListView.separated(
              controller: _episodeRailController,
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: visibleChunk.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final item = visibleChunk[index];
                return _IosSeriesEpisodeCard(
                  key: ValueKey(
                    'ios-detail-episode-${season.key}-${item.identity.localId}',
                  ),
                  source: video.source,
                  item: item,
                  width: cardWidth,
                  selected: item.identity == episode?.identity,
                  revision: revision,
                  colors: colors,
                  fallbackArtwork: artwork?.bytes,
                  fallbackRecord: _fallbackRecordFor(
                    video.entry.episodePlayback,
                    item.identity,
                  ),
                  onTap: () => _selectEpisode(item),
                );
              },
            ),
          ),
          if (chips.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(
                children: [
                  for (var i = 0; i < chips.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    _IosRangePill(
                      key: ValueKey('ios-series-range-$i'),
                      label: _rangeLabel(chips[i], i),
                      selected: i == activeChunk,
                      colors: colors,
                      onTap: () => _selectEpisode(chips[i].first),
                    ),
                  ],
                ],
              ),
            ),
        ],
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: useLightStatusIcons
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: CupertinoPageScaffold(
        backgroundColor: colors.background,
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
                        heroBackground(),
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 6,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 24,
                                ),
                                child: KeyedSubtree(
                                  key: const ValueKey('ios-detail-title'),
                                  child: Semantics(
                                    header: true,
                                    label: logoBytes != null
                                        ? root.title
                                        : null,
                                    excludeSemantics: logoBytes != null,
                                    child: logoBytes != null
                                        ? Center(
                                            child: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: iosTitleLogoMaxWidth,
                                                maxHeight:
                                                    iosTitleLogoMaxHeight,
                                              ),
                                              child: Image.memory(
                                                logoBytes,
                                                key: const ValueKey(
                                                  'ios-detail-logo',
                                                ),
                                                fit: BoxFit.contain,
                                                gaplessPlayback: true,
                                                excludeFromSemantics: true,
                                                errorBuilder: (_, _, _) => Text(
                                                  root.title,
                                                  textAlign: TextAlign.center,
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    color: titleColor,
                                                    fontSize: 31,
                                                    height: 1.14,
                                                    fontWeight: FontWeight.w800,
                                                    letterSpacing: -.4,
                                                    shadows: [
                                                      Shadow(
                                                        color: colors.background
                                                            .withValues(
                                                              alpha: colors.dark
                                                                  ? .55
                                                                  : .72,
                                                            ),
                                                        blurRadius: 16,
                                                        offset: const Offset(
                                                          0,
                                                          2,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          )
                                        : Text(
                                            root.title,
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: titleColor,
                                              fontSize: 31,
                                              height: 1.14,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -.4,
                                              shadows: [
                                                Shadow(
                                                  color: colors.background
                                                      .withValues(
                                                        alpha: colors.dark
                                                            ? .55
                                                            : .72,
                                                      ),
                                                  blurRadius: 16,
                                                  offset: const Offset(0, 2),
                                                ),
                                              ],
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              IosDetailMetaLine(
                                colors: colors,
                                rating: rating,
                                dateLabel: dateLabel,
                                genres: genres,
                                contentRating: detail?.contentRating,
                              ),
                              if (metaLine.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 24,
                                  ),
                                  child: Text(
                                    metaLine,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.label.withValues(
                                        alpha: .92,
                                      ),
                                      fontSize: 13.5,
                                      height: 1.25,
                                      shadows: [
                                        Shadow(
                                          color: colors.background.withValues(
                                            alpha: colors.dark ? .45 : .65,
                                          ),
                                          blurRadius: 12,
                                          offset: const Offset(0, 1),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 16),
                              playPill(),
                              const SizedBox(height: 10),
                              actionButtons(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 12),
                      if (overviewText.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(
                              () => _expandedOverview = !_expandedOverview,
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  if (overviewPrefix != null)
                                    TextSpan(
                                      text: overviewPrefix,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        color: colors.label,
                                      ),
                                    ),
                                  TextSpan(
                                    text: overviewText,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w400,
                                      color: colors.label,
                                    ),
                                  ),
                                ],
                              ),
                              key: const ValueKey('ios-detail-overview'),
                              maxLines: _expandedOverview ? null : 3,
                              overflow: _expandedOverview
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                height: 1.42,
                              ),
                            ),
                          ),
                        ),
                      if (ratings.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        IosRatingsRow(
                          ratings: ratings,
                          labelColor: colors.label,
                        ),
                      ],
                      if (facts.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: IosDetailFacts(facts: facts, colors: colors),
                        ),
                      ],
                      if (detail != null) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: IosDetailLinkChips(
                            title: root.title,
                            detail: detail,
                            colors: colors,
                            onOpen: _openLink,
                          ),
                        ),
                      ],
                      if (detailAsync?.hasError == true && snapshot == null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                          child: IosNotice(
                            kind: IosNoticeKind.info,
                            message: '扩展详情暂时无法读取，已显示本机基础信息。',
                            actionLabel: '重试',
                            onAction: () => setState(() => _detailRefresh++),
                          ),
                        ),
                      if (snapshot?.refreshError != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                          child: IosNotice(
                            message: snapshot!.refreshError!,
                            actionLabel: '重试',
                            onAction: () => setState(() => _detailRefresh++),
                          ),
                        ),
                      if (season != null) ...[
                        const SizedBox(height: 20),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Row(
                            children: [
                              KeyedSubtree(
                                key: _seasonAnchorKey,
                                child: _IosSeasonPicker(
                                  key: const ValueKey(
                                    'ios-series-season-picker',
                                  ),
                                  season: season,
                                  colors: colors,
                                  onTap: () => _openSeasonMenu(
                                    context,
                                    colors,
                                    seasons,
                                    season,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              _IosSeeAllButton(
                                key: const ValueKey('ios-series-see-all'),
                                colors: colors,
                                onTap: episodes.isEmpty
                                    ? null
                                    : () => _openAllEpisodes(
                                        season,
                                        episodes,
                                        episode,
                                        colors,
                                        revision,
                                        artwork?.bytes,
                                      ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        episodeRail(),
                        const SizedBox(height: 24),
                      ] else if (seasonsAsync.isLoading ||
                          seasonsAsync.hasError ||
                          foregroundEpisodes?.isLoading == true ||
                          foregroundEpisodes?.hasError == true) ...[
                        const SizedBox(height: 16),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: episodeRail(),
                        ),
                      ],
                      if (detail != null && detail.crew.isNotEmpty) ...[
                        IosDetailSectionTitle('主创', colors: colors),
                        const SizedBox(height: 12),
                        IosDetailCastStrip(
                          key: const ValueKey('ios-detail-crew-strip'),
                          sourceId: video.source.id,
                          people: detail.crew,
                          revision: revision,
                          colors: colors,
                          keyPrefix: 'ios-detail-crew',
                          onTap: (person) => _openPerson(person, revision),
                        ),
                        const SizedBox(height: 24),
                      ],
                      if (detail != null && detail.cast.isNotEmpty) ...[
                        IosDetailSectionTitle('演员', colors: colors),
                        const SizedBox(height: 12),
                        IosDetailCastStrip(
                          sourceId: video.source.id,
                          people: detail.cast,
                          revision: revision,
                          colors: colors,
                          onTap: (person) => _openPerson(person, revision),
                        ),
                        const SizedBox(height: 24),
                      ],
                      if (stillDetail != null) ...[
                        if (detail == null || detail.people.isEmpty)
                          const SizedBox(height: 24),
                        IosDetailSectionHeader(
                          title: '剧照',
                          trailing: '$stillCount 张',
                          colors: colors,
                        ),
                        const SizedBox(height: 12),
                        IosDetailStillStrip(
                          key: ValueKey(
                            'ios-detail-stills-${stillDetail.itemId}',
                          ),
                          sourceId: video.source.id,
                          itemId: stillDetail.itemId,
                          title: root.title,
                          count: stillCount,
                          backdropCount: stillDetail.backdropCount,
                          hasPoster: stillDetail.hasPoster,
                          revision: stillRevision,
                          colors: colors,
                        ),
                        const SizedBox(height: 24),
                      ],
                      if (genres.isNotEmpty) ...[
                        IosDetailSectionTitle('风格', colors: colors),
                        const SizedBox(height: 12),
                        IosDetailGenreChips(genres: genres, colors: colors),
                        const SizedBox(height: 24),
                      ],
                      if (episodeMediaSources.length > 1) ...[
                        const SizedBox(height: 24),
                        IosDetailSectionTitle('版本', colors: colors),
                        const SizedBox(height: 12),
                        IosDetailVersionStrip(
                          sources: episodeMediaSources,
                          selectedId: selectedMediaSourceId,
                          colors: colors,
                          onSelected: (id) => setState(() {
                            _mediaSourceEpisodeId = episode?.identity.localId;
                            _selectedMediaSourceId = id;
                          }),
                        ),
                        const SizedBox(height: 24),
                      ],
                      if (related.isNotEmpty) ...[
                        IosDetailSectionTitle('相关影片', colors: colors),
                        const SizedBox(height: 12),
                        IosRelatedStrip(
                          source: video.source,
                          items: related,
                          revision: revision,
                          colors: colors,
                          onOpen: _openRelated,
                        ),
                        const SizedBox(height: 24),
                      ],
                      ...iosMediaInfoSection(episodeDetail, colors),
                      if (fileCard != null) ...[
                        const SizedBox(height: 26),
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            0,
                            20,
                            media.padding.bottom + 30,
                          ),
                          child: IosDetailFileCard(
                            colors: colors,
                            fileName: fileCard.fileName,
                            metaLine: fileCard.metaLine,
                          ),
                        ),
                      ] else
                        SizedBox(height: media.padding.bottom + 30),
                    ],
                  ),
                ),
              ],
            ),
            if (_batchCancel != null)
              Positioned(
                top: top + 58,
                left: 16,
                right: 16,
                child: Container(
                  key: const ValueKey('ios-series-batch-progress'),
                  padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
                  decoration: BoxDecoration(
                    color: colors.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: colors.border.withValues(alpha: .9),
                      width: .6,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 18,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      const CupertinoActivityIndicator(radius: 8),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _batchTotal > 0
                              ? '正在写回 $_batchProcessed / $_batchTotal 集…'
                              : '正在准备剧集…',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.label,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      CupertinoButton(
                        key: const ValueKey('ios-series-batch-cancel'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        minimumSize: const Size(44, 32),
                        onPressed: () => _batchCancel?.cancel(),
                        child: Text(
                          '取消',
                          style: TextStyle(
                            color: colors.secondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            IosDetailTopBar(
              colors: colors,
              top: top,
              showScrim: _scrolled,
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
              onMore: () => _openMoreMenu(
                colors,
                episode,
                overviewText,
                season: season,
                userRating: userRating,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openRelated(EmbySimilarItem item) async {
    final repository = ref.read(sourceRepositoryProvider);
    try {
      final target = await repository.media((
        sourceId: widget.video.source.id,
        localId: item.id,
      ));
      if (!mounted) return;
      final entry = VideoLibraryEntry(
        item: target,
        record: PlaybackRecord(identity: target.identity),
        createdAt: DateTime(2000),
      );
      final video = HomeVideo(source: widget.video.source, entry: entry);
      unawaited(context.push(iosWorkDetailLocation(video), extra: video));
    } catch (_) {
      if (mounted) _showToast('该作品尚未同步，请刷新媒体库后重试', error: true);
    }
  }
}

class _IosSeasonPicker extends StatelessWidget {
  const _IosSeasonPicker({
    required this.season,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final IosSeasonEntry season;
  final IosDetailPalette colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '切换季，当前${_seasonName(season.number)}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _seasonName(season.number),
                style: TextStyle(
                  color: colors.label,
                  fontSize: 19,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 5),
              Icon(
                CupertinoIcons.chevron_down,
                size: 14,
                color: colors.label.withValues(alpha: .72),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosSeeAllButton extends StatelessWidget {
  const _IosSeeAllButton({
    required this.colors,
    required this.onTap,
    super.key,
  });

  final IosDetailPalette colors;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      label: '查看全部剧集',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '查看全部',
                style: TextStyle(
                  color: enabled
                      ? colors.label
                      : colors.label.withValues(alpha: .38),
                  fontSize: 15,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                CupertinoIcons.chevron_right,
                size: 15,
                color: (enabled ? colors.label : colors.secondary).withValues(
                  alpha: enabled ? .82 : .38,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosSeasonMenu extends StatelessWidget {
  const _IosSeasonMenu({
    required this.colors,
    required this.seasons,
    required this.selected,
    required this.onSelected,
  });

  final IosDetailPalette colors;
  final List<IosSeasonEntry> seasons;
  final IosSeasonEntry selected;
  final ValueChanged<IosSeasonEntry> onSelected;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: Container(
          key: const ValueKey('ios-series-season-menu'),
          constraints: const BoxConstraints(maxHeight: 420),
          decoration: BoxDecoration(
            color: colors.menuBackground,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: const Color(0x4DFFFFFF), width: .7),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final season in seasons)
                  GestureDetector(
                    key: ValueKey('ios-detail-season-option-${season.key}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelected(season),
                    child: SizedBox(
                      height: 52,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 22,
                              child: season.key == selected.key
                                  ? Icon(
                                      CupertinoIcons.checkmark,
                                      size: 17,
                                      color: colors.menuForeground,
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _seasonName(season.number),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.menuForeground,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w500,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IosRangePill extends StatelessWidget {
  const _IosRangePill({
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final IosDetailPalette colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '集数范围 $label',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected
                ? colors.label.withValues(alpha: colors.dark ? .22 : .18)
                : colors.label.withValues(alpha: colors.dark ? .08 : .06),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: selected
                  ? colors.label.withValues(alpha: .24)
                  : colors.border.withValues(alpha: .55),
              width: .6,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? colors.label : colors.secondary,
              fontSize: 12.5,
              height: 1.1,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _IosSeriesEpisodeCard extends ConsumerWidget {
  const _IosSeriesEpisodeCard({
    required this.source,
    required this.item,
    required this.width,
    required this.selected,
    required this.revision,
    required this.colors,
    required this.fallbackArtwork,
    required this.fallbackRecord,
    required this.onTap,
    super.key,
  });

  final MediaSource source;
  final IndexedMedia item;
  final double width;
  final bool selected;
  final int revision;
  final IosDetailPalette colors;
  final Uint8List? fallbackArtwork;
  final PlaybackRecord fallbackRecord;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recordAsync = ref.watch(playbackRecordProvider(item.identity));
    final record = _effectiveEpisodeRecord(recordAsync.value, fallbackRecord);
    final progress = record.watched
        ? 1.0
        : record.duration.inMilliseconds > 0
        ? record.progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final number = item.episodeNumber;
    final title = number == null ? item.title : '$number. ${item.title}';
    final placeholder = _episodeFallbackArtwork(
      fallbackArtwork,
      item: item,
      source: source,
      record: record,
    );
    final thumbnailHeight = width * 9 / 16;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$title${record.watched
              ? '，已看完'
              : progress > 0
              ? '，看到 ${(progress * 100).round()}%'
              : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                height: thumbnailHeight,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: selected ? const Color(0xFFFFFFFF) : colors.border,
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: selected
                      ? const [
                          BoxShadow(
                            color: Color(0x40000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
                          ),
                        ]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LocalMediaArtwork(
                        source: source,
                        item: item,
                        backdrop: true,
                        fit: BoxFit.cover,
                        minimumDecodeWidth: 256,
                        revision: revision,
                        placeholder: placeholder,
                      ),
                      if (record.watched)
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFFFFFF),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x38000000),
                                  blurRadius: 4,
                                  offset: Offset(0, 1),
                                ),
                              ],
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              CupertinoIcons.checkmark,
                              size: 11,
                              color: Color(0xFF171717),
                            ),
                          ),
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
                                  widthFactor: progress,
                                  child: const ColoredBox(
                                    color: Color(0xFFFFFFFF),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? colors.label : colors.secondary,
                  fontSize: 11.5,
                  height: 1.22,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosSeasonAllEpisodesPage extends ConsumerWidget {
  const _IosSeasonAllEpisodesPage({
    required this.source,
    required this.root,
    required this.season,
    required this.episodes,
    required this.fallbackRecords,
    required this.selectedEpisodeId,
    required this.revision,
    required this.colors,
    required this.fallbackArtwork,
    required this.onSelect,
    required this.onMore,
  });

  final MediaSource source;
  final IndexedMedia root;
  final IosSeasonEntry season;
  final List<IndexedMedia> episodes;
  final List<PlaybackRecord> fallbackRecords;
  final String? selectedEpisodeId;
  final int revision;
  final IosDetailPalette colors;
  final Uint8List? fallbackArtwork;
  final ValueChanged<IndexedMedia> onSelect;
  final Future<void> Function() onMore;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = IosPalette.of(context);
    final media = MediaQuery.of(context);
    final top = media.padding.top;
    final width = (media.size.width - 40 - 12) / 2;
    final thumbHeight = width * 9 / 16;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: CupertinoPageScaffold(
        backgroundColor: p.background,
        child: Stack(
          children: [
            CustomScrollView(
              key: const ValueKey('ios-season-all-page'),
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(child: SizedBox(height: top + 66)),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    4,
                    20,
                    media.padding.bottom + 28,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 18,
                      mainAxisExtent: thumbHeight + 8 + 42,
                    ),
                    delegate: SliverChildBuilderDelegate((context, index) {
                      final item = episodes[index];
                      return _IosAllEpisodeTile(
                        key: ValueKey(
                          'ios-season-all-episode-${item.identity.localId}',
                        ),
                        source: source,
                        item: item,
                        width: width,
                        selected: item.identity.localId == selectedEpisodeId,
                        revision: revision,
                        colors: colors,
                        fallbackArtwork: fallbackArtwork,
                        fallbackRecord: _fallbackRecordFor(
                          fallbackRecords,
                          item.identity,
                        ),
                        onTap: () => onSelect(item),
                      );
                    }, childCount: episodes.length),
                  ),
                ),
              ],
            ),
            Positioned(
              top: top + 6,
              left: 14,
              right: 14,
              child: SizedBox(
                height: 40,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 52),
                      child: Text(
                        '${root.title} ${_seasonName(season.number)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.label,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IosGlassIconButton(
                        key: const ValueKey('ios-season-all-back'),
                        icon: CupertinoIcons.chevron_back,
                        semanticLabel: '返回',
                        onPressed: () => Navigator.of(context).pop(),
                        foregroundColor: p.label,
                        tint: p.card.withValues(alpha: .86),
                        borderColor: p.separator.withValues(alpha: .7),
                        size: 40,
                        iconSize: 20,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: IosGlassIconButton(
                        key: const ValueKey('ios-season-all-more'),
                        icon: CupertinoIcons.ellipsis,
                        semanticLabel: '更多',
                        onPressed: () => unawaited(onMore()),
                        foregroundColor: p.label,
                        tint: p.card.withValues(alpha: .86),
                        borderColor: p.separator.withValues(alpha: .7),
                        size: 40,
                        iconSize: 20,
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
  }
}

class _IosAllEpisodeTile extends ConsumerWidget {
  const _IosAllEpisodeTile({
    required this.source,
    required this.item,
    required this.width,
    required this.selected,
    required this.revision,
    required this.colors,
    required this.fallbackArtwork,
    required this.fallbackRecord,
    required this.onTap,
    super.key,
  });

  final MediaSource source;
  final IndexedMedia item;
  final double width;
  final bool selected;
  final int revision;
  final IosDetailPalette colors;
  final Uint8List? fallbackArtwork;
  final PlaybackRecord fallbackRecord;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recordAsync = ref.watch(playbackRecordProvider(item.identity));
    final record = _effectiveEpisodeRecord(recordAsync.value, fallbackRecord);
    final number = item.episodeNumber;
    final title = number == null ? item.title : '$number.${item.title}';
    final thumbHeight = width * 9 / 16;
    final placeholder = _episodeFallbackArtwork(
      fallbackArtwork,
      item: item,
      source: source,
      record: record,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: '$title${record.watched ? '，已看完' : ''}',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: width,
              height: thumbHeight,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: selected
                    ? Border.all(color: colors.label, width: 2)
                    : null,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(selected ? 10 : 12),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LocalMediaArtwork(
                      source: source,
                      item: item,
                      backdrop: true,
                      fit: BoxFit.cover,
                      minimumDecodeWidth: 300,
                      revision: revision,
                      placeholder: placeholder,
                    ),
                    if (record.watched)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: Container(
                          width: 21,
                          height: 21,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFFFFFF),
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x38000000),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            CupertinoIcons.checkmark,
                            size: 11,
                            color: Color(0xFF171717),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.label,
                fontSize: 12.5,
                height: 1.25,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _rangeLabel(List<IndexedMedia> chunk, int chunkIndex) {
  if (chunk.isEmpty) return '';
  final start = chunk.first.episodeNumber ?? chunkIndex * 10 + 1;
  final end = chunk.last.episodeNumber ?? chunkIndex * 10 + chunk.length;
  return '$start-$end';
}

String _seriesSecondMetaLine({
  required int seasonCount,
  required IndexedMedia? episode,
  required EmbyDetail? episodeDetail,
  required PlaybackRecord record,
}) {
  final technical = episodeDetail?.technical;
  final durationMs =
      technical?.durationMs ??
      episode?.remote?.durationMs ??
      record.duration.inMilliseconds;
  final duration = Duration(milliseconds: durationMs > 0 ? durationMs : 0);
  final size = (technical?.size ?? 0) > 0
      ? technical?.size
      : (episode != null && episode.bytes > 0 ? episode.bytes : null);
  final resolution =
      iosResolution(technical) ??
      (episode?.remote?.resolution?.trim().isNotEmpty == true
          ? episode!.remote!.resolution!.trim()
          : null);
  final codec = technical?.videoCodec?.trim().isNotEmpty == true
      ? technical!.videoCodec!.trim()
      : episode?.remote?.videoCodec?.trim();
  final parts = <String>[
    if (seasonCount > 0) '共 $seasonCount 季',
    if (duration.inMinutes > 0) iosFormatDuration(duration),
    if (size != null && iosFormatSize(size).isNotEmpty) iosFormatSize(size),
    [
      resolution ?? '',
      (codec ?? '').toUpperCase(),
    ].where((value) => value.isNotEmpty).join(' '),
  ].where((value) => value.isNotEmpty).toList();
  return parts.join(' · ');
}

String _episodeSecondLine(IndexedMedia episode, EmbyDetail? detail) {
  final technical = detail?.technical;
  final durationMs = technical?.durationMs ?? episode.remote?.durationMs ?? 0;
  final duration = Duration(milliseconds: durationMs > 0 ? durationMs : 0);
  final size = (technical?.size ?? 0) > 0
      ? technical?.size
      : (episode.bytes > 0 ? episode.bytes : null);
  final resolution =
      iosResolution(technical) ??
      (episode.remote?.resolution?.trim().isNotEmpty == true
          ? episode.remote!.resolution!.trim()
          : null);
  final codec = technical?.videoCodec ?? episode.remote?.videoCodec;
  return [
    if (duration.inMinutes > 0) iosFormatDuration(duration),
    if (size != null) iosFormatSize(size),
    [
      resolution ?? '',
      (codec ?? '').toUpperCase(),
    ].where((value) => value.isNotEmpty).join(' '),
  ].where((value) => value.isNotEmpty).join(' ');
}

String? _seriesDateLabel(String? firstAirDate, String? endDate, int? year) {
  final start = iosDateLabel(firstAirDate, null);
  final end = iosDateLabel(endDate, null);
  if (start != null && start.isNotEmpty) {
    if (end != null && end.isNotEmpty && end != start) {
      return '$start - $end';
    }
    return start;
  }
  return year?.toString();
}

Widget _episodeFallbackArtwork(
  Uint8List? artwork, {
  required IndexedMedia item,
  required MediaSource source,
  required PlaybackRecord record,
}) {
  if (artwork != null && artwork.isNotEmpty) {
    return Image.memory(
      artwork,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      gaplessPlayback: true,
      excludeFromSemantics: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, _, _) => IosHomeArtworkPlaceholder(
        video: HomeVideo(
          source: source,
          entry: VideoLibraryEntry(
            item: item,
            record: record,
            createdAt: DateTime(2000),
          ),
        ),
        landscape: true,
      ),
    );
  }
  return IosHomeArtworkPlaceholder(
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
}
