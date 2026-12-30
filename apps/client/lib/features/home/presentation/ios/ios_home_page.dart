import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart'
    show Brightness, Colors, LinearGradient, Theme;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media_source.dart';
import '../../../../domain/video_library.dart';
import '../../../../shell/ios_dock.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../sources/application/emby_library_providers.dart';
import '../../../sources/application/ios_server_backend.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/presentation/ios/ios_source_error.dart';
import '../../application/ios_movie_work.dart';
import '../../../sources/presentation/ios/ios_source_actions.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../../sources/presentation/media_server_brand_mark.dart';
import '../../application/home_providers.dart';
import '../../application/ios_detail_artwork_providers.dart';
import '../../application/ios_home_providers.dart';
import '../../data/home_repository.dart';
import '../../domain/home_snapshot.dart';
import 'ios_home_navigation.dart';
import 'ios_home_widgets.dart';

const _iosHomeCollections = <(HomeCollection, String)>[
  (HomeCollection.continueWatching, '继续观看'),
  (HomeCollection.recentSeries, '最近添加'),
  (HomeCollection.highRated, '高分精选'),
  (HomeCollection.seriesRecommendations, '剧集推荐'),
  (HomeCollection.recentlyPlayed, '最近播放'),
];

const _posterWidth = 132.0;
const _continueWidth = iosHomeContinueWidth;

class _IosHomeRow {
  const _IosHomeRow({
    required this.collection,
    required this.title,
    required this.items,
    required this.loading,
  });

  final HomeCollection collection;
  final String title;
  final List<HomeVideo> items;
  final bool loading;
}

/// iOS 首页: warm featured hero, continue watching, recently added, high-rated
/// picks, series recommendations and recently played rows.
///
/// All recommendation scoring, filtering, progress and collection queries stay
/// in the shared desktop providers; this page only applies iOS presentation and
/// restricts content to connected remote video sources.
class IosHomePage extends ConsumerStatefulWidget {
  const IosHomePage({super.key});

  @override
  ConsumerState<IosHomePage> createState() => _IosHomePageState();
}

class _IosHomePageState extends ConsumerState<IosHomePage> {
  final _scroll = ScrollController();
  late final IosHomeScrollToTop _scrollHome;
  double _lastScrollOffset = 0;
  bool _scrolled = false;
  bool _statusOverHero = true;
  int _heroPage = 0;
  IosMovieArtwork? _lastHeroArtwork;
  bool _adding = false;
  String? _addError;

  @override
  void initState() {
    super.initState();
    _scrollHome = ref.read(iosHomeScrollToTopProvider)..attach(_scrollToTop);
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollHome.detach();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
      return;
    }
    unawaited(
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 480),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _onScroll() {
    if (!_scroll.hasClients || !mounted) return;
    final offset = _scroll.offset;
    final delta = offset - _lastScrollOffset;
    _lastScrollOffset = offset;
    final dock = ref.read(iosDockCollapsedProvider.notifier);
    if (offset <= 2) {
      dock.expand();
    } else if (delta > 1.5 && offset > 96) {
      dock.collapse();
    }
    final next = offset > 190;
    final overHero =
        offset < iosHomeHeroHeight(context) - MediaQuery.paddingOf(context).top;
    if (next != _scrolled || overHero != _statusOverHero) {
      setState(() {
        _scrolled = next;
        _statusOverHero = overHero;
      });
    }
  }

