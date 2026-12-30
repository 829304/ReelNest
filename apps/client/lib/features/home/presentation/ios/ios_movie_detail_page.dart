import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Colors, Theme;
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
import '../../../sources/presentation/emby_detail_extras.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../application/ios_detail_artwork_providers.dart';
import '../../application/ios_detail_providers.dart';
import '../../application/ios_movie_work.dart';
import '../../domain/home_snapshot.dart';
import '../../../playback/presentation/ios/ios_player_page.dart';
import 'ios_detail_links.dart';
import 'ios_detail_rating_sheet.dart';
import 'ios_detail_versions.dart';
import 'ios_home_widgets.dart';
import 'ios_home_navigation.dart';
import 'ios_person_page.dart';
import 'ios_rating_row.dart';

enum IosDetailMenuAction {
  watched,
  unwatched,
  rating,
  clearHistory,
  seasonWatched,
  seasonUnwatched,
  seasonClearHistory,
  seriesWatched,
  seriesUnwatched,
  seriesClearHistory,
  share,
}

class IosDetailPalette {
  const IosDetailPalette({
    required this.dark,
    required this.background,
    required this.heroBase,
    required this.label,
    required this.secondary,
    required this.tertiary,
    required this.border,
    required this.card,
    required this.chip,
    required this.playTrack,
    required this.playFill,
    required this.buttonForeground,
    required this.star,
    required this.controlFill,
    required this.controlForeground,
    required this.menuBackground,
    required this.menuForeground,
  });

  final bool dark;
  final Color background;
  final Color heroBase;
  final Color label;
  final Color secondary;
  final Color tertiary;
  final Color border;
  final Color card;
  final Color chip;
  final Color playTrack;
  final Color playFill;
  final Color buttonForeground;
  final Color star;
  final Color controlFill;
  final Color controlForeground;
  final Color menuBackground;
  final Color menuForeground;

  factory IosDetailPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final p = IosPalette.of(context);
    if (isDark) {
      return const IosDetailPalette(
        dark: true,
        background: Color(0xFF333333),
        heroBase: Color(0xFF3A3A3A),
        label: Color(0xFFF5F5F5),
        secondary: Color(0xFFB8B8B8),
        tertiary: Color(0xFF8E8E93),
        border: Color(0x38FFFFFF),
        card: Color(0xFF383838),
        chip: Color(0xFF3A3A3A),
        playTrack: Color(0x99D9D9DB),
        playFill: Color(0xFFFFFFFF),
        buttonForeground: Color(0xFF111111),
        star: Color(0xFFF5C542),
        controlFill: Color(0x996E6E71),
        controlForeground: Color(0xFF141414),
        menuBackground: Color(0xD9D3D3D6),
        menuForeground: Color(0xFF101010),
      );
    }
    return IosDetailPalette(
      dark: false,
      background: p.background,
      heroBase: p.background,
      label: p.label,
      secondary: p.secondaryLabel,
      tertiary: p.tertiaryLabel,
      border: p.separator.withValues(alpha: .85),
      card: p.card,
      chip: p.card,
      playTrack: const Color(0xFFE9DFCF),
      playFill: const Color(0xFFFFFDF9),
      buttonForeground: p.label,
      star: const Color(0xFFD99A1A),
      controlFill: const Color(0xB3FFFFFF),
      controlForeground: p.label,
      menuBackground: p.card.withValues(alpha: .96),
      menuForeground: p.label,
    );
  }

  factory IosDetailPalette.fromAmbient(IosAmbientPalette ambient) {
    final background = ambient.background;
    if (ambient.isDark) {
      return IosDetailPalette(
        dark: true,
        background: background,
        heroBase: background,
        label: const Color(0xFFF8F8F8),
        secondary: const Color(0xD9FFFFFF),
        tertiary: const Color(0xA6FFFFFF),
        border: const Color(0x3DFFFFFF),
        card: const Color(0x1FFFFFFF),
        chip: const Color(0x1FFFFFFF),
        playTrack: const Color(0xB8FFFFFF),
        playFill: const Color(0xFFFFFFFF),
        buttonForeground: const Color(0xFF111111),
        star: const Color(0xFFF5C542),
        controlFill: const Color(0x8CFFFFFF),
        controlForeground: const Color(0xFF111111),
        menuBackground: const Color(0xD9D3D3D6),
        menuForeground: const Color(0xFF101010),
      );
    }
    return IosDetailPalette(
      dark: false,
      background: background,
      heroBase: background,
      label: const Color(0xFF171717),
      secondary: const Color(0x99000000),
      tertiary: const Color(0x66000000),
      border: const Color(0x21000000),
      card: const Color(0xB8FFFFFF),
      chip: const Color(0xB8FFFFFF),
      playTrack: const Color(0xB3FFFFFF),
      playFill: const Color(0xFFFFFFFF),
      buttonForeground: const Color(0xFF111111),
      star: const Color(0xFFD99A1A),
      controlFill: const Color(0xB8FFFFFF),
      controlForeground: const Color(0xFF171717),
      menuBackground: const Color(0xF2FFFFFF),
      menuForeground: const Color(0xFF171717),
    );
  }
}

/// VidHub-inspired single movie detail layout. Series keep the existing layout
/// until their separate redesign batch.
class IosMovieDetailPage extends ConsumerStatefulWidget {
  const IosMovieDetailPage({
    required this.video,
    required this.root,
    super.key,
  });

  final HomeVideo video;
  final IndexedMedia root;

  @override
  ConsumerState<IosMovieDetailPage> createState() => _IosMovieDetailPageState();
}

class _IosMovieDetailPageState extends ConsumerState<IosMovieDetailPage> {
  final ScrollController _scrollController = ScrollController();
  int _detailRefresh = 0;
  bool _expandedOverview = false;
  String? _selectedPartKey;
  String? _selectedMediaSourceId;
  String? _mediaSourceItemId;
  bool _busy = false;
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

  IosMoviePiece _pickMoviePiece(
    List<IosMoviePiece> pieces,
    Map<MediaIdentity, PlaybackRecord> records,
    MediaIdentity entryIdentity,
  ) {
    if (_selectedPartKey != null) {
      for (final piece in pieces) {
        if (piece.key == _selectedPartKey) return piece;
      }
    }
    if (pieces.length == 1) return pieces.first;
    for (final piece in pieces) {
      if (piece.item.identity == entryIdentity) return piece;
    }
    IosMoviePiece? best;
    DateTime? bestAt;
    var bestPosition = -1;
    for (final piece in pieces) {
      final record = records[piece.item.identity];
      if (record == null ||
          record.watched ||
          record.position <= Duration.zero) {
        continue;
      }
      final progress = record.duration > Duration.zero
          ? record.position.inMilliseconds / record.duration.inMilliseconds
          : 0.0;
      if (progress >= .95) continue;
      final at = record.lastPlayedAt;
      var better = best == null;
      if (!better) {
        if (at != null && bestAt != null) {
          better = at.isAfter(bestAt);
        } else if (at != null && bestAt == null) {
          better = true;
        } else if (at == null && bestAt == null) {
          better = record.position.inMilliseconds > bestPosition;
        }
      }
      if (better) {
        best = piece;
        bestAt = at;
        bestPosition = record.position.inMilliseconds;
      }
    }
    if (best != null) return best;
    for (final piece in pieces) {
      if (records[piece.item.identity]?.watched != true) return piece;
    }
    return pieces.first;
  }

