enum LibraryMaintenanceKind {
  metadataSupplement('元数据补充'),
  missingIndexCleanup('清理失效索引'),
  spaceCleanup('一键清理');

  const LibraryMaintenanceKind(this.title);
  final String title;
}

enum LibraryMaintenanceStatus {
  running('运行中'),
  completed('已完成'),
  failed('失败'),
  cancelled('已取消'),
  interrupted('已中断');

  const LibraryMaintenanceStatus(this.title);
  final String title;
}

class LibraryMaintenanceTask {
  const LibraryMaintenanceTask({
    required this.id,
    required this.kind,
    required this.startedAt,
    required this.detail,
    this.status = LibraryMaintenanceStatus.running,
    this.progress,
    this.finishedAt,
  });

  final String id, detail;
  final LibraryMaintenanceKind kind;
  final LibraryMaintenanceStatus status;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final double? progress;
  bool get active => status == LibraryMaintenanceStatus.running;
  String get title => kind.title;
  String get stateTitle => status.title;

  LibraryMaintenanceTask update({
    required String detail,
    double? progress,
    LibraryMaintenanceStatus? status,
    DateTime? finishedAt,
  }) => LibraryMaintenanceTask(
    id: id,
    kind: kind,
    startedAt: startedAt,
    detail: detail,
    progress: progress ?? this.progress,
    status: status ?? this.status,
    finishedAt: finishedAt ?? this.finishedAt,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'status': status.name,
    'detail': detail,
    'progress': progress,
    'startedAt': startedAt.millisecondsSinceEpoch,
    'finishedAt': finishedAt?.millisecondsSinceEpoch,
  };

  static LibraryMaintenanceTask? fromJson(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    final id = value['id'];
    final startedAt = value['startedAt'];
    final finishedAt = value['finishedAt'];
    final detail = value['detail'];
    final progress = value['progress'];
    final kind = LibraryMaintenanceKind.values
        .where((kind) => kind.name == value['kind'])
        .firstOrNull;
    final status = LibraryMaintenanceStatus.values
        .where((status) => status.name == value['status'])
        .firstOrNull;
    if (id is! String ||
        id.isEmpty ||
        startedAt is! int ||
        startedAt.abs() > 8640000000000000 ||
        kind == null ||
        status == null) {
      return null;
    }
    return LibraryMaintenanceTask(
      id: id,
      kind: kind,
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedAt, isUtc: true),
      detail: detail is String ? detail : status.title,
      progress: progress is num && progress.isFinite
          ? progress.clamp(0, 1).toDouble()
          : null,
      status: status,
      finishedAt: finishedAt is int && finishedAt.abs() <= 8640000000000000
          ? DateTime.fromMillisecondsSinceEpoch(finishedAt, isUtc: true)
          : null,
    );
  }
}

class LibraryMaintenanceState {
  const LibraryMaintenanceState({this.tasks = const [], this.historyError});

  final List<LibraryMaintenanceTask> tasks;
  final String? historyError;
}
