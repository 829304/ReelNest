import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/api/emby/emby_quality.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_scan.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/features/sources/presentation/emby_cache_actions.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_cache_repository.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_offline_repository.dart';
import 'package:reelnest/features/sources/presentation/emby_offline_menu.dart';
import 'package:reelnest/features/sources/presentation/emby_task_center.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

import 'support/test_database.dart';
import 'support/test_window.dart';

class _Scans extends SourceScans {
  @override
  Map<String, SourceScanState> build() => {};
  void emit(SourceScanState value) => state = {'s': value};
}

class _Cache extends EmbyCacheRepository {
  _Cache({required super.sources, required super.connections});
  void changed() => tasks.value = {...tasks.value};
  @override
  void pause(VideoCacheTask task) {
    task.state = VideoCacheTaskState.paused;
    changed();
  }

  @override
  Future<void> resume(VideoCacheTask task) async {
    task.state = VideoCacheTaskState.queued;
    changed();
  }

  @override
  Future<void> cancel(VideoCacheTask task) async {
    task.state = VideoCacheTaskState.cancelled;
    changed();
  }

  @override
  Future<void> enqueue(IndexedMedia item, EmbyVideoQuality quality) async {
    tasks.value[item.identity]!.state = VideoCacheTaskState.queued;
    changed();
  }
}

VideoCacheTask task(
  String id,
  VideoCacheTaskState state, {
  bool remote = false,
}) =>
    VideoCacheTask(
        IndexedMedia(
          identity: (sourceId: 's', localId: id),
          title: id,
          remote: remote ? RemoteMediaMetadata(externalId: id) : null,
          type: 'movie',
          bytes: 100,
          modified: DateTime.utc(2026),
        ),
        EmbyVideoQuality.source,
      )
      ..state = state
      ..expected = 100
      ..received = 25;

