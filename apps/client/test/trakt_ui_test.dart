import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/trakt/application/trakt_providers.dart';
import 'package:reelnest/features/trakt/presentation/trakt_conflicts_sheet.dart';
import 'package:reelnest/features/trakt/presentation/trakt_settings_panel.dart';
import 'package:reelnest/platform/external_links.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

final _activate = Uri.https('auth.trakt.tv', '/activate');

void main() {
  testWidgets('Trakt 使用用户的 Client ID，保存新 ID 后可连接', (tester) async {
    final controller = _Trakt(
      initial: const TraktState(clientId: 'stored', configured: true),
    );
    await _mount(tester, controller);
    final id = _action('client-id');
    expect(tester.widget<TextField>(id).controller!.text, 'stored');
    expect(_button(tester, 'client-id-save').onPressed, isNull);
    await tester.enterText(id, 'new-client');
    await tester.pumpAndSettle();
    expect(_button(tester, 'connect').onPressed, isNull);
    await _tap(tester, _action('client-id-save'));
    expect(controller.saved.single, 'new-client');
    expect(_button(tester, 'connect').onPressed, isNotNull);
    expect(find.text('Trakt Client ID 已保存。'), findsOneWidget);
  });

  testWidgets('设备码授权打开浏览器，可取消、重新连接、导入和断开', (tester) async {
    final controller = _Trakt(
      initial: const TraktState(clientId: 'fixture', configured: true),
    );
    final urls = <Uri>[];
    await _mount(tester, controller, open: (url) async => urls.add(url));
    await _tap(tester, _action('connect'));
    expect(urls, [_activate]);
    expect(find.text('设备码 ABCD-1234'), findsOneWidget);
    expect(_button(tester, 'connect').onPressed, isNull);
    await _tap(tester, find.text('打开授权网页'));
    expect(urls, [_activate, _activate]);
    await _tap(tester, _action('cancel'));
    expect(controller.cancels, 1);
    expect(find.text('设备码 ABCD-1234'), findsNothing);
    expect(find.text('已取消授权。'), findsOneWidget);
    await _tap(tester, _action('connect'));
    controller.authorize();
    await tester.pumpAndSettle();
    expect(find.text('已连接'), findsOneWidget);
    await _tap(tester, find.text('已启用'));
    expect(_button(tester, 'import').onPressed, isNull);
    await _tap(tester, find.text('已关闭'));
    await _tap(tester, _action('import'));
    expect(controller.imports, 1);
    expect(find.text('导入完成，处理了 3 条状态。'), findsOneWidget);
    await _tap(tester, _action('disconnect'));
    expect(controller.disconnects, 1);
    expect(_action('import'), findsNothing);
    expect(_button(tester, 'connect').onPressed, isNotNull);
  });

  testWidgets('冲突显示本地与远端，支持三种处理并在错误后恢复操作', (tester) async {
    const first = TraktConflict(
      identity: (sourceId: 'source', localId: 'one'),
      title: '影片甲',
      field: TraktField.watched,
      localValue: true,
      remoteValue: false,
    );
    const second = TraktConflict(
      identity: (sourceId: 'source', localId: 'two'),
      title: '影片乙',
      field: TraktField.watchlist,
      localValue: false,
      remoteValue: true,
    );
    const third = TraktConflict(
      identity: (sourceId: 'source', localId: 'three'),
      title: '影片丙',
      field: TraktField.watched,
      localValue: false,
      remoteValue: true,
    );
    final conflicts = [first, second, third];
    final controller = _Trakt();
    final container = ProviderContainer(
      overrides: [
        traktProvider.overrideWith(() => controller),
        traktConflictsProvider.overrideWith((_) async => List.of(conflicts)),
      ],
    );
    addTearDown(container.dispose);
    controller.onResolve = (conflict, _) async {
      if (controller.resolutions.length == 1) {
        throw const SourceFailure('同步冲突已变化，请重试。');
      }
      conflicts.remove(conflict);
      container.invalidate(traktConflictsProvider);
    };
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: TraktConflictsSettingsRow()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 个待处理'), findsOneWidget);
    await _tap(tester, _action('conflicts-open'));
    final firstRow = find.byKey(ValueKey((first.identity, first.field)));
    expect(
      find.descendant(of: firstRow, matching: find.text('本地')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: firstRow, matching: find.text('未看')),
      findsOneWidget,
    );
    await _choose(tester, first, '采用远端');
    expect(find.text('同步冲突已变化，请重试。'), findsOneWidget);
    await _choose(tester, first, '采用远端');
    await _choose(tester, second, '保留本地');
    await _choose(tester, third, '忽略');
    expect(controller.resolutions, [
      (first, TraktResolution.useRemote),
      (first, TraktResolution.useRemote),
      (second, TraktResolution.keepLocal),
      (third, TraktResolution.ignore),
    ]);
    expect(find.text('没有待处理冲突'), findsOneWidget);
    await _tap(tester, find.text('完成'));
    expect(find.text('0 个待处理'), findsOneWidget);
    expect(_button(tester, 'conflicts-open').onPressed, isNull);
  });
}

