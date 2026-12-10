import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/domain/library_health.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/health/application/maintenance_task_providers.dart';
import 'package:reelnest/features/health/application/missing_index_cleanup.dart';
import 'package:reelnest/features/health/application/space_cleanup_providers.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
import 'package:reelnest/features/home/domain/home_snapshot.dart';
import 'package:reelnest/features/home/presentation/widgets/home_video_card.dart';
import 'package:reelnest/features/metadata/application/metadata_supplement_providers.dart';
import 'package:reelnest/features/playback/application/marker_analysis_providers.dart';
import 'package:reelnest/features/playback/data/marker_analysis_repository.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';
import 'package:reelnest/features/sources/data/emby_cache_repository.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_offline_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/emby_task_center.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/sources/presentation/marker_analysis_menu.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/widgets/app_confirmation_dialog.dart';
import 'package:reelnest/ui/widgets/dashboard_surfaces.dart';

class _Scans extends SourceScans {
  @override
  Map<String, SourceScanState> build() => {};
}

class _MarkerController extends PlaybackMarkerAnalysisController {
  _MarkerController(super.repository);

  MediaIdentity? enqueued;
  String? cancelled;
  String? retried;
  var clearCount = 0;

  @override
  Future<String> enqueue(MediaIdentity root) async {
    enqueued = root;
    return 'menu-task';
  }

  @override
  void cancel(String id) {
    cancelled = id;
    tasks.value = [
      for (final task in tasks.value)
        task.id == id
            ? task.copyWith(
                state: MarkerAnalysisState.cancelled,
                finishedAt: DateTime.now().toUtc(),
              )
            : task,
    ];
  }

  @override
  bool canRetry(MarkerAnalysisTask task) =>
      task.state == MarkerAnalysisState.failed;

  @override
  Future<String?> retry(String id) async {
    retried = id;
    tasks.value = [
      for (final task in tasks.value)
        task.id == id ? task.copyWith(state: MarkerAnalysisState.queued) : task,
    ];
    return 'retry-task';
  }

  @override
  Future<void> clearFinished() async {
    clearCount++;
    tasks.value = tasks.value.where((task) => task.active).toList();
  }
}

class _EligibilityProbe {
  int calls = 0;
  Completer<bool>? gate;

  Future<bool> check() {
    calls++;
    return gate?.future ?? Future.value(true);
  }
}

class _MaintenanceController extends LibraryMaintenanceController {
  _MaintenanceController(SourceRepository repository)
    : super(
        repository.database,
        missingCleanup: MissingIndexCleanup(repository),
        loadFreshHealth: () =>
            throw StateError('fresh snapshot not configured'),
      );

  LibraryHealthSnapshot? freshSnapshot;
  int cancelled = 0;
  int clearCount = 0;
  int prepareCount = 0;
  final removed =
      <
        ({
          LibraryHealthSnapshot snapshot,
          Set<MediaIdentity> requested,
          String? retryTaskId,
        })
      >[];

  @override
  bool canRetry(LibraryMaintenanceTask task) =>
      !task.active &&
      (task.status == LibraryMaintenanceStatus.failed ||
          task.status == LibraryMaintenanceStatus.interrupted);

  @override
  void cancelMetadata() => cancelled++;

  @override
  Future<void> clearFinished() async {
    clearCount++;
    state.value = LibraryMaintenanceState(
      tasks: state.value.tasks.where((task) => task.active).toList(),
    );
  }

  @override
  Future<LibraryHealthSnapshot> prepareCleanupRetry(String id) async {
    prepareCount++;
    return freshSnapshot!;
  }

  @override
  Future<({int removed, int retained})> removeMissing(
    LibraryHealthSnapshot snapshot,
    Set<MediaIdentity> requested, {
    String? retryTaskId,
  }) async {
    removed.add((
      snapshot: snapshot,
      requested: requested,
      retryTaskId: retryTaskId,
    ));
    return (removed: requested.length, retained: 0);
  }
}

class _RetrySupplementController extends MetadataSupplementController {
  final retried = <String>[];

  @override
  MetadataSupplementState build() => const MetadataSupplementState();

  @override
  Future<void> retry(String taskId) async => retried.add(taskId);
}

class _SpaceCleanupAction {
  final retries = <String?>[];

