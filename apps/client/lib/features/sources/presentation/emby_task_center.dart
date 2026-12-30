import '../../home/application/home_source.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../vault/application/vault_controller.dart';
import '../../../domain/source_scan.dart';
import '../../../ui/theme/source_sheet_palette.dart';
import '../../../ui/widgets/app_confirmation_dialog.dart';
import '../../../ui/widgets/app_feedback.dart';
import '../../../ui/widgets/dashboard_surfaces.dart';
import '../../../ui/widgets/page_content.dart';
import '../../../ui/widgets/source_sheet_button.dart';
import '../../health/application/maintenance_task_providers.dart';
import '../../health/application/space_cleanup_providers.dart';
import '../../metadata/application/metadata_supplement_providers.dart';
import '../../playback/application/marker_analysis_providers.dart';
import '../application/emby_providers.dart';
import '../application/source_providers.dart';
import '../data/emby_cache_repository.dart';
import 'emby_cache_actions.dart';

bool cacheTaskActive(VideoCacheTask task) => [
  VideoCacheTaskState.queued,
  VideoCacheTaskState.downloading,
  VideoCacheTaskState.saving,
  VideoCacheTaskState.paused,
].contains(task.state);

Color _taskStateTint(BuildContext context, String state, bool active) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  if (state.contains('失败') || state.contains('错误')) {
    return Color(dark ? 0xFFFF8E8E : 0xFFD92D20);
  }
  if (state.contains('暂停') || state.contains('取消')) {
    return Color(dark ? 0xFFFFC66D : 0xFFD98A00);
  }
  if (state.contains('完成')) {
    return Color(dark ? 0xFF67E19A : 0xFF1F9D57);
  }
  return active
      ? Theme.of(context).colorScheme.primary
      : Theme.of(context).colorScheme.onSurfaceVariant;
}

IconData _taskStateIcon(String state, bool active) {
  if (state.contains('失败') || state.contains('错误')) {
    return Icons.error_outline_rounded;
  }
  if (state.contains('暂停')) return Icons.pause_circle_outline_rounded;
  if (state.contains('取消')) return Icons.cancel_outlined;
  if (state.contains('完成')) return Icons.check_circle_outline_rounded;
  if (state.contains('等待')) return Icons.schedule_rounded;
  return active ? Icons.sync_rounded : Icons.radio_button_unchecked_rounded;
}

String cacheTaskTitle(VideoCacheTask t) => switch (t.state) {
  VideoCacheTaskState.queued => '等待中',
  VideoCacheTaskState.downloading => '运行中',
  VideoCacheTaskState.paused => '已暂停',
  VideoCacheTaskState.saving => '正在保存',
  VideoCacheTaskState.complete => '已完成',
  VideoCacheTaskState.failed => '失败',
  VideoCacheTaskState.cancelled => '已取消',
};

class _TaskCenterIcon extends StatelessWidget {
  const _TaskCenterIcon();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF245E85), Color(0xFF227B6B)]
              : const [Color(0xFF2E90FA), Color(0xFF34C759)],
        ),
        borderRadius: BorderRadius.circular(17),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2E90FA).withValues(alpha: dark ? .22 : .18),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: const Icon(Icons.checklist_rounded, color: Colors.white, size: 28),
    );
  }
}

class EmbyTaskCenterPage extends ConsumerStatefulWidget {
  const EmbyTaskCenterPage({super.key});
  @override
  ConsumerState<EmbyTaskCenterPage> createState() => _EmbyTaskCenterPageState();
}

enum _Filter {
  all('全部'),
  active('进行中'),
  paused('已暂停'),
  failed('失败'),
  done('已完成'),
  stopped('已取消 / 中断');

  const _Filter(this.label);
  final String label;
}

