import 'dart:convert';

import '../../../storage/library_database.dart';
import '../../../storage/preference_store.dart';
import '../domain/music_output_settings.dart';

const _key = 'music.output';

Future<MusicOutputSettings> readMusicOutputSettings(
  LibraryDatabase database,
) async {
  final value = await database.preferenceValue(_key);
  if (value == null) return const MusicOutputSettings();
  try {
    final json = jsonDecode(value);
    return json is Map<String, Object?>
        ? MusicOutputSettings.fromJson(json)
        : const MusicOutputSettings();
  } on FormatException {
    return const MusicOutputSettings();
  }
}

Future<void> writeMusicOutputSettings(
  LibraryDatabase database,
  MusicOutputSettings settings,
) => database.writePreference(_key, jsonEncode(settings.toJson()));
