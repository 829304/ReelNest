import 'dart:convert';

import '../../../storage/library_database.dart';
import '../../../storage/preference_store.dart';
import '../domain/local_cover_settings.dart';

class LocalCoverSettingsStore {
  const LocalCoverSettingsStore(this.database);

  final LibraryDatabase database;
  static const key = 'global.localCoverSettings';

  Future<LocalCoverSettings> read() async {
    final stored = await database.preferenceValue(key);
    if (stored != null) {
      try {
        final value = jsonDecode(stored);
        if (value is Map<String, dynamic>) {
          return LocalCoverSettings.fromJson(value);
        }
      } on FormatException {
        // A malformed setting does not prevent scans or later corrections.
      }
    }
    return const LocalCoverSettings();
  }

  Future<LocalCoverSettings> update(
    LocalCoverSettings Function(LocalCoverSettings) change,
  ) => database.transaction(() async {
    final updated = change(await read());
    await database.writePreference(key, jsonEncode(updated.toJson()));
    return updated;
  });
}