  Future<void> _addServer() async {
    if (_adding) return;
    setState(() {
      _adding = true;
      _addError = null;
    });
    try {
      await showIosAddServerFlow(context);
    } catch (error) {
      if (mounted) setState(() => _addError = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _refreshHome({bool retrySeeds = false, bool sync = true}) async {
    if (sync) {
      final source = ref.read(iosActiveSourceProvider);
      if (source != null) {
        await ref.read(sourceScansProvider.notifier).scan(source.id);
        if (!mounted) return;
      }
    }
    try {
      ref.invalidate(sourcesProvider);
      await ref.read(sourcesProvider.future);
    } catch (_) {
      // The visible error state below carries the failure and retry action.
    }
    if (!mounted) return;
    ref.invalidate(sidebarSourcesProvider);
    ref.invalidate(sourceReachabilityProvider);
    ref.invalidate(homeThresholdProvider);
    ref.invalidate(homeRecommendationProvider);
    ref.invalidate(iosHomeActiveRecommendationProvider);
    ref.invalidate(homeRecommendationCandidatesProvider);
    ref.invalidate(homeVideoPageProvider);
    ref.invalidate(homeSourceStatsProvider);
    ref.invalidate(homeOfflineIDsProvider);
    ref.invalidate(iosHomeLibraryDataProvider);
    final activeSource = ref.read(iosActiveSourceProvider);
    if (activeSource != null) {
      ref.invalidate(embyVideoSnapshotProvider(activeSource.id));
    }
    if (retrySeeds) ref.invalidate(homeSeedProvider);
  }

  Future<void> _openLibraryMenu(
    MediaSource? active,
    List<MediaSource> sources,
  ) async {
    final scanBusy =
        active != null &&
        (ref.read(sourceScansProvider)[active.id]?.busy ?? false);
    final result = await showGeneralDialog<_IosLibraryMenuResult>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: '关闭媒体库菜单',
      barrierColor: Colors.black.withValues(alpha: .06),
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => _IosLibraryMenuOverlay(
        active: active,
        others: sources
            .where((source) => source.id != active?.id)
            .toList(growable: false),
        topInset: MediaQuery.paddingOf(context).top,
        settingsEnabled: !scanBusy,
      ),
      transitionBuilder: (_, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(context)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween(begin: .96, end: 1.0).animate(curved),
            alignment: Alignment.topLeft,
            child: child,
          ),
        );
      },
    );
    if (!mounted || result == null) return;
    switch (result.action) {
      case _IosLibraryMenuAction.add:
        await _addServer();
      case _IosLibraryMenuAction.refresh:
        HapticFeedback.selectionClick();
        await _refreshHome(retrySeeds: true);
      case _IosLibraryMenuAction.settings:
        if (active == null) return;
        final saved = await showIosSourceSettings(context, active);
        if (!mounted || saved == null) return;
        await _refreshHome(sync: saved);
      case _IosLibraryMenuAction.switchSource:
        final source = result.source;
        if (source == null) return;
        HapticFeedback.selectionClick();
        ref.read(iosActiveSourceIdProvider.notifier).select(source.id);
        ref.read(iosDockCollapsedProvider.notifier).expand();
        if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  void _openDetail(HomeVideo video) {
    unawaited(context.push(iosWorkDetailLocation(video), extra: video));
  }

  void _openRowCollection(_IosHomeRow row, MediaSource source) {
    final boardBacked =
        row.collection == HomeCollection.highRated ||
        row.collection == HomeCollection.seriesRecommendations;
    final initialItems = boardBacked
        ? ref.read(iosHomeCollectionProvider(row.collection)).items
        : null;
    unawaited(
      context.push(
        iosCollectionLocation(
          sourceId: source.id,
          collection: row.collection,
          title: row.title,
        ),
        extra: IosCollectionArgs(
          sourceName: source.name,
          initialItems: initialItems,
        ),
      ),
    );
  }

  void _openBrowse(
    MediaSource source, {
    String? libraryId,
    String? title,
    LibraryWatchFilter? filter,
    VideoLibrarySort? sort,
    String? genre,
  }) {
    unawaited(
      context.push(
        iosBrowseLocation(
          sourceId: source.id,
          libraryId: libraryId,
          title: title,
          filter: filter,
          sort: sort,
          genre: genre,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final topBarHeight = top + 60;

    final remoteAsync = ref.watch(iosRemoteSourcesProvider);
    final remoteSources = (remoteAsync.value ?? const <MediaSource>[])
        .where(HomeRepository.accepts)
        .toList(growable: false);
    final activeSource = ref.watch(iosActiveSourceProvider);

    final recommendationAsync = ref.watch(iosHomeActiveRecommendationProvider);
    final board = recommendationAsync.value;
    final heroItems = board == null
        ? const <HomeVideo>[]
        : dedupeIosMovieWorkCards(board.hero).take(7).toList(growable: false);
    final heroIndex = heroItems.isEmpty
        ? 0
        : _heroPage.clamp(0, heroItems.length - 1);
    final currentHero = heroItems.isEmpty ? null : heroItems[heroIndex];
    IosMovieArtwork? heroArtwork;
    var heroLoading = false;
    if (currentHero != null) {
      final heroRevision =
          currentHero.source.lastScan?.millisecondsSinceEpoch ?? 0;
      final remoteHero = ref.watch(
        iosMovieRemoteArtworkProvider((
          identity: currentHero.item.identity,
          revision: heroRevision,
        )),
      );
      final coverHero = ref.watch(
        iosMovieCoverArtworkProvider((
          identity: currentHero.item.identity,
          revision: heroRevision,
          hasPoster: currentHero.item.posterPath != null,
        )),
      );
      heroArtwork = remoteHero.value ?? coverHero.value;
      heroLoading = remoteHero.isLoading || coverHero.isLoading;
    }
    final displayedHeroArtwork = heroItems.isEmpty
        ? null
        : heroArtwork ?? (heroLoading ? _lastHeroArtwork : null);
    final heroAmbient = displayedHeroArtwork?.palette;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (heroArtwork != null && heroArtwork != _lastHeroArtwork) {
        setState(() => _lastHeroArtwork = heroArtwork);
      } else if (heroItems.isEmpty && _lastHeroArtwork != null) {
        setState(() => _lastHeroArtwork = null);
      }
      ref
          .read(iosHomeAmbientProvider.notifier)
          .update(heroItems.isEmpty ? null : heroAmbient);
    });
    final scans = ref.watch(sourceScansProvider);
    final reachable = activeSource == null
        ? null
        : ref.watch(sourceReachabilityProvider).value?[activeSource.id];
    final activeSeed = activeSource == null
        ? null
        : ref.watch(homeSeedProvider(activeSource.id));
    final libraryDataAsync = ref.watch(iosHomeLibraryDataProvider);
    final libraryData = libraryDataAsync.value ?? IosHomeLibraryData.empty;

    final rows = <_IosHomeRow>[];
    final errorMap = <String, String>{};
    var rowLoading = false;
    for (final (collection, title) in _iosHomeCollections) {
      final state = ref.watch(iosHomeCollectionProvider(collection));
      for (final entry in state.errors.entries) {
        if (entry.key != 'recommendation' && entry.key != activeSource?.id) {
          continue;
        }
        errorMap.putIfAbsent(entry.key, () => entry.value);
      }
      final items = activeSource == null
          ? const <HomeVideo>[]
          : dedupeIosMovieWorkCards(
              state.items.where(
                (video) =>
                    video.source.id == activeSource.id &&
                    video.belongsTo(activeSource),
              ),
            ).take(12).toList(growable: false);
      rowLoading |= state.loading;
      rows.add(
        _IosHomeRow(
          collection: collection,
          title: title,
          items: items,
          loading: state.loading,
        ),
      );
    }
    if (recommendationAsync.hasError) {
      errorMap.putIfAbsent(
        'recommendation',
        () => '首页推荐：${sourceErrorMessage(recommendationAsync.error!)}',
      );
    }
    if (activeSource != null && activeSeed!.hasError) {
      errorMap.putIfAbsent(
        activeSource.id,
        () => '${activeSource.name}：${sourceErrorMessage(activeSeed.error!)}',
      );
    }

    final anyContent =
        heroItems.isNotEmpty ||
        rows.any((row) => row.items.isNotEmpty) ||
        libraryData.recent.isNotEmpty ||
        libraryData.sections.isNotEmpty;
    final scanning =
        activeSource != null &&
        (scans[activeSource.id] ?? const SourceScanState()).busy;
    final activeScan = activeSource == null ? null : scans[activeSource.id];
    final seedLoading = activeSeed?.isLoading ?? false;
    final initialLoading =
        !anyContent &&
        remoteSources.isNotEmpty &&
        (recommendationAsync.isLoading || rowLoading || seedLoading);
    final loadingMore =
        anyContent &&
        (scanning ||
            recommendationAsync.isLoading ||
            rowLoading ||
            seedLoading);
    final failedScans = [
      if (activeSource != null &&
          (scans[activeSource.id] ?? const SourceScanState()).failed)
        activeSource.name,
    ];

    final Widget body;
    var overHero = false;
    if (remoteAsync.hasError && !remoteAsync.hasValue) {
      body = _buildBootstrapError(context, topBarHeight, remoteAsync.error!);
    } else if (remoteAsync.isLoading && !remoteAsync.hasValue) {
      overHero = true;
      body = const _IosHomeSkeleton();
    } else if (remoteSources.isEmpty) {
      body = _buildOnboarding(context, topBarHeight);
    } else if (initialLoading) {
      overHero = true;
      body = const _IosHomeSkeleton();
    } else if (!anyContent && scanning) {
      body = _buildSyncing(context, p, topBarHeight);
    } else if (!anyContent) {
      body = _buildEmptyLibrary(context, topBarHeight, errorMap, failedScans);
    } else {
      overHero = heroItems.isNotEmpty && !_scrolled;
      body = _buildContent(
        context,
        topBarHeight,
        heroItems,
        board?.subtitle,
        rows,
        libraryData,
        errorMap,
        activeSource: activeSource,
        loadingMore: loadingMore,
        scanning: scanning,
        syncError: activeScan?.failed == true
            ? iosNetworkGuidance(activeScan?.message ?? '媒体库同步失败，请检查服务器连接。')
            : activeSource != null && reachable == false && anyContent
            ? '${activeSource.name} 当前离线，已显示本机缓存内容。'
            : null,
      );
    }

    final darkTheme = Theme.of(context).brightness == Brightness.dark;
    final statusStyle = overHero
        ? (heroAmbient == null
              ? SystemUiOverlayStyle.light
              : heroAmbient.topIsDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark)
        : (heroItems.isNotEmpty && _statusOverHero) || darkTheme
        ? SystemUiOverlayStyle.light
        : SystemUiOverlayStyle.dark;

    final baseTheme = Theme.of(context);
    final homeTheme = heroAmbient == null
        ? baseTheme
        : baseTheme.copyWith(
            brightness: heroAmbient.isDark ? Brightness.dark : Brightness.light,
            extensions: [
              for (final extension in baseTheme.extensions.values)
                if (extension is! IosPalette) extension,
              _ambientHomePalette(heroAmbient, p),
            ],
          );
    return Theme(
      data: homeTheme,
      child: IosPageScaffold(
        statusStyle: statusStyle,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (displayedHeroArtwork != null &&
                heroAmbient != null &&
                heroItems.isNotEmpty)
              Positioned.fill(
                child: _IosHomeAmbientBackground(
                  identityKey:
                      '${currentHero!.item.identity.sourceId}:${currentHero.item.identity.localId}',
                  artwork: displayedHeroArtwork,
                  palette: heroAmbient,
                ),
              ),
            body,
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: _IosHomeTopBar(
                overHero: overHero,
                ambient: heroAmbient,
                activeSource: activeSource,
                onSearch: () => context.go('/search'),
                onLibraries: () =>
                    unawaited(_openLibraryMenu(activeSource, remoteSources)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    double topBarHeight,
    List<HomeVideo> heroItems,
    String? subtitle,
    List<_IosHomeRow> rows,
    IosHomeLibraryData libraryData,
    Map<String, String> errorMap, {
    required MediaSource? activeSource,
    required bool loadingMore,
    required bool scanning,
    String? syncError,
  }) {
    final notices = <Widget>[
      if (_addError case final error?)
        IosNotice(
          kind: IosNoticeKind.error,
          message: error,
          actionLabel: '关闭',
          onAction: () => setState(() => _addError = null),
        ),
      if (syncError != null)
        IosNotice(
          kind: IosNoticeKind.error,
          message: syncError,
          actionLabel: '重试',
          onAction: () => unawaited(_refreshHome(retrySeeds: true)),
        ),
      if (errorMap.isNotEmpty)
        IosNotice(
          kind: IosNoticeKind.error,
          message: _errorSummary(errorMap),
          actionLabel: '重试',
          onAction: () => unawaited(_refreshHome(retrySeeds: true)),
        ),
      if (loadingMore)
        IosNotice(
          kind: IosNoticeKind.info,
          message: scanning ? '正在同步媒体库，已载入的内容可先浏览。' : '正在更新首页内容…',
        ),
    ];
    final posterRailHeight = _posterRailHeight(context);
    final slivers = <Widget>[
      CupertinoSliverRefreshControl(
        onRefresh: () => _refreshHome(),
        refreshIndicatorExtent: 56,
      ),
      if (heroItems.isNotEmpty)
        SliverToBoxAdapter(
          child: IosHomeHero(
            items: heroItems,
            fallbackSubtitle: subtitle,
            onOpen: _openDetail,
            onPageChanged: (index) {
              if (_heroPage != index) setState(() => _heroPage = index);
            },
          ),
        )
      else
        SliverToBoxAdapter(child: SizedBox(height: topBarHeight)),
      if (notices.isNotEmpty)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(20, heroItems.isEmpty ? 6 : 2, 20, 0),
          sliver: SliverList.separated(
            itemCount: notices.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, index) => notices[index],
          ),
        ),
    ];
    var hasSection = false;
    double nextTopPadding() {
      final value = hasSection ? 20.0 : 4.0;
      hasSection = true;
      return value;
    }

    void addHeader(String title, {Widget? action}) {
      slivers.add(
        SliverToBoxAdapter(
          child: IosHomeRailHeader(
            title: title,
            topPadding: nextTopPadding(),
            action: action,
          ),
        ),
      );
    }

    void addVideoRail(
      List<HomeVideo> items, {
      required String railKey,
      required String cardPrefix,
    }) {
      slivers.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: posterRailHeight,
            child: _IosHomeVideoRail(
              railKey: railKey,
              cardPrefix: cardPrefix,
              items: items,
              onOpen: _openDetail,
            ),
          ),
        ),
      );
    }

    for (final row in rows) {
      if (row.collection != HomeCollection.continueWatching ||
          row.items.isEmpty) {
        continue;
      }
      addHeader(
        row.title,
        action: activeSource == null
            ? null
            : _IosHomeRowMore(
                key: ValueKey('ios-home-row-more-${row.collection.name}'),
                onPressed: () => _openRowCollection(row, activeSource),
              ),
      );
      slivers.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: _continueWidth * 9 / 16,
            child: _IosHomeRailList(row: row, onOpen: _openDetail),
          ),
        ),
      );
    }

