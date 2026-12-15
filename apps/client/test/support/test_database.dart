import 'package:drift/drift.dart' show ApplyInterceptor, QueryInterceptor;
import 'package:drift/native.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/platform/directory_safety.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/sources/source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';

/// Each caller owns a fresh database. Close the repository after its consumers.
LibraryDatabase memoryLibraryDatabase({QueryInterceptor? interceptor}) {
  final executor = NativeDatabase.memory(setup: LibraryDatabase.setup);
  return LibraryDatabase(
    interceptor == null ? executor : executor.interceptWith(interceptor),
  );
}

SourceRepository memorySources({
  Map<MediaSourceKind, SourceAdapter>? adapters,
  DirectoryIdentityLookup? identityLookup,
}) => SourceRepository(
  database: memoryLibraryDatabase(),
  adapters: adapters ?? {},
  identityLookup: identityLookup,
);

SourceRepository localMemorySources({String? volume}) => memorySources(
  adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
  identityLookup: volume == null ? null : (_) async => volume,
);