  void _openPlayer(IosPlaybackRequest request) {
    unawaited(context.push('/player', extra: request));
  }

  String? _resolveMediaSourceId(
    List<EmbyMediaSource> sources,
    IndexedMedia item,
  ) {
    if (sources.isEmpty) return null;
    if (_mediaSourceItemId == item.identity.localId &&
        _selectedMediaSourceId != null &&
        sources.any((source) => source.id == _selectedMediaSourceId)) {
      return _selectedMediaSourceId;
    }
    final preferred = item.remote?.mediaSourceId;
    if (preferred != null && sources.any((source) => source.id == preferred)) {
      return preferred;
    }
    return sources.first.id;
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) _showToast(sourceErrorMessage(error), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleFavorite(List<IosMoviePiece> pieces, bool favorite) =>
      _runAction(() async {
        final actions = ref.read(iosDetailActionsProvider);
        for (final piece in pieces) {
          await actions.setFavorite(piece.item.identity, !favorite);
        }
        if (mounted) _showToast(favorite ? '已取消收藏' : '已收藏');
      });

  Future<void> _toggleWatchlist(List<IosMoviePiece> pieces, bool watchlist) =>
      _runAction(() async {
        final actions = ref.read(iosDetailActionsProvider);
        for (final piece in pieces) {
          await actions.setWatchlist(piece.item.identity, !watchlist);
        }
        if (mounted) _showToast(watchlist ? '已移出想看' : '已加入想看');
      });

  Future<void> _markWatched(List<IosMoviePiece> pieces, bool watched) =>
      _runAction(() async {
        final actions = ref.read(iosDetailActionsProvider);
        var failed = 0;
        for (final piece in pieces) {
          failed += await actions.markWatched(piece.item.identity, watched);
        }
        if (!mounted) return;
        _showToast(
          failed == 0
              ? (watched ? '已标记为已观看' : '已标记为未观看')
              : '有 $failed 个条目未能写回远程服务器，本机状态已保存，请检查连接后重新操作。',
          error: failed > 0,
        );
      });

  Future<void> _rate(
    List<IosMoviePiece> pieces,
    String title,
    double? current,
  ) => _runAction(() async {
    final choice = await showIosRatingPicker(
      context: context,
      title: title,
      current: current,
    );
    if (choice == null || !mounted) return;
    final ids = [for (final piece in pieces) piece.item.identity];
    await ref.read(iosSetRatingProvider)(
      ids,
      choice.clear ? null : choice.rating,
    );
    if (!mounted) return;
    _showToast(
      choice.clear ? '已清除评级' : '已设为 ${choice.rating!.toStringAsFixed(0)} 星',
    );
  });

  Future<void> _clearHistory(List<IosMoviePiece> pieces) =>
      _runAction(() async {
        final failed = await ref.read(iosClearHistoryProvider)([
          for (final piece in pieces) piece.item.identity,
        ]);
        if (!mounted) return;
        _showToast(
          failed == 0 ? '已清除播放记录' : '有 $failed 个条目未能清除远程播放记录，本机播放记录已清除。',
          error: failed > 0,
        );
      });

  Future<void> _share(
    String title,
    String? overview,
    double? rating,
  ) => _runAction(() async {
    final year = widget.root.year;
    final text = [
      '$title${year != null ? ' ($year)' : ''}'
          '${rating != null && rating > 0 ? ' · ★${rating.toStringAsFixed(1)}' : ''}',
      if (overview != null && overview.trim().isNotEmpty) overview.trim(),
    ].join('\n');
    await ref.read(shareTextServiceProvider).share(text: text, subject: title);
    if (mounted) _showToast('已打开分享');
  });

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

  Future<void> _openMoreMenu(
    String title,
    String? overview,
    double? rating,
    double? userRating,
    List<IosMoviePiece> pieces,
    IosDetailPalette colors,
  ) async {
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
        await _markWatched(pieces, true);
      case IosDetailMenuAction.unwatched:
        await _markWatched(pieces, false);
      case IosDetailMenuAction.rating:
        await _rate(pieces, title, userRating);
      case IosDetailMenuAction.clearHistory:
        await _clearHistory(pieces);
      case IosDetailMenuAction.share:
        await _share(title, overview, rating);
      case IosDetailMenuAction.seasonWatched:
      case IosDetailMenuAction.seasonUnwatched:
      case IosDetailMenuAction.seasonClearHistory:
      case IosDetailMenuAction.seriesWatched:
      case IosDetailMenuAction.seriesUnwatched:
      case IosDetailMenuAction.seriesClearHistory:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    final entryRoot = widget.root;
    final work =
        ref.watch(iosMovieGroupProvider(entryRoot.identity)).value ??
        IosMovieWork.single(entryRoot);
    final root = work.root;
    final workTitle = work.title;
    final pieces = work.pieces;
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
    final related = video.source.kind.isRemoteVideoSource
        ? ref
                  .watch(
                    iosRelatedProvider((
                      identity: detailIdentity,
                      revision: revision,
                    )),
                  )
                  .value ??
              const <EmbySimilarItem>[]
        : const <EmbySimilarItem>[];
    final pieceRecords = <MediaIdentity, PlaybackRecord>{};
    for (final piece in pieces) {
      final fallback = piece.item.identity == video.item.identity
          ? video.entry.record
          : PlaybackRecord(identity: piece.item.identity);
      final async = ref.watch(playbackRecordProvider(piece.item.identity));
      pieceRecords[piece.item.identity] = _effectiveRecord(
        async.value,
        fallback,
      );
    }
    final selectedPiece = _pickMoviePiece(
      pieces,
      pieceRecords,
      video.item.identity,
    );
    final currentItem = selectedPiece.item;
    final currentDetailAsync =
        video.source.kind.isRemoteVideoSource &&
            currentItem.identity != detailIdentity
        ? ref.watch(
            embyDetailProvider((identity: currentItem.identity, refresh: 0)),
          )
        : detailAsync;
    final currentSnapshot = currentDetailAsync?.value;
    final currentDetail = currentItem.identity == detailIdentity
        ? detail
        : currentSnapshot?.detail;
    final record = pieceRecords[currentItem.identity]!;
    final mediaSources =
        currentDetail?.mediaSources ?? const <EmbyMediaSource>[];
    final selectedMediaSourceId = _resolveMediaSourceId(
      mediaSources,
      currentItem,
    );
    final selectedMediaSource = mediaSources
        .where((source) => source.id == selectedMediaSourceId)
        .firstOrNull;
    final hasLocalPoster = detail?.hasPoster ?? root.posterPath != null;
    final detailLoading = detailAsync?.isLoading == true && snapshot == null;
    final remoteArtwork = detailLoading
        ? null
        : ref
              .watch(
                iosMovieRemoteArtworkProvider((
                  identity: detailIdentity,
                  revision: revision,
                )),
              )
              .value;
    final coverArtwork = ref
        .watch(
          iosMovieCoverArtworkProvider((
            identity: detailIdentity,
            revision: revision,
            hasPoster: hasLocalPoster,
          )),
        )
        .value;
    final artwork = remoteArtwork ?? coverArtwork;
    final rawLogo = detail?.hasLogo == true
        ? ref
              .watch(
                iosMovieLogoProvider((
                  identity: detailIdentity,
                  revision: revision,
                )),
              )
              .value
        : null;
    final colors = artwork != null
        ? IosDetailPalette.fromAmbient(artwork.palette)
        : IosDetailPalette.of(context);
    final logoBytes =
        rawLogo != null && iosLogoContrasts(rawLogo, artwork?.palette)
        ? rawLogo.bytes
        : null;
    final prefsAsync = ref.watch(videoPreferencesProvider(detailIdentity));
    final prefs = prefsAsync.value;
    final favorite = prefs?.favorite ?? root.remote?.favorite == true;
    final watchlist = prefs?.watchlist ?? video.entry.watchlist;
    final currentUserRating = currentItem.identity == detailIdentity
        ? prefs?.rating
        : ref
              .watch(videoPreferencesProvider(currentItem.identity))
              .value
              ?.rating;
    final progress = record.duration.inMilliseconds > 0 ? record.progress : 0.0;
    final playLabel = record.watched
        ? '重新播放'
        : progress > .02 && record.position > Duration.zero
        ? '继续播放'
        : '播放';
    final overview = iosOverviewFor(video, root, detail);
    final genres = detail != null && detail.genres.isNotEmpty
        ? detail.genres
        : root.remote?.genres.isNotEmpty == true
        ? root.remote!.genres
        : video.genres;
    final rating = root.remote?.rating ?? video.providerRating;
    final media = MediaQuery.of(context);
    final screenWidth = media.size.width;
    final top = media.padding.top;
    final heroHeight = _heroExtent(media);
    final partTechnicalLine = _moviePartTechnicalLine(
      currentItem,
      currentDetail,
      record,
    );
    final metaLine = pieces.length > 1
        ? _moviePartsMetaLine(pieces, currentItem, currentDetail, record)
        : iosSecondMetaLine(detail, record);
    final fileCard = iosFileCardInfo(
      currentItem,
      currentDetail,
      pieces.length > 1
          ? [
              if (selectedPiece.label.isNotEmpty) selectedPiece.label,
              partTechnicalLine,
            ].where((value) => value.isNotEmpty).join(' · ')
          : metaLine,
    );
    final partCardWidth = math.min(166.0, (screenWidth - 40 - 12) / 2);
    final partStills =
        currentItem.identity != detailIdentity &&
            currentDetail != null &&
            currentDetail.backdropCount > 0
        ? currentDetail
        : null;
    final workStills = detail != null && detail.backdropCount > 0
        ? detail
        : null;
    final posterOnlyDetail = partStills == null && workStills == null
        ? (currentDetail?.hasPoster == true
              ? currentDetail
              : detail?.hasPoster == true
              ? detail
              : null)
        : null;
    final stillDetail = partStills ?? workStills ?? posterOnlyDetail;
    final stillCount = stillDetail == null
        ? 0
        : stillDetail.backdropCount > 0
        ? stillDetail.backdropCount
        : (stillDetail.hasPoster ? 1 : 0);
    final facts = detail == null ? const <String>[] : iosDetailFacts(detail);
    final stillRevision = math.max(
      stillDetail != null &&
              stillDetail == currentDetail &&
              currentItem.identity != detailIdentity
          ? currentSnapshot?.fetchedAt.millisecondsSinceEpoch ?? 0
          : 0,
      revision,
    );
    final tmdbRating = ref
        .watch(tmdbMovieMetadataProvider(detailIdentity))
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
              mediaType: 'movie',
              tmdbId: ratingTmdbId,
              imdbId: ratingImdbId,
            )),
          )
          .value;
    }
    final ratings = iosMovieRatings(detail, tmdbRating, externalRatings?.items);
    final showResume = !record.watched && record.position > Duration.zero;
    final progressFraction = record.watched
        ? 0.0
        : record.duration.inMilliseconds > 0
        ? record.progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final playHeight = showResume ? 60.0 : 52.0;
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
                onPressed: () => _openPlayer(
                  IosPlaybackRequest(
                    identity: currentItem.identity,
                    title: workTitle,
                    subtitle: pieces.length > 1 ? selectedPiece.label : null,
                    startAt: record.watched ? Duration.zero : null,
                    remoteMedia: widget.video.source.kind.isRemoteVideoSource,
                    source:
                        mediaSources.length > 1 && selectedMediaSource != null
                        ? iosPlaybackSourceFor(selectedMediaSource)
                        : null,
                  ),
                ),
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
                        pieces.length > 1
                            ? '上次播放到: ${selectedPiece.label} ${iosClock(record.position)}'
                            : '上次播放到: ${iosClock(record.position)}',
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
          onTap: _busy ? null : () => _toggleFavorite(pieces, favorite),
        ),
        const SizedBox(width: 14),
        IosDetailIconAction(
          key: const ValueKey('ios-detail-watchlist'),
          icon: watchlist ? CupertinoIcons.flag_fill : CupertinoIcons.flag,
          color: colors.label,
          semanticLabel: watchlist ? '移出想看' : '加入想看',
          onTap: _busy ? null : () => _toggleWatchlist(pieces, watchlist),
        ),
      ],
    );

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
                                    label: logoBytes != null ? workTitle : null,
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
                                                  workTitle,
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
                                            workTitle,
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
                                dateLabel: iosDateLabel(
                                  detail?.firstAirDate,
                                  root.year,
                                ),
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
                      if (overview.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(
                              () => _expandedOverview = !_expandedOverview,
                            ),
                            child: Text(
                              overview,
                              key: const ValueKey('ios-detail-overview'),
                              maxLines: _expandedOverview ? null : 3,
                              overflow: _expandedOverview
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.label,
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
                      if (pieces.length > 1) ...[
                        const SizedBox(height: 24),
                        IosDetailSectionHeader(
                          title: '分卷',
                          trailing: '共 ${pieces.length} 部',
                          colors: colors,
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          height: 134,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            physics: const BouncingScrollPhysics(),
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            itemCount: pieces.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 10),
                            itemBuilder: (context, index) {
                              final piece = pieces[index];
                              return _IosMoviePartCard(
                                key: ValueKey('ios-detail-part-${piece.key}'),
                                piece: piece,
                                source: video.source,
                                width: partCardWidth,
                                selected: piece.key == selectedPiece.key,
                                record: pieceRecords[piece.item.identity]!,
                                artwork: artwork,
                                colors: colors,
                                revision: revision,
                                onTap: () => setState(() {
                                  _selectedPartKey = piece.key;
                                  _expandedOverview = false;
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                      if (detail != null && detail.crew.isNotEmpty) ...[
                        const SizedBox(height: 24),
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
                      ],
                      if (detail != null && detail.cast.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        IosDetailSectionTitle('演员', colors: colors),
                        const SizedBox(height: 12),
                        IosDetailCastStrip(
                          sourceId: video.source.id,
                          people: detail.cast,
                          revision: revision,
                          colors: colors,
                          onTap: (person) => _openPerson(person, revision),
                        ),
                      ],
                      if (stillDetail != null) ...[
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
                          title: workTitle,
                          count: stillCount,
                          backdropCount: stillDetail.backdropCount,
                          hasPoster: stillDetail.hasPoster,
                          revision: stillRevision,
                          colors: colors,
                        ),
                      ],
                      if (genres.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        IosDetailSectionTitle('风格', colors: colors),
                        const SizedBox(height: 12),
                        IosDetailGenreChips(genres: genres, colors: colors),
                      ],
                      if (mediaSources.length > 1) ...[
                        const SizedBox(height: 24),
                        IosDetailSectionTitle('版本', colors: colors),
                        const SizedBox(height: 12),
                        IosDetailVersionStrip(
                          sources: mediaSources,
                          selectedId: selectedMediaSourceId,
                          colors: colors,
                          onSelected: (id) => setState(() {
                            _mediaSourceItemId = currentItem.identity.localId;
                            _selectedMediaSourceId = id;
                          }),
                        ),
                      ],
                      if (related.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        IosDetailSectionTitle('相关影片', colors: colors),
                        const SizedBox(height: 12),
                        IosRelatedStrip(
                          source: video.source,
                          items: related,
                          revision: revision,
                          colors: colors,
                          onOpen: _openRelated,
                        ),
                      ],
                      ...iosMediaInfoSection(currentDetail, colors),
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
            IosDetailTopBar(
              colors: colors,
              top: top,
              showScrim: _scrolled,
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
              onMore: () => _openMoreMenu(
                workTitle,
                overview,
                rating,
                currentUserRating,
                pieces,
                colors,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class IosDetailTopBar extends StatelessWidget {
  const IosDetailTopBar({
    required this.colors,
    required this.top,
    required this.showScrim,
    required this.onBack,
    required this.onMore,
    super.key,
  });

  final IosDetailPalette colors;
  final double top;
  final bool showScrim;
  final VoidCallback onBack;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SizedBox(
        height: top + 84,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (showScrim)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: const [0, .62, 1],
                      colors: [
                        colors.background.withValues(alpha: .98),
                        colors.background.withValues(alpha: .82),
                        colors.background.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            Positioned(
              top: top + 6,
              left: 14,
              right: 14,
              child: Row(
                children: [
                  IosGlassIconButton(
                    key: const ValueKey('ios-detail-back'),
                    icon: CupertinoIcons.chevron_back,
                    semanticLabel: '返回',
                    onPressed: onBack,
                    foregroundColor: colors.controlForeground,
                    tint: colors.controlFill,
                    borderColor: colors.dark
                        ? const Color(0x33FFFFFF)
                        : colors.border,
                    size: 40,
                    iconSize: 20,
                  ),
                  const Spacer(),
                  IosGlassIconButton(
                    key: const ValueKey('ios-detail-more'),
                    icon: CupertinoIcons.ellipsis,
                    semanticLabel: '更多',
                    onPressed: onMore,
                    foregroundColor: colors.controlForeground,
                    tint: colors.controlFill,
                    borderColor: colors.dark
                        ? const Color(0x33FFFFFF)
                        : colors.border,
                    size: 40,
                    iconSize: 20,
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

class IosDetailMetaLine extends StatelessWidget {
  const IosDetailMetaLine({
    required this.colors,
    required this.rating,
    required this.dateLabel,
    required this.genres,
    required this.contentRating,
    super.key,
  });

  final IosDetailPalette colors;
  final double? rating;
  final String? dateLabel;
  final List<String> genres;
  final String? contentRating;

  @override
  Widget build(BuildContext context) {
    final hasRating = rating != null && rating! > 0;
    final genreLabel = genres.join(',');
    if (!hasRating &&
        dateLabel == null &&
        genreLabel.isEmpty &&
        contentRating == null) {
      return const SizedBox.shrink();
    }
    final items = <Widget>[];
    void addSeparator() {
      if (items.isNotEmpty) {
        items.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              '|',
              style: TextStyle(
                color: colors.tertiary,
                fontSize: 13.5,
                height: 1.2,
              ),
            ),
          ),
        );
      }
    }

    if (hasRating) {
      addSeparator();
      items.add(
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.star_fill, size: 15, color: colors.star),
            const SizedBox(width: 4),
            Text(
              rating!.toStringAsFixed(1),
              style: TextStyle(
                color: colors.label,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.2,
              ),
            ),
          ],
        ),
      );
    }
    if (dateLabel != null) {
      addSeparator();
      items.add(
        Text(
          dateLabel!,
          style: TextStyle(color: colors.label, fontSize: 13.5, height: 1.2),
        ),
      );
    }
    if (genreLabel.isNotEmpty) {
      addSeparator();
      items.add(
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width - 130,
          ),
          child: Text(
            genreLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.label, fontSize: 13.5, height: 1.2),
          ),
        ),
      );
    }
    if (contentRating != null) {
      addSeparator();
      items.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: colors.secondary, width: 1),
          ),
          child: Text(
            contentRating!,
            style: TextStyle(
              color: colors.label,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              height: 1.1,
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 7,
        runSpacing: 6,
        children: items,
      ),
    );
  }
}

class IosDetailIconAction extends StatelessWidget {
  const IosDetailIconAction({
    required this.icon,
    required this.color,
    required this.semanticLabel,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final Color color;
  final String semanticLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(40, 40),
        onPressed: onTap,
        child: Icon(icon, size: 20, color: color),
      ),
    );
  }
}

class IosDetailSectionTitle extends StatelessWidget {
  const IosDetailSectionTitle(this.title, {required this.colors, super.key});

  final String title;
  final IosDetailPalette colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Semantics(
      header: true,
      child: Text(
        title,
        style: TextStyle(
          color: colors.label,
          fontSize: 17.5,
          height: 1.2,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}

class IosDetailSectionHeader extends StatelessWidget {
  const IosDetailSectionHeader({
    required this.title,
    required this.trailing,
    required this.colors,
    super.key,
  });

  final String title, trailing;
  final IosDetailPalette colors;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                color: colors.label,
                fontSize: 17.5,
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        Text(
          trailing,
          style: TextStyle(
            color: colors.secondary,
            fontSize: 12.5,
            height: 1.2,
          ),
        ),
      ],
    ),
  );
}

class IosDetailCastStrip extends StatelessWidget {
  const IosDetailCastStrip({
    required this.sourceId,
    required this.people,
    required this.revision,
    required this.colors,
    this.keyPrefix = 'ios-detail-cast',
    this.onTap,
    super.key,
  });

  final String sourceId;
  final List<EmbyPerson> people;
  final int revision;
  final IosDetailPalette colors;
  final String keyPrefix;
  final ValueChanged<EmbyPerson>? onTap;

  @override
  Widget build(BuildContext context) {
    final shown = people.take(24).toList(growable: false);
    return SizedBox(
      height: 128,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: shown.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final person = shown[index];
          return Semantics(
            button: onTap != null,
            label: onTap == null ? null : '查看${person.name}的人物资料',
            child: GestureDetector(
              key: ValueKey('$keyPrefix-$index'),
              behavior: HitTestBehavior.opaque,
              onTap: onTap == null ? null : () => onTap!(person),
              child: SizedBox(
                width: 78,
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox.square(
                        dimension: 68,
                        child: person.imageId == null
                            ? ColoredBox(
                                color: colors.card,
                                child: Icon(
                                  CupertinoIcons.person_fill,
                                  color: colors.tertiary,
                                  size: 26,
                                ),
                              )
                            : EmbyDetailImage(
                                sourceId: sourceId,
                                itemId: person.imageId!,
                                width: 220,
                                revision: revision,
                                person: true,
                              ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      person.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.label,
                        fontSize: 12,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      person.role,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.secondary,
                        fontSize: 10.5,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class IosDetailStillStrip extends StatelessWidget {
  const IosDetailStillStrip({
    required this.sourceId,
    required this.itemId,
    required this.title,
    required this.count,
    required this.revision,
    required this.colors,
    this.backdropCount,
    this.hasPoster = false,
    super.key,
  });

  final String sourceId, itemId, title;
  final int count, revision;
  final int? backdropCount;
  final bool hasPoster;
  final IosDetailPalette colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 112,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final backdropCount = this.backdropCount ?? count;
          final backdrop = backdropCount > 0;
          return Semantics(
            button: true,
            label: backdrop ? '查看第 ${index + 1} 张剧照' : '查看海报',
            child: GestureDetector(
              key: ValueKey('ios-detail-still-$index'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(
                Navigator.of(context, rootNavigator: true).push(
                  CupertinoPageRoute<void>(
                    fullscreenDialog: true,
                    builder: (_) => IosDetailStillViewer(
                      sourceId: sourceId,
                      itemId: itemId,
                      title: title,
                      count: count,
                      backdropCount: backdropCount,
                      hasPoster: hasPoster,
                      initialIndex: index,
                      revision: revision,
                    ),
                  ),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: SizedBox(
                  width: backdrop ? 196 : 78,
                  height: 110,
                  child: EmbyDetailImage(
                    sourceId: sourceId,
                    itemId: itemId,
                    backdrop: backdrop,
                    index: backdrop ? index : 0,
                    width: backdrop ? 480 : 300,
                    revision: revision,
                    fit: backdrop ? BoxFit.cover : BoxFit.contain,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Compact detail metadata chips shared by movie and series pages.
List<String> iosDetailFacts(EmbyDetail detail) => [
  if (detail.status?.trim().isNotEmpty == true) '状态：${detail.status!.trim()}',
  if (detail.companies.isNotEmpty)
    '制作公司：${detail.companies.take(3).join(' / ')}',
  if (detail.networks.isNotEmpty) '播出平台：${detail.networks.take(3).join(' / ')}',
  if (detail.countries.isNotEmpty) '地区：${detail.countries.take(3).join(' / ')}',
];

class IosDetailFacts extends StatelessWidget {
  const IosDetailFacts({required this.facts, required this.colors, super.key});

  final List<String> facts;
  final IosDetailPalette colors;

  @override
  Widget build(BuildContext context) => Wrap(
    key: const ValueKey('ios-detail-facts'),
    spacing: 8,
    runSpacing: 8,
    children: [
      for (var i = 0; i < facts.length; i++)
        Container(
          key: ValueKey('ios-detail-fact-$i'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: colors.border.withValues(alpha: .8),
              width: .5,
            ),
          ),
          child: Text(
            facts[i],
            style: TextStyle(
              color: colors.secondary,
              fontSize: 12,
              height: 1.2,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
    ],
  );
}

class IosDetailGenreChips extends StatelessWidget {
  const IosDetailGenreChips({
    required this.genres,
    required this.colors,
    super.key,
  });

  final List<String> genres;
  final IosDetailPalette colors;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          for (var i = 0; i < genres.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.chip,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: colors.border, width: 1),
              ),
              child: Text(
                genres[i],
                style: TextStyle(
                  color: colors.label,
                  fontSize: 14.5,
                  height: 1.1,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class IosRelatedStrip extends StatelessWidget {
  const IosRelatedStrip({
    super.key,
    required this.source,
    required this.items,
    required this.revision,
    required this.colors,
    required this.onOpen,
  });

  final MediaSource source;
  final List<EmbySimilarItem> items;
  final int revision;
  final IosDetailPalette colors;
  final ValueChanged<EmbySimilarItem> onOpen;

  @override
  Widget build(BuildContext context) {
    final shown = items.take(10).toList(growable: false);
    return SizedBox(
      height: 206,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: shown.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final item = shown[index];
          return Semantics(
            button: true,
            label: '相关影片 ${item.name}',
            child: GestureDetector(
              key: ValueKey('ios-detail-related-$index'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onOpen(item),
              child: SizedBox(
                width: 112,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 112,
                        height: 164,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (item.hasPoster)
                              EmbyDetailImage(
                                sourceId: source.id,
                                itemId: item.id,
                                width: 300,
                                revision: revision,
                              )
                            else
                              ColoredBox(
                                color: colors.card,
                                child: Icon(
                                  CupertinoIcons.chevron_right,
                                  size: 28,
                                  color: colors.tertiary,
                                ),
                              ),
                            if (item.rating != null)
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xCC111111),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    item.rating!.toStringAsFixed(1),
                                    style: const TextStyle(
                                      color: Color(0xFFFFFFFF),
                                      fontSize: 11,
                                      height: 1.1,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.label,
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.year != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '${item.year}',
                        style: TextStyle(
                          color: colors.secondary,
                          fontSize: 11,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class IosDetailVersionStrip extends StatelessWidget {
  const IosDetailVersionStrip({
    required this.sources,
    required this.selectedId,
    required this.colors,
    required this.onSelected,
    super.key,
  });

  final List<EmbyMediaSource> sources;
  final String? selectedId;
  final IosDetailPalette colors;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('ios-detail-versions'),
    height: 56,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: sources.length,
      separatorBuilder: (_, _) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final source = sources[index];
        final selected = source.id == selectedId;
        final title = iosMediaSourceTitle(source, index);
        final detail = iosMediaSourceDetail(source);
        return Semantics(
          button: true,
          selected: selected,
          label: '播放版本 ${index + 1}，$title${detail.isEmpty ? '' : '，$detail'}',
          excludeSemantics: true,
          child: GestureDetector(
            key: ValueKey('ios-detail-version-${source.id}'),
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelected(source.id),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              constraints: const BoxConstraints(minWidth: 96, maxWidth: 220),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? colors.label : colors.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: selected ? colors.label : colors.border,
                  width: 1,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: selected ? colors.background : colors.label,
                      fontSize: 13,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: selected
                            ? colors.background.withValues(alpha: .72)
                            : colors.secondary,
                        fontSize: 11,
                        height: 1.15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _MediaInfoCardData {
  const _MediaInfoCardData(this.title, this.icon, this.rows);

  final String title;
  final IconData icon;
  final List<({String label, String value})> rows;
}

List<Widget> iosMediaInfoSection(EmbyDetail? detail, IosDetailPalette colors) {
  final cards = detail == null
      ? const <_MediaInfoCardData>[]
      : _mediaInfoCards(detail);
  if (cards.isEmpty) return const [];
  final maxRows = cards.fold<int>(
    0,
    (value, card) => math.max(value, card.rows.length),
  );
  final cardHeight = 70.0 + maxRows * 22.0;
  return [
    const SizedBox(height: 24),
    IosDetailSectionTitle('音视频字幕信息', colors: colors),
    const SizedBox(height: 12),
    SizedBox(
      height: cardHeight,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: cards.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) => _MediaInfoCard(
          key: ValueKey('ios-detail-media-card-$index'),
          data: cards[index],
          colors: colors,
        ),
      ),
    ),
  ];
}

List<_MediaInfoCardData> _mediaInfoCards(EmbyDetail detail) {
  final cards = <_MediaInfoCardData>[];
  final videos = detail.streams.where((s) => s.type == 'video').toList();
  final audios = detail.streams.where((s) => s.type == 'audio').toList();
  final subtitles = detail.streams.where((s) => s.type == 'subtitle').toList();
  for (var i = 0; i < videos.length; i++) {
    final s = videos[i];
    final rows = <({String label, String value})>[];
    String? add(String label, String? value) =>
        value != null && value.trim().isNotEmpty ? value.trim() : null;
    void row(String label, String? value) {
      final text = add(label, value);
      if (text != null) rows.add((label: label, value: text));
    }

    final display = s.displayTitle;
    final title = s.title;
    row('标题', display);
    if (title != null && title != display) row('内嵌标题', title);
    row('语言', iosLanguageLabel(s.language));
    row('编码', s.codec?.toUpperCase());
    row('配置文件', s.profile);
    row('等级', s.level?.toString());
    final width = s.width;
    final height = s.height;
    row('分辨率', width != null && height != null ? '${width}x$height' : null);
    row('宽高比', s.aspectRatio);
    row('帧率', s.frameRate?.toStringAsFixed(1));
    final videoBitrate = s.bitrate;
    row(
      '比特率',
      videoBitrate == null ? null : '${(videoBitrate / 1000).round()} kbps',
    );
    row('视频范围', s.videoRange);
    final bitDepth = s.bitDepth;
    row('位深度', bitDepth == null ? null : '$bitDepth bit');
    row('像素格式', s.pixelFormat);
    row('参考帧', s.refFrames?.toString());
    if (rows.isNotEmpty) {
      cards.add(
        _MediaInfoCardData(
          videos.length > 1 ? '视频 ${i + 1}' : '视频',
          CupertinoIcons.videocam_fill,
          rows,
        ),
      );
    }
  }
  for (var i = 0; i < audios.length; i++) {
    final s = audios[i];
    final rows = <({String label, String value})>[];
    void row(String label, String? value) {
      if (value != null && value.trim().isNotEmpty) {
        rows.add((label: label, value: value.trim()));
      }
    }

    final display = s.displayTitle;
    final title = s.title;
    row('标题', display);
    if (title != null && title != display) row('内嵌标题', title);
    row('语言', iosLanguageLabel(s.language));
    row('编码', s.codec?.toUpperCase());
    row('声道布局', s.channelLayout);
    row('声道数', s.channels == null ? null : '${s.channels} ch');
    row('采样率', s.sampleRate == null ? null : '${s.sampleRate} Hz');
    row('配置文件', s.profile);
    final audioBitrate = s.bitrate;
    row(
      '比特率',
      audioBitrate == null ? null : '${(audioBitrate / 1000).round()} kbps',
    );
    row('默认', s.isDefault ? '是' : null);
    if (rows.isNotEmpty) {
      cards.add(
        _MediaInfoCardData(
          audios.length > 1 ? '音频 ${i + 1}' : '音频',
          CupertinoIcons.music_note,
          rows,
        ),
      );
    }
  }
  for (var i = 0; i < subtitles.length; i++) {
    final s = subtitles[i];
    final rows = <({String label, String value})>[];
    void row(String label, String? value) {
      if (value != null && value.trim().isNotEmpty) {
        rows.add((label: label, value: value.trim()));
      }
    }

    final display = s.displayTitle;
    final title = s.title;
    row('标题', display);
    if (title != null && title != display) row('内嵌标题', title);
    row('语言', iosLanguageLabel(s.language));
    row('编码', s.codec?.toUpperCase());
    row('默认', s.isDefault ? '是' : null);
    row('强制', s.isForced ? '是' : null);
    row('外部', s.isExternal ? '是' : null);
    if (rows.isNotEmpty) {
      cards.add(
        _MediaInfoCardData(
          subtitles.length > 1 ? '字幕 ${i + 1}' : '字幕',
          CupertinoIcons.captions_bubble,
          rows,
        ),
      );
    }
  }
  return cards;
}

class _MediaInfoCard extends StatelessWidget {
  const _MediaInfoCard({required this.data, required this.colors, super.key});

  final _MediaInfoCardData data;
  final IosDetailPalette colors;

  @override
  Widget build(BuildContext context) {
    final width = math.min(232.0, MediaQuery.sizeOf(context).width * .53);
    return Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(data.icon, size: 16, color: colors.label),
              const SizedBox(width: 8),
              Text(
                data.title,
                style: TextStyle(
                  color: colors.label,
                  fontSize: 16,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in data.rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${row.label}: ',
                            style: TextStyle(color: colors.secondary),
                          ),
                          TextSpan(
                            text: row.value,
                            style: TextStyle(color: colors.label),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, height: 1.25),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class IosDetailFileCard extends StatelessWidget {
  const IosDetailFileCard({
    required this.colors,
    required this.fileName,
    required this.metaLine,
    super.key,
  });

  final IosDetailPalette colors;
  final String fileName;
  final String metaLine;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('ios-detail-file-card'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border, width: 1),
      ),
      child: Column(
        children: [
          Text(
            fileName,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.label,
              fontSize: 13,
              height: 1.25,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (metaLine.isNotEmpty) ...[
            const SizedBox(height: 7),
            Text(
              metaLine,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.label.withValues(alpha: .92),
                fontSize: 12,
                height: 1.25,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class IosDetailMoreMenu extends StatelessWidget {
  const IosDetailMoreMenu({
    required this.colors,
    required this.onSelected,
    this.showSeriesBatch = false,
    this.hasSeason = false,
    this.userRating,
    super.key,
  });

  final IosDetailPalette colors;
  final ValueChanged<IosDetailMenuAction> onSelected;
  final bool showSeriesBatch;
  final bool hasSeason;
  final double? userRating;

  @override
  Widget build(BuildContext context) {
    final items = <(IosDetailMenuAction, IconData, String, String)>[
      (
        IosDetailMenuAction.watched,
        CupertinoIcons.flag,
        '标记为已观看',
        'ios-detail-more-watched',
      ),
      (
        IosDetailMenuAction.unwatched,
        CupertinoIcons.flag_slash,
        '标记为未观看',
        'ios-detail-more-unwatched',
      ),
      (
        IosDetailMenuAction.rating,
        userRating == null ? CupertinoIcons.star : CupertinoIcons.star_fill,
        userRating == null ? '评级' : '我的评级 ${userRating!.toStringAsFixed(0)} 星',
        'ios-detail-more-rating',
      ),
      (
        IosDetailMenuAction.clearHistory,
        CupertinoIcons.clock,
        '清除播放记录',
        'ios-detail-more-clear-history',
      ),
      if (showSeriesBatch && hasSeason) ...[
        (
          IosDetailMenuAction.seasonWatched,
          CupertinoIcons.checkmark_seal,
          '标记本季为已观看',
          'ios-detail-more-season-watched',
        ),
        (
          IosDetailMenuAction.seasonUnwatched,
          CupertinoIcons.checkmark_seal,
          '标记本季为未观看',
          'ios-detail-more-season-unwatched',
        ),
        (
          IosDetailMenuAction.seasonClearHistory,
          CupertinoIcons.clock,
          '清除本季播放记录',
          'ios-detail-more-season-clear-history',
        ),
      ],
      if (showSeriesBatch) ...[
        (
          IosDetailMenuAction.seriesWatched,
          CupertinoIcons.checkmark_seal_fill,
          '标记整部为已观看',
          'ios-detail-more-series-watched',
        ),
        (
          IosDetailMenuAction.seriesUnwatched,
          CupertinoIcons.checkmark_seal,
          '标记整部为未观看',
          'ios-detail-more-series-unwatched',
        ),
        (
          IosDetailMenuAction.seriesClearHistory,
          CupertinoIcons.clock,
          '清除整部播放记录',
          'ios-detail-more-series-clear-history',
        ),
      ],
      (
        IosDetailMenuAction.share,
        CupertinoIcons.share,
        '分享',
        'ios-detail-more-share',
      ),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
        child: Container(
          key: const ValueKey('ios-detail-more-menu'),
          width: 232,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            color: colors.menuBackground,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x4DFFFFFF), width: .7),
            boxShadow: const [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in items)
                Semantics(
                  button: true,
                  label: item.$3,
                  child: GestureDetector(
                    key: ValueKey(item.$4),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelected(item.$1),
                    child: SizedBox(
                      height: 52,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          children: [
                            Icon(
                              item.$2,
                              size: 20,
                              color: colors.menuForeground,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                item.$3,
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
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosZoomableStill extends StatefulWidget {
  const _IosZoomableStill({required this.child, super.key});

  final Widget child;

  @override
  State<_IosZoomableStill> createState() => _IosZoomableStillState();
}

class _IosZoomableStillState extends State<_IosZoomableStill> {
  final _controller = TransformationController();
  double _scale = 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InteractiveViewer(
    transformationController: _controller,
    minScale: 1,
    maxScale: 4,
    panEnabled: _scale > 1.01,
    onInteractionUpdate: (_) {
      final next = _controller.value.getMaxScaleOnAxis();
      if ((next - _scale).abs() > .02) setState(() => _scale = next);
    },
    child: widget.child,
  );
}

class IosDetailStillViewer extends StatefulWidget {
  const IosDetailStillViewer({
    required this.sourceId,
    required this.itemId,
    required this.title,
    required this.count,
    required this.initialIndex,
    required this.revision,
    this.backdropCount,
    this.hasPoster = false,
    super.key,
  });

  final String sourceId, itemId, title;
  final int count, initialIndex, revision;
  final int? backdropCount;
  final bool hasPoster;

  @override
  State<IosDetailStillViewer> createState() => IosDetailStillViewerState();
}

class IosDetailStillViewerState extends State<IosDetailStillViewer> {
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
        color: const Color(0xFF000000),
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.count,
              onPageChanged: (value) => setState(() => _index = value),
              itemBuilder: (_, index) {
                final backdrop = (widget.backdropCount ?? widget.count) > 0;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 96),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: backdrop ? 16 / 9 : 2 / 3,
                      child: _IosZoomableStill(
                        key: ValueKey('ios-still-zoom-$index'),
                        child: EmbyDetailImage(
                          sourceId: widget.sourceId,
                          itemId: widget.itemId,
                          backdrop: backdrop,
                          index: backdrop ? index : 0,
                          width: backdrop ? 1280 : 720,
                          revision: widget.revision,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                  ),
                );
              },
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
                    foregroundColor: const Color(0xFFFFFFFF),
                    tint: const Color(0x73000000),
                    borderColor: const Color(0x40FFFFFF),
                    size: 40,
                    iconSize: 17,
                  ),
                  const Spacer(),
                  Text(
                    '${_index + 1} / ${widget.count}',
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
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
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFFFFFFF),
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < widget.count; i++)
                        Container(
                          width: 7,
                          height: 7,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == _index
                                ? const Color(0xFFFFFFFF)
                                : const Color(0x66FFFFFF),
                          ),
                        ),
                    ],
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

String iosClock(Duration value) {
  final total = value.inSeconds.clamp(0, 359999);
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

List<MediaRating> iosMovieRatings(
  EmbyDetail? detail,
  double? tmdbRating,
  List<MediaRating>? external,
) {
  if (external != null && external.isNotEmpty) return external;
  final values = <MediaRating>[
    for (final rating in detail?.ratings ?? const <EmbyRating>[])
      MediaRating(
        source: rating.source,
        value: rating.value,
        percent: rating.percent,
      ),
  ];
  final hasTmdb = values.any((rating) {
    final key = rating.source.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    return key == 'tmdb' || key == 'themoviedb';
  });
  if (!hasTmdb && tmdbRating != null && tmdbRating.isFinite && tmdbRating > 0) {
    values.add(MediaRating(source: 'tmdb', value: tmdbRating));
  }
  return values.where((rating) => rating.value > 0).toList(growable: false);
}

String iosOverviewFor(HomeVideo video, IndexedMedia root, EmbyDetail? detail) {
  final original = video.item;
  return (original.overview?.trim().isNotEmpty == true
          ? original.overview!.trim()
          : root.overview?.trim().isNotEmpty == true
          ? root.overview!.trim()
          : detail?.overview?.trim()) ??
      '';
}

String? iosDateLabel(String? firstAirDate, int? year) {
  final raw = firstAirDate?.trim();
  if (raw != null && raw.isNotEmpty) {
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) {
      final local = parsed.toLocal();
      return '${local.year}/${local.month}/${local.day}';
    }
    final match = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})').firstMatch(raw);
    if (match != null) {
      return '${match.group(1)}/${int.parse(match.group(2)!)}/${int.parse(match.group(3)!)}';
    }
  }
  return year?.toString();
}

String iosFormatDuration(Duration value) {
  final minutes = value.inMinutes;
  if (minutes <= 0) return '';
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  if (hours == 0) return '$rest分钟';
  return rest == 0 ? '$hours小时' : '$hours小时 $rest分钟';
}

String iosFormatSize(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final decimals = unit >= 3
      ? 2
      : unit >= 2
      ? 1
      : 0;
  return '${value.toStringAsFixed(decimals)} ${units[unit]}';
}

String? iosResolution(EmbyTechnicalInfo? technical) {
  final width = technical?.width;
  final height = technical?.height;
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  final short = math.min(width, height);
  final long = math.max(width, height);
  return long >= 3800 ? '4K' : '${short}p';
}

String iosSecondMetaLine(EmbyDetail? detail, PlaybackRecord record) {
  final technical = detail?.technical;
  final totalMs = technical?.durationMs;
  final duration = totalMs != null && totalMs > 0
      ? Duration(milliseconds: totalMs)
      : record.duration;
  final parts = <String>[
    if (duration.inMinutes > 0) iosFormatDuration(duration),
    if (iosFormatSize(technical?.size).isNotEmpty)
      iosFormatSize(technical?.size),
    [
      iosResolution(technical) ?? '',
      (technical?.videoCodec ?? '').toUpperCase(),
    ].where((value) => value.isNotEmpty).join(' '),
  ].where((value) => value.isNotEmpty).toList();
  return parts.join(' · ');
}

({String fileName, String metaLine})? iosFileCardInfo(
  IndexedMedia root,
  EmbyDetail? detail,
  String secondLine,
) {
  final fileNameRaw = detail?.mediaFileName;
  final technical = detail?.technical;
  final year = root.year;
  final base = year != null ? '${root.title} ($year)' : root.title;
  final resolution = iosResolution(technical);
  final container = technical?.container?.toLowerCase();
  final fallbackName =
      [base, ?resolution].join(' - ') +
      (container != null && container.isNotEmpty ? '.$container' : '');
  var fileName = fileNameRaw != null && fileNameRaw.trim().isNotEmpty
      ? fileNameRaw.trim()
      : fallbackName;
  if (container != null &&
      container.isNotEmpty &&
      !fileName.toLowerCase().endsWith('.$container') &&
      !RegExp(r'\.[a-z0-9]{2,5}$', caseSensitive: false).hasMatch(fileName)) {
    fileName = '$fileName.$container';
  }
  final meta = [if (secondLine.isNotEmpty) secondLine.replaceAll(' · ', ' ')]
      .join();
  if (fileName.isEmpty && meta.isEmpty) return null;
  return (fileName: fileName, metaLine: meta);
}

String? iosLanguageLabel(String? value) {
  final raw = value?.trim();
  if (raw == null || raw.isEmpty) return null;
  final key = raw.toLowerCase();
  return switch (key) {
    'chi' || 'zho' || 'zh' || 'chs' || 'cht' || 'chinese' => '中文',
    'zhs' || 'zhcn' || 'zhhans' => '简体中文',
    'zht' || 'zhtw' || 'zhhant' => '繁体中文',
    'eng' || 'en' || 'english' => '英语',
    'jpn' || 'ja' || 'japanese' => '日语',
    'kor' || 'ko' || 'korean' => '韩语',
    'fra' || 'fre' || 'fr' || 'french' => '法语',
    'deu' || 'ger' || 'de' || 'german' => '德语',
    'spa' || 'es' || 'spanish' => '西班牙语',
    _ => raw,
  };
}

String _moviePartTechnicalLine(
  IndexedMedia item,
  EmbyDetail? detail,
  PlaybackRecord record,
) {
  final technical = detail?.technical;
  final durationMs =
      technical?.durationMs ??
      item.remote?.durationMs ??
      record.duration.inMilliseconds;
  final duration = Duration(milliseconds: durationMs > 0 ? durationMs : 0);
  final size = (technical?.size ?? 0) > 0
      ? technical?.size
      : (item.bytes > 0 ? item.bytes : null);
  final resolution =
      iosResolution(technical) ??
      (item.remote?.resolution?.trim().isNotEmpty == true
          ? item.remote!.resolution!.trim()
          : null);
  final codec = technical?.videoCodec?.trim().isNotEmpty == true
      ? technical!.videoCodec!.trim()
      : item.remote?.videoCodec?.trim();
  return [
    if (duration.inMinutes > 0) iosFormatDuration(duration),
    if (size != null && iosFormatSize(size).isNotEmpty) iosFormatSize(size),
    [
      resolution ?? '',
      (codec ?? '').toUpperCase(),
    ].where((value) => value.isNotEmpty).join(' '),
  ].where((value) => value.isNotEmpty).join(' · ');
}

String _moviePartsMetaLine(
  List<IosMoviePiece> pieces,
  IndexedMedia current,
  EmbyDetail? currentDetail,
  PlaybackRecord record,
) {
  var totalDurationMs = 0;
  var totalSize = 0;
  for (final piece in pieces) {
    final duration = piece.item.remote?.durationMs ?? 0;
    totalDurationMs += duration > 0 ? duration : 0;
    if (piece.item.bytes > 0) totalSize += piece.item.bytes;
  }
  final currentTechnical = currentDetail?.technical;
  if (totalDurationMs <= 0 && currentTechnical?.durationMs != null) {
    totalDurationMs = currentTechnical!.durationMs!;
  }
  if (totalSize <= 0 && (currentTechnical?.size ?? 0) > 0) {
    totalSize = currentTechnical!.size!;
  }
  final resolution =
      iosResolution(currentTechnical) ??
      (current.remote?.resolution?.trim().isNotEmpty == true
          ? current.remote!.resolution!.trim()
          : null);
  final codec = currentTechnical?.videoCodec?.trim().isNotEmpty == true
      ? currentTechnical!.videoCodec!.trim()
      : current.remote?.videoCodec?.trim();
  return [
    '共 ${pieces.length} 部',
    if (totalDurationMs > 0)
      iosFormatDuration(Duration(milliseconds: totalDurationMs)),
    if (totalSize > 0) iosFormatSize(totalSize),
    [
      resolution ?? '',
      (codec ?? '').toUpperCase(),
    ].where((value) => value.isNotEmpty).join(' '),
  ].where((value) => value.isNotEmpty).join(' · ');
}

class _IosMoviePartCard extends StatelessWidget {
  const _IosMoviePartCard({
    required this.piece,
    required this.source,
    required this.width,
    required this.selected,
    required this.record,
    required this.artwork,
    required this.colors,
    required this.revision,
    required this.onTap,
    super.key,
  });

  final IosMoviePiece piece;
  final MediaSource source;
  final double width;
  final bool selected;
  final PlaybackRecord record;
  final IosMovieArtwork? artwork;
  final IosDetailPalette colors;
  final int revision;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final progress = record.watched
        ? 1.0
        : record.duration.inMilliseconds > 0
        ? record.progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final label = piece.label.isEmpty ? '第${piece.ordinal}部' : piece.label;
    final placeholder = artwork != null && artwork!.bytes.isNotEmpty
        ? Image.memory(
            artwork!.bytes,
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
                  item: piece.item,
                  record: record,
                  createdAt: DateTime(2000),
                ),
              ),
              landscape: true,
            ),
          )
        : IosHomeArtworkPlaceholder(
            video: HomeVideo(
              source: source,
              entry: VideoLibraryEntry(
                item: piece.item,
                record: record,
                createdAt: DateTime(2000),
              ),
            ),
            landscape: true,
          );
    final thumbnailHeight = width * 9 / 16;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$label${record.watched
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
                        item: piece.item,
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
                label,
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