void main() {
  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'offline limit sheet: $platform $brightness bounds, draft and save',
        (tester) async {
          setTestWindow(tester, const Size(1088, 720));
          int? saved;
          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(platform: platform, brightness: brightness),
              home: Scaffold(
                body: Builder(
                  builder: (context) => TextButton(
                    onPressed: () async {
                      saved = await showDialog<int>(
                        context: context,
                        builder: (_) => const OfflineLimitSheet(title: '测试系列'),
                      );
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          final content = find.descendant(
            of: find.byType(Dialog),
            matching: find.byWidgetPredicate(
              (w) => w is SizedBox && w.width == 500,
            ),
          );
          expect(tester.getSize(content).width, 500);
          await tester.enterText(find.byType(TextField), '0');
          await tester.pump();
          expect(
            tester
                .widget<SourceSheetButton>(
                  find.widgetWithText(SourceSheetButton, '保存'),
                )
                .onPressed,
            isNull,
          );
          await tester.enterText(find.byType(TextField), '99');
          await tester.pump();
          expect(
            tester
                .widget<IconButton>(
                  find.byWidgetPredicate(
                    (w) => w is IconButton && w.tooltip == '增加集数',
                  ),
                )
                .onPressed,
            isNull,
          );
          await tester.tap(find.byTooltip('减少集数'));
          await tester.pump();
          expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            '98',
          );
          await tester.tap(find.text('取消'));
          await tester.pumpAndSettle();
          expect(saved, isNull);
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(find.byType(TextField)).controller!.text,
            '3',
          );
          await tester.tap(find.text('保存'));
          await tester.pumpAndSettle();
          expect(saved, 3);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  Future<ProviderContainer> fixture(
    WidgetTester tester, {
    List<VideoCacheTask> tasks = const [],
    _Scans? scans,
    bool restricted = false,
  }) async {
    setTestWindow(tester, const Size(1088, 720));
    // The repositories own real asynchronous Futures; construct and retire
    // them outside the widget clock, like the local HTTP repository fixtures.
    return (await tester.runAsync(() async {
      final sources = memorySources();
      await sources.sources();
      final client = EmbyClient(deviceId: 'offline-widget-fixture');
      final connections = EmbyConnectionRepository(
        sources: sources,
        client: Future.value(client),
        stores: (_) =>
            throw StateError('Widget test must not access credentials'),
      );
      final cache = _Cache(sources: sources, connections: connections);
      cache.tasks.value = {for (final t in tasks) t.item.identity: t};
      final offline = EmbyOfflineRepository(sources: sources, cache: cache);
      final container = ProviderContainer(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          sourcesProvider.overrideWith((_) async => <MediaSource>[]),
          embyCacheProvider.overrideWithValue(cache),
          embyOfflineProvider.overrideWithValue(offline),
          if (restricted) ...[
            remotePolicyProvider.overrideWith(
              (ref, id) async => const RemoteMediaPolicy(download: false),
            ),
            embyCachedVideosProvider.overrideWith(
              (ref) async => [
                const CachedVideo(
                  (sourceId: 's', localId: 'cached'),
                  'bundle',
                  'video.mp4',
                  100,
                  '原画',
                ),
              ],
            ),
          ],
          if (scans != null) sourceScansProvider.overrideWith(() => scans),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await offline.dispose();
        await cache.dispose();
        connections.dispose();
        client.close();
        await sources.close();
      });
      return container;
    }))!;
  }

  testWidgets(
    'restricted account can cancel tasks and remove an existing copy',
    (tester) async {
      final paused = task('paused', VideoCacheTaskState.paused, remote: true);
      final failed = task('failed', VideoCacheTaskState.failed, remote: true);
      final container = await fixture(
        tester,
        tasks: [paused, failed],
        restricted: true,
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('继续缓存'), findsNothing);
      expect(find.byTooltip('重试任务'), findsNothing);
      await tester.tap(find.byTooltip('取消缓存'));
      await tester.pumpAndSettle();
      expect(paused.state, VideoCacheTaskState.cancelled);
      final item = task(
        'cached',
        VideoCacheTaskState.complete,
        remote: true,
      ).item;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(body: EmbyCacheActions(item: item, menuOnly: true)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<MenuItemButton>(
              find.widgetWithText(MenuItemButton, '当前账号没有缓存权限'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<MenuItemButton>(
              find.widgetWithText(MenuItemButton, '删除缓存文件'),
            )
            .onPressed,
        isNotNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'empty task center displays empty state without scan or progress',
    (tester) async {
      final container = await fixture(tester);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('暂无后台任务'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'sync task handles unknown totals then known progress and completion',
    (tester) async {
      final scans = _Scans();
      final container = await fixture(tester, scans: scans);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
        ),
      );
      await tester.pumpAndSettle();
      scans.emit(
        const SourceScanState(
          running: true,
          progress: SourceScanProgress(
            processedFiles: 31382,
            importedItems: 31382,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('已读取 31382 个媒体条目'), findsOneWidget);
      expect(find.textContaining('/ 0'), findsNothing);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        isNull,
      );
      scans.emit(
        const SourceScanState(
          running: true,
          progress: SourceScanProgress(
            totalFiles: 40000,
            processedFiles: 31382,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('已处理 31382 / 40000'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        closeTo(31382 / 40000, 0.00001),
      );
      scans.emit(const SourceScanState(message: '同步完成'));
      await tester.pumpAndSettle();
      expect(find.text('同步完成'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'task center keeps active first and supports resume, pause, cancel, retry and clearing',
    (tester) async {
      final finished = task('finished', VideoCacheTaskState.complete);
      final paused = task('paused', VideoCacheTaskState.paused);
      final failed = task('failed', VideoCacheTaskState.failed);
      final container = await fixture(
        tester,
        tasks: [finished, paused, failed],
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: EmbyTaskCenterPage())),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('缓存 · paused')).dy,
        lessThan(tester.getTopLeft(find.text('缓存 · finished')).dy),
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .25,
      );
      await tester.tap(find.text('下载管理'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('task-filter-paused')));
      await tester.pumpAndSettle();
      expect(find.text('缓存 · paused'), findsOneWidget);
      expect(find.text('缓存 · finished'), findsNothing);
      expect(find.text('清除记录'), findsNothing);
      await tester.tap(find.text('全部任务'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('继续缓存'));
      await tester.pump();
      expect(paused.state, VideoCacheTaskState.queued);
      await tester.tap(find.byTooltip('暂停缓存'));
      await tester.pump();
      expect(paused.state, VideoCacheTaskState.paused);
      await tester.tap(find.byTooltip('取消缓存'));
      await tester.pump();
      expect(paused.state, VideoCacheTaskState.cancelled);
      await tester.tap(find.byTooltip('重试任务'));
      await tester.pump();
      expect(failed.state, VideoCacheTaskState.queued);
      await tester.tap(find.text('清除记录'));
      await tester.pump();
      expect(container.read(embyCacheProvider).tasks.value.keys, [
        failed.item.identity,
      ]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );
  testWidgets('task center remains usable at compact 200 percent scale', (
    tester,
  ) async {
    final scans = _Scans();
    final running = task('long-running-title', VideoCacheTaskState.downloading);
    final container = await fixture(tester, tasks: [running], scans: scans);
    tester.view.physicalSize = const Size(640, 720);
    container.read(sourceScansProvider);
    scans.emit(
      const SourceScanState(
        running: true,
        progress: SourceScanProgress(processedFiles: 7, totalFiles: 20),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const Scaffold(body: EmbyTaskCenterPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('取消扫描'), findsOneWidget);
    expect(find.text('运行中任务优先显示，完成与失败记录保留在下方。'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('取消扫描'));
    await tester.pumpAndSettle();
    expect(find.text('扫描已取消，保留上次索引。'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'cache usage is a static capacity meter, including an empty library',
    (tester) async {
      final container = await fixture(tester);
      final child = ProviderScope(
        overrides: [
          embyCacheStorageProvider.overrideWith(
            (_) async => (count: 0, bytes: 0, limit: 0.0),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: EmbyCacheDashboard())),
      );
      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: child),
      );
      await tester.pumpAndSettle();
      expect(find.text('0 个缓存'), findsOneWidget);
      expect(
        tester
            .widget<FractionallySizedBox>(
              find.byKey(const ValueKey('cache-storage-fraction')),
            )
            .widthFactor,
        0,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
