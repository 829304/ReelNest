import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../home/application/home_providers.dart';
import '../../../home/data/home_repository.dart';
import '../../../home/domain/home_snapshot.dart';
import '../../../home/presentation/ios/ios_home_navigation.dart';
import '../../../home/presentation/ios/ios_home_widgets.dart';
import '../../../sources/application/ios_server_backend.dart';
import '../../application/ios_recent_providers.dart';

/// 最近 tab: session browsing history plus persistent recently played items
/// from the shared home collections (remote video sources only).
class IosRecentPage extends ConsumerWidget {
  const IosRecentPage({super.key});

  void _open(BuildContext context, HomeVideo video) {
    unawaited(
      context.push(iosMediaPreviewLocation(video.item.identity), extra: video),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = IosPalette.of(context);
    final remoteAsync = ref.watch(iosRemoteSourcesProvider);
    final remoteById = {
      for (final source in (remoteAsync.value ?? const <MediaSource>[]).where(
        HomeRepository.accepts,
      ))
        source.id: source,
    };
    final browsed = [
      for (final video in ref.watch(iosRecentBrowsingProvider))
        if (remoteById[video.source.id] case final source?
            when video.belongsTo(source))
          video,
    ];
    final playedState = ref.watch(
      homeCollectionProvider(HomeCollection.recentlyPlayed),
    );
    final played = playedState.items
        .where((video) {
          final source = remoteById[video.source.id];
          return source != null && video.belongsTo(source);
        })
        .toList(growable: false);
    final loading =
        remoteAsync.isLoading && !remoteAsync.hasValue ||
        (playedState.loading && played.isEmpty && browsed.isEmpty);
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
          if (loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: IosLoadingState(label: '正在读取最近记录…'),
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
            if (browsed.isNotEmpty) ...[
              const SliverToBoxAdapter(child: IosSectionHeader(title: '最近浏览')),
              _buildGrid(
                context,
                section: 'browsed',
                items: browsed,
                posterWidth: posterWidth,
                gridExtent: gridExtent,
              ),
            ],
            if (played.isNotEmpty) ...[
              const SliverToBoxAdapter(child: IosSectionHeader(title: '最近播放')),
              _buildGrid(
                context,
                section: 'played',
                items: played,
                posterWidth: posterWidth,
                gridExtent: gridExtent,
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

  Widget _buildGrid(
    BuildContext context, {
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
