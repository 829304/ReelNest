import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/music/application/music_providers.dart';
import 'package:reelnest/features/music/data/music_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/features/music/application/music_output_settings_provider.dart';
import 'package:reelnest/features/music/data/music_engine.dart';
import 'package:reelnest/features/music/data/music_output_preferences.dart';
import 'package:reelnest/features/music/domain/music_library.dart';
import 'package:reelnest/features/music/domain/music_output_settings.dart';
import 'package:reelnest/features/music/domain/music_radio.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/player/mpv_node_property.dart';

const _mpv = String.fromEnvironment('REELNEST_MPV_PATH');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'music EQ changes the native PCM amplitude at its center frequency',
    () async {
      MediaKit.ensureInitialized(libmpv: _mpv);
      final sandbox = await Directory.systemTemp.createTemp(
        'reelnest-music-pcm-',
      );
      try {
        final track = await _wave(sandbox, 'tone.wav', tone: 910);
        Future<double> render(MusicEqualizerPreset preset) async {
          final output = File(
            p.join(sandbox.path, '${preset.name}-output.wav'),
          );
          final player = Player(
            configuration: const PlayerConfiguration(muted: false),
          );
          final native = player.platform as NativePlayer;
          final engine = MediaKitMusicEngine(player: player);
          try {
            await native.setProperty('options/ao', 'pcm');
            await native.setProperty('options/ao-pcm-file', output.path);
            await native.setProperty('options/audio-format', 's16');
            await native.setProperty('options/audio-channels', 'mono');
            await engine.open(track.path);
            await engine.prepareOutput(
              MusicOutputSettings(
                normalization: MusicLoudnessNormalization.off,
                equalizerEnabled: true,
                equalizerPreset: preset,
              ),
              localFile: true,
              allowEqualizer: true,
              isTrackTransition: false,
            );
            await engine.setVolume(1);
            final completed = engine.clockChanges.firstWhere(
              (clock) => clock.completed,
            );
            await engine.play();
            await completed.timeout(const Duration(seconds: 8));
          } finally {
            await engine.close();
          }
          return _pcmRms(await output.readAsBytes());
        }

        final flat = await render(MusicEqualizerPreset.flat);
        final treble = await render(MusicEqualizerPreset.trebleBoost);
        final change = 20 * log(treble / flat) / ln10;
        // The original three active bands give +1.344 dB at 910 Hz.
        expect(change, closeTo(1.344, .03));
      } finally {
        await sandbox.delete(recursive: true);
      }
    },
    skip: _mpv.isEmpty ? 'Set REELNEST_MPV_PATH for native playback' : false,
  );

  test(
    'native gapless keeps both tracks contiguous and loads next-track DSP',
    () async {
      MediaKit.ensureInitialized(libmpv: _mpv);
      final sandbox = await Directory.systemTemp.createTemp(
        'reelnest-gapless-',
      );
      final pcmFile = File(p.join(sandbox.path, 'output.wav'));
      final first = await _wave(sandbox, 'first.wav', tone: 910);
      final second = await _wave(
        sandbox,
        'second.wav',
        tone: 910,
        tags: {'REPLAYGAIN_TRACK_GAIN': '-6.00 dB'},
      );
      final player = Player(
        configuration: const PlayerConfiguration(muted: false),
      );
      final native = player.platform as NativePlayer;
      final engine = MediaKitMusicEngine(player: player);
      final token = Object();
      try {
        await native.setProperty('options/ao', 'pcm');
        await native.setProperty('options/ao-pcm-file', pcmFile.path);
        await native.setProperty('options/audio-format', 's16');
        await native.setProperty('options/audio-channels', 'mono');
        await engine.open(first.path);
        await engine.prepareOutput(
          const MusicOutputSettings(),
          localFile: true,
          allowEqualizer: true,
          isTrackTransition: false,
        );
        await engine.setVolume(1);
        final changed = engine.gaplessTransitions.first.timeout(
          const Duration(seconds: 7),
        );
        final finished = engine.clockChanges
            .firstWhere((clock) => clock.completed)
            .timeout(const Duration(seconds: 7));
        expect(
          await engine.queueGapless(
            second.path,
            token,
            settings: const MusicOutputSettings(
              equalizerEnabled: true,
              equalizerPreset: MusicEqualizerPreset.trebleBoost,
            ),
            allowEqualizer: true,
          ),
          isTrue,
        );
        expect(await native.getProperty('prefetch-playlist'), 'yes');
        await engine.play();
        await Future.wait([
          changed.then((result) => expect(result, same(token))),
          finished,
        ]);
        expect(
          readMpvNodeProperty(native, 'af').toString(),
          contains('reelnest-music-equalizer'),
        );
        await engine.close();

        final firstPcm = _pcmBytes(await first.readAsBytes());
        final pcm = _pcmBytes(await pcmFile.readAsBytes());
        expect(pcm.lengthInBytes, 2 * firstPcm.lengthInBytes);
        final atBoundary = firstPcm.lengthInBytes;
        expect(
          pcm.getInt16(atBoundary - 2, Endian.little),
          closeTo(firstPcm.getInt16(atBoundary - 2, Endian.little), 1),
        );
        // Measure the first 5ms after a short filter transient and match the
        // full-duration response, so the test rejects an inserted silence gap.
        final nearBoundary = _rmsRange(pcm, atBoundary + 480, atBoundary + 960);
        final stable = _rmsRange(pcm, atBoundary + 4800, atBoundary + 9600);
        final baseline = _rmsRange(pcm, 4800, 9600);
        expect(20 * log(stable / baseline) / ln10, closeTo(-6 + 1.344, .06));
        expect(nearBoundary, closeTo(stable, stable * .08));
      } finally {
        if (!native.disposed) await engine.close();
        await sandbox.delete(recursive: true);
      }
    },
    skip: _mpv.isEmpty ? 'Set REELNEST_MPV_PATH for native playback' : false,
  );

  test('native queue drops stale preload on shuffle or reorder and adopts manual next', () async {
    MediaKit.ensureInitialized(libmpv: _mpv);
    final sandbox = await Directory.systemTemp.createTemp('reelnest-queue-');
    final sources = SourceRepository(
      database: LibraryDatabase(NativeDatabase.memory()),
      adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
    );
    final repository = MusicRepository(sources);
    final player = Player(
      configuration: const PlayerConfiguration(muted: false),
    );
    final native = player.platform as NativePlayer;
    final engine = MediaKitMusicEngine(player: player);
    final container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        musicRepositoryProvider.overrideWithValue(repository),
        musicEngineFactoryProvider.overrideWithValue(() => engine),
      ],
    );
    final controller = container.read(musicPlaybackProvider.notifier);
    try {
      await native.setProperty('options/ao', 'null');
      await _wave(sandbox, 'a.wav');
      await _wave(sandbox, 'b.wav');
      await _wave(sandbox, 'c.wav');
      final source = await sources.add(
        kind: MediaSourceKind.localFolder,
        name: 'Music fixture',
        location: sandbox.path,
        mediaType: SourceMediaType.music,
        minimumFileSize: 0,
      );
      await sources.scan(source.id);
      final [first, second, third] = (await repository.load()).tracks;
      await controller.play(first, queue: [first, second, third]);
      await controller.togglePlayback();
      Future<void> expectNativeNext(String name) => _eventually(
        () async =>
            (await native.getProperty('playlist/1/filename')).endsWith(name),
      );
      await expectNativeNext('b.wav');

      await controller.toggleShuffle();
      expect(await native.getProperty('playlist-count'), '1');
      await controller.toggleShuffle();
      await expectNativeNext('b.wav');

      final settings = container.read(musicOutputSettingsProvider.notifier);
      await settings.updateSettings(transition: MusicTransitionMode.softFade);
      await _eventually(
        () async => (await native.getProperty('playlist-count')) == '1',
      );
      await settings.updateSettings(transition: MusicTransitionMode.immediate);
      await expectNativeNext('b.wav');

      await controller.playNext(third);
      await expectNativeNext('c.wav');
      final advanced = engine.gaplessTransitions.first.timeout(
        const Duration(seconds: 5),
      );
      await controller.next();
      await advanced;
      final state = container.read(musicPlaybackProvider);
      expect(state.current?.identity, third.identity);
      expect(state.queue.map((track) => track.identity), [
        first.identity,
        third.identity,
        second.identity,
      ]);
      await expectNativeNext('b.wav');
      await _eventually(() async {
        final recent = await repository.load();
        return recent.recent.any(
          (track) => track.identity == third.identity && track.playCount == 1,
        );
      });
    } finally {
      await controller.close();
      container.dispose();
      await repository.close();
      await sources.close();
      await sandbox.delete(recursive: true);
    }
  }, skip: _mpv.isEmpty ? 'Set REELNEST_MPV_PATH for native playback' : false);

  test('normalization matches peak, fallback and R128 rules', () {
    final tags = MusicLoudnessTags.fromMetadata({
      'REPLAYGAIN TRACK GAIN': '+6.00 dB',
      'replaygain_track_peak': '0.80000',
      'R128_ALBUM_GAIN': '-1536',
    });
    expect(tags.albumGain, -6);
    expect(tags.linearGain(MusicLoudnessNormalization.off), 1);
    expect(tags.linearGain(MusicLoudnessNormalization.track), 1.25);
    expect(
      tags.linearGain(MusicLoudnessNormalization.album),
      closeTo(.501187, .00001),
    );
    const peakless = MusicLoudnessTags(albumGain: 9);
    expect(peakless.linearGain(MusicLoudnessNormalization.track), 1);
    const albumOnly = MusicLoudnessTags(albumGain: -10);
    expect(
      albumOnly.linearGain(MusicLoudnessNormalization.track),
      closeTo(.316228, .00001),
    );
    expect(musicFadeScale(.25), .15625);
    expect(musicFadeScale(.5), .5);
    expect(musicFadeScale(2), 1);
  });

  test(
    'saves music settings independently and consecutive edits merge',
    () async {
      final repository = SourceRepository(
        database: LibraryDatabase(NativeDatabase.memory()),
        adapters: {},
      );
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(repository)],
      );
      try {
        final initial = await container.read(
          musicOutputSettingsProvider.future,
        );
        expect(initial.normalization, MusicLoudnessNormalization.track);
        expect(initial.transition, MusicTransitionMode.immediate);
        expect(initial.fadeDuration, .8);
        expect(initial.equalizerEnabled, isFalse);
        final controller = container.read(musicOutputSettingsProvider.notifier);
        await Future.wait([
          controller.updateSettings(
            normalization: MusicLoudnessNormalization.album,
          ),
          controller.updateSettings(
            equalizerEnabled: true,
            equalizerPreset: MusicEqualizerPreset.rock,
          ),
          controller.updateSettings(
            transition: MusicTransitionMode.softFade,
            fadeDuration: 9,
          ),
        ]);
        final saved = await readMusicOutputSettings(repository.database);
        expect(saved.normalization, MusicLoudnessNormalization.album);
        expect(saved.transition, MusicTransitionMode.softFade);
        expect(saved.fadeDuration, 2);
        expect(saved.equalizerEnabled, isTrue);
        expect(saved.equalizerPreset, MusicEqualizerPreset.rock);
        expect(
          saved.equalizerPreset.filterGraph(48000),
          contains('transform=tdii:precision=f64'),
        );
        expect(MusicEqualizerPreset.flat.filterGraph(48000), isNull);
      } finally {
        container.dispose();
        await repository.close();
      }
    },
  );

  test('radio seeds local tracks, applies artist and genre weights, caps unique results', () {
    final random = _RecordingRandom();
    const seed = MusicTrack(
      identity: (sourceId: 'local', localId: 'seed'),
      title: 'Seed',
      artist: 'Artist',
      genre: 'Rock, Jazz',
    );
    const related = MusicTrack(
      identity: (sourceId: 'local', localId: 'related'),
      title: 'Related',
      artist: ' ARTIST ',
      genre: 'rock',
    );
    const remote = MusicTrack(
      identity: (sourceId: 'emby', localId: 'remote'),
      title: 'Remote',
      remote: true,
    );
    final queue = buildMusicRadio(seed, [
      seed,
      related,
      related,
      remote,
      for (var i = 0; i < 70; i++)
        MusicTrack(
          identity: (sourceId: 'local', localId: '$i'),
          title: 'Track $i',
        ),
    ], random);
    expect(queue.length, 60);
    expect(queue.map((track) => track.identity).toSet(), hasLength(60));
    expect(queue.first, seed);
    expect(queue[1], related);
    expect(queue.every((track) => !track.remote), isTrue);
    expect(random.upperBounds.first, 80);
    expect(random.upperBounds[1], 70);
  });

  test('native music reads loudness tags, applies RBJ EQ and resets filter on next track', () async {
    MediaKit.ensureInitialized(libmpv: _mpv);
    final sandbox = await Directory.systemTemp.createTemp(
      'reelnest-music-output-',
    );
    final track = await _wave(
      sandbox,
      'rg.wav',
      tags: {
        'REPLAYGAIN_TRACK_GAIN': '-6.0 dB',
        'REPLAYGAIN_TRACK_PEAK': '0.95',
      },
    );
    final second = await _wave(sandbox, 'flat.wav');
    final player = Player(
      configuration: const PlayerConfiguration(muted: true),
    );
    final native = player.platform as NativePlayer;
    final engine = MediaKitMusicEngine(player: player);
    try {
      await engine.open(track.path);
      await engine.prepareOutput(
        const MusicOutputSettings(
          equalizerEnabled: true,
          equalizerPreset: MusicEqualizerPreset.rock,
        ),
        localFile: true,
        allowEqualizer: true,
        isTrackTransition: false,
      );
      await engine.setVolume(.8);
      final volume = double.parse(await native.getProperty('volume')) / 100;
      expect(
        pow(volume, 3),
        closeTo(.8 * pow(10, -.3), .01),
        reason:
            'mpv demux metadata: ${readMpvNodeProperty(native, 'metadata')}',
      );
      final graph = jsonEncode(readMpvNodeProperty(native, 'af'));
      expect(graph, contains('reelnest-music-equalizer'));
      expect(graph, contains('transform=tdii'));

      await engine.open(second.path);
      await engine.prepareOutput(
        const MusicOutputSettings(
          equalizerEnabled: true,
          equalizerPreset: MusicEqualizerPreset.rock,
          transition: MusicTransitionMode.softFade,
          fadeDuration: .3,
        ),
        localFile: true,
        allowEqualizer: false,
        isTrackTransition: true,
      );
      await engine.setVolume(.8);
      expect(double.parse(await native.getProperty('volume')), 0);
      expect(
        jsonEncode(readMpvNodeProperty(native, 'af')),
        isNot(contains('reelnest-music-equalizer')),
      );
      await engine.play();
      await Future<void>.delayed(const Duration(milliseconds: 85));
      final rising = double.parse(await native.getProperty('volume'));
      expect(rising, inExclusiveRange(0.0, 91.0));
      await engine.setVolume(.5);
      await Future<void>.delayed(const Duration(milliseconds: 420));
      final settled = double.parse(await native.getProperty('volume')) / 100;
      expect(pow(settled, 3), closeTo(.5, .01));

      await engine.open(track.path);
      await engine.prepareOutput(
        const MusicOutputSettings(transition: MusicTransitionMode.softFade),
        localFile: false,
        allowEqualizer: false,
        isTrackTransition: false,
      );
      await engine.setVolume(.5);
      final unchanged = double.parse(await native.getProperty('volume')) / 100;
      expect(pow(unchanged, 3), closeTo(.5, .01));
    } finally {
      await engine.close();
      await sandbox.delete(recursive: true);
    }
  }, skip: _mpv.isEmpty ? 'Set REELNEST_MPV_PATH for native playback' : false);
}