    if (activeSource != null && libraryData.sections.isNotEmpty) {
      addHeader('我的媒体');
      slivers.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: _iosHomeFolderRailHeight(context),
            child: _IosHomeLibraryFolders(
              source: activeSource,
              sections: libraryData.sections,
              onOpen: (section) => _openBrowse(
                activeSource,
                libraryId: section.id,
                title: section.name,
              ),
            ),
          ),
        ),
      );
    }
    if (activeSource != null && libraryData.recent.isNotEmpty) {
      addHeader(
        '最近更新',
        action: _IosHomeRowMore(
          key: const ValueKey('ios-home-row-more-recent'),
          onPressed: () => _openBrowse(
            activeSource,
            title: '最近更新',
            filter: LibraryWatchFilter.all,
            sort: VideoLibrarySort.recentlyUpdated,
          ),
        ),
      );
      addVideoRail(
        libraryData.recent,
        railKey: 'recent',
        cardPrefix: 'ios-home-recent-card',
      );
    }
    if (activeSource != null) {
      for (final section in libraryData.sections) {
        addHeader(
          section.name,
          action: _IosHomeRowMore(
            key: ValueKey('ios-home-row-more-library-${section.id}'),
            onPressed: () => _openBrowse(
              activeSource,
              libraryId: section.id,
              title: section.name,
            ),
          ),
        );
        addVideoRail(
          section.items,
          railKey: 'library-${section.id}',
          cardPrefix: 'ios-home-library-section-card',
        );
      }
    }

    for (final row in rows) {
      if (row.collection == HomeCollection.continueWatching ||
          row.items.isEmpty) {
        continue;
      }
      addHeader(
        row.title,
        action: activeSource == null
            ? null
            : _IosHomeRowMore(
                key: ValueKey('ios-home-row-more-${row.collection.name}'),
                onPressed: () => _openRowCollection(row, activeSource),
              ),
      );
      slivers.add(
        SliverToBoxAdapter(
          child: SizedBox(
            height: posterRailHeight,
            child: _IosHomeRailList(row: row, onOpen: _openDetail),
          ),
        ),
      );
    }
    slivers.add(
      SliverToBoxAdapter(
        child: SizedBox(height: iosBottomContentPadding(context) + 16),
      ),
    );
    return CustomScrollView(
      key: const PageStorageKey<String>('ios-home-scroll'),
      controller: _scroll,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: slivers,
    );
  }

  Widget _buildBootstrapError(
    BuildContext context,
    double topBarHeight,
    Object error,
  ) {
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              topBarHeight + 16,
              20,
              iosBottomContentPadding(context),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IosNotice(
                    kind: IosNoticeKind.error,
                    message: sourceErrorMessage(error),
                    actionLabel: '重试',
                    onAction: () => unawaited(_refreshHome(retrySeeds: true)),
                  ),
                  const SizedBox(height: 16),
                  IosSecondaryButton(
                    label: '前往媒体库',
                    icon: CupertinoIcons.rectangle_stack,
                    onPressed: () => context.go('/sources'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOnboarding(BuildContext context, double topBarHeight) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: () => _refreshHome()),
        SliverFillRemaining(
          hasScrollBody: false,
          child: _IosHomeOnboarding(
            topPadding: topBarHeight + 12,
            adding: _adding,
            error: _addError,
            onAdd: _addServer,
            onDismissError: () => setState(() => _addError = null),
          ),
        ),
      ],
    );
  }

  Widget _buildSyncing(
    BuildContext context,
    IosPalette p,
    double topBarHeight,
  ) {
    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: () => _refreshHome()),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              24,
              topBarHeight + 16,
              24,
              iosBottomContentPadding(context),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const IosLoadingState(label: '正在同步媒体库…'),
                  Text(
                    '同步完成后，电影、剧集与续播进度会自动出现在首页。',
                    textAlign: TextAlign.center,
                    style: IosText.subhead(p),
                  ),
                  const SizedBox(height: 18),
                  IosSecondaryButton(
                    label: '查看同步进度',
                    icon: CupertinoIcons.arrow_2_circlepath,
                    onPressed: () => context.go('/sources'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyLibrary(
    BuildContext context,
    double topBarHeight,
    Map<String, String> errorMap,
    List<String> failedScans,
  ) {
    final message = failedScans.isNotEmpty
        ? '${failedScans.join('、')} 同步失败，请检查服务器连接后重试。'
        : '媒体库中暂无公开视频，完成同步后内容会显示在这里。';
    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: () => _refreshHome()),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              topBarHeight + 8,
              20,
              iosBottomContentPadding(context),
            ),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (errorMap.isNotEmpty) ...[
                    IosNotice(
                      kind: IosNoticeKind.error,
                      message: _errorSummary(errorMap),
                      actionLabel: '重试',
                      onAction: () => unawaited(_refreshHome(retrySeeds: true)),
                    ),
                    const SizedBox(height: 16),
                  ],
                  IosEmptyState(
                    icon: CupertinoIcons.film,
                    title: '还没有可展示的影片',
                    message: message,
                    actionLabel: '管理媒体服务器',
                    actionIcon: CupertinoIcons.rectangle_stack,
                    onAction: () => context.go('/sources'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _errorSummary(Map<String, String> errors) {
    final values = errors.values.toList(growable: false);
    if (values.length <= 2) return values.join('\n');
    return '${values.take(2).join('\n')}\n…另有 ${values.length - 2} 项读取失败';
  }

  double _posterRailHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final title = scaler.scale(13.5) * 1.25;
    final meta = scaler.scale(11.5) * 1.25;
    return _posterWidth * 1.5 + 8 + title + 2 + meta + 3;
  }
}

class _IosHomeRowMore extends StatelessWidget {
  const _IosHomeRowMore({required this.onPressed, super.key});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      label: '查看全部',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 3, 0, 3),
          child: Text(
            '查看全部',
            style: IosText.footnote(
              p,
              color: p.accent,
            ).copyWith(fontWeight: FontWeight.w600, height: 1.2),
          ),
        ),
      ),
    );
  }
}

