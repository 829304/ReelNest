import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import '../../../domain/library_health.dart';
import '../../../domain/media_source.dart';
import '../../metadata/domain/tmdb_models.dart';
import '../../../storage/library_database.dart';

/// Original ignoredHealthIssueIDs semantics, with source-scoped media identity.
/// Deliberately independent of scan state and never writes media/source files.
class HealthRepository {
  HealthRepository(this.database);
  final LibraryDatabase database;
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  Future<Set<HealthIssueKey>> ignored() async {
    final rows = await database
        .customSelect('SELECT * FROM ignored_health_issues')
        .get();
    return {
      for (final row in rows)
        (
          kind: HealthIssueKind.values.firstWhere(
            (kind) => kind.storageValue == row.read<String>('category'),
          ),
          sourceId: row.read<String>('source_id'),
          localId: row.read<String>('local_id'),
        ),
    };
  }

  Future<List<({MediaIdentity id, String value})>> detailMetadataRows() async {
    final rows = await database.customSelect('''
      SELECT source_id, local_id, value FROM local_movie_metadata
      UNION ALL
      SELECT source_id, local_id, value FROM local_series_metadata
      ''').get();
    return [
      for (final row in rows)
        (
          id: (
            sourceId: row.read<String>('source_id'),
            localId: row.read<String>('local_id'),
          ),
          value: row.read<String>('value'),
        ),
    ];
  }

  Future<void> ignore(HealthIssueKey key) async {
    await database.customStatement(
      'INSERT OR IGNORE INTO ignored_health_issues VALUES (?, ?, ?)',
      [key.kind.storageValue, key.sourceId, key.localId],
    );
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> restore() async {
    await database.customStatement('DELETE FROM ignored_health_issues');
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> close() => _changes.close();
}

Future<Map<MediaIdentity, List<String>>> readDetailGaps(
  List<({MediaIdentity id, String value})> rows,
) async {
  Map<MediaIdentity, List<String>> decode() {
    final result = <MediaIdentity, List<String>>{};
    for (final row in rows) {
      try {
        final metadata = TmdbMetadata.fromJson(
          jsonDecode(row.value) as Map<String, dynamic>,
        );
        result[row.id] = metadata.detailGaps;
      } on FormatException {
        // The detail page reports the unreadable entry. Keep the gaps visible.
      } on TypeError {
        // Same handling for invalid field types in a stored record.
      }
    }
    return result;
  }

  return rows.length > 180 ? Isolate.run(decode) : decode();
}