// Read the actual PCM emitted by mpv; a present graph alone cannot prove EQ.
double _pcmRms(Uint8List bytes) {
  final pcm = _pcmBytes(bytes);
  // Ignore the first 50 ms of filter startup.
  return _rmsRange(pcm, 4800, pcm.lengthInBytes);
}

double _rmsRange(ByteData data, int start, int end) {
  var energy = 0.0;
  for (var i = start; i + 1 < end; i += 2) {
    final sample = data.getInt16(i, Endian.little).toDouble();
    energy += sample * sample;
  }
  return sqrt(energy / ((end - start) ~/ 2));
}

ByteData _pcmBytes(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  for (var offset = 12; offset + 8 <= bytes.length;) {
    final size = data.getUint32(offset + 4, Endian.little);
    if (data.getUint32(offset) == 0x64617461) {
      // data
      final end = min(bytes.length, offset + 8 + size);
      return ByteData.sublistView(bytes, offset + 8, end);
    }
    offset += 8 + size + (size & 1);
  }
  throw const FormatException('No PCM audio output');
}

Future<void> _eventually(Future<bool> Function() predicate) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!await predicate()) {
    if (DateTime.now().isAfter(deadline)) fail('Music queue did not settle.');
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
}

class _RecordingRandom implements Random {
  final upperBounds = <int>[];
  @override
  int nextInt(int max) {
    upperBounds.add(max);
    return 0;
  }

