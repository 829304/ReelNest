import 'dart:async';
import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media.dart';
import '../../../../domain/media_source.dart';
import '../../../../storage/preference_store.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../home/application/home_search_providers.dart';
import '../../../home/application/ios_movie_work.dart';
import '../../../home/domain/home_search.dart';
import '../../../home/domain/home_snapshot.dart';
import '../../../home/presentation/ios/ios_home_navigation.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/presentation/ios/ios_source_actions.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../../sources/presentation/media_server_brand_mark.dart';
import '../../application/ios_search_providers.dart';

/// 搜索 tab: live cross-source search across connected remote video servers.
/// Result detail navigation arrives with the iOS detail page in P3.
class IosSearchPage extends ConsumerStatefulWidget {
  const IosSearchPage({super.key});

  @override
  ConsumerState<IosSearchPage> createState() => _IosSearchPageState();
}

class _IosSearchPageState extends ConsumerState<IosSearchPage> {
  static const _maxHistory = 8;
  static const _historyPreferenceKey = 'ios.search.history';
  final _controller = TextEditingController();
  final _focusNode = FocusNode();
  String _query = '';
  String? _sourceFilterId;
  HomeSearchGroup? _typeFilter;
  final List<String> _history = [];
  bool _historyDirty = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadHistory());
  }

  Future<void> _loadHistory() async {
    try {
      final value = await ref
          .read(sourceRepositoryProvider)
          .database
          .preferenceValue(_historyPreferenceKey);
      if (!mounted || _historyDirty || value == null || value.isEmpty) return;
      final decoded = jsonDecode(value);
      if (decoded is! List) return;
      final restored = decoded
          .whereType<String>()
          .map((entry) => entry.trim())
          .where((entry) => entry.isNotEmpty)
          .toSet()
          .take(_maxHistory)
          .toList(growable: false);
      if (restored.isEmpty) return;
      setState(() {
        _history
          ..clear()
          ..addAll(restored);
      });
    } catch (_) {
      // A corrupt or unavailable search history must not break search.
    }
  }

  Future<void> _persistHistory() async {
    try {
      await ref
          .read(sourceRepositoryProvider)
          .database
          .writePreference(
            _historyPreferenceKey,
            _history.isEmpty ? null : jsonEncode(_history),
          );
    } catch (_) {
      // Keep the in-session history usable if persistence fails.
    }
  }

  void _clearHistory() {
    if (_history.isEmpty) return;
    _historyDirty = true;
    setState(_history.clear);
    unawaited(_persistHistory());
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _setQuery(String value) {
    if (_query == value) return;
    setState(() {
      _query = value;
      if (value.trim().isEmpty) {
        _sourceFilterId = null;
        _typeFilter = null;
      }
    });
  }

  void _clearFilters() {
    setState(() {
      _sourceFilterId = null;
      _typeFilter = null;
    });
  }

  void _submit(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    _historyDirty = true;
    setState(() {
      _history
        ..remove(query)
        ..insert(0, query);
      if (_history.length > _maxHistory) {
        _history.removeRange(_maxHistory, _history.length);
      }
    });
    unawaited(_persistHistory());
  }

  void _useHistory(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _focusNode.requestFocus();
    _setQuery(query);
  }

  Future<void> _addServer() async {
    if (!mounted) return;
    await showIosAddServerFlow(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final sources = ref.watch(sourcesProvider);
    final remote = (sources.value ?? const <MediaSource>[])
        .where((source) => source.kind.isRemoteVideoSource)
        .toList(growable: false);
    return IosPageScaffold(
      child: CustomScrollView(
        key: const PageStorageKey<String>('ios-search-scroll'),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverToBoxAdapter(
            child: IosLargeTitleHeader(
              title: '搜索',
              subtitle: '跨来源搜索电影与剧集',
              bottom: CupertinoSearchTextField(
                key: const ValueKey('ios-search-field'),
                controller: _controller,
                focusNode: _focusNode,
                placeholder: '片名、演员或拼音首字母',
                style: IosText.body(p),
                placeholderStyle: IosText.body(p, color: p.tertiaryLabel),
                backgroundColor: p.fill,
                borderRadius: BorderRadius.circular(14),
                itemColor: p.secondaryLabel,
                cursorColor: p.accent,
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 11,
                ),
                autocorrect: false,
                onChanged: _setQuery,
                onSubmitted: _submit,
              ),
            ),
          ),
          ..._buildBody(context, p, sources, remote),
        ],
      ),
    );
  }

  List<Widget> _buildBody(
    BuildContext context,
    IosPalette p,
    AsyncValue<List<MediaSource>> sources,
    List<MediaSource> remote,
  ) {
    if (sources.isLoading && !sources.hasValue) {
      return [
        const SliverFillRemaining(
          hasScrollBody: false,
          child: IosLoadingState(label: '正在读取媒体服务器…'),
        ),
      ];
    }
    if (sources.hasError && !sources.hasValue) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                iosBottomContentPadding(context),
              ),
              child: IosNotice(
                kind: IosNoticeKind.error,
                message: sourceErrorMessage(sources.error!),
                actionLabel: '重试',
                onAction: () {
                  ref.invalidate(sourcesProvider);
                  ref.invalidate(sidebarSourcesProvider);
                },
              ),
            ),
          ),
        ),
      ];
    }
    if (remote.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: iosBottomContentPadding(context)),
            child: Center(
              child: IosEmptyState(
                icon: CupertinoIcons.search,
                title: '还没有可搜索的媒体库',
                message: '连接 Emby、Jellyfin 或 Plex 后，可在这里跨来源搜索电影与剧集。',
                actionLabel: '添加媒体服务器',
                actionIcon: CupertinoIcons.add,
                onAction: _addServer,
              ),
            ),
          ),
        ),
      ];
    }
    if (_query.trim().isEmpty) {
      return [_buildDiscover(p, remote.length)];
    }
    final scope = iosSearchScope(remote);
    final key = (query: _query, scope: scope);
    final result = ref.watch(iosSearchProvider(key));
    final state = result.value ?? HomeSearchState(loading: result.isLoading);
    final unfilteredCount = state.count;
    final groups = <HomeSearchGroup, List<HomeVideo>>{};
    for (final entry in state.groups.entries) {
      if (_typeFilter != null && entry.key != _typeFilter) continue;
      final items = dedupeIosMovieWorkCards(
        _sourceFilterId == null
            ? entry.value
            : entry.value.where(
                (video) => video.item.identity.sourceId == _sourceFilterId,
              ),
      );
      if (items.isNotEmpty) groups[entry.key] = items;
    }
    final count = groups.values.fold(0, (sum, items) => sum + items.length);
    final loading = result.isLoading || state.loading;
    final errors = [
      for (final entry in state.errors.entries)
        if (_sourceFilterId == null ||
            entry.key == _sourceFilterId ||
            entry.key == 'sources')
          entry.value,
      if (result.hasError && state.errors.isEmpty) '搜索暂时失败，请重试。',
    ];
    final failed = errors.isNotEmpty;
    final hasFilters = _sourceFilterId != null || _typeFilter != null;
    final slivers = <Widget>[
      SliverToBoxAdapter(child: _buildFilters(p, remote)),
    ];
    if (state.partial) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: IosNotice(
              kind: IosNoticeKind.info,
              message: '远程媒体库当前只显示已载入范围的结果，完整同步后将补齐。',
            ),
          ),
        ),
      );
    }
    if (failed) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: IosNotice(
              kind: IosNoticeKind.error,
              message: errors.join('\n'),
              actionLabel: '重试',
              onAction: () => _retry(remote, state, scope),
            ),
          ),
        ),
      );
    }
    if (loading && unfilteredCount == 0 && !failed) {
      slivers.add(
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: iosBottomContentPadding(context)),
            child: Center(
              child: IosLoadingState(label: '正在搜索“${_query.trim()}”…'),
            ),
          ),
        ),
      );
      return slivers;
    }
    if (count == 0 && !loading) {
      final filteredEmpty = hasFilters && unfilteredCount > 0;
      slivers.add(
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: iosBottomContentPadding(context)),
            child: Center(
              child: IosEmptyState(
                icon: CupertinoIcons.search,
                title: filteredEmpty
                    ? '当前筛选下没有匹配内容'
                    : failed
                    ? '搜索未完成'
                    : '未找到“${_query.trim()}”',
                message: filteredEmpty
                    ? '尝试切换来源或类型，或清除筛选后查看全部结果。'
                    : failed
                    ? '部分来源搜索失败，请重试后再确认结果。'
                    : '试试片名、演员、剧集名称，或使用拼音首字母。',
                actionLabel: filteredEmpty ? '清除筛选' : null,
                actionIcon: filteredEmpty ? CupertinoIcons.xmark_circle : null,
                onAction: filteredEmpty ? _clearFilters : null,
              ),
            ),
          ),
        ),
      );
      return slivers;
    }
    for (final group in groups.entries) {
      slivers.add(
        SliverToBoxAdapter(
          child: IosSectionHeader(
            title: group.key.title,
            action: Text('${group.value.length} 项', style: IosText.footnote(p)),
          ),
        ),
      );
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          sliver: SliverList.builder(
            itemCount: group.value.length,
            itemBuilder: (_, index) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _IosSearchResultTile(
                key: ValueKey(
                  'ios-search-result-${group.value[index].item.identity.sourceId}-${group.value[index].item.identity.localId}',
                ),
                video: group.value[index],
                onTap: () => context.push(
                  iosWorkDetailLocation(group.value[index]),
                  extra: group.value[index],
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (loading && count > 0) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CupertinoActivityIndicator(radius: 9),
                const SizedBox(width: 8),
                Text('正在继续搜索其他来源…', style: IosText.footnote(p)),
              ],
            ),
          ),
        ),
      );
    }
    slivers.add(
      SliverToBoxAdapter(
        child: SizedBox(height: iosBottomContentPadding(context)),
      ),
    );
    return slivers;
  }

  Widget _buildFilters(IosPalette p, List<MediaSource> remote) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 0, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 32,
            child: ListView(
              key: const PageStorageKey<String>('ios-search-type-filters'),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              children: [
                _IosSearchFilterChip(
                  key: const ValueKey('ios-search-type-all'),
                  label: '全部类型',
                  selected: _typeFilter == null,
                  onTap: () => setState(() => _typeFilter = null),
                ),
                for (final group in HomeSearchGroup.values) ...[
                  const SizedBox(width: 8),
                  _IosSearchFilterChip(
                    key: ValueKey('ios-search-type-${group.name}'),
                    label: group.title,
                    selected: _typeFilter == group,
                    onTap: () => setState(() => _typeFilter = group),
                  ),
                ],
                const SizedBox(width: 20),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 32,
            child: ListView(
              key: const PageStorageKey<String>('ios-search-source-filters'),
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              children: [
                _IosSearchFilterChip(
                  key: const ValueKey('ios-search-source-all'),
                  label: '全部来源',
                  selected: _sourceFilterId == null,
                  onTap: () => setState(() => _sourceFilterId = null),
                ),
                for (final source in remote) ...[
                  const SizedBox(width: 8),
                  _IosSearchFilterChip(
                    key: ValueKey('ios-search-source-${source.id}'),
                    label: source.name,
                    selected: _sourceFilterId == source.id,
                    onTap: () => setState(() => _sourceFilterId = source.id),
                  ),
                ],
                const SizedBox(width: 20),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDiscover(IosPalette p, int sourceCount) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_history.isNotEmpty) ...[
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('最近搜索', style: IosText.headline(p)),
                    ),
                  ),
                  IosInlineAction(
                    key: const ValueKey('ios-search-clear-history'),
                    label: '清空',
                    onPressed: _clearHistory,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              IosCard(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  children: [
                    for (var i = 0; i < _history.length; i++) ...[
                      if (i > 0)
                        Container(
                          height: .5,
                          margin: const EdgeInsets.only(left: 14),
                          color: p.separator.withValues(alpha: .6),
                        ),
                      _IosHistoryRow(
                        key: ValueKey('ios-search-history-${_history[i]}'),
                        query: _history[i],
                        onTap: () => _useHistory(_history[i]),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
            ],
            IosCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: p.accentSoft,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          CupertinoIcons.search,
                          size: 20,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '跨 $sourceCount 个媒体服务器搜索',
                          style: IosText.headline(p),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '支持中文片名、演员与拼音首字母。结果按电影、电视剧等类型分组，并实时显示已命中的来源。',
                    style: IosText.subhead(p),
                  ),
                ],
              ),
            ),
            SizedBox(height: iosBottomContentPadding(context) + 8),
          ],
        ),
      ),
    );
  }

  void _retry(List<MediaSource> remote, HomeSearchState state, String scope) {
    if (state.errors.containsKey('sources')) {
      ref.invalidate(sourcesProvider);
      ref.invalidate(sidebarSourcesProvider);
    }
    for (final source in remote) {
      if (state.errors.containsKey(source.id)) {
        ref.invalidate(
          homeSearchSourceProvider((
            sourceId: source.id,
            scope: homeSearchScope(source),
            query: _query,
          )),
        );
      }
    }
    ref.invalidate(iosSearchProvider((query: _query, scope: scope)));
  }
}