  Future<String> call({String? retryTaskId}) async {
    retries.add(retryTaskId);
    return '缓存和任务历史已整理完成。';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<
    ({
      ProviderContainer container,
      _MarkerController markers,
      _MaintenanceController maintenance,
      _RetrySupplementController supplement,
      _SpaceCleanupAction spaceCleanup,
      _EligibilityProbe eligibility,
      SourceRepository sources,
    })
  >
  fixture(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1088, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    return (await tester.runAsync(() async {
      final sources = SourceRepository(
        database: LibraryDatabase(NativeDatabase.memory()),
        adapters: {},
      );
      await sources.sources();
      final client = EmbyClient(deviceId: 'marker-analysis-ui');
      final connections = EmbyConnectionRepository(
        sources: sources,
        client: Future.value(client),
        stores: (_) => throw StateError('No credentials in widget tests'),
      );
      final cache = EmbyCacheRepository(
        sources: sources,
        connections: connections,
      );
      final offline = EmbyOfflineRepository(sources: sources, cache: cache);
      final markers = _MarkerController(MarkerAnalysisRepository(sources));
      final maintenance = _MaintenanceController(sources);
      final supplement = _RetrySupplementController();
      final spaceCleanup = _SpaceCleanupAction();
      final eligibility = _EligibilityProbe();
      await markers.ready;
      await maintenance.ready;
      final container = ProviderContainer(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          sourcesProvider.overrideWith((_) async => <MediaSource>[]),
          sourceScansProvider.overrideWith(_Scans.new),
          embyCacheProvider.overrideWithValue(cache),
          embyOfflineProvider.overrideWithValue(offline),
          markerAnalysisProvider.overrideWithValue(markers),
          libraryMaintenanceProvider.overrideWithValue(maintenance),
          metadataSupplementProvider.overrideWith(() => supplement),
          spaceCleanupActionProvider.overrideWithValue(spaceCleanup.call),
          markerAnalysisEligibilityProvider.overrideWith(
            (ref, id) => eligibility.check(),
          ),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await markers.dispose();
        await maintenance.dispose();
        await offline.dispose();
        await cache.dispose();
        connections.dispose();
        client.close();
        await sources.close();
      });
      return (
        container: container,
        markers: markers,
        maintenance: maintenance,
        supplement: supplement,
        spaceCleanup: spaceCleanup,
        eligibility: eligibility,
        sources: sources,
      );
    }))!;
  }

