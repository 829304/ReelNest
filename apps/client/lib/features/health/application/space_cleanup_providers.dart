import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/runtime_observations.dart';
import '../../playback/application/marker_analysis_providers.dart';
import '../../sources/application/emby_providers.dart';
import '../../sources/application/source_providers.dart';
import '../../sources/data/emby_cache_repository.dart';
import 'maintenance_task_providers.dart';

typedef SpaceCleanupAction = Future<String> Function({String? retryTaskId});

final spaceCleanupActionProvider = Provider<SpaceCleanupAction>((ref) {
  return ({retryTaskId}) {
    final maintenance = ref.read(libraryMaintenanceProvider);
    final cache = ref.read(embyCacheProvider);
    final scans = ref.read(sourceScansProvider.notifier);
    final markers = ref.read(markerAnalysisProvider);
    return maintenance.runSpaceCleanup(
      retryTaskId: retryTaskId,
      clean: () async {
        final video = await cache.organizeVideoCache();
        final emptyDirectories = await cache.removeEmptyArtworkCache();
        await markers.ready;
        final obsolete = obsoleteCleanupTaskIds(
          ref.read(observedTasksProvider),
        );
        final persisted = await Future.wait([
          markers.trimFinished(obsolete),
          maintenance.trimFinished(obsolete),
        ]);
        final taskHistory =
            scans.trimFinished(obsolete) +
            cache.trimFinished(obsolete) +
            persisted[0] +
            persisted[1];
        return spaceCleanupSummary(video, emptyDirectories, taskHistory);
      },
    );
  };
});

Set<String> obsoleteCleanupTaskIds(Iterable<RuntimeTask> tasks) {
  final finished = tasks.where((task) => !task.active).toList()
    ..sort((a, b) {
      final finishedOrder = b.sortDate.compareTo(a.sortDate);
      if (finishedOrder != 0) return finishedOrder;
      final startOrder = b.startedAt.compareTo(a.startedAt);
      return startOrder != 0 ? startOrder : a.id.compareTo(b.id);
    });
  return finished.skip(24).map((task) => task.id).toSet();
}

String spaceCleanupSummary(
  VideoCacheMaintenance video,
  int emptyDirectories,
  int taskHistory,
) {
  final parts = [
    if (video.staleRecords > 0) '清理 ${video.staleRecords} 条缓存记录',
    if (video.orphanBundles > 0) '删除 ${video.orphanBundles} 组无用缓存',
    if (video.overLimit > 0) '回收 ${video.overLimit} 个超限缓存',
    if (video.reclaimedBytes > 0) '释放 ${_shortByteCount(video.reclaimedBytes)}',
    if (taskHistory > 0) '整理 $taskHistory 条任务历史',
    if (emptyDirectories > 0) '移除 $emptyDirectories 个空缓存目录',
  ];
  return parts.isEmpty ? '缓存和任务历史已经很干净' : parts.join('，');
}

String _shortByteCount(int bytes) {
  var value = bytes.toDouble();
  for (final unit in ['B', 'KB', 'MB', 'GB', 'TB']) {
    if (value < 1024 || unit == 'TB') {
      return '${value.toStringAsFixed(unit == 'B' || value >= 10 ? 0 : 1)} $unit';
    }
    value /= 1024;
  }
  throw StateError('Invalid cache byte count');
}