  @override
  bool nextBool() => false;
  @override
  double nextDouble() => 0;
}

Future<File> _wave(
  Directory directory,
  String name, {
  Map<String, String> tags = const {},
  double? tone,
}) async {
  const rate = 48000;
  final format = ByteData(16)
    ..setUint16(0, 1, Endian.little)
    ..setUint16(2, 1, Endian.little)
    ..setUint32(4, rate, Endian.little)
    ..setUint32(8, 2 * rate, Endian.little)
    ..setUint16(12, 2, Endian.little)
    ..setUint16(14, 16, Endian.little);
  final frames = <int>[];
  for (final entry in tags.entries) {
    final payload = [
      0,
      ...ascii.encode(entry.key),
      0,
      ...ascii.encode(entry.value),
    ];
    final size = ByteData(4)..setUint32(0, payload.length);
    frames.addAll([
      ...ascii.encode('TXXX'),
      ...size.buffer.asUint8List(),
      0,
      0,
      ...payload,
    ]);
  }
  final id3 = [
    ...ascii.encode('ID3'),
    3,
    0,
    0,
    for (final shift in [21, 14, 7, 0]) (frames.length >> shift) & 0x7f,
    ...frames,
  ];
  final samples = ByteData(4 * rate);
  if (tone != null) {
    for (var i = 0; i < 2 * rate; i++) {
      samples.setInt16(
        i * 2,
        (2800 * sin(2 * pi * tone * i / rate)).round(),
        Endian.little,
      );
    }
  }
  final wave = _chunk('RIFF', [
    ...ascii.encode('WAVE'),
    ..._chunk('fmt ', format.buffer.asUint8List()),
    if (frames.isNotEmpty) ..._chunk('id3 ', id3),
    ..._chunk('data', samples.buffer.asUint8List()),
  ]);
  return File(p.join(directory.path, name)).writeAsBytes(wave);
}

List<int> _chunk(String name, List<int> payload) {
  final size = ByteData(4)..setUint32(0, payload.length, Endian.little);
  return [
    ...ascii.encode(name),
    ...size.buffer.asUint8List(),
    ...payload,
    if (payload.length.isOdd) 0,
  ];
}
