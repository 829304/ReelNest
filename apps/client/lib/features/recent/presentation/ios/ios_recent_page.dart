import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../home/application/home_providers.dart';
import '../../../home/application/ios_movie_work.dart';
import '../../../home/application/ios_detail_providers.dart';
import '../../../home/data/home_repository.dart';
import '../../../home/domain/home_snapshot.dart';
import '../../../home/presentation/ios/ios_home_navigation.dart';
import '../../../home/presentation/ios/ios_home_widgets.dart';
import '../../../playback/data/player_preferences_repository.dart';
import '../../../sources/application/ios_server_backend.dart';
import '../../../sources/application/source_providers.dart';
import '../../application/ios_recent_providers.dart';

/// 最近 tab: session browsing history plus paginated, refreshable recently
/// played items from every accepted remote video source.
class IosRecentPage extends ConsumerStatefulWidget {
  const IosRecentPage({super.key});

  @override
  ConsumerState<IosRecentPage> createState() => _IosRecentPageState();
}

class _IosRecentPageState extends ConsumerState<IosRecentPage> {
  static const _pageSize = 36;

  final _scroll = ScrollController();
  final _items = <HomeVideo>[];
  final _offsets = <String, int>{};
  final _hasMore = <String, bool>{};
  List<MediaSource> _sources = const [];