class _EmbyTaskCenterPageState extends ConsumerState<EmbyTaskCenterPage> {
  _Filter _filter = _Filter.all;
  bool _downloads = false;
  bool _matches(_Filter value) => _filter == _Filter.all || _filter == value;
  Widget _filters() => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final downloads in [false, true])
              ChoiceChip(
                showCheckmark: false,
                label: Text(downloads ? '下载管理' : '全部任务'),
                selected: _downloads == downloads,
                onSelected: (_) => setState(() {
                  _downloads = downloads;
                  _filter = _Filter.all;
                }),
              ),
            TextButton.icon(
              onPressed: () => context.go('/health'),
              icon: const Icon(Icons.monitor_heart_outlined),
              label: const Text('片库健康'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final f in _Filter.values)
              ChoiceChip(
                key: ValueKey('task-filter-${f.name}'),
                label: Text(f.label),
                selected: _filter == f,
                showCheckmark: false,
                onSelected: (_) => setState(() => _filter = f),
              ),
          ],
        ),
      ],
    ),
  );

  String? _error;
  String? _retryingCleanupId;
  String? _retryingSpaceCleanupId;

  Future<void> _run(Future<void> Function() work) async {
    try {
      await work();
      if (mounted) setState(() => _error = null);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is SourceFailure ? error.message : '任务操作失败，请重试。',
        );
      }
    }
  }

  Future<void> _retryCleanup(LibraryMaintenanceTask task) async {
    if (_retryingCleanupId != null) return;
    final controller = ref.read(libraryMaintenanceProvider);
    setState(() {
      _retryingCleanupId = task.id;
      _error = null;
    });
    try {
      final snapshot = await controller.prepareCleanupRetry(task.id);
      if (!mounted) return;
      final requested = snapshot.missingItems
          .map((item) => item.identity)
          .where(snapshot.safeMissing.contains)
          .toSet();
      if (requested.isEmpty) {
        showAppToast(
          context,
          '重新检测后没有可安全清理的失效条目。',
          kind: AppFeedbackKind.success,
        );
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AppConfirmationDialog(
          title: '重新清理 ${requested.length} 个失效条目？',
          message: '已按当前媒体库重新检测，仅会清理本次确认的安全失效索引；不会修改媒体文件，离线或状态不明的条目会保留。',
          confirmLabel: '仅从 ReelNest 索引移除',
          destructive: true,
        ),
      );
      if (confirmed != true || !mounted) return;
      final result = await controller.removeMissing(
        snapshot,
        requested,
        retryTaskId: task.id,
      );
      if (!mounted) return;
      showAppToast(
        context,
        result.removed == 0
            ? '没有可清理条目。离线、已恢复或状态不明的条目已保留。'
            : '索引已清理：已移除 ${result.removed} 个失效条目，保留 ${result.retained} 个条目。媒体文件没有被修改。',
        kind: AppFeedbackKind.success,
      );
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _retryingCleanupId = null);
    }
  }

  Future<void> _retrySpaceCleanup(LibraryMaintenanceTask task) async {
    if (_retryingSpaceCleanupId != null) return;
    setState(() {
      _retryingSpaceCleanupId = task.id;
      _error = null;
    });
    try {
      final summary = await ref.read(spaceCleanupActionProvider)(
        retryTaskId: task.id,
      );
      if (!mounted) return;
      showAppToast(context, summary, kind: AppFeedbackKind.success);
    } catch (error) {
      if (mounted) setState(() => _error = sourceErrorMessage(error));
    } finally {
      if (mounted) setState(() => _retryingSpaceCleanupId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cache = ref.watch(embyCacheProvider);
    final markerAnalysis = ref.watch(markerAnalysisProvider);
    final maintenance = ref.watch(libraryMaintenanceStateProvider);
    final maintenanceState = maintenance.asData?.value;
    final maintenanceTasks =
        <LibraryMaintenanceTask>[...?maintenanceState?.tasks]..sort((a, b) {
          final active = (b.active ? 1 : 0) - (a.active ? 1 : 0);
          return active != 0 ? active : b.startedAt.compareTo(a.startedAt);
        });
    final scans = ref.watch(sourceScansProvider);
    final unlocked = ref.watch(vaultProvider).asData?.value.unlocked == true;
    final names = {
      for (final s
          in ref.watch(sourcesProvider).asData?.value ?? <MediaSource>[])
        s.id: !unlocked && s.mediaType == SourceMediaType.privateCollection
            ? '保险库媒体源'
            : s.name,
    };
    return ValueListenableBuilder<List<MarkerAnalysisTask>>(
      valueListenable: markerAnalysis.tasks,
      builder: (context, markerTasks, _) {
        final sortedMarkers = [...markerTasks]
          ..sort((a, b) {
            final active = (b.active ? 1 : 0) - (a.active ? 1 : 0);
            return active != 0 ? active : b.startedAt.compareTo(a.startedAt);
          });
        return ValueListenableBuilder(
          valueListenable: cache.tasks,
          builder: (context, tasks, _) {
            final sorted = tasks.values.toList()
              ..sort((a, b) {
                final priority =
                    (cacheTaskActive(b) ? 1 : 0) - (cacheTaskActive(a) ? 1 : 0);
                return priority == 0 ? 0 : priority;
              });

            final visibleScans = scans.entries
                .where(
                  (e) =>
                      !_downloads &&
                      _matches(
                        e.value.busy
                            ? _Filter.active
                            : e.value.failed
                            ? _Filter.failed
                            : e.value.cancelled
                            ? _Filter.stopped
                            : _Filter.done,
                      ),
                )
                .toList();
            final visibleMarkers = sortedMarkers
                .where(
                  (t) =>
                      !_downloads &&
                      _matches(switch (t.state) {
                        MarkerAnalysisState.failed => _Filter.failed,
                        MarkerAnalysisState.cancelled => _Filter.stopped,
                        MarkerAnalysisState.completed => _Filter.done,
                        _ => _Filter.active,
                      }),
                )
                .toList();
            final visibleMaintenance = maintenanceTasks
                .where(
                  (t) =>
                      !_downloads &&
                      _matches(switch (t.status) {
                        LibraryMaintenanceStatus.failed => _Filter.failed,
                        LibraryMaintenanceStatus.completed => _Filter.done,
                        LibraryMaintenanceStatus.running => _Filter.active,
                        _ => _Filter.stopped,
                      }),
                )
                .toList();
            final visibleCache = sorted
                .where(
                  (t) => _matches(switch (t.state) {
                    VideoCacheTaskState.failed => _Filter.failed,
                    VideoCacheTaskState.paused => _Filter.paused,
                    VideoCacheTaskState.complete => _Filter.done,
                    VideoCacheTaskState.cancelled => _Filter.stopped,
                    _ => _Filter.active,
                  }),
                )
                .toList();
            final total =
                visibleScans.length +
                visibleMarkers.length +
                visibleMaintenance.length +
                visibleCache.length;
            final activeCount =
                visibleScans.where((e) => e.value.busy).length +
                visibleMarkers.where((t) => t.active).length +
                visibleMaintenance.where((t) => t.active).length +
                visibleCache
                    .where(
                      (t) =>
                          cacheTaskActive(t) &&
                          t.state != VideoCacheTaskState.paused,
                    )
                    .length;
            final busyScanIds = scans.entries
                .where((entry) => entry.value.busy)
                .map((entry) => entry.key)
                .toList(growable: false);
            return PageContent(
              storageKey: const PageStorageKey('task-center-scroll'),
              title: '任务中心',
              subtitle: '查看扫描、文件更新和服务同步进度。',
              header: DashboardPageHeader(
                title: '任务中心',
                subtitle: '查看扫描、文件更新和服务同步进度。',
                icon: const _TaskCenterIcon(),
                actions: _downloads || _filter != _Filter.all
                    ? []
                    : [
                        if (busyScanIds.isNotEmpty)
                          SourceSheetButton(
                            label: '取消扫描',
                            icon: const Icon(
                              Icons.stop_circle_outlined,
                              size: 15,
                            ),
                            danger: true,
                            outlined: true,
                            onPressed: () {
                              final controller = ref.read(
                                sourceScansProvider.notifier,
                              );
                              for (final id in busyScanIds) {
                                controller.cancel(id);
                              }
                            },
                          ),
                        if (tasks.values.any((t) => !cacheTaskActive(t)) ||
                            scans.values.any((s) => !s.busy) ||
                            markerTasks.any((task) => !task.active) ||
                            maintenanceTasks.any((task) => !task.active))
                          SourceSheetButton(
                            label: '清除记录',
                            danger: true,
                            outlined: true,
                            onPressed: () {
                              final maintenanceController = ref.read(
                                libraryMaintenanceProvider,
                              );
                              unawaited(
                                _run(() async {
                                  cache.clearFinished();
                                  ref
                                      .read(sourceScansProvider.notifier)
                                      .clearFinished();
                                  await markerAnalysis.clearFinished();
                                  await maintenanceController.clearFinished();
                                }),
                              );
                            },
                          ),
                      ],
              ),
              children: [
                if (usesDesktopShell) _filters(),
                if (_error != null ||
                    markerAnalysis.historyError != null ||
                    maintenanceState?.historyError != null ||
                    maintenance.hasError)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AppInlineNotice(
                      message:
                          _error ??
                          markerAnalysis.historyError ??
                          maintenanceState?.historyError ??
                          sourceErrorMessage(maintenance.error!),
                      kind: AppFeedbackKind.error,
                    ),
                  ),
                if (maintenance.isLoading &&
                    tasks.isEmpty &&
                    scans.isEmpty &&
                    markerTasks.isEmpty)
                  const DashboardStatePanel(
                    title: '正在读取任务记录',
                    message: '正在恢复媒体库维护和后台任务状态…',
                    icon: Icons.history_rounded,
                    busy: true,
                  )
                else if (total == 0 && (_downloads || _filter != _Filter.all))
                  const DashboardEmptyState(
                    title: '没有匹配的任务',
                    message: '尝试其他任务状态。',
                    icon: Icons.filter_list,
                  )
                else if (total == 0)
                  const DashboardEmptyState(
                    title: '暂无后台任务',
                    message: '扫描、同步和缓存任务会在运行时集中展示。',
                    icon: Icons.task_alt_rounded,
                  )
                else ...[
                  DashboardSectionHeading(
                    title: '任务记录',
                    subtitle: '运行中任务优先显示，完成与失败记录保留在下方。',
                    icon: Icons.history_rounded,
                    badge: '$total 项${activeCount == 0 ? ' · 当前空闲' : ''}',
                  ),
                  for (final active in [true, false]) ...[
                    for (final entry in visibleScans.where(
                      (e) => e.value.busy == active,
                    ))
                      _TaskRow(
                        title: names[entry.key] ?? '媒体源',
                        icon: Icons.sync,
                        state: entry.value.queued
                            ? '等待中'
                            : entry.value.running
                            ? '运行中'
                            : entry.value.failed
                            ? '失败'
                            : entry.value.cancelled
                            ? '已取消'
                            : '已完成',
                        detail: entry.value.busy
                            ? entry.value.progress.phase ==
                                      SourceScanPhase.persisting
                                  ? '正在入库 ${entry.value.progress.processedFiles} / ${entry.value.progress.totalFiles}'
                                  : entry.value.progress.totalFiles > 0
                                  ? '已处理 ${entry.value.progress.processedFiles} / ${entry.value.progress.totalFiles}'
                                  : '已读取 ${entry.value.progress.processedFiles} 个媒体条目'
                            : entry.value.message ?? '操作已结束',
                        active: entry.value.busy,
                        progress: entry.value.progress.totalFiles == 0
                            ? null
                            : entry.value.progress.fraction,
                        actions: [
                          if (entry.value.busy)
                            DashboardIconAction(
                              tooltip: '取消扫描',
                              onPressed: () => ref
                                  .read(sourceScansProvider.notifier)
                                  .cancel(entry.key),
                              icon: Icons.stop_circle_outlined,
                              danger: true,
                            ),
                          if (entry.value.failed)
                            DashboardIconAction(
                              tooltip: '重试任务',
                              onPressed: () => unawaited(
                                _run(
                                  () => ref
                                      .read(sourceScansProvider.notifier)
                                      .scan(entry.key),
                                ),
                              ),
                              icon: Icons.refresh_rounded,
                            ),
                        ],
                      ),
                    for (final task in visibleMarkers.where(
                      (task) => task.active == active,
                    ))
                      _TaskRow(
                        title: task.title,
                        icon: Icons.auto_awesome_outlined,
                        state: task.stateTitle,
                        detail: task.detail,
                        active: task.active,
                        progress: task.progress,
                        actions: [
                          _MarkerAnalysisTaskActions(
                            task: task,
                            controller: markerAnalysis,
                            run: _run,
                          ),
                        ],
                      ),
                    for (final task in visibleMaintenance.where(
                      (task) => task.active == active,
                    ))
                      _TaskRow(
                        title: task.title,
                        icon: switch (task.kind) {
                          LibraryMaintenanceKind.metadataSupplement =>
                            Icons.auto_fix_high_outlined,
                          LibraryMaintenanceKind.spaceCleanup =>
                            Icons.auto_awesome_rounded,
                          LibraryMaintenanceKind.missingIndexCleanup =>
                            Icons.cleaning_services_outlined,
                        },
                        state: task.stateTitle,
                        detail: task.detail,
                        active: task.active,
                        progress: task.progress,
                        actions: [
                          if (ref
                              .read(libraryMaintenanceProvider)
                              .canRetry(task))
                            DashboardIconAction(
                              tooltip: '重试任务',
                              onPressed: switch (task.kind) {
                                LibraryMaintenanceKind.metadataSupplement =>
                                  () {
                                    final controller = ref.read(
                                      metadataSupplementProvider.notifier,
                                    );
                                    unawaited(
                                      _run(() => controller.retry(task.id)),
                                    );
                                  },
                                LibraryMaintenanceKind.spaceCleanup =>
                                  _retryingSpaceCleanupId == null
                                      ? () =>
                                            unawaited(_retrySpaceCleanup(task))
                                      : null,
                                LibraryMaintenanceKind.missingIndexCleanup =>
                                  _retryingCleanupId == null
                                      ? () => unawaited(_retryCleanup(task))
                                      : null,
                              },
                              icon: Icons.refresh_rounded,
                            ),
                          if (task.active &&
                              task.kind ==
                                  LibraryMaintenanceKind.metadataSupplement)
                            DashboardIconAction(
                              tooltip: '取消补充',
                              onPressed: () => ref
                                  .read(libraryMaintenanceProvider)
                                  .cancelMetadata(),
                              icon: Icons.cancel_outlined,
                              danger: true,
                            ),
                        ],
                      ),
                    for (final task in visibleCache.where(
                      (t) => cacheTaskActive(t) == active,
                    ))
                      _TaskRow(
                        title: '缓存 · ${task.item.cardTitle}',
                        icon: Icons.download_outlined,
                        state: cacheTaskTitle(task),
                        active:
                            cacheTaskActive(task) &&
                            task.state != VideoCacheTaskState.paused,
                        progress: task.expected == null || task.expected == 0
                            ? null
                            : (task.received / task.expected!).clamp(0, 1),
                        detail:
                            task.error ??
                            '${cacheBytes(task.received)}${task.expected == null ? '' : ' / ${cacheBytes(task.expected!)}'}',
                        actions: [
                          if (task.state == VideoCacheTaskState.queued ||
                              task.state == VideoCacheTaskState.downloading)
                            DashboardIconAction(
                              tooltip: '暂停缓存',
                              onPressed: () => cache.pause(task),
                              icon: Icons.pause_circle_outline,
                            ),
                          if (task.state == VideoCacheTaskState.paused &&
                              canRetryCacheTask(ref, task))
                            DashboardIconAction(
                              tooltip: '继续缓存',
                              onPressed: () =>
                                  unawaited(_run(() => cache.resume(task))),
                              icon: Icons.play_circle_outline,
                            ),
                          if (task.state == VideoCacheTaskState.failed &&
                              canRetryCacheTask(ref, task))
                            DashboardIconAction(
                              tooltip: '重试任务',
                              onPressed: () => unawaited(
                                _run(
                                  () => cache.enqueue(task.item, task.quality),
                                ),
                              ),
                              icon: Icons.refresh_rounded,
                            ),
                          if (cacheTaskActive(task))
                            DashboardIconAction(
                              tooltip: '取消缓存',
                              onPressed: () =>
                                  unawaited(_run(() => cache.cancel(task))),
                              icon: Icons.cancel_outlined,
                              danger: true,
                            ),
                        ],
                      ),
                  ],
                ],
                const SizedBox(height: 22),
                if (_filter == _Filter.all) const OfflineSubscriptionsSection(),
              ],
            );
          },
        );
      },
    );
  }
}

