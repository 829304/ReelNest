import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/media_source.dart';
import '../../../ui/theme/design_tokens.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/library_state_panel.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/domain/emby_library.dart';
import '../application/home_providers.dart';
import '../application/home_source.dart';
import '../application/home_layout_provider.dart';
import '../application/home_music_providers.dart';
import '../data/home_repository.dart';
import '../domain/home_snapshot.dart';
import '../domain/home_layout.dart';
import '../domain/home_music.dart';
import '../domain/home_recommendation.dart';
import 'widgets/home_video_row.dart';
import '../../collections/application/manual_video_collection_providers.dart';
import '../../collections/application/smart_video_collection_providers.dart';
import 'widgets/home_hero.dart';
import 'widgets/home_page_background.dart';
import 'widgets/home_header.dart';
import 'widgets/home_search_results.dart';
import 'widgets/home_inline_notice.dart';
import 'widgets/home_runtime_status.dart';
import 'widgets/home_layout_editor.dart';
import 'widgets/home_music_module.dart';
import '../../music/application/music_providers.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _viewportKey = GlobalKey();
  HomeModule? _dragged;
  Timer? _dragScroll;
  double _dragVelocity = 0;
  Timer? _debounce;
  String _query = '';
  void _submit() {
    _debounce?.cancel();
    final query = _search.text.trim();
    if (_query == query) return;
    // Only a new query resets the result viewport. Detail pops and
    // checkpoint refreshes retain their position in the current results.
    if (_scroll.hasClients && _scroll.offset > 0) _scroll.jumpTo(0);
    setState(() => _query = query);
  }

  void _changed(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), _submit);
  }

  bool _visible = true;
  bool _windowHidden = false;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    didChangeAppLifecycleState(
      binding.lifecycleState ?? AppLifecycleState.resumed,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _windowHidden =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
    if (_windowHidden) _stopScroll();
  }

  void _stopScroll() {
    _dragScroll?.cancel();
    _dragScroll = null;
    _dragVelocity = 0;
  }

  void _endDrag() {
    _stopScroll();
    if (mounted && _dragged != null) setState(() => _dragged = null);
  }

  void _updateDrag(DragUpdateDetails details) {
    if (!_visible || _windowHidden || _dragged == null) return;
    final box = _viewportKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !_scroll.hasClients) return;
    final y = box.globalToLocal(details.globalPosition).dy;
    const edge = 64.0;
    final bottom = box.size.height - 64;
    _dragVelocity = y < edge
        ? -((edge - y) / 3).clamp(2.0, 22.0)
        : y > bottom
        ? ((y - bottom) / 3).clamp(2.0, 22.0)
        : 0.0;
    if (_dragVelocity == 0) return _stopScroll();
    _dragScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      if (!mounted || _dragged == null || !_scroll.hasClients) {
        return _stopScroll();
      }
      final next = (_scroll.offset + _dragVelocity).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      if (next == _scroll.offset) return _stopScroll();
      _scroll.jumpTo(next);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _stopScroll();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _visible =
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (!_visible) _stopScroll();
    final palette = SourceSheetPalette.of(context);
    return HomePageBackground(
      color: palette.page,
      child: ref
          .watch(homeSourcesProvider)
          .when(
            skipLoadingOnReload: true,
            loading: () => const _HomeBootstrapState(
              title: '正在整理媒体库…',
              subtitle: '正在读取媒体源和首页布局，请稍候。',
              loading: true,
            ),
            error: (error, _) => _HomeBootstrapState(
              title: '暂时无法载入首页',
              subtitle: sourceErrorMessage(error),
              onRetry: () => ref.invalidate(sidebarSourcesProvider),
            ),
            data: (sources) => _content(context, ref, sources, palette),
          ),
    );
  }

  Widget _content(
    BuildContext context,
    WidgetRef ref,
    List<MediaSource> sources,
    SourceSheetPalette palette,
  ) {
    final layoutState = ref.watch(homeLayoutProvider);
    final layoutController = ref.read(homeLayoutProvider.notifier);
    final eligible = sources.where(HomeRepository.accepts).toList();
    final recommendation = ref.watch(visibleHomeRecommendationProvider);
    final musicScope = homeMusicScope(sources);
    final music = _query.isEmpty && musicScope.isNotEmpty
        ? ref.watch(homeMusicBoardProvider(musicScope))
        : const AsyncData(HomeMusicBoard());
    final musicBoard = music.value ?? const HomeMusicBoard();
    final playingMusic = ref.watch(
      musicPlaybackProvider.select((state) => state.current != null),
    );
    final manualCollections = ref.watch(manualVideoCollectionsProvider);
    final manualPreviews = ref.watch(
      manualVideoCollectionPreviewsProvider((publishedOnly: true, limit: 12)),
    );
    final smartCollections = ref.watch(smartVideoCollectionsProvider);
    final smartPreviews = ref.watch(
      smartVideoCollectionPreviewsProvider((publishedOnly: true, limit: 12)),
    );
    final modules = {
      for (final c in HomeCollection.values)
        if (usesDesktopShell || c != HomeCollection.recentlyAdded)
          c: ref.watch(homeCollectionProvider(c)),
    };
    var stats = const HomeStats();
    var ready = 0, loading = music.isLoading;
    final errors = <String, String>{
      if (_query.isEmpty && musicScope.isNotEmpty)
        ...ref.watch(homeMusicIndexProvider(musicScope)).errors,
      if (music.hasError) 'music-recommendation': '音乐推荐暂时无法读取。',
    };
    for (final source in eligible) {
      final seed = ref.watch(homeSeedProvider(source.id));
      final summary = ref.watch(homeSourceStatsProvider(source.id));
      if (summary.value case final value?) {
        stats += value;
        ready++;
      }
      loading |= summary.isLoading || seed.isLoading;
      if (seed.hasError) {
        errors[source.id] = '${source.name}：${sourceErrorMessage(seed.error!)}';
      }
      if (summary.hasError) {
        errors[source.id] =
            '${source.name}：${sourceErrorMessage(summary.error!)}';
      }
    }
    for (final m in modules.values) {
      errors.addAll(m.errors);
      loading |= m.loading;
    }
    loading |= manualCollections.isLoading || manualPreviews.isLoading;
    if (manualCollections.hasError) {
      errors['manual-collections'] =
          '手动集合：${sourceErrorMessage(manualCollections.error!)}';
    }
    if (manualPreviews.hasError) {
      errors['manual-collection-previews'] = '手动集合：首页预览读取失败。';
    }
    final visible = ref.watch(homeVisibleCardsProvider);
    final rows = <HomeVideoRow>[];
    final current = eligible.firstOrNull;
    if (usesDesktopShell &&
        current != null &&
        layoutState.layout.added.contains(HomeModule.libraries)) {
      final id = current.id;
      if (current.kind.isRemoteVideoSource) {
        final catalog = ref.watch(embyBrowseCatalogProvider(id));
        final previews = ref.watch(homeLibraryPreviewsProvider(id));
        loading |= catalog.isLoading || previews.isLoading;
        if (catalog.hasError || previews.hasError) {
          errors['library-rows'] = '${current.name}：媒体库预览读取失败。';
        }
        for (final library in catalog.value ?? const []) {
          if (const {
            'music',
            'photos',
            'photo',
          }.contains(library.collectionType?.toLowerCase())) {
            continue;
          }
          final items = visible(previews.value?[library.id] ?? [])
              .where((v) => v.item.displayType != 'music')
              .toList();
          if (items.isEmpty) continue;
          final path = embyVideoLocation((
            sourceId: id,
            section: EmbyVideoSection.videos,
            libraryId: library.id,
          ));
          rows.add(
            HomeVideoRow.library(
              key: ValueKey(path),
              location: path,
              title: library.name,
              items: items,
            ),
          );
        }
      } else {
        final items = modules[HomeCollection.recentlyAdded]?.items ?? [];
        final path = Uri(pathSegments: ['', 'sources', id]).toString();
        if (items.isNotEmpty) {
          rows.add(
            HomeVideoRow.library(
              key: ValueKey(path),
              location: path,
              title: current.name,
              items: items,
            ),
          );
        }
      }
    }
    final publishedCollections = [
      for (final collection in manualCollections.value ?? const [])
        if (collection.showOnHome)
          if (visible(manualPreviews.value?[collection.id] ?? [])
              case final cards when cards.isNotEmpty)
            (collection, cards),
    ];
    loading |= smartCollections.isLoading || smartPreviews.isLoading;
    if (smartCollections.hasError) {
      errors['smart-collections'] =
          '智能集合：${sourceErrorMessage(smartCollections.error!)}';
    }
    if (smartPreviews.hasError) {
      errors['smart-collection-previews'] = '智能集合：首页预览读取失败。';
    }
    final publishedSmartCollections = [
      for (final collection in smartCollections.value ?? const [])
        if (collection.showOnHome)
          if (visible(smartPreviews.value?[collection.id] ?? [])
              case final cards when cards.isNotEmpty)
            (collection, cards),
    ];
    final partial = eligible.any(
      (s) => s.kind.isRemoteVideoSource && s.lastScan == null,
    );
    final hasCards =
        modules.values.any((m) => m.items.isNotEmpty) ||
        publishedCollections.isNotEmpty ||
        publishedSmartCollections.isNotEmpty ||
        recommendation?.hero.isNotEmpty == true ||
        musicBoard.recommended.isNotEmpty ||
        musicBoard.recent.isNotEmpty;
    final h = DateTime.now().hour;
    final greeting = h >= 5 && h < 12
        ? '早上好'
        : h >= 12 && h < 14
        ? '中午好'
        : h >= 14 && h < 18
        ? '下午好'
        : h >= 18 && h < 23
        ? '晚上好'
        : '夜深了';
    return Stack(
      key: _viewportKey,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final inset = usesDesktopShell
                ? DesignTokens.contentInset(box.maxWidth, normal: 36)
                : 36.0;
            return CustomScrollView(
              key: const PageStorageKey('home-overview'),
              controller: _scroll,
              slivers: [
                if (!usesDesktopShell)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(36, 28, 36, 0),
                    sliver: SliverToBoxAdapter(
                      child: HomeHeader(
                        greeting: greeting,
                        controller: _search,
                        onChanged: _changed,
                        onSubmit: _submit,
                      ),
                    ),
                  ),
                if (sources.isEmpty)
                  SliverPadding(
                    padding: EdgeInsets.symmetric(
                      horizontal: inset,
                      vertical: 36,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _empty(
                        context,
                        palette,
                        '媒体源待添加',
                        '接入本地文件夹、移动硬盘、网络挂载、Emby、Jellyfin 或 Plex 媒体库后，ReelNest 会整理索引。',
                      ),
                    ),
                  )
                else if (_query.isNotEmpty)
                  HomeSearchResults(key: ValueKey(_query), query: _query)
                else ...[
                  if (loading || partial)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
                      sliver: SliverToBoxAdapter(
                        child: HomeInlineNotice(
                          icon: Icons.sync_rounded,
                          message: loading
                              ? '正在整理媒体库… 已有内容可先浏览。'
                              : '显示已载入的内容；完整同步后将补齐统计与记录。',
                        ),
                      ),
                    ),
                  if (errors.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 12, inset, 0),
                      sliver: SliverToBoxAdapter(
                        child: HomeInlineNotice(
                          kind: AppFeedbackKind.error,
                          icon: Icons.error_outline_rounded,
                          message: errors.values.join('\n'),
                          actionLabel: '重试',
                          onAction: () {
                            for (final source in eligible) {
                              final id = source.id;
                              if (!errors.containsKey(id)) continue;
                              retryHomeFailure(
                                ref,
                                homeSourceStatsProvider(id),
                              );
                              retryHomeFailure(ref, homeSeedProvider(id));
                            }
                            if (current != null &&
                                errors.containsKey('library-rows')) {
                              retryHomeFailure(
                                ref,
                                embyBrowseCatalogProvider(current.id),
                              );
                              retryHomeFailure(
                                ref,
                                homeLibraryPreviewsProvider(current.id),
                              );
                            }
                            final failedRecommendations = <String>{};
                            for (final entry in modules.entries) {
                              final failures = entry.value.errors.keys;
                              if (entry.key.usesRecommendations) {
                                failedRecommendations.addAll(failures);
                                continue;
                              }
                              for (final id in failures) {
                                retryHomeFailure(
                                  ref,
                                  homeVideoPageProvider((
                                    sourceId: id,
                                    collection: entry.key,
                                    offset: 0,
                                  )),
                                );
                              }
                            }
                            retryHomeRecommendations(
                              ref,
                              failedRecommendations,
                            );
                            if (music.hasError ||
                                (musicScope.isNotEmpty &&
                                    ref
                                        .read(
                                          homeMusicIndexProvider(musicScope),
                                        )
                                        .errors
                                        .isNotEmpty)) {
                              ref.invalidate(musicLibraryProvider);
                              ref.invalidate(homeRemoteMusicProvider);
                              ref.invalidate(
                                homeMusicBoardProvider(musicScope),
                              );
                            }
                            if (manualCollections.hasError) {
                              ref.invalidate(manualVideoCollectionsProvider);
                            }
                            if (manualPreviews.hasError) {
                              ref.invalidate(
                                manualVideoCollectionPreviewsProvider,
                              );
                            }
                            if (smartCollections.hasError) {
                              ref.invalidate(smartVideoCollectionsProvider);
                            }
                            if (smartPreviews.hasError) {
                              ref.invalidate(
                                smartVideoCollectionPreviewsProvider,
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  for (final module in layoutState.layout.added)
                    if (!usesDesktopShell &&
                        (module == HomeModule.libraries ||
                            module == HomeModule.recentlyAdded))
                      const SliverToBoxAdapter(child: SizedBox.shrink())
                    else if (module == HomeModule.libraries &&
                        !layoutState.editing)
                      SliverList.builder(
                        key: ValueKey('home-libraries-${current?.id}'),
                        itemCount: rows.length,
                        itemBuilder: (_, index) => Padding(
                          padding: EdgeInsets.fromLTRB(inset, 22, inset, 0),
                          child: rows[index],
                        ),
                      )
                    else if (layoutState.editing ||
                        _hasModuleContent(
                          module,
                          recommendation,
                          modules,
                          musicBoard,
                        ))
                      SliverToBoxAdapter(
                        key: ValueKey('home-module-${module.name}'),
                        child: HomeEditableModule(
                          module: module,
                          editing: layoutState.editing,
                          enabled: !layoutState.finishing,
                          canHide: layoutState.layout.added.length > 1,
                          dragged: _dragged,
                          onStart: () => setState(() => _dragged = module),
                          onMove: layoutController.move,
                          onEnd: _endDrag,
                          onUpdate: _updateDrag,
                          onHide: () => layoutController.hide(module),
                          padding: module == HomeModule.hero
                              ? EdgeInsets.zero
                              : EdgeInsets.fromLTRB(inset, 22, inset, 0),
                          child: module == HomeModule.libraries
                              ? rows.isEmpty
                                    ? const SizedBox.shrink()
                                    : rows.first
                              : _moduleContent(
                                  module,
                                  recommendation,
                                  modules,
                                  musicBoard,
                                  stats,
                                  palette,
                                  ready == 0 && eligible.isNotEmpty,
                                ),
                        ),
                      ),
                  if (!layoutState.editing)
                    for (final (collection, cards) in publishedCollections)
                      SliverPadding(
                        key: ValueKey(
                          'home-manual-collection-${collection.id}',
                        ),
                        padding: EdgeInsets.fromLTRB(inset, 22, inset, 0),
                        sliver: SliverToBoxAdapter(
                          child: HomeVideoRow.manual(
                            collectionId: collection.id,
                            title: collection.name,
                            items: cards,
                          ),
                        ),
                      ),
                  if (!layoutState.editing)
                    for (final (collection, cards) in publishedSmartCollections)
                      SliverPadding(
                        key: ValueKey('home-smart-collection-${collection.id}'),
                        padding: EdgeInsets.fromLTRB(inset, 22, inset, 0),
                        sliver: SliverToBoxAdapter(
                          child: HomeVideoRow.smart(
                            collectionId: collection.id,
                            title: collection.name,
                            items: cards,
                          ),
                        ),
                      ),
                  if (!hasCards &&
                      !loading &&
                      errors.isEmpty &&
                      stats.movies + stats.series == 0)
                    SliverPadding(
                      padding: EdgeInsets.symmetric(
                        horizontal: inset,
                        vertical: 36,
                      ),
                      sliver: SliverToBoxAdapter(
                        child: _empty(
                          context,
                          palette,
                          '还没有可展示的视频',
                          '媒体源中的公开影视内容会在这里汇总。',
                        ),
                      ),
                    ),
                  if (!layoutState.editing)
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(inset, 8, inset, 0),
                      sliver: SliverToBoxAdapter(
                        child: HomeLayoutFooter(
                          state: layoutState,
                          onEdit: () {
                            FocusManager.instance.primaryFocus?.unfocus();
                            layoutController.begin();
                          },
                          onRetry: layoutController.retryLoad,
                        ),
                      ),
                    ),
                  if (layoutState.editing)
                    const SliverToBoxAdapter(child: SizedBox(height: 82)),
                ],
                SliverToBoxAdapter(
                  child: SizedBox(height: playingMusic ? 110 : 28),
                ),
              ],
            );
          },
        ),
        if (layoutState.editing && _query.isEmpty && sources.isNotEmpty)
          Positioned(
            left: 14,
            right: 14,
            bottom: 14,
            child: Center(
              child: HomeLayoutEditorDock(
                state: layoutState,
                controller: layoutController,
              ),
            ),
          ),
      ],
    );
  }

  bool _hasModuleContent(
    HomeModule module,
    HomeRecommendation? board,
    Map<HomeCollection, HomeCollectionState> collections,
    HomeMusicBoard music,
  ) => switch (module) {
    HomeModule.hero => board?.hero.isNotEmpty == true,
    HomeModule.stats || HomeModule.dashboard => true,
    HomeModule.musicRecommendations => music.recommended.isNotEmpty,
    HomeModule.continueListening => music.recent.isNotEmpty,
    _ => collections[module.collection]?.items.isNotEmpty == true,
  };

  Widget _moduleContent(
    HomeModule module,
    HomeRecommendation? board,
    Map<HomeCollection, HomeCollectionState> collections,
    HomeMusicBoard music,
    HomeStats stats,
    SourceSheetPalette palette,
    bool loading,
  ) => switch (module) {
    HomeModule.hero =>
      board?.hero.isNotEmpty == true
          ? HomeHero(key: ValueKey(board!.hero.first.source.id), board: board)
          : const SizedBox.shrink(),
    HomeModule.stats => _stats(stats, palette, loading),
    HomeModule.dashboard => const HomeRuntimeStatus(),
    HomeModule.musicRecommendations => HomeMusicModule(
      board: music,
      recent: false,
    ),
    HomeModule.continueListening => HomeMusicModule(board: music, recent: true),
    _ =>
      collections[module.collection]?.items.isNotEmpty == true
          ? HomeVideoRow(
              key: ValueKey(module.collection!),
              collection: module.collection!,
              items: collections[module.collection]!.items,
            )
          : const SizedBox.shrink(),
  };

  Widget _empty(
    BuildContext context,
    SourceSheetPalette palette,
    String title,
    String subtitle,
  ) => LibraryStatusPanel(
    minHeight: 480,
    palette: palette,
    icon: Icons.add_to_drive_outlined,
    title: title,
    message: subtitle,
    action: FilledButton.icon(
      onPressed: () => context.go('/sources'),
      icon: const Icon(Icons.arrow_circle_right),
      label: const Text('前往媒体源添加'),
    ),
  );
  Widget _stats(HomeStats stats, SourceSheetPalette p, bool loading) {
    final tiles = [
      (stats.movies, '影片', Icons.movie_outlined, const Color(0xFF2E90FA)),
      (stats.series, '系列', Icons.layers_outlined, const Color(0xFF22D3A8)),
      (
        stats.episodes,
        '剧集',
        Icons.video_library_outlined,
        const Color(0xFFFF9F45),
      ),
      (
        stats.unwatched,
        '未观看',
        Icons.visibility_outlined,
        const Color(0xFFFF5C8A),
      ),
    ];
    return LayoutBuilder(
      builder: (context, size) {
        final labelWidth = MediaQuery.textScalerOf(context).scale(12.5) * 4;
        final minimum = 100 + labelWidth;
        final columns = size.maxWidth >= minimum * 4 + 48
            ? 4
            : size.maxWidth >= minimum * 2 + 16
            ? 2
            : 1;
        return Wrap(
          spacing: 16,
          runSpacing: 16,
          children: [
            for (final t in tiles)
              _HomeStatCard(
                width: (size.maxWidth - 16 * (columns - 1)) / columns,
                label: t.$2,
                value: loading ? '—' : _count(t.$1),
                icon: t.$3,
                color: t.$4,
              ),
          ],
        );
      },
    );
  }

  String _count(int value) =>
      value >= 10000 ? '${value ~/ 1000}K' : value.toString();
}