  testWidgets('media context menu enqueues the stored root identity', (
    tester,
  ) async {
    final harness = await fixture(tester);
    const identity = (sourceId: 'local', localId: 'Series');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: const MaterialApp(
          home: Scaffold(
            body: MarkerAnalysisContextMenu(
              identity: identity,
              child: SizedBox(
                key: ValueKey('marker-context-target'),
                width: 160,
                height: 90,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(harness.eligibility.calls, 0);
    harness.eligibility.gate = Completer<bool>();

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('marker-context-target'))),
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
    await tester.pump();
    expect(harness.eligibility.calls, 1);
    expect(find.text('检测片头片尾'), findsNothing);
    harness.eligibility.gate!.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('检测片头片尾'), findsOneWidget);
    await tester.tap(find.text('检测片头片尾'));
    await tester.pump();
    expect(harness.markers.enqueued, identity);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('home card lazily checks and enqueues its series root', (
    tester,
  ) async {
    final harness = await fixture(tester);
    late HomeVideo video;
    await tester.runAsync(() async {
      final source = await harness.sources.add(
        kind: MediaSourceKind.emby,
        name: '首页媒体',
        location: 'emby://fixture/server',
      );
      await harness.sources.database.customStatement(
        '''INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,is_series)
        VALUES (?,?,?,?,0,1000,'video',1)''',
        [source.id, 'series-root', '首页系列', 'tvShow'],
      );
      await harness.sources.database.customStatement(
        'INSERT INTO playback_states VALUES (?,?,0,120000,0,0)',
        [source.id, 'series-root'],
      );
      video = (await HomeRepository(
        harness.sources,
      ).recommendationCandidates(source.id)).single;
    });
    final identity = video.item.identity;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: HomeVideoCard(video: video)),
        ),
      ),
    );
    await tester.pump();
    expect(harness.eligibility.calls, 0);
    expect(
      tester
          .widget<LocalMediaArtwork>(find.byType(LocalMediaArtwork))
          .minimumDecodeWidth,
      homePosterDecodeWidth,
    );

    await tester.tap(
      find.byKey(ValueKey('home-open-$identity')),
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    expect(harness.eligibility.calls, 1);
    expect(find.text('检测片头片尾'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('home-context-play-icon')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('home-context-watchlist-icon')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('home-context-favorite-icon')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('home-context-markerAnalysis-icon')),
      findsOneWidget,
    );
    expect(find.byType(PopupMenuDivider), findsOneWidget);
    await tester.tap(find.text('检测片头片尾'));
    for (var attempt = 0; attempt < 100; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
      if (harness.markers.enqueued != null) break;
    }
    expect(harness.markers.enqueued, identity);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: HomeVideoCard(video: video, progress: true)),
        ),
      ),
    );
    await tester.pump();
    expect(
      tester
          .widget<LocalMediaArtwork>(find.byType(LocalMediaArtwork))
          .minimumDecodeWidth,
      homeBackdropDecodeWidth,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('task center shows marker progress and supports all actions', (
    tester,
  ) async {
    final harness = await fixture(tester);
    final now = DateTime.utc(2026, 10, 15);
    harness.markers.tasks.value = [
      MarkerAnalysisTask(
        id: 'running',
        root: (sourceId: 's', localId: 'series'),
        title: '片头片尾检测 · 测试系列',
        startedAt: now,
        state: MarkerAnalysisState.running,
        total: 10,
        processed: 4,
      ),
      MarkerAnalysisTask(
        id: 'failed',
        root: (sourceId: 's', localId: 'episode'),
        title: '片头片尾检测 · 失败影片',
        startedAt: now.subtract(const Duration(minutes: 1)),
        state: MarkerAnalysisState.failed,
        total: 1,
        error: '媒体源配置已变化，请重新检测。',
      ),
      MarkerAnalysisTask(
        id: 'completed',
        root: (sourceId: 's', localId: 'movie'),
        title: '片头片尾检测 · 完成影片',
        startedAt: now.subtract(const Duration(minutes: 2)),
        state: MarkerAnalysisState.completed,
        total: 1,
        processed: 1,
        createdCandidates: 2,
      ),
    ];
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is DashboardSectionHeading &&
            widget.title == '任务记录' &&
            widget.badge == '3 项',
      ),
      findsOneWidget,
    );
    expect(find.text('已分析 4/10 个视频'), findsOneWidget);
    expect(find.text('新增 2 个待审核标记'), findsOneWidget);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator).first,
    );
    expect(progress.value, .4);

    await tester.tap(find.byTooltip('取消检测'));
    await tester.pump();
    expect(harness.markers.cancelled, 'running');
    expect(find.text('已取消'), findsOneWidget);

    await tester.tap(find.byTooltip('重试任务'));
    await tester.pump();
    expect(harness.markers.retried, 'failed');
    expect(find.text('等待中'), findsOneWidget);

    await tester.tap(find.text('清除记录'));
    await tester.pump();
    expect(harness.markers.clearCount, 1);
    expect(find.textContaining('完成影片'), findsNothing);
    expect(find.textContaining('测试系列'), findsNothing);
    expect(find.textContaining('失败影片'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'task center merges maintenance tasks and exposes valid metadata actions',
    (tester) async {
      final harness = await fixture(tester);
      final now = DateTime.utc(2026, 11, 9);
      harness.maintenance.state.value = LibraryMaintenanceState(
        tasks: [
          LibraryMaintenanceTask(
            id: 'cleanup-failed',
            kind: LibraryMaintenanceKind.missingIndexCleanup,
            startedAt: now.subtract(const Duration(minutes: 1)),
            detail: '清理失败，请重试。',
            status: LibraryMaintenanceStatus.failed,
            finishedAt: now,
          ),
          LibraryMaintenanceTask(
            id: 'metadata-running',
            kind: LibraryMaintenanceKind.metadataSupplement,
            startedAt: now,
            detail: '已处理 1 / 3 项，失败 0 项。',
            progress: 1 / 3,
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is DashboardSectionHeading && widget.badge == '2 项',
        ),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(find.text('元数据补充')).dy,
        lessThan(tester.getTopLeft(find.text('清理失效索引')).dy),
      );
      expect(find.byTooltip('取消补充'), findsOneWidget);
      await tester.tap(find.byTooltip('取消补充'));
      expect(harness.maintenance.cancelled, 1);

      harness.maintenance.state.value = LibraryMaintenanceState(
        tasks: [
          LibraryMaintenanceTask(
            id: 'metadata-failed',
            kind: LibraryMaintenanceKind.metadataSupplement,
            startedAt: now,
            detail: '补充失败，请重试。',
            status: LibraryMaintenanceStatus.failed,
            finishedAt: now,
          ),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('重试任务'));
      await tester.pump();
      expect(harness.supplement.retried, ['metadata-failed']);
      expect(find.byTooltip('取消补充'), findsNothing);

      await tester.tap(find.text('清除记录'));
      await tester.pumpAndSettle();
      expect(harness.maintenance.clearCount, 1);
      expect(find.text('暂无后台任务'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'cleanup retry re-detects safe items and confirms the current count',
    (tester) async {
      final harness = await fixture(tester);
      final now = DateTime.utc(2026, 11, 9);
      const safeId = (sourceId: 'source', localId: 'safe.mkv');
      const unsafeId = (sourceId: 'source', localId: 'offline.mkv');
      final safe = IndexedMedia(
        identity: safeId,
        title: '可清理影片',
        type: 'movie',
        bytes: 1,
        modified: now,
      );
      final unsafe = IndexedMedia(
        identity: unsafeId,
        title: '离线影片',
        type: 'movie',
        bytes: 1,
        modified: now,
      );
      final snapshot = LibraryHealthSnapshot(
        inventory: (sources: const [], items: [safe, unsafe]),
        missing: const {safeId, unsafeId},
        safeMissing: const {safeId},
        offline: const {},
        metadataGaps: const {},
        evaluationComplete: true,
      );
      harness.maintenance.freshSnapshot = snapshot;
      harness.maintenance.state.value = LibraryMaintenanceState(
        tasks: [
          LibraryMaintenanceTask(
            id: 'cleanup-retry',
            kind: LibraryMaintenanceKind.missingIndexCleanup,
            startedAt: now,
            detail: '清理失败，请重试。',
            status: LibraryMaintenanceStatus.interrupted,
            finishedAt: now,
          ),
        ],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('重试任务'));
      await tester.pumpAndSettle();
      expect(find.text('重新清理 1 个失效条目？'), findsOneWidget);
      expect(harness.maintenance.prepareCount, 1);
      expect(harness.maintenance.removed, isEmpty);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('重试任务'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仅从 ReelNest 索引移除'));
      await tester.pumpAndSettle();
      expect(harness.maintenance.prepareCount, 2);
      expect(harness.maintenance.removed, hasLength(1));
      expect(harness.maintenance.removed.single.snapshot, same(snapshot));
      expect(harness.maintenance.removed.single.requested, {safeId});
      expect(harness.maintenance.removed.single.retryTaskId, 'cleanup-retry');
      expect(find.textContaining('已移除 1 个失效条目'), findsOneWidget);

      harness.maintenance.freshSnapshot = LibraryHealthSnapshot(
        inventory: (sources: const [], items: [safe, unsafe]),
        missing: const {safeId, unsafeId},
        safeMissing: const {},
        offline: const {},
        metadataGaps: const {},
        evaluationComplete: true,
      );
      await tester.tap(find.byTooltip('重试任务'));
      await tester.pumpAndSettle();
      expect(find.text('重新检测后没有可安全清理的失效条目。'), findsOneWidget);
      expect(harness.maintenance.prepareCount, 3);
      expect(harness.maintenance.removed, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('task center retries one-click cleanup without confirmation', (
    tester,
  ) async {
    final harness = await fixture(tester);
    final now = DateTime.utc(2026, 11, 16);
    harness.maintenance.state.value = LibraryMaintenanceState(
      tasks: [
        LibraryMaintenanceTask(
          id: 'space-cleanup-failed',
          kind: LibraryMaintenanceKind.spaceCleanup,
          startedAt: now.subtract(const Duration(minutes: 1)),
          detail: '空间整理失败，请重试。',
          status: LibraryMaintenanceStatus.failed,
          finishedAt: now,
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: harness.container,
        child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('一键清理'), findsOneWidget);
    expect(find.byTooltip('重试任务'), findsOneWidget);
    await tester.tap(find.byTooltip('重试任务'));
    await tester.pumpAndSettle();

    expect(harness.spaceCleanup.retries, ['space-cleanup-failed']);
    expect(find.byType(AppConfirmationDialog), findsNothing);
    expect(find.text('缓存和任务历史已整理完成。'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
