import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/async_tasks.dart';
import '../../sources/application/source_providers.dart';
import '../data/music_output_preferences.dart';
import '../domain/music_output_settings.dart';

final musicOutputSettingsProvider =
    AsyncNotifierProvider<MusicOutputSettingsController, MusicOutputSettings>(
      MusicOutputSettingsController.new,
    );

class MusicOutputSettingsController extends AsyncNotifier<MusicOutputSettings> {
  final _writes = SerialTaskQueue();

  @override
  Future<MusicOutputSettings> build() =>
      readMusicOutputSettings(ref.watch(sourceRepositoryProvider).database);

  Future<void> updateSettings({
    MusicLoudnessNormalization? normalization,
    MusicTransitionMode? transition,
    double? fadeDuration,
    bool? equalizerEnabled,
    MusicEqualizerPreset? equalizerPreset,
  }) => _writes.run(() async {
    final database = ref.read(sourceRepositoryProvider).database;
    final previous = await future;
    if (!ref.mounted) return;
    final changed = previous.copyWith(
      normalization: normalization,
      transition: transition,
      fadeDuration: fadeDuration,
      equalizerEnabled: equalizerEnabled,
      equalizerPreset: equalizerPreset,
    );
    await writeMusicOutputSettings(database, changed);
    if (ref.mounted) state = AsyncData(changed);
  });
}
