import '../../../api/emby/emby_client.dart';
import '../../../domain/media_source.dart';
import '../../../sources/emby/emby_item_mapper.dart';
import '../../sources/data/emby_browse_repository.dart';
import 'music_repository.dart';

class EmbyMusicRepository {
  EmbyMusicRepository(this.music, this.browse);

  final MusicRepository music;
  final EmbyBrowseRepository browse;
  final _initiallyLoaded = <String, (DateTime, DateTime?)>{};

  bool _isMusic(EmbyLibrary library) =>
      library.collectionType?.toLowerCase() == 'music';

  bool _selected(MediaSource source, EmbyLibrary library) {
    final ids = source.options.selectedEmbyLibraryIDs;
    return ids.isEmpty || ids.contains(library.id);
  }

  Future<bool> available(String sourceId, ScanCancellation token) async {
    final source = await music.sources.source(sourceId, includeCounts: false);
    if (!source.kind.isRemoteVideoSource) return false;
    if (await music.hasRemoteTracks(sourceId)) return true;
    final views = await browse.catalog(sourceId, token);
    return views.any((view) => _isMusic(view) && _selected(source, view));
  }

  /// Populate the normal source index without loading any video pages or
  /// touching the complete-sync marker. The first page is published immediately.
  Future<void> importIfNeeded(String sourceId, ScanCancellation token) async {
    final sources = music.sources;
    final expected = await sources.source(sourceId, includeCounts: false);
    final snapshot = (expected.updatedAt, expected.lastScan);
    if (!expected.kind.isRemoteVideoSource ||
        _initiallyLoaded[sourceId] == snapshot ||
        (expected.lastScan != null &&
            !await music.needsRemoteTrackNumbers(sourceId))) {
      return;
    }
    final views = await browse.catalog(sourceId, token);
    final libraries = <EmbyLibrary?>[
      ...views.where(
        (view) =>
            _selected(expected, view) &&
            (_isMusic(view) ||
                const {
                  null,
                  '',
                  'mixed',
                }.contains(view.collectionType?.toLowerCase())),
      ),
      if (views.isEmpty && expected.options.selectedEmbyLibraryIDs.isEmpty)
        null,
    ];
    final mapper = EmbyItemMapper(sourceId, DateTime.now().toUtc());
    final pending = <IndexedMedia>[];
    final sinceCommit = Stopwatch()..start();
    var firstPage = true;

    Future<void> flush() async {
      if (pending.isEmpty) return;
      await sources.cacheRemoteItems(
        expected,
        pending,
        cancellation: token,
        fillMusicTrackNumbers: true,
      );
      pending.clear();
      sinceCommit.reset();
      firstPage = false;
    }

    try {
      for (final library in libraries) {
        final seen = <String>{};
        var start = 0, pages = 0;
        int? declaredTotal;
        while (true) {
          token.check();
          final page = await browse.connections.musicPage(
            sourceId,
            parentId: library?.id,
            start: start,
            cancellation: token,
          );
          if (declaredTotal != null &&
              page.total != null &&
              page.total != declaredTotal) {
            throw const SourceFailure('音乐库在分页期间发生变化，请重试。');
          }
          declaredTotal ??= page.total;
          if (page.items.isEmpty) {
            if (declaredTotal case final total? when total > seen.length) {
              throw const SourceFailure('音乐分页提前结束，请重试。');
            }
            break;
          }
          final previousCount = seen.length;
          for (final dto in page.items) {
            if (!seen.add(dto.id) || dto.type != 'audio') continue;
            final mapped = mapper.map(dto, library);
            if (mapped != null) pending.add(mapped);
          }
          if (previousCount == seen.length || ++pages > 10000) {
            throw const SourceFailure('音乐分页未继续返回新曲目，请重试。');
          }
          if (firstPage ||
              pending.length >= 800 ||
              sinceCommit.elapsedMilliseconds >= 500) {
            await flush();
          }
          start += page.items.length;
          if (declaredTotal case final total? when start >= total) {
            if (seen.length < total) {
              throw const SourceFailure('音乐分页有重复或缺失的曲目，请重试。');
            }
            break;
          }
        }
      }
      await flush();
      token.check();
      _initiallyLoaded[sourceId] = snapshot;
    } on SourceFailure {
      token.check();
      final current = await sources.source(sourceId, includeCounts: false);
      // A newer complete scan supersedes foreground pages for the same source.
      if (current.lastScan == null || current.lastScan == expected.lastScan) {
        rethrow;
      }
    }
  }
}
