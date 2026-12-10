import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/music/application/music_output_settings_provider.dart';
import 'package:reelnest/features/music/domain/music_output_settings.dart';
import 'package:reelnest/features/settings/presentation/music_output_settings_panel.dart';

void main() {
  testWidgets('响度、淡入步进和五段 EQ 预设通过原有控件保存', (tester) async {
    final controller = _Settings();
    await _mount(tester, controller);
    expect(find.text('单曲均衡'), findsOneWidget);
    expect(_control('fade-duration'), findsNothing);
    expect(_control('equalizer-preset'), findsNothing);

    await _select(tester, 'normalization', '专辑均衡');
    expect(controller.saved.normalization, MusicLoudnessNormalization.album);
    await _select(tester, 'transition', '柔和淡入');
    expect(controller.saved.transition, MusicTransitionMode.softFade);
    expect(find.text('0.8 秒'), findsOneWidget);
    final slider = tester.widget<Slider>(_control('fade-duration'));
    expect((slider.min, slider.max, slider.divisions), (.3, 2.0, 17));
    // Keyboard arrows commit just like slider release.
    await tester.ensureVisible(_control('fade-duration'));
    await tester.tap(_control('fade-duration'));
    await tester.pumpAndSettle();
    final before = controller.saved.fadeDuration;
    expect(slider.focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(controller.saved.fadeDuration, closeTo(before + .1, .001));
    expect(
      find.text('${controller.saved.fadeDuration.toStringAsFixed(1)} 秒'),
      findsOneWidget,
    );

    await _tap(tester, _control('equalizer-toggle'));
    expect(controller.saved.equalizerEnabled, isTrue);
    await _tap(tester, _control('equalizer-preset'));
    for (final preset in MusicEqualizerPreset.values) {
      expect(find.text(preset.displayName), findsWidgets);
    }
    await _tap(tester, find.text('人声'));
    expect(controller.saved.equalizerPreset, MusicEqualizerPreset.vocal);
    await _tap(tester, _control('equalizer-toggle'));
    expect(controller.saved.equalizerPreset, MusicEqualizerPreset.vocal);
    expect(_control('equalizer-preset'), findsNothing);
  });

  testWidgets('写入失败保留旧值，重试提交原选项', (tester) async {
    final controller = _Settings()..failNext = true;
    await _mount(tester, controller);
    await _select(tester, 'transition', '柔和淡入');
    expect(find.text('即时衔接'), findsOneWidget);
    expect(find.text('音乐播放设置保存失败。'), findsOneWidget);
    expect(_control('fade-duration'), findsNothing);
    await _tap(tester, find.text('重试'));
    expect(_control('fade-duration'), findsOneWidget);
    expect(controller.saved.transition, MusicTransitionMode.softFade);
  });

  testWidgets('暗色紧凑窗口在 200% 字号下可以访问淡入与 EQ', (tester) async {
    await tester.binding.setSurfaceSize(const Size(544, 360));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _mount(
      tester,
      _Settings(
        const MusicOutputSettings(
          transition: MusicTransitionMode.softFade,
          equalizerEnabled: true,
        ),
      ),
      scale: 2,
    );
    await tester.ensureVisible(_control('fade-duration'));
    await tester.pumpAndSettle();
    expect(_control('fade-duration').hitTestable(), findsOneWidget);
    await _tap(tester, _control('equalizer-preset'));
    expect(find.text('爵士'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Finder _control(String name) => find.byKey(ValueKey('music-$name'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, String name, String option) async {
  await _tap(tester, _control(name));
  await _tap(tester, find.text(option).last);
}

Future<void> _mount(
  WidgetTester tester,
  _Settings controller, {
  double scale = 1,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [musicOutputSettingsProvider.overrideWith(() => controller)],
      child: MaterialApp(
        theme: scale > 1 ? ThemeData.dark() : ThemeData.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(20),
            child: MusicOutputSettingsPanel(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Settings extends MusicOutputSettingsController {
  _Settings([this.saved = const MusicOutputSettings()]);

  MusicOutputSettings saved;
  bool failNext = false;

  @override
  Future<MusicOutputSettings> build() async => saved;

  @override
  Future<void> updateSettings({
    MusicLoudnessNormalization? normalization,
    MusicTransitionMode? transition,
    double? fadeDuration,
    bool? equalizerEnabled,
    MusicEqualizerPreset? equalizerPreset,
  }) async {
    if (failNext) {
      failNext = false;
      throw StateError('fixture write failure');
    }
    saved = saved.copyWith(
      normalization: normalization,
      transition: transition,
      fadeDuration: fadeDuration,
      equalizerEnabled: equalizerEnabled,
      equalizerPreset: equalizerPreset,
    );
    state = AsyncData(saved);
  }
}
