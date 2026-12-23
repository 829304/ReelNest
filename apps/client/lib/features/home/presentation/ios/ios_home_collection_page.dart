import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../playback/data/player_preferences_repository.dart';
import '../../../sources/application/source_providers.dart';
import '../../application/home_providers.dart';
import '../../domain/home_snapshot.dart';
import 'ios_home_navigation.dart';
import 'ios_home_widgets.dart';

/// Full-list page behind home-row “查看全部” and the 收藏 / 想看 settings entries.
class IosHomeCollectionPage extends ConsumerStatefulWidget {
  const IosHomeCollectionPage({
    required this.sourceId,
    required this.collection,
    required this.title,
    this.sourceName,
    this.initialItems,
    super.key,
  });

  final String sourceId;
  final HomeCollection collection;
  final String title;
  final String? sourceName;

  /// Scored recommendation rows carry their complete board list; paginated
  /// rows leave this null and load through [HomeRepository.page].
  final List<HomeVideo>? initialItems;

  @override
  ConsumerState<IosHomeCollectionPage> createState() =>
      _IosHomeCollectionPageState();
}

class _IosHomeCollectionPageState extends ConsumerState<IosHomeCollectionPage> {
  static const _pageSize = 36;

  final _scroll = ScrollController();
  final _items = <HomeVideo>[];
  int _nextOffset = 0;
  int _generation = 0;
  bool _hasMore = true;
  bool _loading = false;
  bool _loadedOnce = false;
  String? _error;

  bool get _preloaded => widget.initialItems != null;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    if (_preloaded) {
      _items.addAll(widget.initialItems!);
      _loadedOnce = true;
      _hasMore = false;
    } else {
      unawaited(_reload());
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_preloaded || _loading || !_hasMore || _error != null) return;
    if (_scroll.hasClients && _scroll.position.extentAfter < 600) {
      unawaited(_loadMore());
    }
  }

  Future<void> _reload() async {
    if (_preloaded) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final threshold = await PlayerPreferencesRepository(
        ref.read(sourceRepositoryProvider).database,
      ).watchedThreshold;
      if (!mounted || generation != _generation) return;
      final page = await ref
          .read(homeRepositoryProvider)
          .page(
            widget.sourceId,
            widget.collection,
            offset: 0,
            limit: _pageSize,
            threshold: threshold,
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        _items
          ..clear()
          ..addAll(page.items);
        _nextOffset = page.nextOffset;
        _hasMore = page.hasMore;
        _loadedOnce = true;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = sourceErrorMessage(error);
        _loadedOnce = true;
      });
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadMore() async {
    if (_preloaded || _loading || !_hasMore) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final threshold = await PlayerPreferencesRepository(
        ref.read(sourceRepositoryProvider).database,
      ).watchedThreshold;
      if (!mounted || generation != _generation) return;
      final page = await ref
          .read(homeRepositoryProvider)
          .page(
            widget.sourceId,
            widget.collection,
            offset: _nextOffset,
            limit: _pageSize,
            threshold: threshold,
          );
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _nextOffset = page.nextOffset;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loading = false);
      }
    }
  }

  String get _emptyTitle => switch (widget.collection) {
    HomeCollection.watchlist => '还没有想看',
    HomeCollection.favorites => '还没有收藏',
    HomeCollection.recentlyPlayed => '还没有最近播放',
    HomeCollection.continueWatching => '没有正在观看的内容',
    HomeCollection.recentSeries => '还没有最近添加的剧集',
    _ => '暂无内容',
  };

  String get _emptyMessage => switch (widget.collection) {
    HomeCollection.watchlist => '在详情页标记想看的影片，会集中显示在这里。',
    HomeCollection.favorites => '在详情页标记喜欢的影片，会集中显示在这里。',
    HomeCollection.recentlyPlayed => '开始播放电视剧集或电影后，最近播放记录会显示在这里。',
    HomeCollection.continueWatching => '开始观看剧集后，可从继续观看列表接着播放。',
    HomeCollection.recentSeries => '同步媒体库后，最近更新的剧集会显示在这里。',
    _ => '同步完成后，符合条件的内容会显示在这里。',
  };

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final subtitle = [
      if (widget.sourceName?.isNotEmpty == true) widget.sourceName!,
      if (_loadedOnce) '${_items.length} 项',
    ].join(' · ');

    return CupertinoPageScaffold(
      backgroundColor: p.background,
      child: CustomScrollView(
        key: const PageStorageKey<String>('ios-collection-scroll'),
        controller: _scroll,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          if (!_preloaded)
            CupertinoSliverRefreshControl(
              onRefresh: _reload,
              refreshIndicatorExtent: 52,
            ),
          SliverToBoxAdapter(child: _header(context, p, subtitle)),
          ..._body(context, p),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, IosPalette p, String subtitle) {
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      padding: EdgeInsets.fromLTRB(10, top + 6, 20, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IosCircleIconButton(
            key: const ValueKey('ios-collection-back'),
            icon: CupertinoIcons.chevron_back,
            semanticLabel: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
            backgroundColor: p.fill,
            size: 36,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosText.title(p),
                  ),
                ),
                if (subtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: IosText.footnote(p),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _body(BuildContext context, IosPalette p) {
    if (_error != null && _items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              iosBottomContentPadding(context),
            ),
            child: Column(
              children: [
                IosNotice(
                  kind: IosNoticeKind.error,
                  message: _error!,
                  actionLabel: _preloaded ? null : '重试',
                  onAction: _preloaded ? null : () => unawaited(_reload()),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    if (!_loadedOnce && _items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 36),
            child: IosLoadingState(label: '正在载入${widget.title}…'),
          ),
        ),
      ];
    }
    if (_items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(
              top: 12,
              bottom: iosBottomContentPadding(context),
            ),
            child: IosEmptyState(
              icon: widget.collection == HomeCollection.favorites
                  ? CupertinoIcons.heart
                  : widget.collection == HomeCollection.watchlist
                  ? CupertinoIcons.bookmark
                  : CupertinoIcons.film,
              title: _emptyTitle,
              message: _emptyMessage,
              actionLabel: '返回',
              actionIcon: CupertinoIcons.chevron_back,
              onAction: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          iosBottomContentPadding(context) + 12,
        ),
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final columns = ((constraints.crossAxisExtent + gap) / 124)
                .floor()
                .clamp(2, 6);
            final width =
                (constraints.crossAxisExtent - gap * (columns - 1)) / columns;
            final scaler = MediaQuery.textScalerOf(context);
            final textHeight =
                scaler.scale(13.5) * 1.25 + 2 + scaler.scale(11.5) * 1.25 + 10;
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: gap,
                mainAxisSpacing: 16,
                mainAxisExtent: width * 1.5 + textHeight,
              ),
              itemCount: _items.length,
              itemBuilder: (context, index) {
                final video = _items[index];
                final identity = video.item.identity;
                return IosHomePosterCard(
                  key: ValueKey(
                    'ios-collection-item-${identity.sourceId}-${identity.localId}',
                  ),
                  video: video,
                  width: width,
                  onTap: () => unawaited(
                    context.push(iosWorkDetailLocation(video), extra: video),
                  ),
                );
              },
            );
          },
        ),
      ),
      if (_loading)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(bottom: 18),
            child: Center(child: CupertinoActivityIndicator(radius: 9)),
          ),
        )
      else if (_error != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: IosNotice(
              kind: IosNoticeKind.error,
              message: _error!,
              actionLabel: '重试',
              onAction: () => unawaited(_loadMore()),
            ),
          ),
        ),
    ];
  }
}
