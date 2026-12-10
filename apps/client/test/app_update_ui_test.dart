import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/updates/application/update_provider.dart';
import 'package:reelnest/features/updates/presentation/about_settings.dart';
import 'package:reelnest/features/updates/presentation/app_update_presenter.dart';
import 'package:reelnest/platform/external_links.dart';

const _prompt = ValueKey('app-update-prompt');
const _check = ValueKey('app-update-check');
const _restore = ValueKey('app-update-restore');
final _page = Uri.https('github.com', '/829304/ReelNest/releases/tag/v0.2.0');
final _asset = Uri.https(
  'github.com',
  '/829304/ReelNest/releases/download/v0.2.0/ReelNest-Windows.zip',
);

AppRelease _release({bool hasAsset = true}) => AppRelease(
  tag: 'v0.2.0',
  version: '0.2.0',
  title: '桌面更新',
  notes: '## 修复\n- 改善目录选择\n1. 恢复搜索焦点',
  pageUrl: _page,
  publishedAt: DateTime.utc(2026, 12, 7, 12),
  download: hasAsset
      ? AppUpdateAsset(
          name: 'ReelNest-Windows.zip',
          size: 24000000,
          url: _asset,
        )
      : null,
);

void main() {
  testWidgets('关于页显示构建版本，项目和问题链接交给浏览器', (tester) async {
    final controller = _Updates();
    final opened = <Uri>[];
    await _mount(tester, controller, open: (uri) async => opened.add(uri));
    expect(controller.checks, isEmpty);
    expect(find.text('当前版本 0.1.0+1'), findsOneWidget);
    await _tap(tester, find.text('查看关于…'));
    expect(find.text('关于 ReelNest'), findsOneWidget);
    expect(find.text('0.1.0+1'), findsOneWidget);
    await _tap(tester, find.text('GitHub 项目'));
    await _tap(tester, find.text('提交问题'));
    expect(opened, [reelNestProjectUrl, reelNestIssuesUrl]);
    await _tap(tester, find.text('关闭'));
    await _tap(tester, find.byKey(_check));
    expect(controller.checks, [true]);
    expect(find.text('已是最新版本。'), findsOneWidget);
    controller.result = UpdateCheckResult.unpublished;
    await _tap(tester, find.byKey(_check));
    expect(find.text('项目尚未发布可用版本。'), findsOneWidget);
  });

  testWidgets('启动只自动检查一次，等待引导完成再提示，支持跳过和恢复', (tester) async {
    final controller = _Updates()
      ..candidate = _release()
      ..result = UpdateCheckResult.available;
    final ready = ValueNotifier(false);
    addTearDown(ready.dispose);
    final opened = <Uri>[];
    await _mount(
      tester,
      controller,
      auto: true,
      ready: ready,
      open: (uri) async => opened.add(uri),
    );
    expect(controller.checks, [false]);
    expect(find.byKey(_prompt), findsNothing);
    ready.value = true;
    await tester.pumpAndSettle();
    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('0.1.0+1'), findsOneWidget);
    expect(find.text('0.2.0'), findsOneWidget);
    expect(find.text('发布日期'), findsOneWidget);
    expect(find.text('ReelNest-Windows.zip · 24 MB'), findsOneWidget);
    expect(find.text('修复'), findsOneWidget);
    expect(find.text('改善目录选择'), findsOneWidget);
    expect(find.text('恢复搜索焦点'), findsOneWidget);
    await _tap(tester, find.text('跳过此版'));
    expect(controller.skips, ['v0.2.0']);
    expect(find.byKey(_prompt), findsNothing);
    await _tap(tester, find.byKey(_restore));
    expect(controller.restores, 1);
    expect(find.byKey(_restore), findsNothing);
    await _tap(tester, find.byKey(_check));
    expect(controller.checks, [false, true]);
    await _tap(tester, find.text('下载更新'));
    expect(opened, [_asset]);
    expect(find.byKey(_prompt), findsNothing);
  });

  testWidgets('无平台安装包时显示 Release，浏览器失败保留弹窗', (tester) async {
    await tester.binding.setSurfaceSize(const Size(544, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = _Updates()
      ..candidate = _release(hasAsset: false)
      ..result = UpdateCheckResult.available;
    final attempts = <Uri>[];
    await _mount(
      tester,
      controller,
      showSettings: false,
      zoom: 2,
      open: (uri) async {
        attempts.add(uri);
        if (attempts.length == 1) throw StateError('browser fixture');
      },
    );
    expect(controller.checks, isEmpty);
    await controller.check();
    await tester.pumpAndSettle();
    expect(find.text('下载更新'), findsNothing);
    await _tap(tester, find.text('打开 Release'));
    expect(find.text('无法打开浏览器，请重试。'), findsOneWidget);
    expect(find.byKey(_prompt), findsOneWidget);
    await _tap(tester, find.text('打开 Release'));
    expect(attempts, [_page, _page]);
    expect(find.byKey(_prompt), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自动检查失败静默，手动检查失败可在设置中看到', (tester) async {
    final controller = _Updates()..failure = const SourceFailure('发布服务暂不可用。');
    await _mount(tester, controller, auto: true);
    expect(controller.checks, [false]);
    expect(find.text('发布服务暂不可用。'), findsNothing);
    await _tap(tester, find.byKey(_check));
    expect(controller.checks, [false, true]);
    expect(find.text('发布服务暂不可用。'), findsOneWidget);
  });
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _mount(
  WidgetTester tester,
  _Updates controller, {
  bool auto = false,
  ValueNotifier<bool>? ready,
  ExternalLinkOpener? open,
  bool showSettings = true,
  double zoom = 1,
}) async {
  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appVersionProvider.overrideWith(
          (_) async => AppVersion.parse('0.1.0+1')!,
        ),
        appUpdateProvider.overrideWith(() => controller),
        externalLinkOpenerProvider.overrideWithValue(open ?? (_) async {}),
      ],
      child: MaterialApp(
        navigatorKey: navigator,
        builder: (context, child) {
          Widget presenter(bool available) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(zoom)),
            child: AppUpdatePresenter(
              navigatorKey: navigator,
              checkOnStartup: auto,
              readyToPresent: available,
              child: child!,
            ),
          );
          final readiness = ready;
          return readiness == null
              ? presenter(true)
              : ValueListenableBuilder<bool>(
                  valueListenable: readiness,
                  builder: (_, available, _) => presenter(available),
                );
        },
        home: Scaffold(
          body: showSettings
              ? const SingleChildScrollView(child: AboutSettingsPanel())
              : const Text('首页'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Updates extends AppUpdateController {
  final checks = <bool>[];
  final skips = <String>[];
  int restores = 0;
  AppRelease? candidate;
  SourceFailure? failure;
  UpdateCheckResult result = UpdateCheckResult.current;

  @override
  Future<AppUpdateState> build() async => const AppUpdateState();

  @override
  Future<UpdateCheckResult> check({bool manual = true}) async {
    await future;
    checks.add(manual);
    if (failure case final error?) throw error;
    if (result == UpdateCheckResult.available) {
      state = AsyncData(
        AppUpdateState(
          release: candidate,
          skippedTag: state.requireValue.skippedTag,
        ),
      );
    }
    return result;
  }

  @override
  Future<void> skip(String tag) async {
    skips.add(tag);
    state = AsyncData(AppUpdateState(skippedTag: tag));
  }

  @override
  Future<void> restoreReminder() async {
    restores++;
    state = const AsyncData(AppUpdateState());
  }

  @override
  void dismiss(String tag) {
    final current = state.requireValue;
    if (current.release?.tag == tag) {
      state = AsyncData(AppUpdateState(skippedTag: current.skippedTag));
    }
  }
}