  bool _loading = true;
  bool _loadingMore = false;
  bool _loaded = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_reload());
    });
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_loading || _loadingMore || !_hasMore.values.any((value) => value)) {
      return;
    }
    if (_scroll.hasClients && _scroll.position.extentAfter < 600) {
      unawaited(_loadMore());
    }
  }

  Future<double> _threshold() async =>
      PlayerPreferencesRepository(ref.read(sourceRepositoryProvider).database)
          .watchedThreshold;

  Future<void> _reload({bool showSpinner = true}) async {
    final generation = ++_generation;
    if (showSpinner && mounted) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
      });
    }
    try {
      final remote = [
        for (final source in await ref.read(iosRemoteSourcesProvider.future))
          if (HomeRepository.accepts(source)) source,
      ];
      final threshold = await _threshold();
      final collected = <HomeVideo>[];
      final offsets = <String, int>{};
      final more = <String, bool>{};
      final errors = <String>[];
      final repository = ref.read(homeRepositoryProvider);
      for (final source in remote) {
        try {
          final page = await repository.page(
            source.id,
            HomeCollection.recentlyPlayed,
            offset: 0,
            limit: _pageSize,
            threshold: threshold,
          );
          collected.addAll(page.items);
          offsets[source.id] = page.nextOffset;
          more[source.id] = page.hasMore;
        } catch (error) {
          offsets[source.id] = 0;
          more[source.id] = false;
          errors.add('${source.name}：${sourceErrorMessage(error)}');
        }
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _sources = remote;
        _items
          ..clear()
          ..addAll(
            HomeVideoPolicy.merge(HomeCollection.recentlyPlayed, collected),
          );
        _offsets
          ..clear()
          ..addAll(offsets);
        _hasMore
          ..clear()
          ..addAll(more);
        _error = errors.isEmpty ? null : errors.join('；');
        _loading = false;
        _loadingMore = false;
        _loaded = true;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = sourceErrorMessage(error);
        _loading = false;
        _loadingMore = false;
        _loaded = true;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore.values.any((value) => value)) {
      return;
    }
    final generation = _generation;
    final sources = [..._sources];
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final threshold = await _threshold();
      final repository = ref.read(homeRepositoryProvider);
      final added = <HomeVideo>[];
      final offsets = {..._offsets};
      final more = {..._hasMore};
      final errors = <String>[];
      for (final source in sources) {
        if (more[source.id] != true) continue;
        try {
          final page = await repository.page(
            source.id,
            HomeCollection.recentlyPlayed,
            offset: offsets[source.id] ?? 0,
            limit: _pageSize,
            threshold: threshold,
          );
          added.addAll(page.items);
          offsets[source.id] = page.nextOffset;
          more[source.id] = page.hasMore;
        } catch (error) {
          errors.add('${source.name}：${sourceErrorMessage(error)}');
        }
      }
      if (!mounted || generation != _generation) return;
      final merged = HomeVideoPolicy.merge(HomeCollection.recentlyPlayed, [
        ..._items,
        ...added,
      ]);
      setState(() {
        _items
          ..clear()
          ..addAll(merged);
        _offsets
          ..clear()
          ..addAll(offsets);
        _hasMore
          ..clear()
          ..addAll(more);
        _error = errors.isEmpty ? null : errors.join('；');
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = sourceErrorMessage(error);
        _loadingMore = false;
      });
    }
  }

  Future<void> _clearPlayedHistory() async {
    if (_loading || _loadingMore || _items.isEmpty) return;
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('清除播放记录？'),
        content: const Text('将清除最近播放记录和本机播放进度，服务器上的媒体文件不会被删除。'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('ios-recent-clear-played-confirm'),
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _loadingMore = true;
      _error = null;
    });
    try {
      final threshold = await _threshold();
      final repository = ref.read(homeRepositoryProvider);
      final bySource = <String, Set<MediaIdentity>>{};
      for (final source in _sources) {
        var offset = 0;
        while (offset < 5000) {
          final page = await repository.page(
            source.id,
            HomeCollection.recentlyPlayed,
            offset: offset,
            limit: _pageSize,
            threshold: threshold,
          );
          for (final item in page.items) {
            bySource.putIfAbsent(source.id, () => {}).add(item.item.identity);
          }
          if (!page.hasMore || page.nextOffset <= offset) break;
          offset = page.nextOffset;
        }
      }
      var failed = 0;
      final expand = ref.read(iosExpandSeriesTargetsProvider);
      final clear = ref.read(iosClearHistoryProvider);
      for (final entry in bySource.entries) {
        if (entry.value.isEmpty) continue;
        final targets = await expand(entry.value);
        if (targets.isEmpty) continue;
        failed += await clear(targets);
      }
      if (!mounted) return;
      await _reload(showSpinner: false);
      if (!mounted) return;
      if (failed > 0) {
        setState(() {
          _error = '有 $failed 项未能清除远程播放记录，本机记录已清除。';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadingMore = false;
          _error = sourceErrorMessage(error);
        });
      }
    }
  }

  void _open(BuildContext context, HomeVideo video) {
    unawaited(context.push(iosWorkDetailLocation(video), extra: video));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(homePlaybackRevisionsProvider, (_, _) {
      unawaited(_reload(showSpinner: false));
    });
    ref.listen(sourceChangesProvider, (_, _) {
      unawaited(_reload(showSpinner: false));
    });

    final p = IosPalette.of(context);
    final remoteAsync = ref.watch(iosRemoteSourcesProvider);
    final remoteById = {
      for (final source in (remoteAsync.value ?? const <MediaSource>[]).where(
        HomeRepository.accepts,
      ))
        source.id: source,
    };
    final browsed = dedupeIosMovieWorkCards([
      for (final video in ref.watch(iosRecentBrowsingProvider))
        if (remoteById[video.source.id] case final source?
            when video.belongsTo(source))
          video,
    ]);
    final played = dedupeIosMovieWorkCards(
      _items.where((video) {
        final source = remoteById[video.source.id];
        return source != null && video.belongsTo(source);
      }),
    );
    final loading = _loading && !_loaded;
    final sourcesEmpty =
        remoteAsync.hasValue && remoteById.isEmpty && browsed.isEmpty;

    final scaler = MediaQuery.textScalerOf(context);
    final width = MediaQuery.sizeOf(context).width;
    final posterWidth = ((width - 40 - 20) / 3).clamp(84.0, 152.0);
    final gridExtent =
        posterWidth * 1.5 +
        8 +
        scaler.scale(13.5) * 1.25 +
        2 +
        scaler.scale(11.5) * 1.25 +
        4;

    return IosPageScaffold(
      child: CustomScrollView(
        key: const PageStorageKey<String>('ios-recent-scroll'),
        controller: _scroll,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: IosLargeTitleHeader(
              title: '最近',
              subtitle: '浏览记录与最近播放',
              trailing: browsed.isEmpty
                  ? null
                  : CupertinoButton(
                      key: const ValueKey('ios-recent-clear'),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(44, 36),
                      onPressed: () =>
                          ref.read(iosRecentBrowsingProvider.notifier).clear(),
                      child: Text(
                        '清除浏览',
                        style: IosText.footnote(p).copyWith(
                          color: p.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            ),
          ),
          CupertinoSliverRefreshControl(
            onRefresh: () => _reload(showSpinner: false),
            refreshIndicatorExtent: 52,
          ),
          if (loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: IosLoadingState(label: '正在读取最近记录…'),
            )
          else if (_error != null && browsed.isEmpty && played.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: iosBottomContentPadding(context),
                ),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: IosNotice(
                      key: const ValueKey('ios-recent-error'),
                      kind: IosNoticeKind.error,
                      message: _error!,
                      actionLabel: '重试',
                      onAction: () => unawaited(_reload()),
                    ),
                  ),
                ),
              ),
            )
          else if (browsed.isEmpty && played.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: iosBottomContentPadding(context),
                ),
                child: Center(
                  child: IosEmptyState(
                    icon: CupertinoIcons.clock,
                    title: sourcesEmpty ? '还没有最近记录' : '还没有可展示的记录',
                    message: sourcesEmpty
                        ? '添加 Emby、Jellyfin 或 Plex 后，浏览过的影片会出现在这里。'
                        : '在首页打开任意影片后，会出现在最近浏览里；播放过的内容会保留在最近播放。',
                    actionLabel: sourcesEmpty ? '添加媒体服务器' : '去首页看看',
                    actionIcon: sourcesEmpty
                        ? CupertinoIcons.add
                        : CupertinoIcons.house,
                    onAction: () => context.go(sourcesEmpty ? '/sources' : '/'),
                  ),
                ),
              ),
            )
          else ...[
            if (_error != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: IosNotice(
                    key: const ValueKey('ios-recent-error'),
                    kind: IosNoticeKind.error,
                    message: _error!,
                    actionLabel: '重试',
                    onAction: () => unawaited(_reload()),
                  ),
                ),
              ),
            if (browsed.isNotEmpty) ...[
              const SliverToBoxAdapter(child: IosSectionHeader(title: '最近浏览')),
              _buildGrid(
                section: 'browsed',
                items: browsed,
                posterWidth: posterWidth,
                gridExtent: gridExtent,
              ),
            ],
            if (played.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: IosSectionHeader(
                  title: '最近播放',
                  action: CupertinoButton(
                    key: const ValueKey('ios-recent-clear-played'),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(44, 32),
                    onPressed: _loadingMore
                        ? null
                        : () => unawaited(_clearPlayedHistory()),
                    child: Text(
                      '清除播放',
                      style: IosText.footnote(
                        p,
                      ).copyWith(color: p.accent, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
              _buildGrid(
                section: 'played',
                items: played,
                posterWidth: posterWidth,
                gridExtent: gridExtent,
              ),
              if (_loadingMore)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.only(top: 12, bottom: 18),
                    child: Center(child: CupertinoActivityIndicator(radius: 9)),
                  ),
                )
              else if (_hasMore.values.any((value) => value))
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 14),
                    child: Center(
                      child: CupertinoButton(
                        key: const ValueKey('ios-recent-load-more'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        minimumSize: const Size(44, 36),
                        onPressed: () => unawaited(_loadMore()),
                        child: Text(
                          '加载更多',
                          style: IosText.footnote(p).copyWith(
                            color: p.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
            SliverToBoxAdapter(
              child: SizedBox(height: iosBottomContentPadding(context) + 8),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGrid({
    required String section,
    required List<HomeVideo> items,
    required double posterWidth,
    required double gridExtent,
  }) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 16,
          crossAxisSpacing: 10,
          mainAxisExtent: gridExtent,
        ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final video = items[index];
          final identity = video.item.identity;
          return IosHomePosterCard(
            key: ValueKey(
              'ios-recent-$section-${identity.sourceId}-${identity.localId}',
            ),
            video: video,
            width: posterWidth,
            onTap: () => _open(context, video),
          );
        }, childCount: items.length),
      ),
    );
  }
}
