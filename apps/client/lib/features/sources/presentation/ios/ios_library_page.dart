import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/media_source.dart';
import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';
import '../../application/emby_providers.dart';
import '../../application/source_providers.dart';
import '../media_server_brand_mark.dart';
import 'ios_source_actions.dart';

enum _IosSourceAction { sync, cancelSync, settings, reauthenticate, remove }

/// 媒体库 tab: add and manage remote media servers/libraries. Poster browsing
/// and category lists live in home browse pages, not in this management tab.
class IosLibraryPage extends ConsumerStatefulWidget {
  const IosLibraryPage({super.key});

  @override
  ConsumerState<IosLibraryPage> createState() => _IosLibraryPageState();
}

class _IosLibraryPageState extends ConsumerState<IosLibraryPage>
    with WidgetsBindingObserver {
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(sourceReachabilityProvider);
    }
  }

  Future<void> _add() async {
    if (_busy) return;
    setState(() => _error = null);
    try {
      final added = await showIosAddServerFlow(context);
      if (added != null && mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    }
  }

  Future<void> _showSourceActions(
    MediaSource source,
    SourceScanState scan,
  ) async {
    if (_busy) return;
    final action = await showCupertinoModalPopup<_IosSourceAction>(
      context: context,
      builder: (sheetContext) => CupertinoActionSheet(
        title: Text(source.name),
        message: Text('${source.kind.label} · 来源管理'),
        actions: [
          CupertinoActionSheetAction(
            key: const ValueKey('ios-source-action-sync'),
            onPressed: () => Navigator.of(sheetContext).pop(
              scan.busy ? _IosSourceAction.cancelSync : _IosSourceAction.sync,
            ),
            child: Text(scan.busy ? '取消同步' : '立即同步'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('ios-source-action-settings'),
            onPressed: () =>
                Navigator.of(sheetContext).pop(_IosSourceAction.settings),
            child: const Text('选库与同步策略…'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('ios-source-action-reauthenticate'),
            onPressed: () =>
                Navigator.of(sheetContext).pop(_IosSourceAction.reauthenticate),
            child: const Text('重新认证…'),
          ),
          CupertinoActionSheetAction(
            key: const ValueKey('ios-source-action-remove'),
            isDestructiveAction: true,
            onPressed: () =>
                Navigator.of(sheetContext).pop(_IosSourceAction.remove),
            child: const Text('移除服务器'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.of(sheetContext).pop(),
          child: const Text('取消'),
        ),
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _IosSourceAction.sync:
        setState(() => _error = null);
        unawaited(ref.read(sourceScansProvider.notifier).scan(source.id));
      case _IosSourceAction.cancelSync:
        ref.read(sourceScansProvider.notifier).cancel(source.id);
      case _IosSourceAction.settings:
        await showIosSourceSettings(context, source);
      case _IosSourceAction.reauthenticate:
        await showIosSourceReauthentication(context, source);
      case _IosSourceAction.remove:
        await _confirmRemove(source);
    }
  }

  Future<void> _confirmRemove(MediaSource source) async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialogContext) => CupertinoAlertDialog(
        title: const Text('移除媒体服务器？'),
        content: Text('将移除「${source.name}」及其应用内索引，服务器上的媒体文件不会被删除。'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            key: const ValueKey('ios-confirm-remove-source'),
            isDestructiveAction: true,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(embyConnectionProvider).remove(source.id);
      if (!mounted) return;
      ref.invalidate(sourcesProvider);
      ref.invalidate(sourceReachabilityProvider);
    } catch (error) {
      if (mounted) _error = sourceErrorMessage(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref
        .watch(sourcesProvider)
        .whenData(
          (items) =>
              items.where((source) => source.kind.isRemoteVideoSource).toList(),
        );
    final scans = ref.watch(sourceScansProvider);
    final reachable = ref.watch(sourceReachabilityProvider).value;
    final items = sources.value;
    final subtitle = items == null || items.isEmpty
        ? '添加与管理媒体服务器和媒体库'
        : '${items.length} 个媒体服务器 · 管理媒体库';

    return IosPageScaffold(
      child: CustomScrollView(
        key: const PageStorageKey<String>('ios-library-scroll'),
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverToBoxAdapter(
            child: IosLargeTitleHeader(
              title: '媒体库',
              subtitle: subtitle,
              trailing: IosCircleIconButton(
                key: const ValueKey('ios-add-server'),
                icon: CupertinoIcons.add,
                semanticLabel: '添加媒体服务器',
                onPressed: _busy ? null : _add,
              ),
            ),
          ),
          ..._buildBody(context, sources, scans, reachable),
        ],
      ),
    );
  }

  List<Widget> _buildBody(
    BuildContext context,
    AsyncValue<List<MediaSource>> sources,
    Map<String, SourceScanState> scans,
    Map<String, bool>? reachable,
  ) {
    final errorNotice = _error == null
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
        ...errorNotice,
        const SliverFillRemaining(
          hasScrollBody: false,
          child: IosLoadingState(label: '正在读取媒体服务器…'),
        ),
      ];
    }
    if (sources.hasError && !sources.hasValue) {
      return [
        ...errorNotice,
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
                  ref.invalidate(sourceReachabilityProvider);
                },
              ),
            ),
          ),
        ),
      ];
    }
    final items = sources.value ?? const <MediaSource>[];
    if (items.isEmpty) {
      return [
        ...errorNotice,
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.only(bottom: iosBottomContentPadding(context)),
            child: Center(
              child: IosEmptyState(
                icon: CupertinoIcons.rectangle_stack,
                title: '还没有媒体服务器',
                message: '连接 Emby、Jellyfin 或 Plex，同步电影与剧集。',
                actionLabel: '添加媒体服务器',
                actionIcon: CupertinoIcons.add,
                onAction: _busy ? null : _add,
              ),
            ),
          ),
        ),
      ];
    }
    return [
      ...errorNotice,
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          20,
          2,
          20,
          iosBottomContentPadding(context),
        ),
        sliver: SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, index) {
            final source = items[index];
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _IosSourceCard(
                key: ValueKey('ios-source-${source.id}'),
                source: source,
                scan: scans[source.id] ?? const SourceScanState(),
                reachable: reachable?[source.id],
                enabled: !_busy,
                onOpen: () => showIosSourceSettings(context, source),
                onActions: () => _showSourceActions(
                  source,
                  scans[source.id] ?? const SourceScanState(),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }
}

class _IosSourceCard extends StatelessWidget {
  const _IosSourceCard({
    required this.source,
    required this.scan,
    required this.reachable,
    required this.enabled,
    required this.onOpen,
    required this.onActions,
    super.key,
  });

  final MediaSource source;
  final SourceScanState scan;
  final bool? reachable;
  final bool enabled;
  final VoidCallback onOpen;
  final VoidCallback onActions;

  String get _address {
    final uri = Uri.tryParse(source.location);
    if (uri != null && uri.host.isNotEmpty) {
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    }
    return source.location;
  }

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final brandColor = mediaServerBrandColor(source.kind);
    final (statusLabel, statusColor) = _status(p);
    final address = _address;
    final detail = [
      if (address.isNotEmpty && address != source.name) address,
      if (source.itemCount > 0) '${source.itemCount} 项',
    ].join(' · ');
    return IosCard(
      onTap: enabled ? onOpen : null,
      semanticLabel: '${source.name}，$statusLabel',
      padding: const EdgeInsets.fromLTRB(14, 14, 4, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: brandColor.withValues(alpha: .15),
              borderRadius: BorderRadius.circular(14),
            ),
            child: MediaServerBrandMark(kind: source.kind, size: 27),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        source.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: IosText.headline(p),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IosStatusChip(
                      label: statusLabel,
                      color: statusColor,
                      icon: scan.busy
                          ? null
                          : reachable == false
                          ? CupertinoIcons.wifi_slash
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  detail.isEmpty ? source.kind.label : detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosText.footnote(p),
                ),
                if (scan.message case final message?) ...[
                  const SizedBox(height: 6),
                  Text(
                    message,
                    style: IosText.caption(
                      p,
                      color: scan.failed
                          ? p.destructive
                          : scan.cancelled
                          ? p.warning
                          : p.secondaryLabel,
                    ),
                  ),
                ],
                if (scan.busy) ...[
                  const SizedBox(height: 8),
                  Container(
                    height: 4,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: p.fill,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: scan.progress.totalFiles > 0
                            ? scan.progress.fraction.clamp(0.0, 1.0)
                            : 0.35,
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: p.accent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Semantics(
            button: true,
            label: '${source.name} 更多操作',
            child: CupertinoButton(
              key: ValueKey('ios-source-actions-${source.id}'),
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 44),
              onPressed: enabled ? onActions : null,
              child: Icon(
                CupertinoIcons.ellipsis,
                size: 20,
                color: p.secondaryLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  (String, Color) _status(IosPalette p) {
    if (scan.busy) {
      return (scan.queued ? '等待同步' : '同步中', p.accent);
    }
    if (scan.failed) return ('同步失败', p.destructive);
    if (scan.cancelled) return ('已取消', p.warning);
    if (source.lastScan == null) return ('等待同步', p.warning);
    return switch (reachable) {
      false => ('离线', p.warning),
      true => ('在线', p.success),
      null => ('在线', p.success),
    };
  }
}
