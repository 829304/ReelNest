import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/features/playback/application/online_subtitle_providers.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/playback_marker.dart';
import 'package:reelnest/features/playback/domain/video_display_settings.dart';
import 'package:reelnest/features/playback/domain/video_equalizer_settings.dart';
import 'package:reelnest/features/playback/domain/video_screenshot.dart';
import 'package:reelnest/features/playback/domain/video_queue.dart';
import 'package:reelnest/features/playback/domain/video_subtitle_settings.dart';
import 'package:reelnest/features/settings/presentation/ios/ios_playback_settings_page.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';

import 'support/fake_online_subtitle_settings.dart';
import 'support/test_database.dart';

void main() {
  late SourceRepository sources;
  late PlayerPreferencesRepository preferences;

  setUp(() {
    sources = memorySources();
    preferences = PlayerPreferencesRepository(sources.database);
  });

  tearDown(() async {
    await sources.close();
  });

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      if (done()) return;
    }
    fail('Playback settings did not settle');
  }

  Future<void> readPreferences(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> toggle(WidgetTester tester, String tileKey) async {
    final finder = find.descendant(
      of: find.byKey(ValueKey(tileKey)),
      matching: find.byType(CupertinoSwitch),
    );
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
    await tester.pumpAndSettle();
    await readPreferences(tester);
  }

  Future<void> choose(
    WidgetTester tester,
    String rowKey,
    String choiceKey,
  ) async {
    await tapKey(tester, rowKey);
    await tapKey(tester, choiceKey);
    await readPreferences(tester);
  }

  testWidgets(
    'iOS global playback settings persist defaults into preferences',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(sources),
            onlineSubtitleSettingsRepositoryProvider.overrideWithValue(
              FakeOnlineSubtitleSettingsRepository(preferences),
            ),
          ],
          child: const CupertinoApp(home: IosPlaybackSettingsPage()),
        ),
      );
      await waitFor(
        tester,
        () => find
            .byKey(const ValueKey('ios-playback-end-action'))
            .evaluate()
            .isNotEmpty,
      );
      expect(find.text('播放设置'), findsOneWidget);
      expect(find.text('自动下一集'), findsOneWidget);
      expect(find.text('90%'), findsOneWidget);
      expect(find.text('1.0x'), findsOneWidget);
      expect(find.text('显示按钮'), findsOneWidget);
      expect(find.text('白色'), findsOneWidget);
      expect(find.text('简体中文'), findsOneWidget);

      await choose(
        tester,
        'ios-playback-end-action',
        'ios-playback-choice-end-action-holdLastFrame',
      );
      expect(find.text('停在结尾'), findsOneWidget);
      await toggle(tester, 'ios-playback-auto-mark-watched');
      await choose(
        tester,
        'ios-playback-watched-threshold',
        'ios-playback-choice-watched-threshold-80',
      );
      expect(find.text('80%'), findsOneWidget);
      await choose(
        tester,
        'ios-playback-skip-seconds',
        'ios-playback-choice-skip-seconds-15',
      );
      expect(find.text('15秒'), findsOneWidget);
      await choose(
        tester,
        'ios-playback-rewind-seconds',
        'ios-playback-choice-rewind-seconds-0',
      );
      expect(find.text('关闭'), findsOneWidget);
      await toggle(tester, 'ios-playback-show-remaining');
      await toggle(tester, 'ios-playback-launch-volume');
      await tapKey(tester, 'ios-playback-launch-volume-plus');
      await readPreferences(tester);
      expect(find.text('85%'), findsOneWidget);
      await toggle(tester, 'ios-playback-remember-position');
      await choose(
        tester,
        'ios-playback-default-rate',
        'ios-playback-choice-default-rate-1.25',
      );
      expect(find.text('1.25x'), findsOneWidget);
      await toggle(tester, 'ios-playback-remember-rate');
      await toggle(tester, 'ios-playback-loop-current');
      await choose(
        tester,
        'ios-playback-marker-skip',
        'ios-playback-choice-marker-skip-automatic',
      );
      expect(find.text('自动跳过'), findsOneWidget);
      await toggle(tester, 'ios-playback-pitch-correction');
      await choose(
        tester,
        'ios-playback-subtitle-color',
        'ios-playback-choice-subtitle-color-yellow',
      );
      expect(find.text('黄色'), findsOneWidget);
      await toggle(tester, 'ios-playback-subtitle-bold');
      await tapKey(tester, 'ios-playback-subtitle-border-plus');
      await tapKey(tester, 'ios-playback-subtitle-border-plus');
      await readPreferences(tester);
      expect(find.text('4.0'), findsOneWidget);
      await tapKey(tester, 'ios-playback-subtitle-background-plus');
      await readPreferences(tester);
      expect(find.text('5%'), findsOneWidget);
      await choose(
        tester,
        'ios-playback-subtitle-language',
        'ios-playback-choice-subtitle-language-en',
      );
      expect(find.text('English'), findsOneWidget);

      final options = await tester.runAsync(() => preferences.options);
      expect(options!.defaultRate, 1.25);
      expect(options.autoMarkWatched, isFalse);
      expect(options.watchedThreshold, .8);
      expect(options.skipSeconds, 15);
      expect(options.rewindSeconds, 0);
      expect(options.showRemainingTime, isTrue);
      expect(options.useLaunchVolume, isTrue);
      expect(options.launchVolume, 85);
      expect(options.rememberPosition, isFalse);
      expect(options.rememberRate, isFalse);
      expect(options.pitchCorrection, isFalse);
      expect(
        await tester.runAsync(() => preferences.endAction),
        VideoEndAction.holdLastFrame,
      );
      expect(
        await tester.runAsync(() => preferences.markerSkipBehavior),
        VideoMarkerSkipBehavior.automatic,
      );
      expect(await tester.runAsync(() => preferences.loopCurrentItem), isTrue);
      final style = await tester.runAsync(() => preferences.subtitleStyle);
      expect(style!.colorPreset, VideoSubtitleColorPreset.yellow);
      expect(style.bold, isTrue);
      expect(style.borderSize, 4);
      expect(style.backgroundOpacity, .05);
      expect(await tester.runAsync(() => preferences.subtitleLanguage), 'en');
    },
  );

  testWidgets('iOS playback settings selects a subtitle font family', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const channel = MethodChannel('reelnest/subtitle_fonts');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'families') {
            return ['PingFang SC', 'Avenir Next'];
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          onlineSubtitleSettingsRepositoryProvider.overrideWithValue(
            FakeOnlineSubtitleSettingsRepository(preferences),
          ),
        ],
        child: const CupertinoApp(home: IosPlaybackSettingsPage()),
      ),
    );
    await waitFor(
      tester,
      () => find
          .byKey(const ValueKey('ios-playback-subtitle-font'))
          .evaluate()
          .isNotEmpty,
    );
    await tester.pumpAndSettle();
    expect(find.text('系统默认'), findsOneWidget);
    await choose(
      tester,
      'ios-playback-subtitle-font',
      'ios-playback-choice-subtitle-font-PingFang SC',
    );
    expect(find.text('PingFang SC'), findsOneWidget);
    final style = await tester.runAsync(() => preferences.subtitleStyle);
    expect(style?.fontName, 'PingFang SC');

    await choose(
      tester,
      'ios-playback-subtitle-font',
      'ios-playback-choice-subtitle-font-',
    );
    expect(find.text('系统默认'), findsOneWidget);
    final cleared = await tester.runAsync(() => preferences.subtitleStyle);
    expect(cleared?.fontName, isNull);
  });

  testWidgets('iOS playback settings saves and clears online subtitle key', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final online = FakeOnlineSubtitleSettingsRepository(preferences);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(sources),
          onlineSubtitleSettingsRepositoryProvider.overrideWithValue(online),
        ],
        child: const CupertinoApp(home: IosPlaybackSettingsPage()),
      ),
    );
    await waitFor(
      tester,
      () => find
          .byKey(const ValueKey('ios-playback-end-action'))
          .evaluate()
          .isNotEmpty,
    );
    final row = find.byKey(const ValueKey('ios-playback-online-subtitle-key'));
    final scroll = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(row, 320, scrollable: scroll.first);
    await tester.pump();
    expect(find.text('未配置'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('ios-online-key-input')),
      'online-key-123',
    );
    await tester.tap(find.byKey(const ValueKey('ios-online-key-save')));
    await tester.pumpAndSettle();
    await readPreferences(tester);
    expect(find.text('已配置'), findsOneWidget);
    expect((await tester.runAsync(online.read))!.apiKey, 'online-key-123');

    await tester.ensureVisible(row);
    await tester.pump();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ios-online-key-clear')));
    await tester.pumpAndSettle();
    await readPreferences(tester);
    expect(find.text('未配置'), findsOneWidget);
    expect((await tester.runAsync(online.read))!.apiKey, isEmpty);
  });

  testWidgets(
    'iOS playback settings persist display, timing, equalizer and screenshot defaults',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sourceRepositoryProvider.overrideWithValue(sources),
            onlineSubtitleSettingsRepositoryProvider.overrideWithValue(
              FakeOnlineSubtitleSettingsRepository(preferences),
            ),
          ],
          child: const CupertinoApp(home: IosPlaybackSettingsPage()),
        ),
      );
      await waitFor(
        tester,
        () => find
            .byKey(const ValueKey('ios-playback-end-action'))
            .evaluate()
            .isNotEmpty,
      );
      final scrollable = find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first;

      Future<void> revealAndTap(String key) async {
        final finder = find.byKey(ValueKey(key));
        await tester.scrollUntilVisible(finder, 180, scrollable: scrollable);
        await tester.pump();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> pick(String rowKey, String choiceKey) async {
        await revealAndTap(rowKey);
        final choice = find.byKey(ValueKey(choiceKey));
        if (choice.evaluate().isNotEmpty) {
          await tester.ensureVisible(choice);
          await tester.pump();
        }
        await tester.tap(choice);
        await tester.pumpAndSettle();
        await readPreferences(tester);
      }

      await revealAndTap('ios-playback-audio-delay-plus');
      await revealAndTap('ios-playback-audio-delay-plus');
      await revealAndTap('ios-playback-subtitle-delay-minus');
      await revealAndTap('ios-playback-subtitle-scale-plus');
      await readPreferences(tester);
      await revealAndTap('ios-playback-subtitle-position-minus');

      await pick(
        'ios-playback-display-aspect',
        'ios-playback-choice-display-aspect-sixteenByNine',
      );
      await pick(
        'ios-playback-display-crop',
        'ios-playback-choice-display-crop-fill',
      );
      await pick(
        'ios-playback-display-deinterlace',
        'ios-playback-choice-display-deinterlace-auto',
      );
      await pick(
        'ios-playback-display-rotation',
        'ios-playback-choice-display-rotation-rotate180',
      );
      await pick(
        'ios-playback-display-flip',
        'ios-playback-choice-display-flip-horizontal',
      );

      final equalizerSwitch = find.descendant(
        of: find.byKey(const ValueKey('ios-playback-equalizer-enabled')),
        matching: find.byType(CupertinoSwitch),
      );
      await tester.scrollUntilVisible(
        equalizerSwitch,
        180,
        scrollable: scrollable,
      );
      await tester.pump();
      await tester.tap(equalizerSwitch);
      await tester.pumpAndSettle();
      await readPreferences(tester);
      await pick(
        'ios-playback-equalizer-preset',
        'ios-playback-choice-equalizer-preset-rock',
      );
      await pick(
        'ios-playback-screenshot-mode',
        'ios-playback-choice-screenshot-mode-window',
      );

      final timing = await tester.runAsync(() => preferences.timing);
      expect(timing!.audioDelay, .2);
      expect(timing.subtitleDelay, -.1);
      expect(timing.subtitleScale, 1.05);
      expect(timing.subtitlePosition, 95);
      final display = await tester.runAsync(() => preferences.displaySettings);
      expect(display!.aspectOverride, VideoAspectOverride.sixteenByNine);
      expect(display.cropMode, VideoCropMode.fill);
      expect(display.deinterlaceMode, VideoDeinterlaceMode.auto);
      expect(display.rotationMode, VideoRotationMode.rotate180);
      expect(display.flipMode, VideoFlipMode.horizontal);
      final equalizer = await tester.runAsync(
        () => preferences.equalizerSettings,
      );
      expect(equalizer!.enabled, isTrue);
      expect(equalizer.preset, VideoEqualizerPreset.rock);
      expect(
        await tester.runAsync(() => preferences.screenshotMode),
        VideoScreenshotMode.window,
      );
    },
  );
}
