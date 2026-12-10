import 'dart:io';

import 'package:drift/drift.dart';

import 'package:path/path.dart' as p;

import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../sources/data/source_repository.dart';

Future<String> resolveIndexedVideoPath(
  SourceRepository sources,
  MediaSource source,
  MediaIdentity identity,
) async {
  final path = p.normalize(
    p.joinAll([source.location, ...p.posix.split(identity.localId)]),
  );
  if (!p.isWithin(source.location, path) ||
      !await sources.isReachable(source) ||
      !await File(path).exists()) {
    throw const SourceFailure('媒体文件不存在，可能是 NAS 未挂载、移动硬盘断开，或文件已被移动。');
  }
  return path;
}

/// Recognizes vault paths even while indexing is pending, including aliases
/// through an existing directory link.
Future<MediaIdentity?> vaultFileIdentity(
  SourceRepository sources,
  String path,
) async {
  final absolute = p.normalize(p.absolute(path));
  final privateSources = (await sources.sources(includeCounts: false)).where(
    (source) =>
        source.kind.isFileSource &&
        source.mediaType == SourceMediaType.privateCollection,
  );
  if (privateSources.isEmpty) return null;
  final canonical = await File(absolute)
      .resolveSymbolicLinks()
      .onError<FileSystemException>((_, _) => absolute);
  for (final source in privateSources) {
    final insideSource = p.isWithin(source.location, absolute);
    final relativeTo = insideSource
        ? source.location
        : await Directory(source.location)
              .resolveSymbolicLinks()
              .onError<FileSystemException>((_, _) => source.location);
    final file = insideSource ? absolute : canonical;
    if (p.isWithin(relativeTo, file)) {
      return (
        sourceId: source.id,
        localId: p.posix.joinAll(p.split(p.relative(file, from: relativeTo))),
      );
    }
  }
  return null;
}

/// A bounded lookup by source-relative identity, never a full library scan.
Future<MediaIdentity?> indexedFileIdentity(
  SourceRepository sources,
  String path,
) async {
  final absolute = p.normalize(p.absolute(path));
  for (final source in await sources.sources(includeCounts: false)) {
    if (!source.kind.isFileSource || !p.isWithin(source.location, absolute)) {
      continue;
    }
    final relative = p.posix.joinAll(
      p.split(p.relative(absolute, from: source.location)),
    );
    final row = await sources.database
        .customSelect(
          "SELECT local_id FROM media WHERE source_id=? AND local_id=? ${Platform.isWindows ? 'COLLATE NOCASE' : ''} AND is_series=0 AND type NOT IN ('music','photo')",
          variables: [Variable(source.id), Variable(relative)],
        )
        .getSingleOrNull();
    if (row != null) {
      return (sourceId: source.id, localId: row.read<String>('local_id'));
    }
  }
  return null;
}