class _HomeBootstrapState extends StatelessWidget {
  const _HomeBootstrapState({
    required this.title,
    required this.subtitle,
    this.loading = false,
    this.onRetry,
  });

  final String title;
  final String subtitle;
  final bool loading;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: LibraryStatusPanel(
            palette: palette,
            minHeight: 260,
            loading: loading,
            icon: loading ? Icons.sync_rounded : Icons.cloud_off_outlined,
            kind: loading ? AppFeedbackKind.information : AppFeedbackKind.error,
            title: title,
            message: subtitle,
            actionLabel: '重试',
            onAction: onRetry,
          ),
        ),
      ),
    );
  }
}

class _HomeStatCard extends StatefulWidget {
  const _HomeStatCard({
    required this.width,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });

  final double width;
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  State<_HomeStatCard> createState() => _HomeStatCardState();
}

class _HomeStatCardState extends State<_HomeStatCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = SourceSheetPalette.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final companion = Color.lerp(widget.color, const Color(0xFF36BFFA), .38)!;
    final gradient = LinearGradient(colors: [widget.color, companion]);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        label: '${widget.label} ${widget.value}',
        child: AnimatedContainer(
          key: ValueKey('home-stat-card-${widget.label}'),
          width: widget.width,
          height:
              (42 +
                      MediaQuery.textScalerOf(context).scale(27) * 1.1 +
                      MediaQuery.textScalerOf(context).scale(12.5) * 1.2)
                  .ceilToDouble()
                  .clamp(87.0, double.infinity),
          duration: reduced ? Duration.zero : const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(
            0,
            _hovered && !reduced ? -4 : 0,
            0,
          ),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: palette.border),
            boxShadow: _hovered
                ? [
                    BoxShadow(
                      color: palette.shadow.withValues(alpha: .16),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ]
                : const [],
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  gradient: gradient,
                  borderRadius: BorderRadius.circular(13),
                  boxShadow: [
                    BoxShadow(
                      color: widget.color.withValues(alpha: .30),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Icon(widget.icon, color: Colors.white, size: 21),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ShaderMask(
                          blendMode: BlendMode.srcIn,
                          shaderCallback: gradient.createShader,
                          child: Text(
                            widget.value,
                            key: ValueKey('home-stat-${widget.label}'),
                            style: const TextStyle(
                              fontSize: 27,
                              height: 1.1,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      widget.label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.2,
                        fontWeight: FontWeight.w600,
                        color: palette.secondary,
                      ),
                    ),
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