class _MarkerAnalysisTaskActions extends ConsumerWidget {
  const _MarkerAnalysisTaskActions({
    required this.task,
    required this.controller,
    required this.run,
  });

  final MarkerAnalysisTask task;
  final PlaybackMarkerAnalysisController controller;
  final Future<void> Function(Future<void> Function() work) run;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final retryable =
        task.state == MarkerAnalysisState.failed && controller.canRetry(task);
    final eligible = retryable
        ? ref
                  .watch(markerAnalysisEligibilityProvider(task.root))
                  .asData
                  ?.value ==
              true
        : false;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (retryable && eligible)
          DashboardIconAction(
            tooltip: '重试任务',
            onPressed: () => unawaited(
              run(() async {
                await controller.retry(task.id);
              }),
            ),
            icon: Icons.refresh_rounded,
          ),
        if (task.isCancellable)
          DashboardIconAction(
            tooltip: '取消检测',
            onPressed: () => controller.cancel(task.id),
            icon: Icons.cancel_outlined,
            danger: true,
          ),
      ],
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    required this.title,
    required this.icon,
    required this.state,
    required this.detail,
    required this.active,
    required this.actions,
    this.progress,
  });
  final String title, state, detail;
  final IconData icon;
  final bool active;
  final double? progress;
  final List<Widget> actions;
  @override
  Widget build(BuildContext context) {
    final p = SourceSheetPalette.of(context);
    final tint = _taskStateTint(context, state, active);
    return DashboardPanel(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(13),
      radius: 15,
      accent: active ? tint : null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scaled = MediaQuery.textScalerOf(context).scale(13) > 18;
          final compact = constraints.maxWidth < 560 || scaled;
          final leading = Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: p.dark ? .16 : .09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 20, color: tint),
          );
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  DashboardStatusBadge(
                    label: state,
                    tint: tint,
                    icon: _taskStateIcon(state, active),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              SizedBox(
                height: 5,
                child: active || (state.contains("暂停") && progress != null)
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 5,
                          color: tint,
                          backgroundColor: tint.withValues(alpha: .13),
                        ),
                      )
                    : null,
              ),
              const SizedBox(height: 7),
              Tooltip(
                message: detail,
                child: Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.secondary),
                ),
              ),
            ],
          );
          final actionBlock = FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: Wrap(spacing: 6, runSpacing: 6, children: actions),
          );
          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(child: content),
                  ],
                ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerRight, child: actionBlock),
                ],
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(child: content),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 10),
                actionBlock,
              ],
            ],
          );
        },
      ),
    );
  }
}

