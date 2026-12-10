import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/library_health.dart';
import 'package:reelnest/domain/runtime_status.dart';
import 'package:reelnest/features/health/application/space_cleanup_providers.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_scan.dart';
import 'package:reelnest/features/health/application/maintenance_task_controller.dart';
import 'package:reelnest/features/health/application/missing_index_cleanup.dart';
import 'package:reelnest/features/health/domain/local_health_evaluator.dart';
import 'package:reelnest/features/health/domain/maintenance_task.dart';
import 'package:reelnest/features/health/domain/video_health_evaluator.dart';
import 'package:reelnest/features/metadata/domain/metadata_supplement_state.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/storage/preference_store.dart';

class _DirectoryAdapter implements SourceAdapter {
  @override
  Future<String> validateLocation(String location) async => location;

  @override
  Future<bool> isReachable(String location) async => true;

  @override
  Stream<SourceScanEvent> scan(
    MediaSource source,
    ScanCancellation cancellation,
  ) => const Stream.empty();
}

void main() {
  late Directory directory;
  late SourceRepository sources;
  late LibraryMaintenanceController controller;

  Future<LibraryHealthSnapshot> detect() async => VideoHealthEvaluator(
    LocalHealthEvaluator(
      paths: p.context,
      exists: (path) async =>
          await FileSystemEntity.type(path) != FileSystemEntityType.notFound,
      sourceAvailable: sources.isSafeDirectory,
    ),
  ).evaluate(await sources.inventory(), cancellation: ScanCancellation());

  LibraryMaintenanceController buildController() =>
      LibraryMaintenanceController(
        sources.database,
        missingCleanup: MissingIndexCleanup(sources),
        loadFreshHealth: detect,
      );

  Future<MediaIdentity> index(String file) async {
    await sources.database.customStatement(
      '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind)
         VALUES('local',?,?,'movie',1,1,'video')''',
      [file, file],
    );
    return (sourceId: 'local', localId: file);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('reelnest-maintenance-');
    sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.localFolder: _DirectoryAdapter()},
      identityLookup: (_) async => 'fixture-volume',
    );
    await sources.add(
      sourceId: 'local',
      kind: MediaSourceKind.localFolder,
      name: '片库',
      location: directory.path,
    );
    controller = buildController();
    await controller.ready;
  });

  tearDown(() async {
    await controller.dispose();
    await sources.close();
    await directory.delete(recursive: true);
  });

  test('space cleanup retains 24 finished tasks across groups and preserves running work', () async {
    await controller.runSpaceCleanup(clean: () async => 'first');
    final original = controller.state.value.tasks.single;
    final finish = Completer<String>();
    final running = controller.runSpaceCleanup(clean: () => finish.future);
    await Future<void>.delayed(Duration.zero);
    final active = controller.state.value.tasks.first;
    final anchor = DateTime.now().toUtc();
    final observed = [
      for (var i = 0; i < 24; i++)
        RuntimeTask(
          id: 'external-$i',
          group: i.isEven ? 'scan' : 'cache',
          sourceId: 'local',
          title: 'fixture',
          detail: '',
          stateTitle: '完成',
          active: false,
          startedAt: anchor.subtract(const Duration(days: 2)),
          finishedAt: anchor.add(Duration(seconds: i + 1)),
        ),
      for (final task in [original, active])
        RuntimeTask(
          id: task.id,
          group: 'libraryMaintenance',
          sourceId: '',
          title: task.title,
          detail: task.detail,
          stateTitle: task.stateTitle,
          active: task.active,
          startedAt: task.startedAt,
          finishedAt: task.finishedAt,
        ),
    ];

    try {
      final obsolete = obsoleteCleanupTaskIds(observed);
      expect(obsolete, {original.id});
      expect(await controller.trimFinished({...obsolete, active.id}), 1);
      expect(controller.state.value.tasks.single.id, active.id);
      expect(controller.state.value.tasks.single.active, isTrue);
    } finally {
      finish.complete('空间已整理');
      await running;
    }
    expect(controller.state.value.tasks.single.detail, '空间已整理');
    expect(
      controller.state.value.tasks.single.status,
      LibraryMaintenanceStatus.completed,
    );
  });

  test(
    'metadata failures are retryable and an active retry keeps its record',
    () async {
      await expectLater(
        controller.runMetadata(
          start: () async => throw const SourceFailure('测试：TMDB 配置缺失。'),
          cancel: () {},
        ),
        throwsA(isA<SourceFailure>()),
      );
      final failed = controller.state.value.tasks.single;
      expect(failed.status, LibraryMaintenanceStatus.failed);
      expect(failed.detail, '测试：TMDB 配置缺失。');
      expect(controller.canRetry(failed), isTrue);

      final started = Completer<void>();
      final release = Completer<void>();
      final retry = controller.runMetadata(
        retryTaskId: failed.id,
        start: () async {
          controller.updateMetadata(
            const MetadataSupplementState(
              running: true,
              total: 4,
              processed: 1,
            ),
          );
          started.complete();
          await release.future;
          controller.updateMetadata(
            const MetadataSupplementState(
              total: 4,
              processed: 4,
              failed: 1,
              message: '已处理 4 项。',
              failureReason: '测试：资料读取失败。',
            ),
          );
        },
        cancel: () {},
      );
      await started.future;
      try {
        expect(controller.canRetry(failed), isFalse);
        expect(controller.state.value.tasks.first.progress, .25);
        await expectLater(
          controller.runMetadata(
            retryTaskId: failed.id,
            start: () async => fail('Started a duplicate retry'),
            cancel: () {},
          ),
          throwsA(isA<SourceFailure>()),
        );
        await controller.clearFinished();
        expect(controller.state.value.tasks.single.active, isTrue);
      } finally {
        release.complete();
        await retry;
      }

      final result = controller.state.value.tasks.single;
      expect(result.status, LibraryMaintenanceStatus.failed);
      expect(result.detail, '已处理 4 项。 测试：资料读取失败。');
      expect(controller.canRetry(result), isTrue);
      await controller.dispose();
      controller = buildController();
      await controller.ready;
      final restored = controller.state.value.tasks.single;
      expect(restored.id, result.id);
      expect(restored.status, LibraryMaintenanceStatus.failed);
      expect(controller.canRetry(restored), isTrue);
    },
  );

  test('metadata cancellation uses the existing executor', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    var cancelled = false;
    final running = controller.runMetadata(
      start: () async {
        controller.updateMetadata(const MetadataSupplementState(running: true));
        started.complete();
        await release.future;
        controller.updateMetadata(
          const MetadataSupplementState(
            cancelled: true,
            message: '补充已取消，已完成的资料保留。',
          ),
        );
      },
      cancel: () {
        cancelled = true;
        if (!release.isCompleted) release.complete();
      },
    );
    await started.future;
    controller.cancelMetadata();
    await running;
    final task = controller.state.value.tasks.single;
    expect(cancelled, isTrue);
    expect(task.status, LibraryMaintenanceStatus.cancelled);
    expect(controller.canRetry(task), isFalse);
  });

  test(
    'cleanup retry uses freshly confirmed safe scope and keeps a restored file',
    () async {
      final recovered = await index('restored.mp4');
      final missing = await index('missing.mp4');
      final old = await detect();
      expect(old.safeMissing, {recovered, missing});
      await sources.updateSettings('local', recursive: false);

      await expectLater(
        controller.removeMissing(old, {recovered, missing}),
        throwsA(isA<SourceFailure>()),
      );
      final failure = controller.state.value.tasks.single;
      expect(failure.status, LibraryMaintenanceStatus.failed);

      final file = File(p.join(directory.path, recovered.localId));
      await file.writeAsString('restored');
      final fresh = await controller.prepareCleanupRetry(failure.id);
      expect(fresh.safeMissing, {missing});
      await expectLater(
        controller.removeMissing(old, {
          recovered,
          missing,
        }, retryTaskId: failure.id),
        throwsA(isA<SourceFailure>()),
      );

      final result = await controller.removeMissing(fresh, {
        recovered,
        missing,
      }, retryTaskId: failure.id);
      expect(result, (removed: 1, retained: 1));
      expect(
        controller.state.value.tasks.first.status,
        LibraryMaintenanceStatus.completed,
      );
      expect(await file.readAsString(), 'restored');
      expect((await sources.media(recovered)).identity, recovered);
      await expectLater(sources.media(missing), throwsA(isA<SourceFailure>()));
    },
  );

  test('shutdown persists an unfinished supplement as interrupted', () async {
    final started = Completer<void>();
    final stop = Completer<void>();
    final work = controller.runMetadata(
      start: () async {
        controller.updateMetadata(const MetadataSupplementState(running: true));
        started.complete();
        await stop.future;
        // The real service suppresses final updates once its disposal starts.
      },
      cancel: () {
        if (!stop.isCompleted) stop.complete();
      },
    );
    await started.future;
    await controller.dispose();
    await work;
    controller = buildController();
    await controller.ready;
    final task = controller.state.value.tasks.single;
    expect(task.status, LibraryMaintenanceStatus.interrupted);
    expect(controller.canRetry(task), isTrue);
  });

  test(
    'restore caps history at 60 and marks old running tasks interrupted',
    () async {
      await controller.dispose();
      final start = DateTime.utc(2026);
      final payload = [
        for (var index = 0; index < 65; index++)
          LibraryMaintenanceTask(
            id: 'fixture-$index',
            kind: LibraryMaintenanceKind.metadataSupplement,
            startedAt: start,
            detail: 'fixture',
            status: index == 0
                ? LibraryMaintenanceStatus.running
                : LibraryMaintenanceStatus.completed,
            finishedAt: index == 0 ? null : start,
          ).toJson(),
      ];
      await sources.database.writePreference(
        LibraryMaintenanceController.historyKey,
        jsonEncode(payload),
      );
      controller = buildController();
      await controller.ready;
      final tasks = controller.state.value.tasks;
      expect(tasks, hasLength(60));
      expect(tasks.first.status, LibraryMaintenanceStatus.interrupted);
      expect(tasks.first.active, isFalse);
      expect(controller.canRetry(tasks.first), isTrue);
      final saved = jsonDecode(
        (await sources.database.preferenceValue(
          LibraryMaintenanceController.historyKey,
        ))!,
      ) as List<dynamic>;
      expect(saved, hasLength(60));
      expect(saved.first['status'], 'interrupted');
      await controller.clearFinished();
      expect(controller.state.value.tasks, isEmpty);
      expect(
        await sources.database.preferenceValue(
          LibraryMaintenanceController.historyKey,
        ),
        isNull,
      );
    },
  );
}
