import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_scan.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/sources_page.dart';
import 'package:reelnest/sources/source_adapter.dart';
import 'package:reelnest/ui/theme/app_theme.dart';

import 'support/test_database.dart';

void main() {
  testWidgets('empty and loading states preserve the original page geometry', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(836, 720);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = memorySources(adapters: const {});
    addTearDown(repository.close);

    Future<void> pumpWith(Future<List<MediaSource>> Function() load) =>
        tester.pumpWidget(
          ProviderScope(
            overrides: [
              sourceRepositoryProvider.overrideWithValue(repository),
              sourcesProvider.overrideWith((ref) => load()),
            ],
            child: MaterialApp(
              theme: AppTheme.light,
              home: const Scaffold(body: SourcesPage()),
            ),
          ),
        );

    await pumpWith(() async => const []);
    await tester.pumpAndSettle();
    final empty = find.byKey(const ValueKey('sources-empty-state'));
    expect(empty, findsOneWidget);
    expect(tester.getSize(empty).height, 320);
    expect(
      tester.getSize(find.byKey(const ValueKey('sources-empty-icon-glow'))),
      const Size.square(104),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('sources-empty-icon-tile'))),
      const Size.square(76),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpWith(() => Completer<List<MediaSource>>().future);
    await tester.pump();
    final loading = find.byKey(const ValueKey('sources-loading-state'));
    expect(loading, findsOneWidget);
    expect(tester.getSize(loading).height, greaterThanOrEqualTo(320));
    expect(
      tester.getSize(find.byKey(const ValueKey('sources-loading-row-0'))),
      const Size(736, 72),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'wide source selection changes actions and survives resizing',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final files = _Files();
      final repository = SourceRepository(
        database: memoryLibraryDatabase(),
        adapters: {MediaSourceKind.localFolder: files},
      );
      addTearDown(repository.close);
      for (final name in ['Online', 'Offline']) {
        await repository.add(
          kind: MediaSourceKind.localFolder,
          name: name,
          location: '/$name',
        );
      }
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(
              body: ColoredBox(color: Colors.white, child: SourcesPage()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sources = await repository.sources();
      final other = sources.last;
      await tester.tap(find.byKey(ValueKey('manage-source-${other.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('source-${other.id}')), findsOneWidget);
      expect(find.byKey(ValueKey('source-${sources.first.id}')), findsNothing);
      tester.view.physicalSize = const Size(836, 720);
      await tester.pumpAndSettle();
      expect(find.text('已连接媒体源'), findsOneWidget);
      tester.view.physicalSize = const Size(1280, 720);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('source-${other.id}')), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    }),
  );
  testWidgets(
    'connected/offline groups, scan-all and focus refresh use actual reachability',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(
        836,
        720,
      ); // 1088 minus desktop sidebar.
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final files = _Files();
      final repository = SourceRepository(
        database: memoryLibraryDatabase(),
        adapters: {MediaSourceKind.localFolder: files},
      );
      addTearDown(repository.close);
      for (final name in ['Online', 'Offline']) {
        await repository.add(
          kind: MediaSourceKind.localFolder,
          name: name,
          location: '/$name',
        );
      }
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: SourcesPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已连接媒体源'), findsOneWidget);
      expect(find.text('已断开媒体源'), findsOneWidget);
      expect(find.text('1个'), findsNWidgets(2));
      expect(find.text('可访问'), findsOneWidget);
      expect(find.text('不可访问'), findsOneWidget);
      final persistedSources = await repository.sources();
      final firstCard = find.byKey(
        ValueKey('source-${persistedSources.first.id}'),
      );
      expect(firstCard, findsOneWidget);
      expect(
        find.descendant(of: firstCard, matching: find.byType(Card)),
        findsNothing,
      );
      final firstSource = persistedSources.first;
      expect(
        tester.getSize(find.byKey(ValueKey('source-avatar-${firstSource.id}'))),
        const Size.square(52),
      );
      expect(
        find.byKey(ValueKey('source-actions-${firstSource.id}')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: firstCard, matching: find.text('浏览媒体')),
        findsNothing,
      );
      expect(
        find.descendant(of: firstCard, matching: find.text('重新扫描')),
        findsNothing,
      );
      // The original has 16-point vertical insets around a 52-point avatar.
      expect(tester.getSize(firstCard).height, 84);
      final previousHighlightStrategy = FocusManager.instance.highlightStrategy;
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() {
        FocusManager.instance.highlightStrategy = previousHighlightStrategy;
      });
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(firstCard));
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.getSize(firstCard).height, 84);
      expect(tester.takeException(), isNull);
      final localSource = persistedSources.first;
      final surface = find.byKey(ValueKey('source-surface-${localSource.id}'));
      BoxDecoration surfaceDecoration() =>
          tester.widget<AnimatedContainer>(surface).decoration!
              as BoxDecoration;
      final hoveredDecoration = surfaceDecoration();
      expect(hoveredDecoration.boxShadow, isNotEmpty);
      expect(
        tester.widget<AnimatedContainer>(surface).transform!.storage[13],
        closeTo(-4, .01),
      );

      final press = await tester.startGesture(tester.getCenter(firstCard));
      await tester.pump(const Duration(milliseconds: 220));
      final pressedDecoration = surfaceDecoration();
      expect(pressedDecoration.boxShadow, isEmpty);
      expect(pressedDecoration.color, isNot(hoveredDecoration.color));
      await press.cancel();
      await tester.pump(const Duration(milliseconds: 220));

      tester
          .widget<InkWell>(
            find.byKey(ValueKey('source-browse-${localSource.id}')),
          )
          .focusNode!
          .requestFocus();
      await tester.pump(const Duration(milliseconds: 220));
      final focusDecoration =
          tester.widget<AnimatedContainer>(surface).foregroundDecoration!
              as BoxDecoration;
      expect(focusDecoration.border!.top.width, 1.6);
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('source-settings-${localSource.id}')),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey('source-settings-${localSource.id}')),
        findsNothing,
      );

      await tester.tap(find.byKey(ValueKey('source-more-${localSource.id}')));
      await tester.pumpAndSettle();
      final relocate = find.byKey(
        ValueKey('source-relocate-${localSource.id}'),
      );
      expect(relocate, findsOneWidget);
      expect(tester.widget<MenuItemButton>(relocate).onPressed, isNotNull);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final rowScans = <MenuItemButton>[];
      for (final source in persistedSources) {
        await tester.tap(find.byKey(ValueKey('source-more-${source.id}')));
        await tester.pumpAndSettle();
        rowScans.add(
          tester.widget<MenuItemButton>(
            find.byKey(ValueKey('source-scan-${source.id}')),
          ),
        );
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
      expect(
        rowScans.where((button) => button.onPressed != null),
        hasLength(1),
      );
      await tester.tap(find.byKey(const ValueKey('scan-all')));
      await tester.pumpAndSettle();
      expect(files.scanned, ['/Online']);
      expect(
        container.read(sourceScansProvider).values.every((scan) => !scan.busy),
        isTrue,
      );

      files.connected.add('/Offline');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('已断开媒体源'), findsNothing);
      expect(find.text('2个'), findsOneWidget);
      tester.view.physicalSize = const Size(680, 382);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('add-source')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('add-source')));
      await tester.pumpAndSettle();
      expect(find.text('选择要接入 ReelNest 的来源类型。'), findsOneWidget);
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      expect(find.text('选择文件夹并指定分类。'), findsOneWidget);
      await tester.tap(find.text('上一步'));
      await tester.pumpAndSettle();
      expect(find.text('选择要接入 ReelNest 的来源类型。'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'scan, wait and failure states keep the source row height stable',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(836, 720);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = memorySources(adapters: const {});
      addTearDown(repository.close);
      final source = _source('local', MediaSourceKind.localFolder, '本地电影');
      final scans = _FixedSourceScans(const {});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(repository),
            sourcesProvider.overrideWith((ref) async => [source]),
            sourceReachabilityProvider.overrideWith(
              (ref) async => {source.id: true},
            ),
            sourceScansProvider.overrideWith(() => scans),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: SourcesPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey('source-${source.id}'));
      final idleHeight = tester.getSize(row).height;

      scans.replace({
        source.id: const SourceScanState(queued: true, message: '等待扫描'),
      });
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(row).height, idleHeight);
      expect(find.text('等待扫描'), findsWidgets);

      scans.replace({
        source.id: const SourceScanState(
          running: true,
          progress: SourceScanProgress(totalFiles: 10, processedFiles: 3),
        ),
      });
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(row).height, idleHeight);
      expect(find.text('正在扫描'), findsOneWidget);
      expect(
        tester
            .widget<AnimatedOpacity>(
              find.byKey(ValueKey('source-progress-${source.id}')),
            )
            .opacity,
        1,
      );

      scans.replace({
        source.id: const SourceScanState(failed: true, message: '目录不可访问'),
      });
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(row).height, idleHeight);
      expect(find.text('扫描失败'), findsOneWidget);
      expect(find.text('目录不可访问'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'all source kinds share one menu and retain status at 200 percent scale',
    (tester) async {
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(1672, 2200);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final repository = memorySources(adapters: const {});
      addTearDown(repository.close);
      final sources = [
        _source(
          'local',
          MediaSourceKind.localFolder,
          '这是一个非常长的本地媒体来源名称用于验证缩放布局',
        ),
        _source('url', MediaSourceKind.url, 'URL 视频'),
        _source('emby', MediaSourceKind.emby, '家庭影音服务器名称很长但状态不能被截断'),
        _source('jellyfin', MediaSourceKind.jellyfin, '客厅 Jellyfin 服务器'),
        _source('plex', MediaSourceKind.plex, 'Plex 家庭服务器'),
      ];
      final scans = _FixedSourceScans(const {});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(repository),
            sourcesProvider.overrideWith((ref) async => sources),
            sourceReachabilityProvider.overrideWith(
              (ref) async => {for (final source in sources) source.id: true},
            ),
            sourceScansProvider.overrideWith(() => scans),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: SourcesPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      scans.replace({
        'emby': const SourceScanState(
          running: true,
          progress: SourceScanProgress(totalFiles: 10, processedFiles: 4),
        ),
        'jellyfin': const SourceScanState(queued: true, message: '等待同步'),
        'plex': const SourceScanState(failed: true, message: '认证已失效'),
      });
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('正在同步'), findsOneWidget);
      expect(find.text('等待同步'), findsWidgets);
      expect(find.text('同步失败'), findsOneWidget);
      scans.replace(const {});
      await tester.pump(const Duration(milliseconds: 200));

      for (final source in sources) {
        final row = find.byKey(ValueKey('source-${source.id}'));
        await tester.ensureVisible(row);
        await tester.pump();
        expect(row, findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.byType(IconButton)),
          findsOneWidget,
        );
        final status = find.byKey(ValueKey('source-status-${source.id}'));
        final rowRect = tester.getRect(row);
        final statusRect = tester.getRect(status);
        expect(statusRect.left, greaterThanOrEqualTo(rowRect.left));
        expect(statusRect.right, lessThanOrEqualTo(rowRect.right));

        await tester.tap(find.byKey(ValueKey('source-more-${source.id}')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey('source-settings-${source.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey('source-remove-${source.id}')),
          findsOneWidget,
        );
        if (source.kind.isRemoteVideoSource) {
          expect(find.text('同步媒体'), findsOneWidget);
          expect(
            find.byKey(ValueKey('source-reauthenticate-${source.id}')),
            findsOneWidget,
          );
          expect(find.text('断开并移除'), findsOneWidget);
        } else if (source.kind.isFileSource) {
          expect(find.text('扫描媒体'), findsOneWidget);
          expect(
            find.byKey(ValueKey('source-relocate-${source.id}')),
            findsOneWidget,
          );
        } else {
          expect(
            find.byKey(ValueKey('source-scan-${source.id}')),
            findsNothing,
          );
        }
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
      }
      expect(find.text('这是一个非常长的本地媒体来源名称用于验证缩放布局'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

MediaSource _source(String id, MediaSourceKind kind, String name) =>
    MediaSource(
      id: id,
      kind: kind,
      name: name,
      location: kind.isRemoteVideoSource
          ? 'https://media.example.com/a/very/long/server/path/$id'
          : '/a/very/long/source/path/$id',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    );

class _FixedSourceScans extends SourceScans {
  _FixedSourceScans(this.initial);
  final Map<String, SourceScanState> initial;

  @override
  Map<String, SourceScanState> build() => initial;

  void replace(Map<String, SourceScanState> value) => state = value;
}

class _Files implements SourceAdapter {
  final connected = {'/Online'};
  final scanned = <String>[];
  @override
  Future<bool> isReachable(String location) async =>
      connected.contains(location);
  @override
  Future<String> validateLocation(String location) async => location;
  @override
  Stream<SourceScanEvent> scan(
    MediaSource source,
    ScanCancellation cancellation,
  ) async* {
    scanned.add(source.location);
    yield const ScanCatalogued(1);
    yield ScanFileProcessed(
      path: 'film.mp4',
      item: IndexedMedia(
        identity: (sourceId: source.id, localId: 'film.mp4'),
        title: 'Film',
        type: 'homeVideo',
        bytes: 52428800,
        modified: DateTime.utc(2026),
      ),
    );
  }
}
