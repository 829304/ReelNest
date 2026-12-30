import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../music/application/music_playlists.dart';
import '../../music/application/music_providers.dart';
import '../../music/domain/music_library.dart';
import '../../music/domain/music_playlist.dart';
import '../../sources/application/source_providers.dart';
import '../data/home_search_worker.dart';
import '../domain/home_music.dart';
import '../domain/home_search.dart';
import 'home_search_providers.dart';
import 'home_source.dart';

final homeRemoteMusicProvider = FutureProvider.autoDispose
    .family<MusicLibrarySnapshot, (String, String)>((ref, key) {
      final sources = ref.watch(sourceRepositoryProvider);
      ref.watch(
        sourceChangesProvider.select(
          (_) => sources.sourceContentRevision(key.$1),
        ),
      );
      return ref.watch(musicRepositoryProvider).loadRemote(key.$1);
    }, retry: (_, _) => null);

/// Home and search only read the indexed music scope. Opening the home page
/// must not start remote audio imports or send third-party lookup requests.
final homeMusicIndexProvider = Provider.autoDispose
    .family<HomeMusicIndex, String>((ref, scope) {
      var sources =
          ref.watch(sidebarSourcesProvider).value ?? const <MediaSource>[];
      if (homeMusicScope(sources) != scope) {
        sources = ref.watch(homeSourcesProvider).value ?? const <MediaSource>[];
      }
      if (homeMusicScope(sources) != scope) {
        return const HomeMusicIndex(loading: true);
      }
      final eligible = sources.where(homeAcceptsMusic);
      final local = eligible
          .where((source) => source.kind.isDirectorySource)
          .map((source) => source.id)
          .toSet();
      final tracks = <MusicTrack>[];
      final errors = <String, String>{};
      var loading = false;
      if (local.isNotEmpty) {
        final library = ref.watch(musicLibraryProvider);
        loading |= library.isLoading;
        if (library.hasError) errors['local-music'] = '本地音乐读取失败。';
        tracks.addAll(
          (library.value?.tracks ?? const <MusicTrack>[]).where(
            (track) => !track.remote && local.contains(track.identity.sourceId),
          ),
        );
      }
      for (final source in eligible.where(
        (source) => source.kind.isRemoteVideoSource,
      )) {
        final library = ref.watch(
          homeRemoteMusicProvider((source.id, homeSearchScope(source))),
        );
        loading |= library.isLoading;
        if (library.hasError) errors[source.id] = '${source.name}：音乐读取失败。';
        tracks.addAll(library.value?.tracks ?? const <MusicTrack>[]);
      }
      return HomeMusicIndex(tracks: tracks, loading: loading, errors: errors);
    });

final homeMusicBoardProvider = FutureProvider.autoDispose
    .family<HomeMusicBoard, String>((ref, scope) {
      final tracks = ref.watch(homeMusicIndexProvider(scope)).tracks;
      if (tracks.isEmpty) return const HomeMusicBoard();
      final playlists =
          ref.watch(musicPlaylistsProvider).value ?? const <MusicPlaylist>[];
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      return _board(tracks, playlists, DateTime.now(), cancellation);
    }, retry: (_, _) => null);

Future<HomeMusicBoard> _board(
  List<MusicTrack> tracks,
  List<MusicPlaylist> playlists,
  DateTime now,
  ScanCancellation cancellation,
) async => tracks.length > 180
    ? runHomeSearchWorker(
        () => buildHomeMusic(tracks, playlists, now),
        cancellation,
      )
    : buildHomeMusic(tracks, playlists, now);

final homeMusicSearchProvider = FutureProvider.autoDispose
    .family<List<MusicTrack>, HomeSearchKey>((ref, key) {
      final tracks = ref.watch(homeMusicIndexProvider(key.scope)).tracks;
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      return _search(tracks, key.query, cancellation);
    }, retry: (_, _) => null);

Future<List<MusicTrack>> _search(
  List<MusicTrack> tracks,
  String query,
  ScanCancellation cancellation,
) async => tracks.length > 180
    ? runHomeSearchWorker(() => searchHomeMusic(tracks, query), cancellation)
    : searchHomeMusic(tracks, query);