const _iosHomeFolderWidth = 196.0;

double _iosHomeFolderRailHeight(BuildContext context) {
  final scaler = MediaQuery.textScalerOf(context);
  return _iosHomeFolderWidth * 9 / 16 + 8 + scaler.scale(14) * 1.25 + 4;
}

class _IosHomeLibraryFolders extends StatelessWidget {
  const _IosHomeLibraryFolders({
    required this.source,
    required this.sections,
    required this.onOpen,
  });

  final MediaSource source;
  final List<IosHomeLibrarySection> sections;
  final ValueChanged<IosHomeLibrarySection> onOpen;

  @override
  Widget build(BuildContext context) => ListView.separated(
    key: const PageStorageKey<String>('ios-home-libraries'),
    scrollDirection: Axis.horizontal,
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    itemCount: sections.length,
    separatorBuilder: (_, _) => const SizedBox(width: 12),
    itemBuilder: (_, index) {
      final section = sections[index];
      return _IosHomeLibraryFolderCard(
        key: ValueKey('ios-home-library-folder-${section.id}'),
        source: source,
        section: section,
        width: _iosHomeFolderWidth,
        onTap: () => onOpen(section),
      );
    },
  );
}

class _IosHomeLibraryFolderCard extends StatelessWidget {
  const _IosHomeLibraryFolderCard({
    required this.source,
    required this.section,
    required this.width,
    required this.onTap,
    super.key,
  });

