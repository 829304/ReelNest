import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/music/application/music_lookup_provider.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/data/music_repository.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/domain/music_lookup.dart';
import 'package:reelnest/features/music/domain/music_tag_apply_result.dart';
import 'package:reelnest/features/music/presentation/music_metadata_dialog.dart';

const _track = MusicTrack(
  identity: (sourceId: 'local-fixture', localId: 'private-path/audio.flac'),
  title: '测试歌曲',
  artist: '测试歌手',
  album: '测试专辑',
  genre: '测试流派',
);

const _onlineTrack = MusicLookupCandidate(
  id: 'test-result',
  title: '候选歌曲',
  artist: '候选艺术家',
  year: 2025,
  trackNumber: 3,
);

void main() {
  testWidgets('查询只使用手动确认的字段，候选须保存才入库', (tester) async {
    final lookup = _Lookup()..results = [_onlineTrack];
    final repository = _Repository();
    await _open(tester, lookup, repository);
    expect(lookup.calls, isEmpty);
    expect(find.textContaining('发送给所选资料服务或 LRCLIB'), findsOneWidget);

    await tester.enterText(_key('title'), '  手改曲名  ');
    await tester.enterText(_key('artist'), '');
    await tester.enterText(_key('album'), '  手改专辑  ');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await _tap(tester, _key('provider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(MusicLookupProvider.iTunes.label).last);
    await tester.pumpAndSettle();
    expect(lookup.calls, isEmpty);

    await _tap(tester, _key('search'));
    await tester.pumpAndSettle();
    final call = lookup.calls.single;
    expect(call.provider, MusicLookupProvider.iTunes);
    expect(call.query.title, '手改曲名');
    expect(call.query.artist, isNull);
    expect(call.query.album, '手改专辑');
    expect(find.text('候选歌曲'), findsOneWidget);
    expect(_field(tester, 'title'), '  手改曲名  ');
    expect(repository.writes, isEmpty);

    await _tap(tester, find.text('填入资料'));
    await tester.pumpAndSettle();
    expect(_field(tester, 'title'), '候选歌曲');
    expect(_field(tester, 'artist'), '候选艺术家');
    expect(_field(tester, 'album'), '  手改专辑  ');
    expect(repository.writes, isEmpty);

    await _tap(tester, _key('save'));
    await tester.pumpAndSettle();
    expect(repository.writes.single.identity, _track.identity);
    expect(repository.writes.single.tags, {
      'title': '候选歌曲',
      'artist': '候选艺术家',
      'album': '手改专辑',
      'genre': '测试流派',
      'year': 2025,
      'trackNumber': 3,
    });
  });

  testWidgets('LRCLIB 歌词候选只填歌词，取消放弃草稿', (tester) async {
    final lookup = _Lookup()
      ..results = const [
        MusicLookupCandidate(id: 'empty', title: '无歌词'),
        MusicLookupCandidate(
          id: 'lyric',
          title: '另一首曲名',
          artist: '另一位歌手',
          plainLyrics: '纯文本',
          syncedLyrics: '[00:01.25]合成歌词',
        ),
      ];
    final repository = _Repository();
    await _open(tester, lookup, repository);
    await _tap(tester, _key('search-lyrics'));
    await tester.pumpAndSettle();

    expect(lookup.calls.single.provider, MusicLookupProvider.lrclib);
    expect(find.text('无歌词'), findsNothing);
    expect(find.text('同步歌词'), findsOneWidget);
    expect(find.text('[00:01.25]合成歌词'), findsOneWidget);
    await _tap(tester, find.text('填入歌词'));
    await tester.pumpAndSettle();
    expect(_field(tester, 'title'), _track.title);
    expect(_field(tester, 'artist'), _track.artist);
    expect(_field(tester, 'lyrics'), '[00:01.25]合成歌词');

    await tester.tap(find.byKey(const ValueKey('app-form-cancel')));
    await tester.pumpAndSettle();
    expect(repository.writes, isEmpty);
  });

  testWidgets('查询失败保留草稿并允许重试', (tester) async {
    final lookup = _Lookup()..failure = const MusicLookupFailure('模拟服务暂不可用。');
    final repository = _Repository();
    await _open(tester, lookup, repository);
    await _tap(tester, _key('search'));
    await tester.pumpAndSettle();
    expect(find.text('模拟服务暂不可用。'), findsOneWidget);
    expect(_field(tester, 'title'), _track.title);
    expect(repository.writes, isEmpty);

    lookup
      ..failure = null
      ..results = [_onlineTrack];
    await _tap(tester, _key('search'));
    await tester.pumpAndSettle();
    expect(lookup.calls.length, 2);
    expect(find.text('候选歌曲'), findsOneWidget);
  });

  testWidgets('关闭编辑器取消进行中的查询', (tester) async {
    final lookup = _Lookup()..pending = Completer<List<MusicLookupCandidate>>();
    final repository = _Repository();
    await _open(tester, lookup, repository);
    await _tap(tester, _key('search-lyrics'));
    await tester.pump();
    final token = lookup.calls.single.cancellation!;
    expect(token.isCancelled, isFalse);

    await tester.tap(find.byKey(const ValueKey('app-form-cancel')));
    await tester.pumpAndSettle();
    expect(token.isCancelled, isTrue);
    lookup.pending!.complete([_onlineTrack]);
    await tester.pump();
    expect(repository.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('紧凑窗口和 200% 字号下可达查询按钮，空曲名不发送', (tester) async {
    await tester.binding.setSurfaceSize(const Size(544, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final lookup = _Lookup();
    await _open(tester, lookup, _Repository(), textScale: 2);
    await tester.enterText(_key('title'), '   ');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await _tap(tester, _key('search-lyrics'));
    await tester.pumpAndSettle();
    expect(lookup.calls, isEmpty);
    expect(find.text('请输入歌曲名后再查询。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('单曲写回默认关闭，显式启用后显示逐次写入结果', (tester) async {
    final repository = _Repository();
    await _open(tester, _Lookup(), repository);
    final option = _key('write-file');
    expect(tester.widget<CheckboxListTile>(option).value, isFalse);
    expect(repository.fileWrites, isEmpty);
    await _tap(tester, option);
    await tester.pumpAndSettle();
    expect(find.text('保存并写入文件'), findsOneWidget);
    await _tap(tester, _key('save'));
    await tester.pumpAndSettle();
    expect(repository.fileWrites.single.identity, _track.identity);
    expect(repository.fileWrites.single.tags['title'], _track.title);
    expect(repository.writes, isEmpty);
    expect(find.text('已更新媒体库并写入音频文件。'), findsOneWidget);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(option, findsNothing);
  });

  testWidgets('FTP 音乐仍可编辑索引与显式写回，隐藏本机标签读取', (tester) async {
    const track = MusicTrack(
      identity: (sourceId: 'ftp', localId: 'music/network.flac'),
      title: '网络曲目',
      networkFile: true,
    );
    final repository = _Repository();
    await _open(tester, _Lookup(), repository, track: track);
    expect(find.text('读取本地标签与歌词'), findsNothing);
    final option = _key('write-file');
    expect(tester.widget<CheckboxListTile>(option).value, isFalse);
    await tester.enterText(_key('title'), '网络曲目修订');
    await _tap(tester, _key('save'));
    await tester.pumpAndSettle();
    expect(repository.writes.single.identity, track.identity);
    expect(repository.writes.single.tags['title'], '网络曲目修订');
    expect(repository.fileWrites, isEmpty);

    await tester.tap(find.text('打开音乐标签'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(option).value, isFalse);
    await _tap(tester, option);
    await tester.pumpAndSettle();
    await _tap(tester, _key('save'));
    await tester.pumpAndSettle();
    expect(repository.fileWrites.single.identity, track.identity);
    expect(find.text('已更新媒体库并写入音频文件。'), findsOneWidget);
  });
}

Finder _key(String name) => find.byKey(ValueKey('music-tag-$name'));

String _field(WidgetTester tester, String name) =>
    tester.widget<TextField>(_key(name)).controller!.text;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
}

Future<void> _open(
  WidgetTester tester,
  _Lookup lookup,
  _Repository repository, {
  double textScale = 1,
  MusicTrack track = _track,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        musicLookupClientProvider.overrideWithValue(lookup),
        musicRepositoryProvider.overrideWithValue(repository),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMusicMetadataDialog(context, track),
              child: const Text('打开音乐标签'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开音乐标签'));
  await tester.pumpAndSettle();
}

class _Lookup implements MusicLookupClient {
  final calls =
      <
        ({
          MusicLookupProvider provider,
          MusicLookupQuery query,
          ScanCancellation? cancellation,
        })
      >[];
  List<MusicLookupCandidate> results = const [];
  MusicLookupFailure? failure;
  Completer<List<MusicLookupCandidate>>? pending;

  @override
  Future<List<MusicLookupCandidate>> search(
    MusicLookupProvider provider,
    MusicLookupQuery query, {
    ScanCancellation? cancellation,
  }) async {
    calls.add((provider: provider, query: query, cancellation: cancellation));
    if (failure case final error?) throw error;
    return pending?.future ?? results;
  }
}

class _Repository extends Fake implements MusicRepository {
  final writes = <({MediaIdentity identity, Map<String, Object?> tags})>[];
  final fileWrites = <({MediaIdentity identity, Map<String, Object?> tags})>[];

  @override
  Future<void> supplement(MusicTrack track, Map<String, Object?> tags) async {
    writes.add((identity: track.identity, tags: Map.of(tags)));
  }

  @override
  Future<MusicTagApplyResult> applyTags(
    MusicTrack track,
    Map<String, Object?> tags, {
    String? artworkReference,
    bool writeFileTags = false,
    ScanCancellation? cancellation,
  }) async {
    if (writeFileTags) {
      fileWrites.add((identity: track.identity, tags: Map.of(tags)));
    }
    return MusicTagApplyResult(didWriteFile: writeFileTags);
  }
}
