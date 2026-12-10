import 'dart:convert';

import 'package:path/path.dart' as p;

import '../../domain/ftp_location.dart';
import '../../domain/media_source.dart';
import '../../domain/source_media_type.dart';
import '../../domain/source_scan.dart';
import '../filesystem/filename_parser.dart';
import '../filesystem/media_file_policy.dart';
import '../source_adapter.dart';
import 'ftp_client.dart';

typedef FtpCredentialLookup = Future<FtpCredentials> Function(MediaSource);

class FtpSourceAdapter implements SourceAdapter {
  FtpSourceAdapter(this.client, this.credentials);

  final FtpClient client;
  final FtpCredentialLookup credentials;
  final _parser = FilenameParser(paths: p.posix);

  @override
  Future<String> validateLocation(String location) async =>
      FtpLocation.parse(location).uri.toString();

  @override
  Future<bool> isReachable(String location) async {
    try {
      await client.list(FtpLocation.parse(location), FtpCredentials());
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isSourceReachable(MediaSource source) async {
    try {
      await client.list(
        FtpLocation.parse(source.location),
        await credentials(source),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Stream<SourceScanEvent> scan(
    MediaSource source,
    ScanCancellation cancellation,
  ) async* {
    final root = FtpLocation.parse(source.location);
    final account = await credentials(source);
    final pending = <(FtpLocation, String)>[(root, '')];
    final files = <(String, FtpEntry)>[];
    while (pending.isNotEmpty) {
      cancellation.check();
      final (directory, relative) = pending.removeLast();
      final entries = await client.list(
        directory,
        account,
        cancellation: cancellation,
      );
      for (final entry in entries) {
        if (source.ignoreHidden && entry.name.startsWith('.')) continue;
        final path = p.posix.join(relative, entry.name);
        if (entry.directory) {
          if (source.recursive) {
            if (p.posix.split(path).length > 100) {
              throw const SourceFailure('FTP 目录层级过深，请选更小的目录。');
            }
            pending.add((directory.child(entry.name, directory: true), path));
          }
        } else if (MediaFilePolicy.accepts(path, source.mediaType)) {
          files.add((path, entry));
        }
      }
    }
    yield ScanCatalogued(files.length);
    for (final (path, entry) in files) {
      cancellation.check();
      if (entry.bytes < MediaFilePolicy.minimumBytes(path, source)) {
        yield ScanFileProcessed(path: path);
        continue;
      }
      if (MediaFilePolicy.isAudio(path)) {
        final name = p.posix.basenameWithoutExtension(path);
        final cleaned = name
            .replaceFirst(RegExp(r'^\d{1,3}\s*[-_.]\s*'), '')
            .replaceAll('_', ' ')
            .trim();
        yield ScanFileProcessed(
          path: path,
          item: IndexedMedia(
            identity: (sourceId: source.id, localId: path),
            title: cleaned.isEmpty ? name : cleaned,
            type: 'music',
            bytes: entry.bytes,
            modified: entry.modified,
          ),
        );
        continue;
      }
      final media = _parser.parse(path, preferredType: source.mediaType);
      final episode = media.kind == ParsedMediaKind.episode;
      final seriesDirectory =
          media.seriesDirectoryPath ?? p.posix.dirname(path);
      final seriesKey = seriesDirectory == '.' ? media.title : seriesDirectory;
      final parentId = episode
          ? 'series:${base64Url.encode(utf8.encode(seriesKey)).replaceAll('=', '')}'
          : null;
      final group = source.mediaType;
      final title = media.title;
      final parent = parentId == null
          ? null
          : IndexedMedia(
              identity: (sourceId: source.id, localId: parentId),
              title: title,
              type: group == SourceMediaType.anime ? 'anime' : 'tvShow',
              bytes: 0,
              modified: entry.modified,
              isSeries: true,
              year: media.year,
              seriesDirectory: seriesDirectory,
            );
      yield ScanFileProcessed(
        path: path,
        parent: parent,
        item: IndexedMedia(
          identity: (sourceId: source.id, localId: path),
          title: title,
          type: episode ? 'episode' : _movieType(group),
          bytes: entry.bytes,
          modified: entry.modified,
          year: media.year,
          parentId: parentId,
          seasonNumber: media.seasonNumber,
          episodeNumber: media.episodeNumber,
        ),
      );
    }
  }

  static String _movieType(SourceMediaType type) => switch (type) {
    SourceMediaType.auto ||
    SourceMediaType.tvShow ||
    SourceMediaType.episode => 'movie',
    _ => type.storageValue,
  };
}
