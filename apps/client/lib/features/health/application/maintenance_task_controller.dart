import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../domain/library_health.dart';
import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import '../../../storage/preference_store.dart';
import '../../metadata/domain/metadata_supplement_state.dart';
import '../domain/maintenance_task.dart';
import 'missing_index_cleanup.dart';

class LibraryMaintenanceController {
  LibraryMaintenanceController(
    this.database, {
    required this.missingCleanup,
    required this.loadFreshHealth,
    this.onTasks,
  }) {
    ready = _restore();
  }

  static const historyKey = 'global.libraryMaintenanceTasks';
  static const historyLimit = 60;
  static const _metadata = LibraryMaintenanceKind.metadataSupplement;
  static const _cleanup = LibraryMaintenanceKind.missingIndexCleanup;

  final LibraryDatabase database;
  final MissingIndexCleanup missingCleanup;
  final Future<LibraryHealthSnapshot> Function() loadFreshHealth;
  final void Function(List<LibraryMaintenanceTask>)? onTasks;
  final state = ValueNotifier(const LibraryMaintenanceState());
  late final Future<void> ready;
  final _active = <LibraryMaintenanceKind, Completer<void>>{};
  final _retrySnapshots = Expando<String>();
  Future<void> _writes = Future.value();
  Future<void>? _disposing;
  bool _closing = false;
  bool _cancelRequested = false;
  void Function()? _cancelMetadata;
  MetadataSupplementState? _metadataState;

  LibraryMaintenanceTask? _find(String id) =>
      state.value.tasks.where((task) => task.id == id).firstOrNull;

  bool canRetry(LibraryMaintenanceTask task) {
    final current = _find(task.id);
    return !_closing &&
        current != null &&
        !_active.containsKey(current.kind) &&
        (current.status == LibraryMaintenanceStatus.failed ||
            current.status == LibraryMaintenanceStatus.interrupted);
  }

  void _checkOpen() {
    if (_closing) throw const SourceFailure('媒体库维护正在关闭。');
  }

  void _requireRetry(String id, LibraryMaintenanceKind kind) {
    final task = _find(id);
    if (task == null || task.kind != kind || !canRetry(task)) {
      throw const SourceFailure('任务已不可重试，或同类任务正在运行。');
    }
  }

  Future<LibraryHealthSnapshot> prepareCleanupRetry(String id) async {
    await ready;
    _requireRetry(id, _cleanup);
    final snapshot = await loadFreshHealth();
    _requireRetry(id, _cleanup);
    _retrySnapshots[snapshot] = id;
    return snapshot;
  }

  Future<({int removed, int retained})> removeMissing(
    LibraryHealthSnapshot snapshot,
    Set<MediaIdentity> requested, {
    String? retryTaskId,
  }) async {
    if (retryTaskId != null && _retrySnapshots[snapshot] != retryTaskId) {
      throw const SourceFailure('请重新检测并确认当前清理范围。');
    }
    final confirmed = requested.intersection(snapshot.safeMissing);
    if (confirmed.isEmpty) return (removed: 0, retained: requested.length);
    return _run(
      _cleanup,
      retryTaskId: retryTaskId,
      detail: '正在核验 ${confirmed.length} 个失效条目…',
      work: () async {
        if (retryTaskId != null) _retrySnapshots[snapshot] = null;
        final result = await missingCleanup.remove(snapshot, confirmed);
        final retained = result.retained + requested.length - confirmed.length;
        return (
          value: (removed: result.removed, retained: retained),
          status: LibraryMaintenanceStatus.completed,
          detail: '已移除 ${result.removed} 项，保留 $retained 项。',
        );
      },
    );
  }

  Future<String> runSpaceCleanup({
    required Future<String> Function() clean,
    String? retryTaskId,
  }) => _run(
    LibraryMaintenanceKind.spaceCleanup,
    retryTaskId: retryTaskId,
    detail: '正在整理缓存和任务历史…',
    work: () async {
      final summary = await clean();
      return (
        value: summary,
        status: LibraryMaintenanceStatus.completed,
        detail: summary,
      );
    },
  );

  Future<void> runMetadata({
    required Future<void> Function() start,
    required void Function() cancel,
    String? retryTaskId,
  }) => _run<void>(
    _metadata,
    retryTaskId: retryTaskId,
    detail: '正在准备元数据补充…',
    work: () async {
      if (_cancelRequested) {
        return (
          value: null,
          status: _closing
              ? LibraryMaintenanceStatus.interrupted
              : LibraryMaintenanceStatus.cancelled,
          detail: _closing ? '退出时任务尚未开始。' : '元数据补充已取消。',
        );
      }
      _cancelMetadata = cancel;
      await start();
      final outcome = _metadataState;
      final status = outcome?.cancelled == true
          ? LibraryMaintenanceStatus.cancelled
          : _closing && (outcome?.running ?? true)
          ? LibraryMaintenanceStatus.interrupted
          : (outcome?.failed ?? 0) > 0
          ? LibraryMaintenanceStatus.failed
          : LibraryMaintenanceStatus.completed;
      return (
        value: null,
        status: status,
        detail: status == LibraryMaintenanceStatus.interrupted
            ? '退出时任务尚未完成。'
            : [
                outcome?.message ?? status.title,
                ?outcome?.failureReason,
              ].join(' '),
      );
    },
  );

