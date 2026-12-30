import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../ui/theme/design_tokens.dart';
import '../../../../domain/media.dart';
import '../../../../ui/theme/source_sheet_palette.dart';
import '../../../music/application/music_providers.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/data/artwork_image_pipeline.dart';
import '../../../sources/presentation/local_media_artwork.dart';
import '../../application/home_actions.dart';
import '../../application/home_music_providers.dart';
import '../../application/home_search_providers.dart';
import '../../domain/home_search.dart';
import '../../domain/home_music.dart';
import '../../domain/home_snapshot.dart';
import '../../data/home_repository.dart';
import 'home_music_module.dart';
import 'home_inline_notice.dart';
import '../../../../ui/widgets/library_state_panel.dart';
import '../../../../ui/widgets/app_feedback.dart';

/// GlobalSearchView embeds in the homepage scroll view. Each result is a lazy
/// 40x60 poster row, not another independently scrolling list/grid.
class HomeSearchResults extends ConsumerWidget {
  const HomeSearchResults({required this.query, super.key});
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = SourceSheetPalette.of(context);
    final sources = ref.watch(sidebarSourcesProvider).value ?? [];
    final key = (
      query: query,
      scope: sources
          .where(HomeRepository.accepts)
          .map(homeSearchScope)
          .join('\n'),
    );
    final result = ref.watch(homeSearchProvider(key));
    final state = result.value ?? HomeSearchState(loading: result.isLoading);
    final musicScope = homeMusicScope(sources);
    final musicKey = (query: query, scope: musicScope);
    final musicIndex = musicScope.isNotEmpty
        ? ref.watch(homeMusicIndexProvider(musicScope))
        : const HomeMusicIndex();
    final musicResult = musicScope.isNotEmpty
        ? ref.watch(homeMusicSearchProvider(musicKey))
        : null;
    final songs = musicResult?.value ?? const [];
    final count = state.count + songs.length;
    final loading =
        result.isLoading ||
        state.loading ||
        musicIndex.loading ||
        musicResult?.isLoading == true;
    final errors = [
      ...state.errors.values,
      ...musicIndex.errors.values,
      if (result.hasError) '搜索暂时失败，请重试。',
      if (musicResult?.hasError == true) '音乐搜索暂时失败，请重试。',
    ];
    final failed = errors.isNotEmpty;
    final showFailurePanel = failed && count == 0 && !loading;
    void retry() {
      if (state.errors.containsKey('sources')) {
        ref.invalidate(sidebarSourcesProvider);
      }
      for (final source in sources.where(HomeRepository.accepts)) {
        if (state.errors.containsKey(source.id)) {
          ref.invalidate(
            homeSearchSourceProvider((
              sourceId: source.id,
              scope: homeSearchScope(source),
              query: query,
            )),
          );
        }
      }
      ref.invalidate(homeSearchProvider(key));
      if (musicIndex.errors.isNotEmpty || musicResult?.hasError == true) {
        ref.invalidate(musicLibraryProvider);
        ref.invalidate(homeRemoteMusicProvider);
        ref.invalidate(homeMusicSearchProvider(musicKey));
      }
    }

