import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/metadata/application/metadata_history_providers.dart';
import 'package:reelnest/features/metadata/data/metadata_history_repository.dart';
import 'package:reelnest/features/metadata/presentation/metadata_history_sheet.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/local_media_detail_page.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

const _identity = (sourceId: 'fixture', localId: 'sample');
const _open = ValueKey('metadata-history-open');
const _latest = ValueKey('metadata-undo-latest');

MetadataCorrectionBatch _batch(
  int id, {
  String title = '已订正影片',
  bool canUndo = true,
}) => MetadataCorrectionBatch(
  id: id,
  identity: _identity,
  title: title,
  sourceLabel: '手动修改',
  createdAt: DateTime.utc(2026, 12, 6),
  fields: const ['标题', '年份', '简介', '封面', '背景图'],
  canUndo: canUndo,
);

void main() {
  testWidgets('设置显示字段总数，按批次撤销并刷新列表', (tester) async {
    final eligible = _batch(2);
    final blocked = _batch(1, title: '较早批次', canUndo: false);
    var history = MetadataHistory(
      recordCount: 10,
      batches: [eligible, blocked],
    );
    final completion = Completer<void>();
    final repository = _HistoryRepository();
    final container = ProviderContainer(
      overrides: [
        metadataHistoryRepositoryProvider.overrideWithValue(repository),
        metadataHistoryProvider.overrideWith((_) async => history),
      ],
    );
    addTearDown(container.dispose);
    repository.onUndo = (_) async {
      if (repository.undone.length == 1) throw const SourceFailure('请先重新解锁。');
      await completion.future;
      history = const MetadataHistory(recordCount: 0, batches: []);
      container.invalidate(metadataHistoryProvider);
    };
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: MetadataHistorySettings()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('10 条可撤销记录'), findsOneWidget);
    await tester.tap(find.byKey(_open));
    await tester.pumpAndSettle();
    expect(find.text('已订正影片'), findsOneWidget);
    expect(find.text('手动修改 · 标题、年份、简介、封面 等 5 项'), findsNWidgets(2));
    const action = ValueKey('metadata-history-undo-2');
    expect(
      tester
          .widget<SourceSheetButton>(
            find.byKey(const ValueKey('metadata-history-undo-1')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(action));
    await tester.pumpAndSettle();
    expect(find.text('请先重新解锁。'), findsOneWidget);
    await tester.tap(find.byKey(action));
    await tester.pump();
    expect(find.text('正在撤销…'), findsOneWidget);
    expect(
      tester.widget<SourceSheetButton>(find.byKey(action)).onPressed,
      isNull,
    );
    completion.complete();
    await tester.pumpAndSettle();
    expect(repository.undone, [eligible, eligible]);
    expect(find.text('没有可撤销的元数据历史'), findsOneWidget);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.text('0 条可撤销记录'), findsOneWidget);
    expect(
      tester.widget<SourceSheetButton>(find.byKey(_open)).onPressed,
      isNull,
    );
  });

  testWidgets('历史重新加载时立即遮盖原来的批次内容', (tester) async {
    final reloading = Completer<MetadataHistory>();
    var initial = true;
    final container = ProviderContainer(
      overrides: [
        metadataHistoryProvider.overrideWith(
          (_) async => initial
              ? MetadataHistory(
                  recordCount: 5,
                  batches: [_batch(1, title: '已解锁时可见的标题')],
                )
              : reloading.future,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: MetadataHistorySheet())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已解锁时可见的标题'), findsOneWidget);
    initial = false;
    container.invalidate(metadataHistoryProvider);
    await tester.pump();
    await tester.pump();
    expect(find.text('已解锁时可见的标题'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    reloading.complete(const MetadataHistory(recordCount: 0, batches: []));
    await tester.pumpAndSettle();
    expect(find.text('没有可撤销的元数据历史'), findsOneWidget);
  });

  testWidgets('URL 视频详情撤销当前批次，并随索引刷新显示原名', (tester) async {
    final database = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: const {},
    );
    addTearDown(database.close);
    final now = DateTime(2026, 12, 6);
    final source = MediaSource(
      id: _identity.sourceId,
      kind: MediaSourceKind.url,
      name: 'URL 媒体源',
      location: 'url://fixture',
      createdAt: now,
      updatedAt: now,
    );
    MetadataCorrectionBatch? batch = _batch(1);
    var title = batch.title;
    final repository = _HistoryRepository();
    final container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(database),
        sourcesProvider.overrideWith((_) async => [source]),
        vaultMediaClassProvider.overrideWith((_, _) async => false),
        metadataHistoryRepositoryProvider.overrideWithValue(repository),
        latestMetadataCorrectionProvider.overrideWith((_, identity) async {
          expect(identity, _identity);
          return batch;
        }),
        sourceMediaDetailProvider.overrideWith(
          (_, id) async => IndexedMedia(
            identity: id,
            title: title,
            type: 'other',
            bytes: 0,
            modified: now,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    repository.onUndo = (_) async {
      title = '原始标题';
      batch = null;
      container.invalidate(sourceMediaDetailProvider(_identity));
      container.invalidate(latestMetadataCorrectionProvider(_identity));
    };
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: LocalMediaDetailPage(identity: _identity)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('已订正影片'), findsWidgets);
    final action = find.byKey(_latest);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(repository.undone.single.identity, _identity);
    expect(find.text('原始标题'), findsWidgets);
    expect(find.text('已订正影片'), findsNothing);
    expect(action, findsNothing);
  });
}

class _HistoryRepository extends Fake implements MetadataHistoryRepository {
  final undone = <MetadataCorrectionBatch>[];
  Future<void> Function(MetadataCorrectionBatch)? onUndo;

  @override
  Future<void> undo(MetadataCorrectionBatch batch) async {
    undone.add(batch);
    await onUndo?.call(batch);
  }
}
