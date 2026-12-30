import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/playback_marker.dart';
import 'package:reelnest/features/playback/domain/playback_options.dart';
import 'package:reelnest/features/playback/domain/video_display_settings.dart';
import 'package:reelnest/features/playback/domain/video_equalizer_settings.dart';
import 'package:reelnest/features/playback/domain/video_screenshot.dart';
import 'package:reelnest/features/playback/domain/video_queue.dart';
import 'package:reelnest/features/playback/domain/video_subtitle_settings.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/player/video_display_settings_engine.dart';
import 'package:reelnest/player/video_equalizer_engine.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';

import 'support/fake_video_engine.dart';
import 'support/test_database.dart';

class _ScopedVideoEngine extends FakeVideoEngine
    implements VideoDisplayEngine, VideoEqualizerEngine {
  @override
  VideoDisplaySettings displaySettings = const VideoDisplaySettings();
  @override
  VideoEqualizerSettings equalizerSettings = const VideoEqualizerSettings();

  @override
  Future<void> setEqualizerSettings(VideoEqualizerSettings value) async {
    if (failControl) throw StateError('equalizer command failed');
    equalizerSettings = value;
  }

  @override
  Future<void> setDisplaySettings(VideoDisplaySettings value) async {
    if (failControl) throw StateError('display command failed');
    displaySettings = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory sandbox;
  late SourceRepository sources;
  late PlayerPreferencesRepository preferences;
  late MediaIdentity film;
  final engines = <_ScopedVideoEngine>[];

  PlaybackSession createSession({required bool persist}) {
    return PlaybackSession(
      sources: sources,
      records: PlaybackRepository(sources.database),
      checkpointInterval: const Duration(hours: 1),
      persistPlaybackAdjustments: persist,
      createEngine: () {
        final engine = _ScopedVideoEngine();
        engines.add(engine);
        return engine;
      },
    );
  }

  setUp(() async {
    engines.clear();
    sandbox = await Directory.systemTemp.createTemp('reelnest-ios-scope-');
    await File(p.join(sandbox.path, 'Film.mkv'))
        .writeAsString('fake engine fixture');
    sources = SourceRepository(
      database: memoryLibraryDatabase(),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      identityLookup: (_) async => 'ios-scope-volume',
    );
    final source = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Test',
      location: sandbox.path,
      minimumFileSize: 0,
    );
    await sources.scan(source.id);
    film = (sourceId: source.id, localId: 'Film.mkv');
    preferences = PlayerPreferencesRepository(sources.database);
  });

  tearDown(() async {
    await sources.close();
    expect(p.isWithin(Directory.systemTemp.path, sandbox.path), isTrue);
    await sandbox.delete(recursive: true);
  });

  test(
    'iOS session adjustments apply live without overwriting global defaults',
    () async {
      final session = createSession(persist: false);
      addTearDown(() async {
        if (!session.isClosed) await session.close(discardProgress: true);
        session.dispose();
      });
      await session.open(film);
      final engine = engines.single;

      await session.updateDisplaySettings(
        (current) => current.copyWith(
          aspectOverride: VideoAspectOverride.sixteenByNine,
          rotationMode: VideoRotationMode.clockwise90,
        ),
      );
      await session.subtitleDelay(.2);
      await session.subtitleScale(1.2);
      await session.subtitlePosition(90);
      await session.updateSubtitleStyle(
        (current) => current.copyWith(
          bold: true,
          colorPreset: VideoSubtitleColorPreset.yellow,
        ),
      );
      await session.audioDelay(.1);
      await session.volumeBoost(1.5);
      await session.setMarkerSkipBehavior(VideoMarkerSkipBehavior.automatic);
      await session.setLoopCurrentItem(true);
      await session.setEndAction(VideoEndAction.holdLastFrame);
      await session.updateEqualizerSettings(
        enabled: true,
        preset: VideoEqualizerPreset.rock,
      );
      await session.setScreenshotMode(VideoScreenshotMode.video);

      expect(
        engine.displaySettings.aspectOverride,
        VideoAspectOverride.sixteenByNine,
      );
      expect(engine.equalizerSettings.enabled, isTrue);
      expect(engine.equalizerSettings.preset, VideoEqualizerPreset.rock);
      expect(session.screenshotMode, VideoScreenshotMode.video);
      expect(
        engine.displaySettings.rotationMode,
        VideoRotationMode.clockwise90,
      );
      expect(engine.timing.audioDelay, .1);
      expect(engine.timing.subtitleDelay, .2);
      expect(engine.timing.subtitleScale, 1.2);
      expect(engine.timing.subtitlePosition, 90);
      expect(engine.subtitleStyle.bold, isTrue);
      expect(engine.subtitleStyle.colorPreset, VideoSubtitleColorPreset.yellow);
      expect(engine.tracks.volumeBoost, 1.5);
      expect(
        session.precision.value.skipBehavior,
        VideoMarkerSkipBehavior.automatic,
      );
      expect(session.precision.value.loop.loopCurrentItem, isTrue);
      expect(session.endAction, VideoEndAction.holdLastFrame);

      expect(await preferences.displaySettings, const VideoDisplaySettings());
      expect(await preferences.timing, const VideoTimingSettings());
      expect(await preferences.subtitleStyle, VideoSubtitleStyle.standard);
      expect(await preferences.number('videoVolumeBoost', 1), 1);
      expect(
        await preferences.markerSkipBehavior,
        VideoMarkerSkipBehavior.prompt,
      );
      expect(await preferences.loopCurrentItem, isFalse);
      expect(await preferences.endAction, VideoEndAction.nextEpisode);
      expect(
        await preferences.equalizerSettings,
        const VideoEqualizerSettings(),
      );
      expect(await preferences.screenshotMode, VideoScreenshotMode.subtitles);
    },
  );

  test(
    'global defaults load into new sessions and desktop persistence remains',
    () async {
      await preferences.rememberOptions(
        const PlaybackOptions(
          defaultRate: 1.25,
          pitchCorrection: false,
          rememberRate: false,
        ),
      );
      await preferences.rememberEndAction(VideoEndAction.holdLastFrame);
      await preferences.rememberMarkerSkipBehavior(VideoMarkerSkipBehavior.off);
      await preferences.rememberLoopCurrentItem(true);
      await preferences.rememberSubtitleStyle(
        const VideoSubtitleStyle(
          bold: true,
          colorPreset: VideoSubtitleColorPreset.yellow,
          borderSize: 4,
          backgroundOpacity: .2,
        ),
      );
      await preferences.rememberSubtitleLanguage('en');
      await preferences.rememberDisplaySettings(
        const VideoDisplaySettings(
          aspectOverride: VideoAspectOverride.sixteenByNine,
        ),
      );
      await preferences.rememberNumber('videoDefaultSubtitleScale', 1.2);
      await preferences.rememberNumber('videoDefaultSubtitlePosition', 90);
      await preferences.rememberEqualizerSettings(
        const VideoEqualizerSettings(
          enabled: true,
          preset: VideoEqualizerPreset.vocal,
        ),
      );
      await preferences.rememberScreenshotMode(VideoScreenshotMode.window);

      final session = createSession(persist: false);
      var sessionDisposed = false;
      addTearDown(() async {
        if (sessionDisposed) return;
        if (!session.isClosed) await session.close(discardProgress: true);
        session.dispose();
      });
      await session.open(film);
      final engine = engines.single;
      expect(engine.clock.rate, 1.25);
      expect(engine.pitchCorrection, isFalse);
      expect(session.endAction, VideoEndAction.holdLastFrame);
      expect(session.precision.value.skipBehavior, VideoMarkerSkipBehavior.off);
      expect(session.precision.value.loop.loopCurrentItem, isTrue);
      expect(engine.subtitleStyle, await preferences.subtitleStyle);
      expect(engine.timing.subtitleScale, 1.2);
      expect(engine.timing.subtitlePosition, 90);
      expect(
        engine.displaySettings.aspectOverride,
        VideoAspectOverride.sixteenByNine,
      );
      expect(engine.equalizerSettings.enabled, isTrue);
      expect(engine.equalizerSettings.preset, VideoEqualizerPreset.vocal);
      expect(session.screenshotMode, VideoScreenshotMode.window);

      await session.close(discardProgress: true);
      session.dispose();
      sessionDisposed = true;

      // The shared default keeps desktop's original global-persistence path.
      final desktop = createSession(persist: true);
      addTearDown(() async {
        if (!desktop.isClosed) await desktop.close(discardProgress: true);
        desktop.dispose();
      });
      await desktop.open(film);
      await desktop.updateDisplaySettings(
        (current) => current.copyWith(cropMode: VideoCropMode.fill),
      );
      await desktop.subtitleDelay(.3);
      await desktop.updateEqualizerSettings(preset: VideoEqualizerPreset.rock);
      await desktop.setScreenshotMode(VideoScreenshotMode.video);
      expect((await preferences.displaySettings).cropMode, VideoCropMode.fill);
      expect((await preferences.timing).subtitleDelay, .3);
      expect(
        (await preferences.equalizerSettings).preset,
        VideoEqualizerPreset.rock,
      );
      expect(await preferences.screenshotMode, VideoScreenshotMode.video);
    },
  );
}
