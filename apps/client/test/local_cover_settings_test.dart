import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/settings/application/local_cover_settings_provider.dart';
import 'package:reelnest/features/settings/presentation/local_cover_settings.dart';
import 'package:reelnest/ui/theme/app_theme.dart';
import 'package:reelnest/ui/widgets/app_menu_control.dart';

void main() {
  Widget app(
    _FakeLocalCoverSettingsController controller, {
    double width = 800,
  }) {
    return ProviderScope(
      overrides: [localCoverSettingsProvider.overrideWith(() => controller)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SizedBox(
              width: width,
              child: const LocalCoverSettingsPanel(),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('matches original cover modes without Photos library entry', (
    tester,
  ) async {
    final controller = _FakeLocalCoverSettingsController(
      const LocalCoverSettings(
        mode: LocalCoverMode.videoFrame,
        avoidBlackFrames: true,
        capturePercent: 10,
        concurrency: 2,
      ),
    );
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();

    expect(find.text('封面与截图'), findsOneWidget);
    expect(find.text('系统照片图库'), findsNothing);
    expect(find.text('截取视频帧'), findsOneWidget);
    expect(find.text('绘制默认封面'), findsOneWidget);
    expect(find.text('不生成'), findsOneWidget);
    expect(find.text('从视频中截取一帧，并保留原始画面比例。'), findsOneWidget);
    expect(find.text('10%'), findsOneWidget);
    expect(find.text('2 个任务'), findsOneWidget);

    await tester.tap(find.text('绘制默认封面'));
    await tester.pumpAndSettle();
    expect(controller.modes, [LocalCoverMode.generatedDefault]);
    expect(find.text('使用统一风格的默认封面，不展示视频画面。'), findsOneWidget);
    expect(
      tester
          .widget<Slider>(
            find.byKey(const ValueKey('local-cover-capture-percent')),
          )
          .onChanged,
      isNull,
    );
    expect(
      tester
          .widget<AppMenuControl<int>>(
            find.byKey(const ValueKey('local-cover-concurrency')),
          )
          .enabled,
      isTrue,
    );

    await tester.tap(find.text('不生成'));
    await tester.pumpAndSettle();
    expect(controller.modes, [
      LocalCoverMode.generatedDefault,
      LocalCoverMode.none,
    ]);
    expect(
      tester
          .widget<AppMenuControl<int>>(
            find.byKey(const ValueKey('local-cover-concurrency')),
          )
          .enabled,
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('saves black-frame, stepped position and concurrency controls', (
    tester,
  ) async {
    final controller = _FakeLocalCoverSettingsController(
      const LocalCoverSettings(
        mode: LocalCoverMode.videoFrame,
        avoidBlackFrames: true,
        capturePercent: 10,
        concurrency: 2,
      ),
    );
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('local-cover-avoid-black-frames')),
    );
    await tester.pumpAndSettle();
    expect(controller.avoidBlackFrames, [false]);

    final slider = tester.widget<Slider>(
      find.byKey(const ValueKey('local-cover-capture-percent')),
    );
    slider.onChanged!(24);
    await tester.pump();
    expect(find.text('25%'), findsOneWidget);
    slider.onChangeEnd!(24);
    await tester.pumpAndSettle();
    expect(controller.capturePercents, [25]);

    await tester.tap(find.byKey(const ValueKey('local-cover-concurrency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('4 个任务').last);
    await tester.pumpAndSettle();
    expect(controller.concurrencies, [4]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact enlarged-text layout uses bounded mode menu', (
    tester,
  ) async {
    final controller = _FakeLocalCoverSettingsController(
      const LocalCoverSettings(
        mode: LocalCoverMode.videoFrame,
        avoidBlackFrames: true,
        capturePercent: 10,
        concurrency: 2,
      ),
    );
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: app(controller, width: 360),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('local-cover-mode-menu')), findsOneWidget);
    expect(find.text('系统照片图库'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('saving and failure feedback keep a stable footer', (
    tester,
  ) async {
    final controller = _FakeLocalCoverSettingsController(
      const LocalCoverSettings(),
    )..pending = Completer<void>();
    await tester.pumpWidget(app(controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('绘制默认封面'));
    await tester.pump();
    expect(find.text('正在保存…'), findsOneWidget);
    final feedback = find.byKey(
      const ValueKey('local-cover-settings-feedback'),
    );
    final savingHeight = tester.getSize(feedback).height;

    controller.pending!.completeError(StateError('fixture failure'));
    await tester.pumpAndSettle();
    expect(find.text('缺失封面处理保存失败，请重试。'), findsOneWidget);
    expect(tester.getSize(feedback).height, savingHeight);
    expect(controller.modes, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

class _FakeLocalCoverSettingsController extends LocalCoverSettingsController {
  _FakeLocalCoverSettingsController(this.initial);

  final LocalCoverSettings initial;
  final modes = <LocalCoverMode>[];
  final avoidBlackFrames = <bool>[];
  final capturePercents = <int>[];
  final concurrencies = <int>[];
  Completer<void>? pending;

  @override
  Future<LocalCoverSettings> build() async => initial;

  LocalCoverSettings get current => state.requireValue;

  void replace({
    LocalCoverMode? mode,
    bool? avoidBlackFrames,
    int? capturePercent,
    int? concurrency,
  }) {
    final value = current;
    state = AsyncData(
      LocalCoverSettings(
        mode: mode ?? value.mode,
        avoidBlackFrames: avoidBlackFrames ?? value.avoidBlackFrames,
        capturePercent: capturePercent ?? value.capturePercent,
        concurrency: concurrency ?? value.concurrency,
      ),
    );
  }

  @override
  Future<void> setMode(LocalCoverMode mode) async {
    await pending?.future;
    modes.add(mode);
    replace(mode: mode);
  }

  @override
  Future<void> setAvoidBlackFrames(bool value) async {
    avoidBlackFrames.add(value);
    replace(avoidBlackFrames: value);
  }

  @override
  Future<void> setCapturePercent(int value) async {
    capturePercents.add(value);
    replace(capturePercent: value);
  }

  @override
  Future<void> setConcurrency(int value) async {
    concurrencies.add(value);
    replace(concurrency: value);
  }
}