  final MediaSource source;
  final IosHomeLibrarySection section;
  final double width;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final items = section.items;
    return Semantics(
      button: true,
      label: '${section.name}，${items.length} 项',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Row(
                        children: [
                          for (var i = 0; i < 4; i++)
                            Expanded(
                              child: i < items.length
                                  ? LocalMediaArtwork(
                                      source: source,
                                      item: items[i].item,
                                      minimumDecodeWidth: 160,
                                      placeholder: IosHomeArtworkPlaceholder(
                                        video: items[i],
                                        landscape: false,
                                      ),
                                    )
                                  : ColoredBox(color: p.fill),
                            ),
                        ],
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: [.55, 1],
                            colors: [Color(0x00000000), Color(0x40000000)],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                section.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IosText.subhead(p).copyWith(
                  color: p.label,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosHomeVideoRail extends StatelessWidget {
  const _IosHomeVideoRail({
    required this.railKey,
    required this.cardPrefix,
    required this.items,
    required this.onOpen,
  });

  final String railKey, cardPrefix;
  final List<HomeVideo> items;
  final ValueChanged<HomeVideo> onOpen;

  @override
  Widget build(BuildContext context) => ListView.separated(
    key: PageStorageKey<String>('ios-home-rail-$railKey'),
    scrollDirection: Axis.horizontal,
    physics: const BouncingScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: 20),
    itemCount: items.length,
    separatorBuilder: (_, _) => const SizedBox(width: 10),
    itemBuilder: (_, index) {
      final video = items[index];
      final identity = video.item.identity;
      return IosHomePosterCard(
        key: ValueKey('$cardPrefix-${identity.sourceId}-${identity.localId}'),
        video: video,
        width: _posterWidth,
        onTap: () => onOpen(video),
      );
    },
  );
}

class _IosHomeRailList extends StatelessWidget {
  const _IosHomeRailList({required this.row, required this.onOpen});

  final _IosHomeRow row;
  final ValueChanged<HomeVideo> onOpen;

  @override
  Widget build(BuildContext context) {
    final progress = row.collection == HomeCollection.continueWatching;
    return ListView.separated(
      key: PageStorageKey<String>('ios-home-row-${row.collection.name}'),
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: row.items.length,
      separatorBuilder: (_, _) => SizedBox(width: progress ? 12 : 10),
      itemBuilder: (_, index) {
        final video = row.items[index];
        final identity = video.item.identity;
        final key = ValueKey(
          'ios-home-card-${row.collection.name}-${identity.sourceId}-${identity.localId}',
        );
        if (progress) {
          return IosHomeContinueCard(
            key: key,
            video: video,
            width: _continueWidth,
            onTap: () => onOpen(video),
          );
        }
        return IosHomePosterCard(
          key: key,
          video: video,
          width: _posterWidth,
          onTap: () => onOpen(video),
        );
      },
    );
  }
}

class _IosHomeTopBar extends StatelessWidget {
  const _IosHomeTopBar({
    required this.overHero,
    required this.ambient,
    required this.activeSource,
    required this.onSearch,
    required this.onLibraries,
  });

  final bool overHero;
  final IosAmbientPalette? ambient;
  final MediaSource? activeSource;
  final VoidCallback onSearch;
  final VoidCallback onLibraries;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final top = MediaQuery.paddingOf(context).top;
    final topDark = ambient?.topIsDark ?? true;
    final foreground = overHero
        ? (topDark ? Colors.white : const Color(0xFF171717))
        : p.label;
    final sourceLabel = activeSource?.name ?? '媒体服务器';
    final tint = overHero
        ? (topDark ? const Color(0x2EFFFFFF) : const Color(0xB8FFFFFF))
        : dark
        ? const Color(0xA61A1510)
        : const Color(0xB8FFFDF9);
    final border = overHero
        ? (topDark ? const Color(0x4DFFFFFF) : const Color(0x33000000))
        : dark
        ? const Color(0x29FFFFFF)
        : const Color(0xD9FFFFFF);

    final scrim = overHero
        ? (topDark
              ? const <Color>[
                  Color(0x59000000),
                  Color(0x1F000000),
                  Color(0x00000000),
                ]
              : const <Color>[
                  Color(0x66FFFFFF),
                  Color(0x26FFFFFF),
                  Color(0x00FFFFFF),
                ])
        : <Color>[
            p.background.withValues(alpha: .96),
            p.background.withValues(alpha: .78),
            p.background.withValues(alpha: 0),
          ];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, .62, 1],
          colors: scrim,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, top + 8, 16, 12),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: true,
                  label: activeSource == null
                      ? '媒体库，$sourceLabel'
                      : '当前媒体库，$sourceLabel',
                  excludeSemantics: true,
                  child: CupertinoButton(
                    key: const ValueKey('ios-home-sources'),
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: onLibraries,
                    child: IosGlassSurface(
                      borderRadius: const BorderRadius.all(
                        Radius.circular(999),
                      ),
                      tint: tint,
                      borderColor: border,
                      blur: 24,
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: SizedBox(
                          height: 40,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (activeSource != null)
                                MediaServerBrandMark(
                                  key: const ValueKey('ios-home-source-brand'),
                                  kind: activeSource!.kind,
                                  size: 19,
                                )
                              else
                                Icon(
                                  CupertinoIcons.rectangle_stack,
                                  size: 16,
                                  color: foreground,
                                ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  sourceLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: IosText.callout(p).copyWith(
                                    color: foreground,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    shadows: overHero
                                        ? const [
                                            Shadow(
                                              color: Color(0x80000000),
                                              blurRadius: 8,
                                            ),
                                          ]
                                        : null,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 3),
                              Icon(
                                CupertinoIcons.chevron_down,
                                size: 11,
                                color: foreground.withValues(alpha: .8),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IosGlassIconButton(
              key: const ValueKey('ios-home-search'),
              icon: CupertinoIcons.search,
              semanticLabel: '搜索',
              onPressed: onSearch,
              foregroundColor: foreground,
              tint: tint,
              borderColor: border,
              size: 40,
              iconSize: 18,
            ),
          ],
        ),
      ),
    );
  }
}

enum _IosLibraryMenuAction { add, refresh, settings, switchSource }

class _IosLibraryMenuResult {
  const _IosLibraryMenuResult(this.action, {this.source});
  final _IosLibraryMenuAction action;
  final MediaSource? source;
}

class _IosLibraryMenuOverlay extends StatelessWidget {
  const _IosLibraryMenuOverlay({
    required this.active,
    required this.others,
    required this.topInset,
    this.settingsEnabled = true,
  });

