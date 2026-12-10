import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/playback_session.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/data/player_preferences_repository.dart';
import 'package:reelnest/features/playback/domain/playback_options.dart';
import 'package:reelnest/features/playback/domain/video_denoise_mode.dart';
import 'package:reelnest/features/playback/domain/video_gesture_settings.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/player/mpv_owned_video_filters.dart';
import 'package:reelnest/player/video_denoise_engine.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';

import 'support/fake_mpv_video_filters.dart';
import 'support/fake_video_engine.dart';

class _DenoiseEngine extends FakeVideoEngine implements VideoDenoiseEngine {
  @override
  VideoDenoiseMode denoiseMode = VideoDenoiseMode.off;

  @override
  Future<void> setDenoiseMode(VideoDenoiseMode mode) async =>
      denoiseMode = mode;
}

class _Preferences extends PlayerPreferencesRepository {
  _Preferences(super.database);
  bool failDenoiseWrite = false;

  @override
  Future<void> rememberDenoiseMode(VideoDenoiseMode mode) async {
    if (failDenoiseWrite) throw StateError('Fixture rejected write');
    await super.rememberDenoiseMode(mode);
  }
}

void main() {
  test('existing or malformed options use original gesture defaults', () {
    final defaults = PlaybackOptions.fromJson({}).gestures;
    expect(defaults.doubleClickFullscreen, isTrue);
    expect(defaults.mouseWheelVolumeEnabled, isFalse);
    expect(defaults.trackpadGesturesEnabled, isTrue);
    expect(defaults.trackpadHorizontalSeekEnabled, isTrue);
    expect(defaults.trackpadVerticalVolumeEnabled, isTrue);
    expect(defaults.trackpadPinchFullscreenEnabled, isFalse);
    expect(defaults.sensitivity, VideoTrackpadGestureSensitivity.standard);
    final partial = PlaybackOptions.fromJson({
      'gestures': {'mouseWheelVolumeEnabled': true, 'sensitivity': 2},
    }).gestures;
    expect(partial.mouseWheelVolumeEnabled, isTrue);
    expect(partial.sensitivity, defaults.sensitivity);
  });

  test(
    'denoise maintains filter order and rolls back rejected edits',
    () async {
      final native = FakeMpvVideoFilters();
      native.filters.addAll([
        {'label': 'quality', 'name': 'format'},
        {
          'label': 'reelnest-sharpen',
          'name': 'unsharp',
          'params': {'la': '.8'},
        },
        {
          'label': 'reelnest-color',
          'name': 'lavfi',
          'params': {'graph': 'null'},
        },
      ]);
      final commands = MpvDenoiseCommands(
        MpvOwnedVideoFilters(command: native.command, read: native.read),
      );
      for (final mode in VideoDenoiseMode.values) {
        await commands.apply(mode);
        expect(await commands.current(), mode);
      }
      expect(native.filters.map((f) => f['label']), [
        'quality',
        'reelnest-sharpen',
        'reelnest-denoise',
        'reelnest-color',
      ]);
      native.reject = (args) => args.last.contains('0a=.032');
      await expectLater(
        commands.apply(VideoDenoiseMode.medium),
        throwsStateError,
      );
      expect(await commands.current(), VideoDenoiseMode.strong);
      await commands.apply(VideoDenoiseMode.off);
      expect(native.filters.map((f) => f['label']), [
        'quality',
        'reelnest-sharpen',
        'reelnest-color',
      ]);
    },
  );

  test(
    'gesture deltas accumulate and saved settings reach the next engine',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'reelnest-denoise-',
      );
      final database = LibraryDatabase(NativeDatabase.memory());
      final sources = SourceRepository(
        database: database,
        adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
        identityLookup: (_) async => 'denoise-fixture',
      );
      final preferences = _Preferences(database);
      final session = PlaybackSession(
        sources: sources,
        records: PlaybackRepository(database),
        preferences: preferences,
        createEngine: _DenoiseEngine.new,
      );
      const names = ['First.mkv', 'Second.mkv'];
      try {
        for (final name in names) {
          await File(p.join(directory.path, name)).writeAsString('fixture');
        }
        final source = await sources.add(
          kind: MediaSourceKind.localFolder,
          name: 'Fixture videos',
          location: directory.path,
          minimumFileSize: 0,
        );
        await sources.scan(source.id);
        await session.open((sourceId: source.id, localId: names.first));
        await Future.wait([
          session.adjustGestureVolume(2.5),
          session.adjustGestureVolume(3.5),
          session.seekByGesture(const Duration(seconds: 2)),
          session.seekByGesture(const Duration(seconds: 3)),
        ]);
        expect(session.engine!.clock.volume, 86);
        expect(session.engine!.clock.position, const Duration(seconds: 5));
        expect(await preferences.number('videoVolume', 80), 86);

        await Future.wait([
          session.changeOptions(
            (o) => o.copyWith(
              gestures: o.gestures.copyWith(mouseWheelVolumeEnabled: true),
            ),
          ),
          session.changeOptions(
            (o) => o.copyWith(
              gestures: o.gestures.copyWith(
                trackpadPinchFullscreenEnabled: true,
                sensitivity: VideoTrackpadGestureSensitivity.fast,
              ),
            ),
          ),
        ]);
        expect(
          (await preferences.options).gestures.mouseWheelVolumeEnabled,
          isTrue,
        );
        expect(session.options.gestures.trackpadPinchFullscreenEnabled, isTrue);
        await session.setDenoiseMode(VideoDenoiseMode.medium);
        expect(await preferences.denoiseMode, VideoDenoiseMode.medium);
        preferences.failDenoiseWrite = true;
        await session.setDenoiseMode(VideoDenoiseMode.strong);
        expect(session.controlError, isNotNull);
        expect(session.denoiseMode, VideoDenoiseMode.medium);
        expect(
          (session.engine as VideoDenoiseEngine).denoiseMode,
          VideoDenoiseMode.medium,
        );

        await session.open((sourceId: source.id, localId: names.last));
        expect(session.denoiseMode, VideoDenoiseMode.medium);
        expect(
          session.options.gestures.sensitivity,
          VideoTrackpadGestureSensitivity.fast,
        );
        expect(session.options.gestures.mouseWheelVolumeEnabled, isTrue);
      } finally {
        await session.close();
        session.dispose();
        await sources.close();
        for (final name in names) {
          final file = File(p.join(directory.path, name));
          if (await file.exists()) await file.delete();
        }
        await directory.delete();
      }
    },
  );
}
