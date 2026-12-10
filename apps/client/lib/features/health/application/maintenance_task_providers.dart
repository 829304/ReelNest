import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/runtime_observations.dart';
import '../../sources/application/source_providers.dart';
import '../domain/maintenance_task.dart';
import 'health_providers.dart';
import 'maintenance_task_controller.dart';

export '../domain/maintenance_task.dart';
export 'maintenance_task_controller.dart';

final libraryMaintenanceProvider = Provider<LibraryMaintenanceController>((
  ref,
) {
  final controller = LibraryMaintenanceController(
    ref.watch(sourceRepositoryProvider).database,
    missingCleanup: ref.watch(missingIndexCleanupProvider),
    loadFreshHealth: () {
      ref.invalidate(rawLibraryHealthProvider);
      ref.invalidate(libraryHealthProvider);
      return ref.read(libraryHealthProvider.future);
    },
    onTasks: (tasks) {
      if (!ref.mounted) return;
      const group = 'libraryMaintenance';
      ref.read(observedTasksProvider.notifier).replace(group, [
        for (final task in tasks)
          RuntimeTask(
            id: task.id,
            group: group,
            sourceId: '',
            title: task.title,
            detail: task.detail,
            stateTitle: task.stateTitle,
            active: task.active,
            startedAt: task.startedAt,
            finishedAt: task.finishedAt,
            progress: task.progress,
          ),
      ]);
    },
  );
  ref.onDispose(() => unawaited(controller.dispose()));
  return controller;
});

final libraryMaintenanceStateProvider = StreamProvider<LibraryMaintenanceState>(
  (ref) {
    final state = ref.watch(libraryMaintenanceProvider).state;
    return Stream.multi((sink) {
      void publish() => sink.add(state.value);
      state.addListener(publish);
      sink.onCancel = () => state.removeListener(publish);
      publish();
    });
  },
);
