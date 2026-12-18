import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../../sources/application/source_providers.dart';
import '../../../sources/presentation/ios/ios_source_actions.dart';
import '../../../sources/presentation/media_server_brand_mark.dart';

/// 首页 tab (P2 skeleton): remote server overview and quick entries. Continue
/// watching / recently added / recommendations rows are wired with the P3
/// remote browsing and detail pipeline.
class IosHomePage extends ConsumerStatefulWidget {
  const IosHomePage({super.key});

  @override
  ConsumerState<IosHomePage> createState() => _IosHomePageState();
}

class _IosHomePageState extends ConsumerState<IosHomePage> {
  bool _adding = false;
  String? _error;

  Future<void> _add() async {
    if (_adding) return;
    setState(() {
      _adding = true;
      _error = null;
    });
    try {
      await showIosAddServerFlow(context);
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final sources = ref.watch(sourcesProvider);
    final scans = ref.watch(sourceScansProvider);
    final remote = (sources.value ?? const <MediaSource>[])
        .where((source) => source.kind.isRemoteVideoSource)
        .toList(growable: false);
    final subtitle = remote.isEmpty
        ? '连接媒体服务器，开始你的观影主页'
        : '${remote.length} 个媒体服务器';
    return IosPageScaffold(
      child: CustomScrollView(
        key: const PageStorageKey<String>('ios-home-scroll'),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: IosLargeTitleHeader(title: '首页', subtitle: subtitle),
          ),
          ..._buildBody(context, p, sources, remote, scans),
        ],
      ),
    );
  }

  List<Widget> _buildBody(
    BuildContext context,
    IosPalette p,
    AsyncValue<List<MediaSource>> sources,
    List<MediaSource> remote,
    Map<String, SourceScanState> scans,
  ) {
    final errorSliver = _error == null
        ? const <Widget>[]
        : [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                child: IosNotice(
                  kind: IosNoticeKind.error,
                  message: _error!,
                  actionLabel: '关闭',
                  onAction: () => setState(() => _error = null),
                ),
              ),
            ),
          ];
    if (sources.isLoading && !sources.hasValue) {
      return [
        ...errorSliver,
        const SliverFillRemaining(
          hasScrollBody: false,
          child: IosLoadingState(label: '正在读取媒体服务器…'),
        ),
      ];
    }
    if (sources.hasError && !sources.hasValue) {
      return [
        ...errorSliver,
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
                onAction: () => ref.invalidate(sourcesProvider),
              ),
            ),
          ),
        ),
      ];
    }
    if (remote.isEmpty) {
      return [
        ...errorSliver,
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: iosBottomContentPadding(context)),
            child: Center(
              child: IosEmptyState(
                icon: CupertinoIcons.play_rectangle,
                title: '连接你的媒体服务器',
                message: '添加 Emby、Jellyfin 或 Plex 服务器，即可在首页浏览媒体库、继续观看并跨来源搜索。',
                actionLabel: _adding ? '正在打开…' : '添加媒体服务器',
                actionIcon: CupertinoIcons.add,
                onAction: _adding ? null : _add,
              ),
            ),
          ),
        ),
      ];
    }
    return [
      ...errorSliver,
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
          child: Row(
            children: [
              Expanded(
                child: _IosQuickAction(
                  key: const ValueKey('ios-home-quick-search'),
                  icon: CupertinoIcons.search,
                  title: '搜索',
                  subtitle: '跨来源查找',
                  onTap: () => context.go('/search'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _IosQuickAction(
                  key: const ValueKey('ios-home-quick-add'),
                  icon: CupertinoIcons.add,
                  title: '添加服务器',
                  subtitle: 'Emby / Jellyfin / Plex',
                  onTap: _adding ? null : _add,
                ),
              ),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: IosSectionHeader(
          title: '我的媒体服务器',
          action: IosInlineAction(
            label: '管理',
            onPressed: () => context.go('/sources'),
          ),
        ),
      ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          iosBottomContentPadding(context),
        ),
        sliver: SliverList.builder(
          itemCount: remote.length,
          itemBuilder: (_, index) {
            final source = remote[index];
            final scan = scans[source.id] ?? const SourceScanState();
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _IosHomeSourceCard(
                key: ValueKey('ios-home-source-${source.id}'),
                source: source,
                scan: scan,
                onTap: () => context.go('/sources'),
              ),
            );
          },
        ),
      ),
    ];
  }
}

class _IosQuickAction extends StatelessWidget {
  const _IosQuickAction({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    return IosCard(
      onTap: onTap,
      semanticLabel: title,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: p.accentSoft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: p.accent),
          ),
          const SizedBox(height: 10),
          Text(title, style: IosText.headline(p)),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: IosText.caption(p),
          ),
        ],
      ),
    );
  }
}

class _IosHomeSourceCard extends StatelessWidget {
  const _IosHomeSourceCard({
    required this.source,
    required this.scan,
    required this.onTap,
    super.key,
  });

  final MediaSource source;
  final SourceScanState scan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final brandColor = mediaServerBrandColor(source.kind);
    final status = scan.busy
        ? (scan.queued ? '等待同步' : '同步中')
        : scan.failed
        ? '同步失败'
        : source.lastScan == null
        ? '等待同步'
        : '已连接';
    final statusColor = scan.failed
        ? p.destructive
        : scan.busy || source.lastScan == null
        ? p.warning
        : p.success;
    final detail = [
      source.kind.label,
      if (source.itemCount > 0) '${source.itemCount} 项',
    ].join(' · ');
    return IosCard(
      onTap: onTap,
      semanticLabel: '${source.name}，$detail，$status',
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: brandColor.withValues(alpha: .15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: MediaServerBrandMark(kind: source.kind, size: 26),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  source.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.headline(p),
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.footnote(p),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IosStatusChip(label: status, color: statusColor),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_right, size: 16, color: p.tertiaryLabel),
        ],
      ),
    );
  }
}