class _IosSearchFilterChip extends StatelessWidget {
  const _IosSearchFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: selected ? p.accent : p.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? p.accent : p.separator.withValues(alpha: .65),
              width: .7,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IosText.footnote(
              p,
              color: selected ? p.onAccent : p.label,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

class _IosSearchResultTile extends StatelessWidget {
  const _IosSearchResultTile({
    required this.video,
    required this.onTap,
    super.key,
  });

  final HomeVideo video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final item = video.item;
    final genres = item.remote?.genres ?? video.genres;
    final rating = video.providerRating;
    final meta = [
      mediaTypes[item.displayType] ?? '其他',
      if (item.year != null) '${item.year}',
      if (genres.isNotEmpty) genres.take(2).join(', '),
      if (rating != null && rating > 0) '★ ${rating.toStringAsFixed(1)}',
    ].join(' · ');
    return IosCard(
      onTap: onTap,
      semanticLabel: '${item.title}，$meta，来自 ${video.source.name}',
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 64,
              height: 96,
              child: LocalMediaArtwork(
                source: video.source,
                item: item,
                minimumDecodeWidth: 64,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.headline(p),
                ),
                const SizedBox(height: 5),
                if (meta.isNotEmpty)
                  Text(
                    meta,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: IosText.footnote(p),
                  ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    MediaServerBrandMark(kind: video.source.kind, size: 15),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        video.source.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.caption(p),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _IosHistoryRow extends StatelessWidget {
  const _IosHistoryRow({required this.query, required this.onTap, super.key});

  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 46,
        child: Row(
          children: [
            const SizedBox(width: 14),
            Icon(CupertinoIcons.time, size: 17, color: p.tertiaryLabel),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                query,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IosText.callout(p),
              ),
            ),
            const SizedBox(width: 10),
            Icon(
              CupertinoIcons.arrow_up_left,
              size: 15,
              color: p.tertiaryLabel,
            ),
            const SizedBox(width: 14),
          ],
        ),
      ),
    );
  }
}