  final MediaSource? active;
  final List<MediaSource> others;
  final double topInset;
  final bool settingsEnabled;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final screen = MediaQuery.sizeOf(context);
    final menuWidth = math.min(272.0, screen.width - 32);
    final top = topInset + 54;
    final maxHeight = math.max(120.0, screen.height - top - 24);
    final tint = dark ? const Color(0xF21F1913) : const Color(0xF5FFFBF4);
    final border = dark ? const Color(0x3DFFFFFF) : const Color(0xE6FFFFFF);
    return Stack(
      children: [
        Positioned(
          left: 16,
          top: top,
          width: menuWidth,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: IosGlassSurface(
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              tint: tint,
              borderColor: border,
              blur: 30,
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _IosLibraryMenuItem(
                      key: const ValueKey('ios-library-menu-add'),
                      icon: CupertinoIcons.add,
                      title: '添加媒体库',
                      onTap: () => Navigator.of(context).pop(
                        const _IosLibraryMenuResult(_IosLibraryMenuAction.add),
                      ),
                    ),
                    _IosLibraryMenuItem(
                      key: const ValueKey('ios-library-menu-refresh'),
                      icon: CupertinoIcons.arrow_clockwise,
                      title: '刷新首页',
                      onTap: () => Navigator.of(context).pop(
                        const _IosLibraryMenuResult(
                          _IosLibraryMenuAction.refresh,
                        ),
                      ),
                    ),
                    if (active != null)
                      _IosLibraryMenuItem(
                        key: const ValueKey('ios-library-menu-settings'),
                        icon: CupertinoIcons.slider_horizontal_3,
                        title: '媒体库设置（${active!.name}）',
                        onTap: settingsEnabled
                            ? () => Navigator.of(context).pop(
                                const _IosLibraryMenuResult(
                                  _IosLibraryMenuAction.settings,
                                ),
                              )
                            : null,
                      ),
                    if (others.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        child: Container(
                          height: .6,
                          color: p.separator.withValues(alpha: .8),
                        ),
                      ),
                      for (final source in others)
                        _IosLibraryMenuItem(
                          key: ValueKey('ios-library-menu-source-${source.id}'),
                          leading: MediaServerBrandMark(
                            kind: source.kind,
                            size: 18,
                          ),
                          title: source.name,
                          onTap: () => Navigator.of(context).pop(
                            _IosLibraryMenuResult(
                              _IosLibraryMenuAction.switchSource,
                              source: source,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _IosLibraryMenuItem extends StatelessWidget {
  const _IosLibraryMenuItem({
    super.key,
    this.icon,
    this.leading,
    required this.title,
    required this.onTap,
  });

  final IconData? icon;
  final Widget? leading;
  final String title;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(0, 0),
      pressedOpacity: .55,
      onPressed: onTap,
      child: Opacity(
        opacity: onTap == null ? .42 : 1,
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                SizedBox(
                  width: 22,
                  child: Center(
                    child:
                        leading ??
                        Icon(
                          icon ?? CupertinoIcons.ellipsis,
                          size: 18,
                          color: p.accent,
                        ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosText.callout(p)
                        .copyWith(fontSize: 15, fontWeight: FontWeight.w500),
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

class _IosHomeOnboarding extends StatelessWidget {
  const _IosHomeOnboarding({
    required this.topPadding,
    required this.adding,
    required this.error,
    required this.onAdd,
    required this.onDismissError,
  });

  final double topPadding;
  final bool adding;
  final String? error;
  final VoidCallback onAdd;
  final VoidCallback onDismissError;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        28,
        topPadding,
        28,
        iosBottomContentPadding(context) + 12,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 116,
              height: 116,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [p.accentSoft, p.card],
                ),
                borderRadius: BorderRadius.circular(36),
                border: Border.all(
                  color: p.accent.withValues(alpha: .16),
                  width: .8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: p.shadow.withValues(alpha: .10),
                    blurRadius: 30,
                    offset: const Offset(0, 14),
                  ),
                ],
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(CupertinoIcons.film, size: 48, color: p.accent),
                  Positioned(
                    right: 24,
                    top: 24,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: const BoxDecoration(
                        color: Color(0xFFE9B45C),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                '连接你的媒体服务器',
                textAlign: TextAlign.center,
                style: IosText.title(p).copyWith(fontSize: 25),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '添加 Emby、Jellyfin 或 Plex，把电影、剧集、续播和每日推荐带进首页。',
              textAlign: TextAlign.center,
              style: IosText.callout(p, color: p.secondaryLabel),
            ),
            const SizedBox(height: 18),
            const _IosServerSupportRow(),
            const SizedBox(height: 22),
            IosPrimaryButton(
              key: const ValueKey('ios-home-add-server'),
              label: adding ? '正在打开…' : '添加媒体服务器',
              icon: CupertinoIcons.add,
              onPressed: adding ? null : onAdd,
            ),
            if (error case final error?) ...[
              const SizedBox(height: 16),
              IosNotice(
                kind: IosNoticeKind.error,
                message: error,
                actionLabel: '关闭',
                onAction: onDismissError,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _IosServerSupportRow extends StatelessWidget {
  const _IosServerSupportRow();

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final kind in const [
          MediaSourceKind.emby,
          MediaSourceKind.jellyfin,
          MediaSourceKind.plex,
        ])
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: p.card,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: p.separator.withValues(alpha: .75),
                width: .7,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                MediaServerBrandMark(kind: kind, size: 15),
                const SizedBox(width: 6),
                Text(
                  kind.label,
                  style: IosText.footnote(p).copyWith(
                    color: p.secondaryLabel,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _IosHomeSkeleton extends StatelessWidget {
  const _IosHomeSkeleton();

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final posterRailHeight = _posterWidth * 1.5 + 40;
    return CustomScrollView(
      physics: const NeverScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: iosHomeHeroHeight(context),
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF382314),
                    Color(0xFF2A1B12),
                    Color(0xFF1C130D),
                  ],
                ),
              ),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 30),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _bar(const Color(0x5CFFFFFF), width: 210, height: 28),
                      const SizedBox(height: 12),
                      _bar(const Color(0x38FFFFFF), width: 160, height: 12),
                      const SizedBox(height: 14),
                      _bar(const Color(0x29FFFFFF), width: 300, height: 12),
                      const SizedBox(height: 7),
                      _bar(const Color(0x29FFFFFF), width: 252, height: 12),
                      const SizedBox(height: 7),
                      _bar(const Color(0x29FFFFFF), width: 282, height: 12),
                      const SizedBox(height: 15),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _bar(
                            const Color(0xD9FFFFFF),
                            width: 6,
                            height: 6,
                            radius: 999,
                          ),
                          const SizedBox(width: 8),
                          _bar(
                            const Color(0x52FFFFFF),
                            width: 6,
                            height: 6,
                            radius: 999,
                          ),
                          const SizedBox(width: 8),
                          _bar(
                            const Color(0x52FFFFFF),
                            width: 6,
                            height: 6,
                            radius: 999,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: _bar(p.fill, width: 96, height: 20, radius: 7),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: posterRailHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: 4,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, index) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bar(
                    p.fill,
                    width: _posterWidth,
                    height: _posterWidth * 1.5,
                    radius: 16,
                  ),
                  const SizedBox(height: 10),
                  _bar(p.fill, width: 92, height: 13, radius: 5),
                  const SizedBox(height: 7),
                  _bar(
                    p.fill.withValues(alpha: .7),
                    width: 58,
                    height: 10,
                    radius: 4,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _bar(
    Color color, {
    required double width,
    required double height,
    double radius = 8,
  }) => Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

IosPalette _ambientHomePalette(IosAmbientPalette ambient, IosPalette base) {
  if (ambient.isDark) {
    return IosPalette(
      background: ambient.background,
      card: const Color(0x1FFFFFFF),
      fill: const Color(0x24FFFFFF),
      separator: const Color(0x2EFFFFFF),
      label: const Color(0xFFF8F8F8),
      secondaryLabel: const Color(0xD9FFFFFF),
      tertiaryLabel: const Color(0xA6FFFFFF),
      accent: const Color(0xFFFFFFFF),
      accentSoft: const Color(0x29FFFFFF),
      onAccent: const Color(0xFF111111),
      destructive: base.destructive,
      success: base.success,
      warning: base.warning,
      chrome: ambient.background,
      shadow: const Color(0xFF000000),
    );
  }
  return IosPalette(
    background: ambient.background,
    card: const Color(0xCCFFFFFF),
    fill: const Color(0x1F000000),
    separator: const Color(0x24000000),
    label: const Color(0xFF171717),
    secondaryLabel: const Color(0xB3000000),
    tertiaryLabel: const Color(0x80000000),
    accent: const Color(0xFF171717),
    accentSoft: const Color(0x14000000),
    onAccent: const Color(0xFFFFFFFF),
    destructive: base.destructive,
    success: base.success,
    warning: base.warning,
    chrome: ambient.background,
    shadow: base.shadow,
  );
}

class _IosHomeAmbientBackground extends StatelessWidget {
  const _IosHomeAmbientBackground({
    required this.identityKey,
    required this.artwork,
    required this.palette,
  });

  final String identityKey;
  final IosMovieArtwork artwork;
  final IosAmbientPalette palette;

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final heroFraction = (iosHomeHeroHeight(context) / screen.height).clamp(
      0.35,
      0.9,
    );
    final fadeEnd = (heroFraction + 0.22).clamp(heroFraction, 1.0);
    final background = palette.background;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: reduce ? Duration.zero : const Duration(milliseconds: 420),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          child: KeyedSubtree(
            key: ValueKey(identityKey),
            child: Stack(
              key: const ValueKey('ios-home-ambient-background'),
              fit: StackFit.expand,
              children: [
                ColoredBox(color: background),
                Positioned.fill(
                  child: ImageFiltered(
                    imageFilter: ImageFilter.blur(sigmaX: 46, sigmaY: 46),
                    child: Image.memory(
                      artwork.bytes,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      cacheWidth: 480,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                      filterQuality: FilterQuality.low,
                      errorBuilder: (_, _, _) => ColoredBox(color: background),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0, heroFraction, fadeEnd, 1],
                        colors: [
                          background,
                          background,
                          background.withValues(
                            alpha: palette.isDark ? .62 : .58,
                          ),
                          background.withValues(
                            alpha: palette.isDark ? .66 : .62,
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