Future<void> _mount(
  WidgetTester tester,
  _Trakt controller, {
  ExternalLinkOpener? open,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        traktProvider.overrideWith(() => controller),
        if (open != null) externalLinkOpenerProvider.overrideWithValue(open),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: TraktSettingsPanel()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _action(String name) => find.byKey(ValueKey('trakt-$name'));

SourceSheetButton _button(WidgetTester tester, String name) =>
    tester.widget<SourceSheetButton>(_action(name));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _choose(
  WidgetTester tester,
  TraktConflict conflict,
  String label,
) => _tap(
  tester,
  find.descendant(
    of: find.byKey(ValueKey((conflict.identity, conflict.field))),
    matching: find.text(label),
  ),
);

class _Trakt extends TraktController {
  _Trakt({this.initial = const TraktState()});
  final TraktState initial;
  final saved = <String>[];
  final resolutions = <(TraktConflict, TraktResolution)>[];
  Future<void> Function(TraktConflict, TraktResolution)? onResolve;
  Completer<void>? _authorization;
  int cancels = 0, disconnects = 0, imports = 0;

  @override
  Future<TraktState> build() async => initial;

  TraktState get _current => state.requireValue;

  @override
  Future<void> configure(String clientId) async {
    saved.add(clientId);
    state = AsyncData(TraktState(clientId: clientId, configured: true));
  }

  @override
  Future<void> connect() {
    final wait = _authorization = Completer<void>();
    state = AsyncData(
      TraktState(
        clientId: _current.clientId,
        configured: true,
        connecting: true,
        device: TraktDeviceCode(
          userCode: 'ABCD-1234',
          verificationUrl: _activate,
        ),
      ),
    );
    return wait.future;
  }

  @override
  void cancelConnect() {
    cancels++;
    state = AsyncData(
      TraktState(clientId: _current.clientId, configured: true),
    );
    _authorization?.complete();
  }

  void authorize() {
    state = AsyncData(
      TraktState(
        clientId: _current.clientId,
        configured: true,
        connected: true,
        enabled: true,
      ),
    );
    _authorization?.complete();
  }

  @override
  Future<void> disconnect() async {
    disconnects++;
    state = AsyncData(
      TraktState(clientId: _current.clientId, configured: true),
    );
  }

  @override
  Future<void> setEnabled(bool enabled) async {
    state = AsyncData(
      TraktState(
        clientId: _current.clientId,
        configured: true,
        connected: true,
        enabled: enabled,
      ),
    );
  }

  @override
  Future<int> importState() async {
    imports++;
    return 3;
  }

  @override
  Future<void> resolve(
    TraktConflict conflict,
    TraktResolution resolution,
  ) async {
    resolutions.add((conflict, resolution));
    await onResolve?.call(conflict, resolution);
  }
}