    final title = loading
        ? '正在搜索“$query”'
        : count == 0
        ? failed
              ? '搜索未完成“$query”'
              : '未找到“$query”'
        : '搜索“$query”';
    Widget panel(String title, String subtitle) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.staticSurface.withValues(alpha: .94),
        borderRadius: BorderRadius.circular(DesignTokens.cardRadius),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: p.iconChip,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(Icons.search, color: p.accent, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12, color: p.secondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: panel(
          title,
          '${count == 0 ? '可尝试片名、演员、剧集名称，或歌曲名、艺人和专辑。' : '影视与音乐结果按媒体类型分组。'}${!loading && count > 0 ? ' $count 个结果' : ''}',
        ),
      ),
      if (state.partial)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: HomeInlineNotice(
              compact: true,
              icon: Icons.info_outline_rounded,
              message: '远程媒体库显示已载入范围内的搜索结果；完整同步后将补齐。',
            ),
          ),
        ),
      if (failed && !showFailurePanel)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: HomeInlineNotice(
              compact: true,
              kind: AppFeedbackKind.error,
              icon: Icons.error_outline_rounded,
              message: errors.join('\n'),
              actionLabel: '重试',
              onAction: retry,
            ),
          ),
        ),
      if (count == 0)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: LibraryStatusPanel(
              palette: p,
              minHeight: 180,
              actionLabel: showFailurePanel ? '重试' : null,
              onAction: showFailurePanel ? retry : null,
              loading: loading,
              kind: !loading && failed
                  ? AppFeedbackKind.error
                  : AppFeedbackKind.information,
              icon: loading
                  ? Icons.search_rounded
                  : failed
                  ? Icons.error_outline_rounded
                  : Icons.search_off_rounded,
              title: loading
                  ? '正在匹配媒体资料'
                  : failed
                  ? '暂时无法完成搜索'
                  : '无匹配结果',
              message: loading
                  ? '按电影、剧集等分类匹配，命中后会立即显示。'
                  : failed
                  ? errors.join('\n')
                  : '支持拼音及首字母搜索，也可以试试曲名、艺人或专辑。',
            ),
          ),
        ),
    ];
    void addMusic() {
      if (songs.isEmpty) return;
      slivers.addAll([
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 12),
            child: Row(
              children: [
                Icon(Icons.music_note_outlined, size: 20, color: p.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '音乐',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '点击条目立即播放',
                        style: TextStyle(fontSize: 12, color: p.secondary),
                      ),
                    ],
                  ),
                ),
                Text('${songs.length} 项', style: TextStyle(color: p.secondary)),
              ],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: songs.length,
          itemBuilder: (_, index) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: HomeMusicSearchRow(
              key: ValueKey(songs[index].identity),
              track: songs[index],
            ),
          ),
        ),
      ]);
    }

    for (final group in state.groups.entries) {
      if (group.key == HomeSearchGroup.other) addMusic();
      slivers.addAll([
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 12),
            child: Row(
              children: [
                Icon(
                  switch (group.key) {
                    HomeSearchGroup.movie => Icons.movie_outlined,
                    HomeSearchGroup.tvShow => Icons.tv,
                    HomeSearchGroup.anime => Icons.auto_awesome,
                    HomeSearchGroup.documentary => Icons.menu_book,
                    HomeSearchGroup.variety => Icons.mic_none,
                    HomeSearchGroup.other => Icons.inbox_outlined,
                  },
                  size: 20,
                  color: p.accent,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.key.title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        '点击条目查看详情',
                        style: TextStyle(fontSize: 12, color: p.secondary),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${group.value.length} 项',
                  style: TextStyle(color: p.secondary),
                ),
              ],
            ),
          ),
        ),
        SliverList.builder(
          itemCount: group.value.length,
          itemBuilder: (_, index) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _SearchRow(
              key: ValueKey(group.value[index].item.identity),
              video: group.value[index],
            ),
          ),
        ),
      ]);
    }
    if (!state.groups.containsKey(HomeSearchGroup.other)) addMusic();
    if (loading && count > 0) {
      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: panel('继续穿透其他分类', '已显示先命中的结果，其余来源仍在匹配。'),
          ),
        ),
      );
    }
    return SliverLayoutBuilder(
      builder: (_, constraints) {
        final inset = DesignTokens.contentInset(
          constraints.crossAxisExtent,
          normal: 36,
        );
        return SliverPadding(
          padding: EdgeInsets.fromLTRB(inset, 22, inset, 28),
          sliver: SliverMainAxisGroup(slivers: slivers),
        );
      },
    );
  }
}

class _SearchRow extends ConsumerStatefulWidget {
  const _SearchRow({required this.video, super.key});
  final HomeVideo video;
  @override
  ConsumerState<_SearchRow> createState() => _SearchRowState();
}

class _SearchRowState extends ConsumerState<_SearchRow> {
  final _rowFocus = FocusNode();
  bool _hover = false, _focused = false;

  @override
  void dispose() {
    _rowFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = SourceSheetPalette.of(context);
    final video = widget.video, item = video.item;
    final genres = item.remote?.genres ?? video.genres;
    final rating = video.providerRating;
    final subtitle = [
      mediaTypes[item.displayType] ?? '其他',
      if (item.year != null) '${item.year}',
      if (genres.isNotEmpty) genres.join(', '),
      if (rating != null && rating > 0) '★ ${rating.toStringAsFixed(1)}',
    ].join(' · ');
    final active =
        (_hover || _focused) &&
        !Scrollable.recommendDeferredLoadingForContext(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (focused) {
          if (_focused != focused) setState(() => _focused = focused);
        },
        child: Semantics(
          label: '${item.title}，$subtitle',
          hint: '打开媒体详情',
          button: true,
          child: AnimatedContainer(
            duration: reduced ? Duration.zero : DesignTokens.hoverMotion,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
              border: DesignTokens.focusBorder(
                focused: _focused,
                accent: p.accent,
                idle: p.border,
              ),
            ),
            child: Material(
              color: active
                  ? p.hoverPill
                  : p.staticSurface.withValues(alpha: .9),
              borderRadius: BorderRadius.circular(11),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('home-search-open-${item.identity}'),
                focusNode: _rowFocus,
                borderRadius: BorderRadius.circular(DesignTokens.controlRadius),
                onTap: () async {
                  // Remember the selected row even when an inactive desktop
                  // window has no primary focus. Restoring the field scrolls
                  // the retained results back to the top.
                  _rowFocus.requestFocus();
                  FocusManager.instance.applyFocusChangesIfNeeded();
                  await context.push(homeDetailLocation(video));
                  // Dependency refresh retains prior rows while cached detail
                  // terms reload. invalidate() would collapse the list on pop.
                  if (mounted) {
                    ref
                        .read(sourceRepositoryProvider)
                        .traceChanged(sourceIds: [item.identity.sourceId]);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: SizedBox(
                          width: 40,
                          height: 60,
                          child: LocalMediaArtwork(
                            source: video.source,
                            item: item,
                            minimumDecodeWidth: searchPosterDecodeWidth,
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
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: p.secondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right,
                        size: 16,
                        color: active ? p.selectedTint : p.secondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