class OfflineSubscriptionsSection extends ConsumerWidget {
  const OfflineSubscriptionsSection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repository = ref.watch(embyOfflineProvider);
    return ValueListenableBuilder(
      valueListenable: repository.state,
      builder: (context, state, _) {
        Future<void> run(Future<void> Function() work) async {
          try {
            await work();
          } catch (error) {
            if (context.mounted) {
              showAppToast(
                context,
                error is SourceFailure ? error.message : '自动缓存设置失败，请重试。',
                kind: AppFeedbackKind.error,
              );
            }
          }
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.error != null)
              AppInlineNotice(
                message: state.error!,
                kind: AppFeedbackKind.error,
                actionLabel: '重试',
                onAction: () => unawaited(run(repository.maintain)),
              ),
            if (state.rules.isNotEmpty) ...[
              DashboardSectionHeading(
                title: '自动缓存订阅',
                subtitle: '为已订阅系列自动维护离线内容。',
                icon: Icons.offline_pin_outlined,
                badge: '${state.rules.length} 项',
              ),
              for (final rule in state.rules)
                DashboardPanel(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  radius: 15,
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.primary
                              .withValues(alpha: .10),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          Icons.cloud_download_outlined,
                          size: 19,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              rule.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '${rule.compact} · ${rule.network.label}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (rule.paused(DateTime.now())) ...[
                        const DashboardStatusBadge(
                          label: '已暂停',
                          tint: Color(0xFFD98A00),
                          icon: Icons.pause_circle_outline,
                        ),
                        const SizedBox(width: 8),
                      ],
                      if (!rule.paused(DateTime.now()) ||
                          canResumeCache(
                            ref,
                            rule.series.sourceId,
                            transcode: rule.qualityId != null,
                          ))
                        DashboardIconAction(
                          tooltip: rule.paused(DateTime.now())
                              ? '继续自动缓存'
                              : '暂停 7 天',
                          onPressed: () => unawaited(
                            run(
                              () => repository.update(
                                rule.series,
                                pause: !rule.paused(DateTime.now()),
                              ),
                            ),
                          ),
                          icon: rule.paused(DateTime.now())
                              ? Icons.play_arrow_rounded
                              : Icons.pause_rounded,
                        ),
                      const SizedBox(width: 6),
                      DashboardIconAction(
                        tooltip: '停止自动缓存',
                        onPressed: () =>
                            unawaited(run(() => repository.stop(rule.series))),
                        icon: Icons.close_rounded,
                        danger: true,
                      ),
                    ],
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// LibraryHealthCenterView.storageCard. The bar is determinate even for an
/// empty library and never denotes a background scan.
class EmbyCacheDashboard extends ConsumerWidget {
  const EmbyCacheDashboard({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(embyCacheStorageProvider);
    final p = SourceSheetPalette.of(context);
    return DashboardPanel(
      margin: const EdgeInsets.only(bottom: 22),
      child: summary.when(
        loading: () => const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LinearProgressIndicator(),
            SizedBox(height: 12),
            Text('正在读取缓存用量…'),
          ],
        ),
        error: (_, _) => AppInlineNotice(
          message: '缓存用量读取失败，请检查缓存目录。',
          kind: AppFeedbackKind.error,
          actionLabel: '重试',
          onAction: () => ref.invalidate(embyCacheStorageProvider),
        ),
        data: (s) {
          final limitBytes = s.limit * 1024 * 1024 * 1024;
          final fraction = limitBytes > 0
              ? (s.bytes / limitBytes).clamp(0.0, 1.0)
              : s.bytes > 0
              ? .05
              : 0.0;
          final over = limitBytes > 0 && s.bytes > limitBytes;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: p.accent.withValues(alpha: p.dark ? .16 : .10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.offline_pin_outlined,
                      size: 20,
                      color: p.accent,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '离线缓存用量',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text('供视频离线播放使用', style: TextStyle(fontSize: 11)),
                      ],
                    ),
                  ),
                  DashboardStatusBadge(
                    label: '${s.count} 个缓存',
                    tint: over ? const Color(0xFFD98A00) : p.accent,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                '${cacheBytes(s.bytes)}${limitBytes > 0 ? ' / ${cacheBytes(limitBytes.round())}' : ' · 未设容量上限'}',
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: SizedBox(
                  height: 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(color: p.accent.withValues(alpha: .12)),
                      FractionallySizedBox(
                        key: const ValueKey('cache-storage-fraction'),
                        alignment: Alignment.centerLeft,
                        widthFactor: fraction,
                        child: ColoredBox(
                          color: over ? Colors.orange : p.accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                over ? '已超出缓存上限，可在设置中清理或调大上限。' : '离线缓存供视频离线播放使用，上限可在设置中调整。',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: SourceSheetButton(
                  label: '打开任务中心',
                  height: 32,
                  horizontalPadding: 12,
                  onPressed: () => context.go('/health/tasks'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
