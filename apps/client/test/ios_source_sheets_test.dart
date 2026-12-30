import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/remote_media_client.dart';
import 'package:reelnest/api/remote_media_models.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_options.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/ios/ios_source_actions.dart';
import 'package:reelnest/features/sources/presentation/ios/ios_source_sheets.dart';

import 'support/memory_credential_store.dart';
import 'support/recording_source_scans.dart';
import 'support/test_database.dart';

class _FakeConnections extends EmbyConnectionRepository {
  _FakeConnections(SourceRepository sources, this.source, this.remoteLibraries)
    : super(
        sources: sources,
        client: Completer<RemoteMediaClient>().future,
        stores: (_) => MemoryCredentialStore(),
      );

  MediaSource source;
  final List<EmbyLibrary> remoteLibraries;
  bool? savedAll;
  Set<String>? savedSelected;
  bool? savedMetadata;
  bool? savedHealth;
  RemoteTraceSyncMode? savedTrace;
  String? connectedServer;
  String? connectedUsername;
  String? connectedPassword;
  SourceOptions? connectedOptions;
  MediaSourceKind? connectedKind;
  Object? connectError;
  Object? librariesError;
  Object? selectError;

  @override
  Future<List<EmbyLibrary>> libraries(
    String id, {
    ScanCancellation? cancellation,
  }) async {
    if (librariesError case final error?) throw error;
    return remoteLibraries;
  }

  @override
  Future<MediaSource> selectLibraries(
    String id, {
    required bool all,
    required Iterable<String> selected,
    bool? metadata,
    bool? health,
    RemoteTraceSyncMode? trace,
  }) async {
    if (selectError case final error?) throw error;
    savedAll = all;
    savedSelected = selected.toSet();
    savedMetadata = metadata;
    savedHealth = health;
    savedTrace = trace;
    return source;
  }

  @override
  Future<MediaSource> connect(
    String server,
    String username,
    String password, {
    SourceOptions? options,
    MediaSourceKind kind = MediaSourceKind.emby,
  }) async {
    connectedServer = server;
    connectedUsername = username;
    connectedPassword = password;
    connectedOptions = options;
    connectedKind = kind;
    if (connectError case final error?) throw error;
    return source;
  }
}

MediaSource _source({
  List<String> selected = const [],
  bool metadata = true,
  bool health = true,
  RemoteTraceSyncMode trace = RemoteTraceSyncMode.bidirectional,
}) => MediaSource(
  id: 'emby-1',
  kind: MediaSourceKind.emby,
  name: 'Emby 媒体库',
  location: 'emby://192.168.1.20:8096/emby-1',
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
  options: SourceOptions(
    selectedEmbyLibraryIDs: selected,
    includeInMetadataFetch: metadata,
    includeInHealthCheck: health,
    remoteTraceSyncMode: trace,
  ),
);

