import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/app/reelnest_app.dart';
import 'package:reelnest/app/service_providers.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_scan.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/platform/directory_access.dart';
import 'package:reelnest/sources/source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/features/music/presentation/music_library_page.dart';

void main() {
  testWidgets(
    'partial add failure still scans successes and retry only scans the recovered folder',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final files = _Files()..rejected.add('/synthetic/broken');
      final repository = SourceRepository(
        database: LibraryDatabase(NativeDatabase.memory()),
        adapters: {MediaSourceKind.localFolder: files},
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(repository),
            directoryAccessProvider.overrideWithValue(
              _Picker([
                '/synthetic/local',
                '/synthetic/broken',
                '/synthetic/second',
              ]),
            ),
          ],
          child: const ReelNestApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('前往媒体源添加'));
      await tester.pumpAndSettle();
      Future<void> addSelection() async {
        await tester.tap(find.byKey(const ValueKey('add-source')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('下一步'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, '选择文件夹'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('下一步'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('添加并扫描'));
        await tester.pumpAndSettle();
      }

      await addSelection();
      expect(files.scanned, ['/synthetic/local', '/synthetic/second']);
      expect(find.textContaining('已添加 2 个来源，1 个目录添加失败'), findsOneWidget);
      expect(find.textContaining('broken：目录不可访问'), findsOneWidget);
      expect(
        (await repository.sources()).every((s) => s.lastScan != null),
        isTrue,
      );
      files.rejected.clear();
      await addSelection();
      expect(files.scanned, [
        '/synthetic/local',
        '/synthetic/second',
        '/synthetic/broken',
      ]);
      expect(await repository.sources(), hasLength(3));
      expect(find.textContaining('目录添加失败'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'add multiple folders, classify, scan in selection order and browse without Mlink',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1280, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final files = _Files();
      final repository = SourceRepository(
        database: LibraryDatabase(NativeDatabase.memory()),
        adapters: {MediaSourceKind.localFolder: files},
      );
      addTearDown(repository.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(repository),
            directoryAccessProvider.overrideWithValue(_Picker()),
            serverRepositoryProvider.overrideWith(
              (ref) => throw StateError(
                'Local UI must not construct a server repository',
              ),
            ),
            credentialStoreProvider.overrideWith(
              (ref) =>
                  throw StateError('Local UI must not require credentials'),
            ),
          ],
          child: const ReelNestApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('前往媒体源添加'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-source')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '选择文件夹'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('media-type-music')),
      );
      await tester.tap(find.byKey(const ValueKey('media-type-music')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下一步'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '自动扫描'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '参与健康检查'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加并扫描'));
      await tester.pumpAndSettle();
      expect(find.text('local'), findsOneWidget);
      expect(find.text('second'), findsOneWidget);
      expect(files.scanned, ['/synthetic/local', '/synthetic/second']);
      expect(
        (await repository.sources()).every(
          (s) =>
              s.mediaType == SourceMediaType.music &&
              s.minimumFileSize == 512 * 1024 &&
              !s.options.autoScan &&
              !s.options.includeInHealthCheck,
        ),
        isTrue,
      );
      expect(find.text('扫描完成：1 个媒体文件'), findsNWidgets(2));
      final firstSource = (await repository.sources()).first;
      await tester.tap(find.byKey(ValueKey('source-browse-${firstSource.id}')));
      await tester.pumpAndSettle();
      expect(find.byType(MusicLibraryPage), findsOneWidget);
      expect(find.text('本地歌曲'), findsOneWidget);
      expect(find.byKey(const ValueKey('music-track-list')), findsOneWidget);
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}

class _Picker implements DirectoryAccess {
  _Picker([this.locations = const ['/synthetic/local', '/synthetic/second']]);
  final List<String> locations;
  @override
  bool get supported => true;
  @override
  String get unavailableReason => '';
  @override
  Future<String?> choose() async => '/synthetic/local';
  @override
  Future<List<String>> chooseMany() async => locations;
}

class _Files implements SourceAdapter {
  final scanned = <String>[];
  final rejected = <String>{};
  @override
  Future<bool> isReachable(String location) async => true;
  @override
  Future<String> validateLocation(String location) async {
    if (rejected.contains(location)) throw const SourceFailure('目录不可访问');
    return location;
  }

  @override
  Stream<SourceScanEvent> scan(
    MediaSource source,
    ScanCancellation cancellation,
  ) async* {
    cancellation.check();
    scanned.add(source.location);
    yield const ScanCatalogued(1);
    yield ScanFileProcessed(
      path: 'song.mp3',
      item: IndexedMedia(
        identity: (sourceId: source.id, localId: 'music/local.mp3'),
        title: '本地歌曲',
        type: 'music',
        bytes: 1024,
        modified: DateTime.utc(2026),
      ),
    );
  }
}