  void updateMetadata(MetadataSupplementState value) {
    final task = state.value.tasks
        .where((task) => task.kind == _metadata && task.active)
        .firstOrNull;
    if (task == null) return;
    _metadataState = value;
    if (!value.running) return;
    _replace(
      task.update(
        detail: value.total > 0
            ? '已处理 ${value.processed} / ${value.total} 项，失败 ${value.failed} 项。'
            : '正在准备元数据补充…',
        progress: value.total > 0 ? value.fraction : null,
      ),
    );
  }

  void cancelMetadata() {
    if (!_active.containsKey(_metadata)) return;
    _cancelRequested = true;
    _cancelMetadata?.call();
  }

  Future<T> _run<T>(
    LibraryMaintenanceKind kind, {
    required String detail,
    required Future<({T value, LibraryMaintenanceStatus status, String detail})>
    Function()
    work,
    String? retryTaskId,
  }) async {
    await ready;
    _checkOpen();
    if (retryTaskId != null) _requireRetry(retryTaskId, kind);
    if (_active.containsKey(kind)) {
      throw const SourceFailure('同类维护任务正在运行。');
    }
    if (kind == _metadata) {
      _metadataState = null;
      _cancelRequested = false;
    }
    final random = Random.secure();
    final id =
        'maintenance-${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final task = LibraryMaintenanceTask(
      id: id,
      kind: kind,
      startedAt: DateTime.now().toUtc(),
      detail: detail,
    );
    final done = _active[kind] = Completer<void>();
    _publish([task, ...state.value.tasks], state.value.historyError);
    await _persist();

    LibraryMaintenanceStatus status = LibraryMaintenanceStatus.failed;
    var finalDetail = '${kind.title}失败，请重试。';
    try {
      final result = await work();
      status = result.status;
      finalDetail = result.detail;
      return result.value;
    } catch (error) {
      if (error is SourceFailure) finalDetail = error.message;
      rethrow;
    } finally {
      final latest = _find(id) ?? task;
      _active.remove(kind);
      if (kind == _metadata) _cancelMetadata = null;
      _replace(
        latest.update(
          detail: finalDetail,
          status: status,
          finishedAt: DateTime.now().toUtc(),
        ),
      );
      await _persist();
      done.complete();
    }
  }

  void _replace(LibraryMaintenanceTask task) => _publish([
    for (final entry in state.value.tasks)
      if (entry.id == task.id) task else entry,
  ], state.value.historyError);

  void _publish(List<LibraryMaintenanceTask> tasks, String? historyError) {
    final active = tasks.where((task) => task.active).length;
    var historySlots = max(0, historyLimit - active);
    state.value = LibraryMaintenanceState(
      tasks: List.unmodifiable(
        tasks.where((task) => task.active || historySlots-- > 0),
      ),
      historyError: historyError,
    );
    onTasks?.call(state.value.tasks);
  }

  Future<void> _restore() async {
    try {
      final data = await database.preferenceValue(historyKey);
      if (data == null) return;
      final decoded = jsonDecode(data);
      if (decoded is! List<dynamic>) throw const FormatException();
      final now = DateTime.now().toUtc();
      final ids = <String>{};
      final restored = <LibraryMaintenanceTask>[];
      var interrupted = false;
      for (final value in decoded.take(historyLimit)) {
        final task = LibraryMaintenanceTask.fromJson(value);
        if (task == null || !ids.add(task.id)) continue;
        interrupted = interrupted || task.active;
        restored.add(
          task.active
              ? task.update(
                  status: LibraryMaintenanceStatus.interrupted,
                  detail: '上次退出时任务尚未完成。',
                  finishedAt: now,
                )
              : task,
        );
      }
      _publish(restored, null);
      if (interrupted) await _persist();
    } catch (_) {
      _publish(state.value.tasks, '无法读取维护任务历史。');
    }
  }

  Future<void> _persist() {
    final tasks = state.value.tasks;
    return _writes = _writes.then((_) async {
      try {
        await database.writePreference(
          historyKey,
          tasks.isEmpty
              ? null
              : jsonEncode(tasks.map((task) => task.toJson()).toList()),
        );
        if (state.value.historyError != null) _publish(state.value.tasks, null);
      } catch (_) {
        _publish(state.value.tasks, '无法保存维护任务历史。');
      }
    });
  }

  Future<void> clearFinished() async {
    await _removeFinished((_) => true);
  }

  Future<int> trimFinished(Set<String> obsoleteIds) async {
    final removed = await _removeFinished(obsoleteIds.contains);
    if (removed > 0 && state.value.historyError != null) {
      throw SourceFailure(state.value.historyError!);
    }
    return removed;
  }

  Future<int> _removeFinished(bool Function(String id) matches) async {
    await ready;
    _checkOpen();
    final current = state.value.tasks;
    final kept = current
        .where((task) => task.active || !matches(task.id))
        .toList();
    if (kept.length == current.length) return 0;
    _publish(kept, null);
    await _persist();
    return current.length - kept.length;
  }

  Future<void> dispose() => _disposing ??= _dispose();

  Future<void> _dispose() async {
    _closing = true;
    cancelMetadata();
    await ready;
    await Future.wait([for (final task in _active.values) task.future]);
    await _writes;
    state.dispose();
  }
}
