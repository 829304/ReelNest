import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../sources/application/source_providers.dart';
import '../application/home_providers.dart';
import '../application/home_source.dart';
import '../data/home_repository.dart';
import '../domain/home_snapshot.dart';
import 'widgets/home_video_card.dart';

class HomeCollectionPage extends ConsumerStatefulWidget {
  const HomeCollectionPage({
    required this.collection,
    this.global = false,
    super.key,
  });
  final HomeCollection collection;
  final bool global;
  @override
  ConsumerState<HomeCollectionPage> createState() => _HomeCollectionPageState();
}

class _HomeCollectionPageState extends ConsumerState<HomeCollectionPage> {
  int _visible = 36;
  final _pageCounts = <String, int>{};
  final _scroll = ScrollController();
  Set<String> _more = {};
  bool _pageRequested = false;
  bool _pageVisible = false;
  int _loaded = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_loadNearEnd);
  }

  void _loadNearEnd() {
    if (!mounted ||
        !_pageVisible ||
        _pageRequested ||
        !_scroll.hasClients ||
        _scroll.position.extentAfter > 500 ||
        (_more.isEmpty && _loaded <= _visible)) {
      return;
    }
    setState(() {
      _visible += 36;
      for (final id in _more) {
        _pageCounts[id] = (_pageCounts[id] ?? 1) + 1;
      }
      _pageRequested = true;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sources = widget.global
        ? ref.watch(sidebarSourcesProvider)
        : ref.watch(homeSourcesProvider);
    final videos = <HomeVideo>[], errors = <String>[];
    final more = <String>{};
    var loading = sources.isLoading;
    final recommended = widget.collection.usesRecommendations;
    final failedPages = <HomeQuery>[];
    Iterable<String> failedRecommendations = const [];
    if (recommended) {
      final board = ref.watch(homeCollectionProvider(widget.collection));
      videos.addAll(board.items);
      errors.addAll(board.errors.values);
      failedRecommendations = board.errors.keys;
      loading |= board.loading;
    }
    for (final source
        in (sources.value ?? [])
            .where(HomeRepository.accepts)
            .where((_) => !recommended)) {
      // A refresh may change how many excluded rows precede the next card.
      final count = _pageCounts[source.id] ?? 1;
      var offset = 0;
      for (var index = 0; index < count; index++) {
        final query = (
          sourceId: source.id,
          collection: widget.collection,
          offset: offset,
        );
        final page = ref.watch(homeVideoPageProvider(query));
        videos.addAll(
          page.value?.items.where((video) => video.belongsTo(source)) ?? [],
        );
        loading |= page.isLoading;
        if (page.hasError) {
          failedPages.add(query);
          errors.add('${source.name}：${sourceErrorMessage(page.error!)}');
        }
        if (page.hasError || page.value?.hasMore != true) break;
        if (page.value!.nextOffset <= offset) break;
        offset = page.value!.nextOffset;
        if (!page.isLoading && index == count - 1) more.add(source.id);
      }
    }
    if (sources.hasError) errors.add(sourceErrorMessage(sources.error!));
    final items = recommended
        ? videos
        : HomeVideoPolicy.merge(widget.collection, videos);
    // Each source applies the series preference before paging. Once the merged
    // list contains a series, a movie-only source cannot contribute later pages.
    if (widget.collection == HomeCollection.continueWatching &&
        items.any(HomeVideoPolicy.isSeries)) {
      final activeSources = items.map((video) => video.source.id).toSet();
      more.removeWhere((id) => !activeSources.contains(id));
    }
    final shown = items.take(_visible).toList();
    _more = more;
    _pageRequested = false;
    _loaded = items.length;
    _pageVisible =
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (_pageVisible && (_more.isNotEmpty || _loaded > _visible)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadNearEnd());
    }
    return CustomScrollView(
      controller: _scroll,
      key: PageStorageKey('home-collection-${widget.collection.name}'),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(36, 28, 36, 22),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.collection.title,
                        style: const TextStyle(
                          fontSize: 29,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          context.canPop() ? context.pop() : context.go('/'),
                      child: const Text('返回'),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  '已载入 ${items.length} 项',
                  style: const TextStyle(fontSize: 12.5),
                ),
                for (final error in errors) Text(error),
                if (errors.isNotEmpty)
                  TextButton(
                    onPressed: () {
                      if (sources.hasError) {
                        ref.invalidate(sidebarSourcesProvider);
                      }
                      for (final query in failedPages) {
                        retryHomeFailure(ref, homeVideoPageProvider(query));
                      }
                      retryHomeRecommendations(ref, failedRecommendations);
                    },
                    child: const Text('重试'),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          sliver: SliverGrid(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 190,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: 158 / 236,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) => HomeVideoCard(
                key: ValueKey(shown[i].item.identity),
                video: shown[i],
              ),
              childCount: shown.length,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.all(22),
          sliver: SliverToBoxAdapter(
            child: Center(
              child: loading
                  ? const Text('正在读取…')
                  : more.isNotEmpty || items.length > _visible
                  ? const SizedBox.shrink()
                  : Text(
                      items.isEmpty && errors.isEmpty ? '暂无内容' : '已显示全部已载入内容',
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
