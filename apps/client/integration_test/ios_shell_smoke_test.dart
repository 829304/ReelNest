import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Brightness, Theme;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reelnest/app/bootstrap.dart' as app;
import 'package:reelnest/shell/ios_shell.dart';

/// iPhone portrait smoke test for the P2 iOS shell. Runs the real app entry
/// point on the simulator. Screenshot checkpoints pause briefly so a host
/// script can capture `xcrun simctl io booted screenshot` frames.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('iOS P2 shell smoke', (tester) async {
    await app.bootstrap(const []);
    await tester.pump();
    Future<void> waitFor(
      String stage,
      bool Function() ready, {
      int attempts = 200,
    }) async {
      for (var i = 0; i < attempts; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        if (ready()) return;
      }
      fail('Timed out at $stage');
    }

    Future<void> shot(String name) async {
      // ignore: avoid_print
      print('IOS_SHOT:$name');
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      await tester.pump();
    }

    Future<void> settle([int ms = 350]) async {
      await tester.pump();
      await Future<void>.delayed(Duration(milliseconds: ms));
      await tester.pump();
    }

    Future<void> tapKey(String key, {String? stage}) async {
      final finder = find.byKey(ValueKey(key));
      await waitFor(stage ?? key, () => finder.evaluate().isNotEmpty);
      await tester.tap(finder);
      await settle();
    }

    await waitFor(
      'iOS shell',
      () => find.byType(IosShell).evaluate().isNotEmpty,
    );
    expect(find.text('首页'), findsWidgets);
    expect(find.byKey(const ValueKey('ios-tab-library')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-tab-recent')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-tab-search')), findsOneWidget);
    expect(find.byKey(const ValueKey('ios-tab-settings')), findsOneWidget);
    expect(find.text('最近'), findsWidgets);
    expect(find.text('我的'), findsWidgets);
    expect(find.text('音乐'), findsNothing);
    expect(find.text('仪表盘'), findsNothing);

    // Some Sandbox databases may be from earlier runs (e.g. dark appearance).
    // Force system appearance first so the home checkpoint is deterministic.
    await tapKey('ios-tab-settings');
    await waitFor(
      'settings tab',
      () => find
          .byKey(const ValueKey('ios-appearance-system'))
          .evaluate()
          .isNotEmpty,
    );
    final playbackEntry = find.byKey(const ValueKey('ios-settings-playback'));
    await waitFor(
      'global playback settings entry',
      () => playbackEntry.evaluate().isNotEmpty,
    );
    await tester.ensureVisible(playbackEntry);
    await settle();
    await tester.tap(playbackEntry);
    await waitFor(
      'global playback settings',
      () => find
          .byKey(const ValueKey('ios-playback-end-action'))
          .evaluate()
          .isNotEmpty,
    );
    await settle(450);
    await shot('playback-settings-light');
    await tapKey('ios-playback-settings-back');
    final settingsScroll = find.descendant(
      of: find.byKey(const PageStorageKey<String>('ios-settings-scroll')),
      matching: find.byType(Scrollable),
    );
    await waitFor(
      'settings tab restored',
      () => settingsScroll.evaluate().isNotEmpty,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('ios-appearance-system')),
      -220,
      scrollable: settingsScroll.first,
    );
    await settle();
    await tapKey('ios-appearance-system');
    await tapKey('ios-tab-home');
    await waitFor('home tab', () => find.text('首页').evaluate().isNotEmpty);
    await shot('home');

    await tapKey('ios-tab-library');
    await waitFor(
      'library tab',
      () => find.byKey(const ValueKey('ios-add-server')).evaluate().isNotEmpty,
    );
    await shot('library-empty');

    await tapKey('ios-add-server');
    await waitFor(
      'add-server sheet',
      () => find
          .byKey(const ValueKey('ios-server-option-emby'))
          .evaluate()
          .isNotEmpty,
    );
    expect(
      find.byKey(const ValueKey('ios-server-option-jellyfin')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('ios-server-option-plex')),
      findsOneWidget,
    );
    await shot('add-server-sheet');

    await tapKey('ios-server-option-emby');
    await waitFor(
      'emby connection form',
      () => find
          .byKey(const ValueKey('ios-source-connection-sheet'))
          .evaluate()
          .isNotEmpty,
    );
    await shot('add-emby-form');
    // Close without connecting.
    final cancel = find.text('取消');
    if (cancel.evaluate().isNotEmpty) {
      await tester.tap(cancel.last);
      await settle(500);
    }

    await tapKey('ios-tab-search');
    await waitFor(
      'search tab',
      () =>
          find.byKey(const ValueKey('ios-search-field')).evaluate().isNotEmpty,
    );
    await shot('search-empty');

    await tapKey('ios-tab-recent');
    await waitFor(
      'recent tab',
      () => find.text('浏览记录与最近播放').evaluate().isNotEmpty,
    );
    await shot('recent-empty');

    await tapKey('ios-tab-settings');
    await waitFor(
      'settings tab again',
      () => find
          .byKey(const ValueKey('ios-appearance-dark'))
          .evaluate()
          .isNotEmpty,
    );
    await shot('settings-light');

    await tapKey('ios-appearance-dark');
    await waitFor(
      'dark theme',
      () =>
          Theme.of(
            tester.element(find.byKey(const ValueKey('ios-appearance-dark'))),
          ).brightness ==
          Brightness.dark,
    );
    await shot('settings-dark');

    await tapKey('ios-tab-home');
    await shot('home-dark');

    await tapKey('ios-tab-settings');
    await tapKey('ios-appearance-system');
    await shot('settings-system-restored');
    expect(find.text('跟随系统浅色或深色外观'), findsOneWidget);
  });
}
