import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/music/application/music_batch_tags.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/domain/music_lookup.dart';
import 'package:reelnest/features/music/presentation/music_batch_tags_dialog.dart';

const _first = MusicTrack(
  identity: (sourceId: 'local', localId: 'first.flac'),
  title: '第一首',
  artist: '筛选歌手',
);
const _second = MusicTrack(
  identity: (sourceId: 'local', localId: 'second.ape'),
  title: '第二首',
);
const _draft = MusicBatchDraft(
  tags: {'title': '匹配结果', 'year': 2025, 'lyrics': '[00:01.00]歌词'},
  artworkReference: 'staged-image',
);

void main() {
  testWidgets('控制台按范围和筛选查询，编辑草稿后只更新所选索引', (tester) async {
    final service = _Batch();
    await _open(tester, service);
    expect(service.matches, isEmpty);
    expect(tester.widget<FilterChip>(_key('write')).selected, isFalse);
    expect(tester.widget<FilterChip>(_key('lyrics')).selected, isFalse);
    await tester.tap(find.text('全部音乐'));
    await tester.pumpAndSettle();
    expect(service.scopes, [MusicBatchScope.unmatched, MusicBatchScope.all]);
    await tester.enterText(_key('filter'), '筛选歌手');
    await tester.pumpAndSettle();
    await _tap(tester, _key('provider'));
    await tester.tap(find.text('iTunes').last);
    await tester.pumpAndSettle();
    await _tap(tester, _key('lyrics'));
    await _tap(tester, _key('match'));
    expect(service.matches.map((match) => match.track), [_first]);
    expect(service.matches.single.provider, MusicLookupProvider.iTunes);
    expect(service.matches.single.includeLyrics, isTrue);
    expect(service.applies, isEmpty);
    await _tap(tester, find.byTooltip('预览与编辑'));
    final title = find.byKey(ValueKey((_first.identity, 'title')));
    await tester.ensureVisible(title);
    await tester.enterText(title, '复核后的曲名');
    await _tap(tester, find.text('使用候选封面'));
    await _tap(tester, _key('apply'));
    expect(service.applies.single.track, _first);
    expect(service.applies.single.tags['title'], '复核后的曲名');
    expect(service.applies.single.tags['year'], 2025);
    expect(service.applies.single.artworkReference, isNull);
    expect(service.applies.single.writeFileTags, isFalse);
    expect(find.text('完成 1/1 首更新。'), findsOneWidget);
  });

  testWidgets('增量入口只匹配未匹配歌曲，批量写回显示逐首结果', (tester) async {
    final service = _Batch()
      ..applyResult = (track) {
        if (track == _second) throw const SourceFailure('格式不支持写回。');
        return const MusicTagApplyResult(didWriteFile: true);
      };
    await _open(tester, service, autoStart: true);
    expect(service.scopes, [MusicBatchScope.unmatched]);
    expect(service.matches.map((call) => call.track), [_first, _second]);
    expect(service.matches.every((call) => call.includeLyrics), isTrue);
    expect(find.textContaining('MusicBrainz 和 LRCLIB'), findsWidgets);
    expect(service.applies, isEmpty);
    await _tap(tester, _key('write'));
    expect(find.text('写入所选'), findsOneWidget);
    await _tap(tester, _key('apply'));
    expect(service.applies.every((call) => call.writeFileTags), isTrue);
    expect(service.applies.first.artworkReference, 'staged-image');
    expect(find.text('已写入文件'), findsOneWidget);
    expect(find.text('格式不支持写回。'), findsOneWidget);
    expect(find.text('完成 1/2 首更新。'), findsOneWidget);
  });

  testWidgets('停止匹配会取消进行中的请求并保留已有结果', (tester) async {
    final pending = Completer<MusicBatchDraft?>();
    final service = _Batch()
      ..matchResult = (track) =>
          track == _first ? Future.value(_draft) : pending.future;
    await _open(tester, service);
    await _tap(tester, _key('match'));
    final token = service.matches.last.token;
    expect(token.isCancelled, isFalse);
    await _tap(tester, find.text('停止'));
    expect(token.isCancelled, isTrue);
    pending.complete(_draft);
    await tester.pumpAndSettle();
    expect(find.text('匹配已停止，保留 1 条结果。'), findsOneWidget);
    expect(find.text('匹配结果'), findsOneWidget);
    expect(service.applies, isEmpty);
  });

  testWidgets('紧凑暗色窗口及双倍字号下可以滚动到匹配操作', (tester) async {
    final service = _Batch();
    await _open(
      tester,
      service,
      size: const Size(544, 360),
      scale: 2,
      useSettings: false,
    );
    await _tap(tester, _key('match'));
    expect(service.matches, hasLength(2));
    expect(find.text('完成 2/2 首匹配。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Finder _key(String action) => find.byKey(ValueKey('music-batch-$action'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _open(
  WidgetTester tester,
  _Batch service, {
  bool autoStart = false,
  bool useSettings = true,
  Size size = const Size(1120, 800),
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        musicBatchTagsProvider.overrideWithValue(service),
        musicLibraryProvider.overrideWith(
          (ref) async => MusicLibrarySnapshot([_first, _second]),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: useSettings
              ? const MusicBatchTagsSettings()
              : Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showMusicBatchTagsDialog(context),
                    child: const Text('显示批量控制台'),
                  ),
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _tap(
    tester,
    find.text(
      useSettings
          ? autoStart
                ? '补充缺失信息'
                : '打开控制台…'
          : '显示批量控制台',
    ),
  );
}

class _Batch implements MusicBatchTags {
  final scopes = <MusicBatchScope>[];
  final matches =
      <
        ({
          MusicTrack track,
          MusicLookupProvider provider,
          bool includeLyrics,
          ScanCancellation token,
        })
      >[];
  final applies =
      <
        ({
          MusicTrack track,
          Map<String, Object?> tags,
          String? artworkReference,
          bool writeFileTags,
        })
      >[];
  Future<MusicBatchDraft?> Function(MusicTrack)? matchResult;
  MusicTagApplyResult Function(MusicTrack)? applyResult;

  @override
  Future<List<MusicTrack>> tracks(MusicBatchScope scope) async {
    scopes.add(scope);
    return [_first, _second];
  }

  @override
  Future<MusicBatchDraft?> match(
    MusicTrack track, {
    required MusicLookupProvider provider,
    required bool includeLyrics,
    required ScanCancellation cancellation,
  }) async {
    matches.add((
      track: track,
      provider: provider,
      includeLyrics: includeLyrics,
      token: cancellation,
    ));
    return matchResult == null ? _draft : await matchResult!(track);
  }

  @override
  Future<MusicTagApplyResult> apply(
    MusicTrack track,
    Map<String, Object?> tags, {
    String? artworkReference,
    bool writeFileTags = false,
    ScanCancellation? cancellation,
  }) async {
    applies.add((
      track: track,
      tags: tags,
      artworkReference: artworkReference,
      writeFileTags: writeFileTags,
    ));
    return applyResult?.call(track) ?? const MusicTagApplyResult();
  }
}
