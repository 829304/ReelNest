import '../../home/application/home_source.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../../domain/library_health.dart';
import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_confirmation_dialog.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/dashboard_surfaces.dart';
import '../../../ui/widgets/page_content.dart';
import '../../../ui/widgets/source_icons.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../metadata/application/metadata_supplement_providers.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/application/network_device_providers.dart';
import '../../sources/application/url_video_providers.dart';
import '../../sources/presentation/url_source_sheet.dart';
import '../application/health_providers.dart';
import '../application/maintenance_task_providers.dart';
import '../../../app/runtime_observations.dart';
import 'health_overview.dart';
import '../../sources/presentation/emby_task_center.dart';

/// LibraryHealthCenterView's video scores, source/file checks, failed URL
/// links and metadata / duplicate candidates. Music remains a separate module.
class LibraryHealthPage extends ConsumerStatefulWidget {
  const LibraryHealthPage({super.key});
  @override
  ConsumerState<LibraryHealthPage> createState() => _LibraryHealthPageState();
}

class _LibraryHealthPageState extends ConsumerState<LibraryHealthPage>
    with WidgetsBindingObserver {
  bool _expanded = true;
  String _tool = '全部';
  Widget _tools(LibraryHealthSnapshot snapshot) {
    final counts = {
      '来源': snapshot.offline.length,
      '元数据': snapshot.metadataGaps.length,
      '失效文件': snapshot.missing.length,
      '失效链接': snapshot.unhealthyURLs.length,
      '重复项': snapshot.duplicates.length,
      '详情资料': snapshot.detailGaps.length,
    };
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: [
            colors.primary.withValues(alpha: .12),
            colors.surfaceContainerLow,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '维护工具',
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final name in ['全部', ...counts.keys])
                ChoiceChip(
                  key: ValueKey('health-tool-$name'),
                  selected: _tool == name,
                  label: Text(name == '全部' ? name : '$name  ${counts[name]}'),
                  onSelected: (_) => setState(() => _tool = name),
                ),
            ],
          ),
          if (counts[_tool] == 0 && snapshot.evaluationComplete)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('当前分类暂无待处理项。'),
            ),
        ],
      ),
    );
  }

  bool _shows(String name) => _tool == '全部' || _tool == name;
  bool _saving = false;
  bool _cleaning = false;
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
      ref.invalidate(rawLibraryHealthProvider);
    }
  }

  Future<void> _ignore(HealthIssueKey key) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(healthRepositoryProvider).ignore(key);
      if (mounted) {
        showAppToast(
          context,
          '已忽略健康项，可在设置中恢复显示。',
          kind: AppFeedbackKind.success,
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = '健康项保存失败，请重试。');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _reconnectNetworkSource(MediaSource source) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(networkDeviceProvider).reconnect(source);
      ref.invalidate(sourceReachabilityProvider);
      ref.invalidate(rawLibraryHealthProvider);
      if (mounted) {
        showAppToast(
          context,
          '${source.name} 已重新挂载，可以继续扫描或播放。',
          kind: AppFeedbackKind.success,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _removeMissing(
    LibraryHealthSnapshot snapshot,
    List<IndexedMedia> items,
  ) async {
    if (_cleaning || items.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppConfirmationDialog(
        title: items.length == 1
            ? '确认从索引移除“${items.single.title}”？'
            : '确认从索引移除 ${items.length} 个失效条目？',
        message: '仅移除 ReelNest 内部索引，不会修改媒体文件；离线来源中的条目会保留。',
        confirmLabel: '仅从 ReelNest 索引移除',
        destructive: true,
      ),
    );
    if (confirmed != true || !mounted || _cleaning) return;
    setState(() {
      _cleaning = true;
      _error = null;
    });
    final controller = ref.read(libraryMaintenanceProvider);
    try {
      final result = await controller.removeMissing(
        snapshot,
        items.map((item) => item.identity).toSet(),
      );
      if (!mounted) return;
      ref.invalidate(rawLibraryHealthProvider);
      showAppToast(
        context,
        result.removed == 0
            ? '没有可清理条目。离线、已恢复或状态不明的条目已保留。'
            : '索引已清理：已移除 ${result.removed} 个失效条目，保留 ${result.retained} 个条目。媒体文件没有被修改。',
      );
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _cleaning = false);
    }
  }

  Future<void> _keepDuplicate(
    LibraryHealthSnapshot snapshot,
    List<IndexedMedia> group,
    IndexedMedia keeping,
  ) async {
    if (_cleaning || group.length < 2) return;
    final removeCount = group.length - 1;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppConfirmationDialog(
        title: '保留“${keeping.title}”，从索引移除同组其余 $removeCount 项？',
        message:
            '将从 ReelNest 索引移除同组其余 $removeCount 个顶层版本及其剧集子条目，并随索引删除这些被移除条目的播放记录、评级和手动合集归属。磁盘文件会保留，当前保留项不受影响。重新扫描可让文件再次入库，但无法恢复上述本地记录。',
        confirmLabel: '保留并移除其余',
        destructive: true,
      ),
    );
    if (confirmed != true || !mounted || _cleaning) return;
    setState(() {
      _cleaning = true;
      _error = null;
    });
    try {
      final removed = await ref
          .read(duplicateIndexCleanupProvider)
          .remove(snapshot: snapshot, group: group, keeping: keeping.identity);
      if (!mounted) return;
      ref.invalidate(rawLibraryHealthProvider);
      showAppToast(
        context,
        removed == 0
            ? '没有可移除的同组条目，请重新检测后再试。'
            : '已保留“${keeping.title}”，从索引移除 $removed 个同组版本。磁盘文件没有被修改；重新扫描可再次入库，但播放记录、评级和手动合集归属不会恢复。',
        kind: AppFeedbackKind.success,
      );
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _cleaning = false);
    }
  }

  Future<void> _copyURL(MediaIdentity identity) async {
    try {
      final url = await ref.read(urlVideoRepositoryProvider).location(identity);
      await Clipboard.setData(ClipboardData(text: url));
      if (mounted) {
        showAppToast(context, '已复制链接', kind: AppFeedbackKind.success);
      }
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    }
  }

  Future<void> _removeURL(IndexedMedia item) async {
    if (_saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AppConfirmationDialog(
        title: '从其他视频移除“${item.title}”？',
        message: '将移除这个网络视频地址；已下载到本机的文件不会被删除。',
        confirmLabel: '移除',
        destructive: true,
      ),
    );
    if (confirmed != true || !mounted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(urlVideoRepositoryProvider).remove({item.identity});
      ref.invalidate(urlVideosProvider);
      ref.invalidate(rawLibraryHealthProvider);
      if (mounted) {
        showAppToast(context, '网络视频地址已移除。', kind: AppFeedbackKind.success);
      }
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _manageURLs() => showDialog<void>(
    context: context,
    builder: (_) => const UrlSourceManagementSheet(),
  );

  Future<void> _supplementMetadata() async {
    setState(() => _error = null);
    try {
      await ref.read(metadataSupplementProvider.notifier).start();
      if (mounted) ref.invalidate(rawLibraryHealthProvider);
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    }
  }

  void _open(IndexedMedia item) => context.pushNamed(
    'local-media-detail',
    pathParameters: {
      'sourceId': item.identity.sourceId,
      'mediaKey': base64Url.encode(utf8.encode(item.identity.localId)),
    },
  );
  List<IndexedMedia> _supplementableGaps(LibraryHealthSnapshot snapshot) {
    final sources = {
      for (final source in snapshot.inventory.sources) source.id: source,
    };
    final byIdentity = <MediaIdentity, IndexedMedia>{
      for (final item in snapshot.metadataGapItems) item.identity: item,
      for (final item in snapshot.detailGapItems) item.identity: item,
    };
    return byIdentity.values
        .where((item) {
          final source = sources[item.identity.sourceId];
          return source?.kind.isDirectorySource == true &&
              source!.options.includeInMetadataFetch &&
              const {'movie', 'tvShow', 'anime'}.contains(item.type);
        })
        .toList(growable: false);
  }

  Widget _action(String label, SourceGlyph glyph, VoidCallback? onPressed) =>
      Tooltip(
        message: label,
        child: SourceSheetButton(
          label: '',
          icon: SourceLineIcon(glyph, size: 13),
          height: 27,
          horizontalPadding: 8,
          onPressed: onPressed,
        ),
      );

  Widget _materialAction(
    String label,
    IconData icon,
    VoidCallback? onPressed, {
    Color? color,
  }) => Tooltip(
    message: label,
    child: SourceSheetButton(
      label: '',
      icon: Icon(icon, size: 14, color: color),
      height: 30,
      horizontalPadding: 9,
      onPressed: onPressed,
    ),
  );
  Widget _pill(String label, Color tint) =>
      DashboardStatusBadge(label: label, tint: tint);
  Widget _heading(
    String title,
    String subtitle, {
    IconData? icon,
    String? badge,
  }) => DashboardSectionHeading(
    title: title,
    subtitle: subtitle,
    icon: icon,
    badge: badge,
  );

  @override
  Widget build(BuildContext context) {
    final health = ref.watch(libraryHealthProvider);
    final supplement = ref.watch(metadataSupplementProvider);
    final scanning = ref.watch(
      sourceScansProvider.select((scans) => scans.values.any((s) => s.busy)),
    );
    final palette = SourceSheetPalette.of(context);
    final hasSupplementableGaps = health.asData == null
        ? false
        : _supplementableGaps(health.requireValue).isNotEmpty;
    return PageContent(
      title: '仪表盘',
      subtitle: '汇总片库健康、后台任务和需要处理的维护事项。',
      header: DashboardPageHeader(
        title: '仪表盘',
        subtitle: '汇总片库健康、后台任务和需要处理的维护事项。',
        icon: const SourceTitleIcon(kind: SourceTitleIconKind.dashboard),
        actions: [
          if (hasSupplementableGaps)
            SourceSheetButton(
              key: const ValueKey('supplement-metadata-header'),
              label: supplement.running ? '补充中…' : '一键补充',
              icon: const SourceLineIcon(SourceGlyph.plus, size: 15),
              onPressed: supplement.running ? null : _supplementMetadata,
            ),
          SourceSheetButton(
            label: '扫描全部',
            icon: const SourceLineIcon(SourceGlyph.refresh, size: 15),
            onPressed:
                scanning ||
                    _cleaning ||
                    health.asData?.value.inventory.sources.isNotEmpty != true
                ? null
                : () => ref
                      .read(sourceScansProvider.notifier)
                      .scanAll(health.requireValue.inventory.sources),
          ),
          if (health.asData?.value.safeMissing.isNotEmpty == true)
            SourceSheetButton(
              label: '清理失效索引',
              outlined: true,
              onPressed: scanning || _cleaning
                  ? null
                  : () {
                      final snapshot = health.requireValue;
                      _removeMissing(
                        snapshot,
                        snapshot.missingItems
                            .where(
                              (item) =>
                                  snapshot.safeMissing.contains(item.identity),
                            )
                            .toList(),
                      );
                    },
            ),
          SourceSheetButton(
            label: '任务中心',
            onPressed: () => context.go('/health/tasks'),
          ),
          SourceSheetButton(
            label: '重新检测',
            icon: const SourceLineIcon(SourceGlyph.refresh, size: 15),
            prominent: true,
            onPressed: () => ref.invalidate(rawLibraryHealthProvider),
          ),
        ],
      ),
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppInlineNotice(
              message: _error!,
              kind: AppFeedbackKind.error,
            ),
          ),
        ...health.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () => const [
            DashboardStatePanel(
              title: '正在读取媒体库状态',
              message: '正在汇总来源、索引、缓存与后台任务，请稍候。',
              icon: Icons.monitor_heart_outlined,
              busy: true,
            ),
          ],
          error: (error, _) => [
            DashboardStatePanel(
              title: '媒体库状态读取失败',
              message: sourceErrorMessage(error),
              kind: AppFeedbackKind.error,
              icon: Icons.error_outline_rounded,
              actionLabel: '重新检测',
              onAction: () => ref.invalidate(rawLibraryHealthProvider),
            ),
          ],
          data: (snapshot) => _sections(snapshot, palette, scanning),
        ),
      ],
    );
  }

  List<Widget> _sections(
    LibraryHealthSnapshot snapshot,
    SourceSheetPalette palette,
    bool scanning,
  ) {
    final supplement = ref.watch(metadataSupplementProvider);
    if (snapshot.inventory.sources.isEmpty) {
      return [
        DashboardEmptyState(
          title: snapshot.configurationSources.isEmpty
              ? '尚未添加媒体源'
              : '没有可检测的视频媒体源',
          message: snapshot.configurationSources.isEmpty
              ? '添加媒体源后，可在这里查看片库健康状态。'
              : '当前没有参与视频检测的媒体源；音乐后续单独实现，照片已移出当前范围。',
          icon: Icons.monitor_heart_outlined,
          action: Column(
            children: [
              DashboardStatusBadge(
                label: snapshot.configurationSources.isEmpty
                    ? '暂无媒体库'
                    : '视频检测范围为空',
                tint: const Color(0xFF0EA5E9),
              ),
              const SizedBox(height: 12),
              SourceSheetButton(
                label: '管理媒体源',
                prominent: true,
                onPressed: () => context.go('/sources'),
              ),
            ],
          ),
        ),
      ];
    }
    final sources = snapshot.localSources;
    final missing = snapshot.missingItems;
    final gaps = snapshot.metadataGapItems;
    final supplementable = _supplementableGaps(snapshot);
    final supplementableIDs = {
      for (final item in supplementable) item.identity,
    };
    return [
      if (snapshot.evaluationComplete) ...[
        HealthOverview(
          snapshot: snapshot,
          tasks: ref.watch(observedTasksProvider),
        ),
        if (snapshot.partialIndex)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: AppInlineNotice(
              message: '当前检测仅覆盖已载入的媒体；完整同步后可重新检测。',
              kind: AppFeedbackKind.warning,
            ),
          ),
      ],
      if (usesDesktopShell) _tools(snapshot),
      if (_tool == '全部') const EmbyCacheDashboard(),
      if (_shows('来源') || _shows('元数据'))
        _heading(
          '监测中心',
          '挂载源在线状态与元数据缺口集中管理，不再在下方重复列出。',
          icon: Icons.monitor_heart_outlined,
          badge: snapshot.offline.isEmpty && gaps.isEmpty
              ? '状态良好'
              : '${snapshot.offline.length + gaps.length} 项待处理',
        ),
      if (_shows('来源'))
        _HealthCard(
          title: '挂载源在线监测',
          status: snapshot.offline.isEmpty
              ? '全部在线'
              : '${snapshot.offline.length} 个离线',
          accent: const Color(0xFF0EA5E9),
          children: [
            if (sources.isEmpty)
              const Text('没有需要检测挂载路径的本地来源；远程视频资料检查显示在下方。')
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = ((constraints.maxWidth + 10) / 274)
                      .floor()
                      .clamp(1, 100);
                  final width =
                      (constraints.maxWidth - (columns - 1) * 10) / columns;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final source in sources)
                        SizedBox(
                          width: width,
                          child: _sourceRow(
                            source,
                            snapshot,
                            palette,
                            scanning,
                          ),
                        ),
                    ],
                  );
                },
              ),
            Divider(color: palette.border),
            Row(
              children: [
                Expanded(
                  child: Text(
                    snapshot.offline.isEmpty
                        ? '全部来源连通正常'
                        : '${snapshot.offline.length} 个来源需要重新挂载或检查',
                    style: TextStyle(fontSize: 11, color: palette.secondary),
                  ),
                ),
                SourceSheetButton(
                  label: '源配置',
                  height: 27,
                  horizontalPadding: 11,
                  onPressed: () => context.go('/sources'),
                ),
              ],
            ),
          ],
        ),
      const SizedBox(height: 14),
      if (_shows('元数据'))
        _HealthCard(
          title: '影视元数据监测',
          status: gaps.isEmpty ? '完整' : '${gaps.length} 项缺口',
          accent: const Color(0xFF6366F1),
          children: [
            Text(
              '缺少封面、年份或简介的会列在这里。',
              style: TextStyle(fontSize: 11, color: palette.secondary),
            ),
            if (gaps.isEmpty)
              const Text('影视元数据完整，无需补充。', style: TextStyle(fontSize: 11))
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 164),
                child: ListView.separated(
                  shrinkWrap: true,
                  primary: false,
                  itemCount: gaps.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 7),
                  itemBuilder: (_, index) {
                    final item = gaps[index],
                        fields = snapshot.metadataGaps[item.identity]!;
                    return Tooltip(
                      message: '缺少：${fields.join('、')}',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: palette.control.withValues(alpha: .72),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.cardTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              fields.length == 1
                                  ? '缺${fields.first}'
                                  : '缺${fields.first}等 ${fields.length} 项',
                              style: TextStyle(
                                fontSize: 10,
                                color: palette.secondary,
                              ),
                            ),
                            _action(
                              supplementableIDs.contains(item.identity)
                                  ? '搜索并补充元数据'
                                  : '此来源不参与本地元数据补充',
                              SourceGlyph.search,
                              supplement.running ||
                                      !supplementableIDs.contains(item.identity)
                                  ? null
                                  : _supplementMetadata,
                            ),
                            _action(
                              '永久忽略此检查结果，可在设置中恢复',
                              SourceGlyph.eyeOff,
                              _saving
                                  ? null
                                  : () => _ignore((
                                      kind: HealthIssueKind.missingMetadata,
                                      sourceId: item.identity.sourceId,
                                      localId: item.identity.localId,
                                    )),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            if (supplementable.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  SourceSheetButton(
                    key: const ValueKey('supplement-metadata'),
                    label: supplement.running ? '补充中…' : '一键补充',
                    icon: const SourceLineIcon(SourceGlyph.plus, size: 13),
                    prominent: true,
                    height: 29,
                    horizontalPadding: 11,
                    onPressed: supplement.running ? null : _supplementMetadata,
                  ),
                  if (supplement.running) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: LinearProgressIndicator(
                        key: const ValueKey('supplement-metadata-progress'),
                        value: supplement.total > 0
                            ? (supplement.processed / supplement.total)
                                  .clamp(0.0, 1.0)
                                  .toDouble()
                            : null,
                        minHeight: 5,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      supplement.total > 0
                          ? '${supplement.processed}/${supplement.total}'
                          : '准备中…',
                      style: TextStyle(fontSize: 10, color: palette.secondary),
                    ),
                  ],
                ],
              ),
            ],
            if (supplement.message != null ||
                (!supplement.running && supplement.processed > 0)) ...[
              const SizedBox(height: 10),
              AppInlineNotice(
                key: const ValueKey('supplement-metadata-result'),
                message:
                    supplement.message ??
                    '补充完成：已更新 ${supplement.updated} 项，跳过 ${supplement.skipped} 项，失败 ${supplement.failed} 项。',
                kind: supplement.warningCount > 0 || supplement.failed > 0
                    ? AppFeedbackKind.warning
                    : supplement.running
                    ? AppFeedbackKind.information
                    : AppFeedbackKind.success,
              ),
            ],
          ],
        ),
      if (_tool != '来源' && _tool != '元数据')
        _heading(
          '健康详情',
          '失效文件、失效链接、重复条目与影视详情资料集中处理。',
          icon: Icons.fact_check_outlined,
          badge:
              '${missing.length + snapshot.duplicates.length + snapshot.detailGapItems.length + snapshot.unhealthyURLs.length} 项',
        ),
      if (_shows("失效文件"))
        if (missing.isEmpty)
          const AppInlineNotice(message: '未发现失效文件。')
        else
          _HealthCard(
            title: '失效文件/播放路径',
            status: '${missing.length} 项',
            accent: palette.accent,
            expanded: _expanded,
            onToggle: () => setState(() => _expanded = !_expanded),
            children: [
              Text(
                '本地文件不存在或远程视频没有可播放路径。确认失效后可仅从内部索引移除。',
                style: TextStyle(fontSize: 11, color: palette.secondary),
              ),
              if (_expanded)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 430),
                  child: ListView.separated(
                    shrinkWrap: true,
                    primary: false,
                    itemCount: missing.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: palette.border),
                    itemBuilder: (_, index) {
                      final item = missing[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.cardTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.identity.localId,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: palette.secondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SourceSheetButton(
                              label: '查看',
                              height: 30,
                              horizontalPadding: 9,
                              onPressed: () => _open(item),
                            ),
                            _action(
                              '永久忽略此检查结果，可在设置中恢复',
                              SourceGlyph.eyeOff,
                              _saving
                                  ? null
                                  : () => _ignore((
                                      kind: HealthIssueKind.missingFile,
                                      sourceId: item.identity.sourceId,
                                      localId: item.identity.localId,
                                    )),
                            ),
                            if (snapshot.safeMissing.contains(item.identity))
                              SourceSheetButton(
                                label: '移出索引',
                                height: 30,
                                horizontalPadding: 9,
                                onPressed: scanning || _cleaning
                                    ? null
                                    : () => _removeMissing(snapshot, [item]),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ..._advancedSections(snapshot, palette),
    ];
  }

  List<Widget> _advancedSections(
    LibraryHealthSnapshot snapshot,
    SourceSheetPalette palette,
  ) {
    final details = snapshot.detailGapItems;
    final rows = snapshot.duplicateRows;
    final videos = ref.watch(urlVideosProvider).value ?? const [];
    final urlByIdentity = {
      for (final video in videos) video.identity: video.url,
    };
    final itemByIdentity = {
      for (final item in snapshot.inventory.items) item.identity: item,
    };
    final unhealthyEntries = snapshot.unhealthyURLs.entries.toList(
      growable: false,
    );
    return [
      if (_shows("失效链接") && snapshot.unhealthyURLs.isNotEmpty) ...[
        const SizedBox(height: 14),
        _HealthCard(
          title: '失效链接',
          status: '${snapshot.unhealthyURLs.length} 项',
          accent: palette.accent,
          children: [
            const Text(
              'URL 媒体源中无法访问或无法解析为视频的地址。可复制链接排查，或从「其他视频」移除。',
              style: TextStyle(fontSize: 11),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 430),
              child: ListView.separated(
                shrinkWrap: true,
                primary: false,
                itemCount: unhealthyEntries.length,
                separatorBuilder: (_, _) =>
                    Divider(height: 1, color: palette.border),
                itemBuilder: (context, index) {
                  final entry = unhealthyEntries[index];
                  final item = itemByIdentity[entry.key]!;
                  final url = urlByIdentity[entry.key] ?? '地址读取中';
                  return Padding(
                    key: ValueKey(
                      'unhealthy-url-${entry.key.sourceId}-${entry.key.localId}',
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Tooltip(
                            message: url,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.cardTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  '${entry.value} · $url',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: palette.secondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SourceSheetButton(
                          label: '管理',
                          height: 30,
                          horizontalPadding: 9,
                          onPressed: _saving ? null : _manageURLs,
                        ),
                        _materialAction(
                          '复制链接',
                          Icons.link_rounded,
                          _saving ? null : () => _copyURL(entry.key),
                        ),
                        _materialAction(
                          '移除链接',
                          Icons.delete_outline_rounded,
                          _saving ? null : () => _removeURL(item),
                          color: Theme.of(context).colorScheme.error,
                        ),
                        _action(
                          '忽略此失效链接，可在设置中恢复',
                          SourceGlyph.eyeOff,
                          _saving
                              ? null
                              : () => _ignore((
                                  kind: HealthIssueKind.unhealthyURL,
                                  sourceId: entry.key.sourceId,
                                  localId: entry.key.localId,
                                )),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ],
      if (_shows("重复项") && rows.isNotEmpty) ...[
        const SizedBox(height: 14),
        _HealthCard(
          title: '疑似重复条目',
          status: '${snapshot.duplicates.length} 组',
          accent: palette.accent,
          children: [
            const Text(
              '按标题、类型和年份列出候选项，需要手动核对。',
              style: TextStyle(fontSize: 11),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 430),
              child: ListView.builder(
                shrinkWrap: true,
                primary: false,
                itemCount: rows.length,
                itemBuilder: (context, index) {
                  final row = rows[index];
                  return row.header
                      ? Row(
                          children: [
                            SourceLineIcon(
                              SourceGlyph.duplicates,
                              size: 15,
                              color: palette.secondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${row.item.title} · ${row.group.length} 项',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            _action(
                              '忽略此重复组，可在设置中恢复',
                              SourceGlyph.eyeOff,
                              _saving
                                  ? null
                                  : () => _ignore(duplicateIssueKey(row.group)),
                            ),
                          ],
                        )
                      : _duplicateItemRow(snapshot, row.item, row.group);
                },
              ),
            ),
          ],
        ),
      ],
      if (_shows("详情资料") && details.isNotEmpty) ...[
        const SizedBox(height: 14),
        _HealthCard(
          title: '影视详情资料不完整',
          status: '${details.length} 项',
          accent: palette.accent,
          children: [
            const Text(
              '区分缺少人物、艺术照、外部 ID 或推荐；查看详情核对已有资料。',
              style: TextStyle(fontSize: 11),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 430),
              child: ListView.builder(
                shrinkWrap: true,
                primary: false,
                itemCount: details.length,
                itemBuilder: (_, index) {
                  final item = details[index];
                  final id = item.identity;
                  return _healthItemRow(
                    item,
                    '缺少${snapshot.detailGaps[id]!.join('、')}',
                    issue: (
                      kind: HealthIssueKind.detailMetadata,
                      sourceId: id.sourceId,
                      localId: id.localId,
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ],
      if (_tool == "全部" &&
          snapshot.evaluationComplete &&
          snapshot.missing.isEmpty &&
          rows.isEmpty &&
          details.isEmpty &&
          snapshot.unhealthyURLs.isEmpty)
        const Padding(
          padding: EdgeInsets.only(top: 14),
          child: Text('未发现其他待处理项。', style: TextStyle(fontSize: 11)),
        ),
    ];
  }

  Widget _duplicateItemRow(
    LibraryHealthSnapshot snapshot,
    IndexedMedia item,
    List<IndexedMedia> group,
  ) {
    final description = [
      _mediaTypeLabel(item.displayType),
      item.year?.toString(),
      item.isSeries
          ? _duplicateSeriesLocation(snapshot, item)
          : _duplicatePath(snapshot, item),
    ].whereType<String>().where((value) => value.isNotEmpty).join(' · ');
    final identity = item.identity;
    final suffix = '${identity.sourceId}-${identity.localId}';
    return Padding(
      key: ValueKey('duplicate-item-$suffix'),
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Tooltip(
              message: description,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              SourceSheetButton(
                key: ValueKey('duplicate-review-$suffix'),
                label: '核对',
                icon: const SourceLineIcon(SourceGlyph.search, size: 13),
                height: 30,
                horizontalPadding: 9,
                onPressed: () => _open(item),
              ),
              SourceSheetButton(
                key: ValueKey('duplicate-keep-$suffix'),
                label: '保留此项',
                icon: const SourceLineIcon(SourceGlyph.checkCircle, size: 13),
                height: 30,
                horizontalPadding: 9,
                onPressed: _cleaning
                    ? null
                    : () => _keepDuplicate(snapshot, group, item),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _mediaTypeLabel(String type) {
    try {
      return SourceMediaType.fromStorage(type).label;
    } on ArgumentError {
      return type;
    }
  }

  String? _duplicatePath(LibraryHealthSnapshot snapshot, IndexedMedia item) {
    final relative = item.filePath;
    if (relative == null || relative.isEmpty) return null;
    final source = snapshot.configurationSources
        .where((source) => source.id == item.identity.sourceId)
        .firstOrNull;
    if (source?.mediaType == SourceMediaType.privateCollection) {
      return '路径已隐藏';
    }
    if (source == null || !source.kind.isFileSource) return relative;
    return p.normalize(
      p.joinAll([source.location, ...p.posix.split(relative)]),
    );
  }

  String _duplicateSeriesLocation(
    LibraryHealthSnapshot snapshot,
    IndexedMedia item,
  ) {
    final source = snapshot.configurationSources
        .where((source) => source.id == item.identity.sourceId)
        .firstOrNull;
    final sourceName = source?.mediaType == SourceMediaType.privateCollection
        ? '保险库'
        : source?.name.trim().isNotEmpty == true
        ? source!.name.trim()
        : '媒体源';
    if (source?.mediaType == SourceMediaType.privateCollection) {
      return '$sourceName · 路径已隐藏';
    }
    final directory = item.seriesDirectory;
    if (source == null || !source.kind.isFileSource) {
      return directory?.isNotEmpty == true
          ? '$sourceName · $directory'
          : '$sourceName · 路径未记录';
    }
    final path = directory?.isNotEmpty == true
        ? p.normalize(
            p.joinAll([source.location, ...p.posix.split(directory!)]),
          )
        : p.normalize(source.location);
    return '$sourceName · $path';
  }

  Widget _healthItemRow(
    IndexedMedia item,
    String description, {
    HealthIssueKey? issue,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        Expanded(
          child: Tooltip(
            message: description,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.cardTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
        ),
        SourceSheetButton(
          label: '查看详情',
          height: 30,
          horizontalPadding: 9,
          onPressed: () => _open(item),
        ),
        if (issue != null)
          _action(
            '忽略此详情资料检查，可在设置中恢复',
            SourceGlyph.eyeOff,
            _saving ? null : () => _ignore(issue),
          ),
      ],
    ),
  );

  Widget _sourceRow(
    MediaSource source,
    LibraryHealthSnapshot snapshot,
    SourceSheetPalette palette,
    bool scanning,
  ) {
    final online = !snapshot.offline.contains(source.id);
    final hidden = source.mediaType == SourceMediaType.privateCollection;
    final canReconnect =
        source.kind == MediaSourceKind.networkDevice &&
        ref.watch(networkDeviceSupportedProvider);
    return Tooltip(
      message: hidden ? '路径已隐藏' : source.location,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: palette.control.withValues(alpha: .72),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            SourceLineIcon(SourceGlyph.drive, size: 14, color: palette.accent),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hidden ? '保险库' : source.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${source.itemCount} 个条目',
                    style: TextStyle(fontSize: 10, color: palette.secondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            _pill(
              online ? '在线' : '离线',
              online ? const Color(0xFF34C759) : const Color(0xFFD98A00),
            ),
            if (!online) ...[
              if (canReconnect)
                _action(
                  '重新挂载',
                  SourceGlyph.refresh,
                  _saving ? null : () => _reconnectNetworkSource(source),
                ),
              _action(
                '扫描',
                SourceGlyph.refresh,
                scanning || hidden
                    ? null
                    : () => ref
                          .read(sourceScansProvider.notifier)
                          .scan(source.id),
              ),
              _action(
                '忽略',
                SourceGlyph.eyeOff,
                _saving
                    ? null
                    : () => _ignore((
                        kind: HealthIssueKind.offlineSource,
                        sourceId: source.id,
                        localId: '',
                      )),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({
    required this.title,
    required this.status,
    required this.accent,
    required this.children,
    this.expanded,
    this.onToggle,
  });
  final String title, status;
  final Color accent;
  final List<Widget> children;
  final bool? expanded;
  final VoidCallback? onToggle;
  @override
  Widget build(BuildContext context) {
    return DashboardPanel(
      radius: 20,
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: expanded,
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(10),
              splashFactory: NoSplash.splashFactory,
              child: Row(
                children: [
                  Container(
                    width: 5,
                    height: 16,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  DashboardStatusBadge(label: status, tint: accent),
                  if (expanded != null) ...[
                    const SizedBox(width: 8),
                    RotatedBox(
                      quarterTurns: expanded! ? 0 : 1,
                      child: const SourceLineIcon(
                        SourceGlyph.chevronDown,
                        size: 13,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          for (final child in children) ...[const SizedBox(height: 12), child],
        ],
      ),
    );
  }
}