Widget _host(Future<Object?> Function(BuildContext context) open) =>
    CupertinoApp(
      home: Builder(
        builder: (context) => CupertinoPageScaffold(
          child: Center(
            child: CupertinoButton(
              key: const ValueKey('open-sheet'),
              onPressed: () => unawaited(open(context)),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

void main() {
  late SourceRepository sources;
  late _FakeConnections connections;
  late MediaSource source;

  setUp(() {
    sources = memorySources();
    source = _source(selected: const ['movies']);
    connections = _FakeConnections(sources, source, const [
      EmbyLibrary(id: 'movies', name: '动画电影', collectionType: 'movies'),
      EmbyLibrary(id: 'shows', name: '国产剧', collectionType: 'tvshows'),
      EmbyLibrary(id: 'music', name: '音乐', collectionType: 'music'),
    ]);
  });

  tearDown(() async {
    connections.dispose();
    await sources.close();
  });

  testWidgets('iOS source settings sheet uses iOS styling and saves policy', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool? result;
    await tester.pumpWidget(
      _host((context) async {
        result = await showIosSourceSettingsSheet(
          context: context,
          source: source,
          repository: connections,
        );
        return result;
      }),
    );
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-settings-sheet')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('remote-libraries-list')), findsOneWidget);
    expect(find.text('同步全部媒体库'), findsOneWidget);
    expect(find.text('动画电影'), findsOneWidget);
    expect(find.text('国产剧'), findsOneWidget);
    expect(find.byKey(const ValueKey('remote-library-music')), findsNothing);
    expect(find.text('音乐'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('remote-library-movies')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('remote-library-shows')));
    await tester.pump();
    final metadataSwitch = find.descendant(
      of: find.byKey(const ValueKey('remote-policy-metadata')),
      matching: find.byType(CupertinoSwitch),
    );
    await tester.ensureVisible(metadataSwitch);
    await tester.tap(metadataSwitch);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('remote-trace-sync-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('remote-trace-sync-disabled')));
    await tester.pumpAndSettle();
    expect(find.text('数据不同步'), findsOneWidget);
    expect(find.text('保存并同步'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-source-settings-save')));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(
      find.byKey(const ValueKey('ios-source-settings-sheet')),
      findsNothing,
    );
    expect(connections.savedAll, isFalse);
    expect(connections.savedSelected, {'shows'});
    expect(connections.savedMetadata, isFalse);
    expect(connections.savedHealth, isTrue);
    expect(connections.savedTrace, RemoteTraceSyncMode.disabled);
  });

  testWidgets('iOS source settings keeps list on save failure and retries', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    connections.selectError = const SourceFailure('保存设置失败');
    bool? result = true;
    await tester.pumpWidget(
      _host((context) async {
        result = await showIosSourceSettingsSheet(
          context: context,
          source: source,
          repository: connections,
        );
        return result;
      }),
    );
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('remote-libraries-list')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ios-source-settings-save')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-settings-sheet')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('remote-libraries-list')), findsOneWidget);
    expect(find.byKey(const ValueKey('remote-libraries-error')), findsNothing);
    expect(
      find.byKey(const ValueKey('ios-source-settings-error')),
      findsOneWidget,
    );
    expect(find.text('保存设置失败'), findsOneWidget);

    connections.selectError = null;
    await tester.tap(find.byKey(const ValueKey('ios-source-settings-save')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-settings-sheet')),
      findsNothing,
    );
    expect(result, isFalse);
    expect(connections.savedSelected, {'movies'});
  });

  testWidgets('iOS source settings load failure stays separate from save', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    connections.librariesError = const SourceFailure('读取媒体库失败');
    await tester.pumpWidget(
      _host(
        (context) => showIosSourceSettingsSheet(
          context: context,
          source: source,
          repository: connections,
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('remote-libraries-error')),
      findsOneWidget,
    );
    expect(find.textContaining('读取媒体库失败'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('ios-source-settings-error')),
      findsNothing,
    );
  });

  testWidgets('iOS add server flow connects and starts source scan', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    MediaSource? added;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          embyConnectionProvider.overrideWithValue(connections),
          sourceScansProvider.overrideWith(RecordingSourceScans.new),
        ],
        child: _host((context) async {
          added = await showIosAddServerFlow(context);
          return added;
        }),
      ),
    );
    final scans = ProviderScope.containerOf(
      tester.element(find.byType(CupertinoApp)),
    ).read(sourceScansProvider.notifier) as RecordingSourceScans;
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-server-option-emby')));
    await tester.pumpAndSettle();
    Future<void> enter(String key, String text) async {
      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(EditableText),
        ),
        text,
      );
      await tester.pump();
    }

    await enter('emby-server', 'http://192.168.1.20:8096');
    await enter('emby-username', 'tester');
    await enter('emby-password', 'secret');
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-primary')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-primary')),
    );
    await tester.pumpAndSettle();
    expect(added, same(source));
    expect(scans.scanned, [source.id]);
  });

  testWidgets('iOS source settings scans only when scope changes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    bool? changed;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          embyConnectionProvider.overrideWithValue(connections),
          sourceScansProvider.overrideWith(RecordingSourceScans.new),
        ],
        child: _host((context) async {
          changed = await showIosSourceSettings(context, source);
          return changed;
        }),
      ),
    );
    final scans = ProviderScope.containerOf(
      tester.element(find.byType(CupertinoApp)),
    ).read(sourceScansProvider.notifier) as RecordingSourceScans;
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('remote-library-shows')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ios-source-settings-save')));
    await tester.pumpAndSettle();
    expect(changed, isTrue);
    expect(scans.scanned, [source.id]);

    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-source-settings-cancel')));
    await tester.pumpAndSettle();
    expect(changed, isNull);
    expect(scans.scanned, [source.id]);
  });

  testWidgets('iOS connection error explains local network permission', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    connections.connectError = const SourceFailure('无法连接服务器，请检查地址和网络后重试。');
    await tester.pumpWidget(
      _host(
        (context) =>
            showIosConnectionSheet(context: context, repository: connections),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    Future<void> enter(String key, String text) async {
      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(EditableText),
        ),
        text,
      );
      await tester.pump();
    }

    await enter('emby-server', 'http://192.168.1.20:8096');
    await enter('emby-username', 'tester');
    await enter('emby-password', 'secret');
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-primary')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-primary')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-connection-sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-source-connection-error')),
      findsOneWidget,
    );
    expect(find.textContaining('隐私与安全性'), findsOneWidget);
    expect(find.textContaining('本地网络'), findsOneWidget);
  });

  testWidgets('iOS connection sheet validates and connects in two steps', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    MediaSource? result;
    await tester.pumpWidget(
      _host((context) async {
        result = await showIosConnectionSheet(
          context: context,
          repository: connections,
        );
        return result;
      }),
    );
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-connection-sheet')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('remote-source-connect-step')),
      findsOneWidget,
    );
    expect(find.text('下一步'), findsOneWidget);

    Future<void> enter(String key, String text) async {
      await tester.enterText(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(EditableText),
        ),
        text,
      );
      await tester.pump();
    }

    await enter('emby-server', 'http://192.168.1.20:8096');
    await enter('emby-username', 'tester');
    await enter('emby-password', 'secret');
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-primary')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('remote-source-settings-step')),
      findsOneWidget,
    );
    expect(find.text('参与元数据拉取'), findsOneWidget);
    expect(find.text('上一步'), findsOneWidget);

    final healthSwitch = find.descendant(
      of: find.byKey(const ValueKey('remote-policy-health')),
      matching: find.byType(CupertinoSwitch),
    );
    await tester.ensureVisible(healthSwitch);
    await tester.tap(healthSwitch);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('remote-trace-sync-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('remote-trace-sync-disabled')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-primary')),
    );
    await tester.pumpAndSettle();
    expect(result, same(source));
    expect(
      find.byKey(const ValueKey('ios-source-connection-sheet')),
      findsNothing,
    );
    expect(connections.connectedServer, 'http://192.168.1.20:8096');
    expect(connections.connectedUsername, 'tester');
    expect(connections.connectedPassword, 'secret');
    expect(connections.connectedKind, MediaSourceKind.emby);
    expect(connections.connectedOptions?.includeInMetadataFetch, isTrue);
    expect(connections.connectedOptions?.includeInHealthCheck, isFalse);
    expect(
      connections.connectedOptions?.remoteTraceSyncMode,
      RemoteTraceSyncMode.disabled,
    );
  });

  testWidgets('iOS connection sheet validates before advancing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _host(
        (context) =>
            showIosConnectionSheet(context: context, repository: connections),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-sheet')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-primary')),
    );
    await tester.pump();
    expect(
      find.byKey(const ValueKey('ios-source-connection-error')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('remote-source-connect-step')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('ios-source-connection-secondary')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ios-source-connection-sheet')),
      findsNothing,
    );
  });
}
