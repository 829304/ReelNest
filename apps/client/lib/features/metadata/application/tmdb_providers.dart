import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../player/playback_diagnostics.dart';
import '../../../domain/automatic_scan_interval.dart';
import '../../sources/application/source_providers.dart';
import '../data/tmdb_artwork_store.dart';
import '../data/tmdb_client.dart';
import '../data/tmdb_settings_repository.dart';
import '../domain/tmdb_models.dart';
import '../domain/tmdb_match_tolerance.dart';
import 'tmdb_video_service.dart';

final tmdbSettingsRepositoryProvider = Provider<TmdbSettingsRepository>(
  (ref) => TmdbSettingsRepository(ref.watch(sourceRepositoryProvider).database),
);
final tmdbSettingsProvider =
    AsyncNotifierProvider<TmdbSettingsController, TmdbSettings>(
      TmdbSettingsController.new,
      retry: (_, _) => null,
    );

class TmdbSettingsController extends AsyncNotifier<TmdbSettings> {
  Future<void> _pending = Future.value();
  @override
  Future<TmdbSettings> build() =>
      ref.watch(tmdbSettingsRepositoryProvider).read();
  Future<void> _change(Future<void> Function(TmdbSettingsRepository) change) {
    final work = _pending.then((_) async {
      try {
        await future;
      } catch (_) {
        /* Explicit edits may repair configuration. */
      }
      if (!ref.mounted) throw const SourceFailure('设置页面已关闭。');
      final repository = ref.read(tmdbSettingsRepositoryProvider);
      await change(repository);
      final value = await repository.read();
      if (ref.mounted) state = AsyncData(value);
    });
    _pending = work.catchError((Object _) {});
    return work;
  }

  Future<void> saveCredential(String value) =>
      _change((repository) => repository.saveCredential(value));
  Future<void> setAutomaticMatchInterval(AutomaticScanInterval value) =>
      _change((repository) => repository.setAutomaticMatchInterval(value));
  Future<void> setMatchTolerance(TmdbMatchTolerance value) =>
      _change((repository) => repository.setMatchTolerance(value));
  Future<void> setLanguage(String value) =>
      _change((repository) => repository.setLanguage(value));
}

final tmdbClientProvider = Provider<TmdbClient>((ref) {
  final client = TmdbClient();
  ref.onDispose(client.close);
  return client;
});
final tmdbArtworkStoreProvider = Provider<TmdbArtworkStore>(
  (_) => TmdbArtworkStore(),
);
final tmdbMovieServiceProvider = Provider<TmdbVideoService>((ref) {
  final service = TmdbVideoService(
    sources: ref.watch(sourceRepositoryProvider),
    settings: ref.watch(tmdbSettingsRepositoryProvider),
    client: ref.watch(tmdbClientProvider),
    artwork: ref.watch(tmdbArtworkStoreProvider),
    onWriteFailure: (error, stack) =>
        PlaybackDiagnostics().begin().failure('nfo_write_failed', error, stack),
  );
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});
final tmdbMovieMetadataProvider = FutureProvider.autoDispose
    .family<TmdbMetadata?, MediaIdentity>((ref, identity) {
      ref.watch(sourceChangesProvider);
      return ref.watch(tmdbMovieServiceProvider).metadata(identity);
    }, retry: (_, _) => null);
final tmdbSeriesServiceProvider = Provider<TmdbVideoService>((ref) {
  final service = TmdbVideoService(
    sources: ref.watch(sourceRepositoryProvider),
    settings: ref.watch(tmdbSettingsRepositoryProvider),
    client: ref.watch(tmdbClientProvider),
    artwork: ref.watch(tmdbArtworkStoreProvider),
    onWriteFailure: (error, stack) =>
        PlaybackDiagnostics().begin().failure('nfo_write_failed', error, stack),
    kind: TmdbMediaKind.tv,
  );
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});
final tmdbSeriesMetadataProvider = FutureProvider.autoDispose
    .family<TmdbMetadata?, MediaIdentity>((ref, identity) {
      ref.watch(sourceChangesProvider);
      return ref.watch(tmdbSeriesServiceProvider).metadata(identity);
    }, retry: (_, _) => null);
final tmdbDetailSupplementProvider = FutureProvider.autoDispose
    .family<
      List<String>,
      ({MediaIdentity identity, TmdbMediaKind kind, int tmdbId})
    >((ref, key) {
      final token = ScanCancellation();
      ref.onDispose(token.cancel);
      final service = ref.watch(
        key.kind == TmdbMediaKind.tv
            ? tmdbSeriesServiceProvider
            : tmdbMovieServiceProvider,
      );
      return service.supplementDetails(
        key.identity,
        expectedTmdbId: key.tmdbId,
        skipChecked: true,
        cancellation: token,
      );
    }, retry: (_, _) => null);

final tmdbEpisodeMetadataProvider = FutureProvider.autoDispose
    .family<TmdbEpisodeMetadata?, MediaIdentity>((ref, identity) {
      ref.watch(sourceChangesProvider);
      return ref.watch(tmdbSeriesServiceProvider).episodeMetadata(identity);
    }, retry: (_, _) => null);
final tmdbDetailArtworkBytesProvider = FutureProvider.autoDispose
    .family<Uint8List, String>((ref, url) {
      final token = ScanCancellation();
      ref.onDispose(token.cancel);
      return ref.watch(tmdbClientProvider).artwork(url, token);
    }, retry: (_, _) => null);

final tmdbPersonWorksProvider = FutureProvider.autoDispose
    .family<List<TmdbPersonWork>, int>((ref, personId) async {
      ref.watch(sourceChangesProvider);
      final values = <TmdbPersonWork>[
        ...await ref.watch(tmdbMovieServiceProvider).personWorks(personId),
        ...await ref.watch(tmdbSeriesServiceProvider).personWorks(personId),
      ];
      final seen = <MediaIdentity>{};
      values.removeWhere((value) => !seen.add(value.item.identity));
      values.sort((a, b) {
        final year = (b.item.year ?? 0).compareTo(a.item.year ?? 0);
        return year != 0 ? year : a.item.title.compareTo(b.item.title);
      });
      return List.unmodifiable(values);
    }, retry: (_, _) => null);

final tmdbPersonDetailProvider = FutureProvider.autoDispose
    .family<TmdbPersonDetail, int>((ref, personId) async {
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      final settings = ref.watch(tmdbSettingsRepositoryProvider);
      final configuration = await settings.read();
      return ref
          .watch(tmdbClientProvider)
          .person(
            personId,
            credential: await settings.credential(),
            language: configuration.language,
            cancellation: cancellation,
          );
    }, retry: (_, _) => null);

final tmdbArtworkFileProvider = FutureProvider.autoDispose.family<File, String>(
  (ref, reference) => ref.watch(tmdbArtworkStoreProvider).file(reference),
  retry: (_, _) => null,
);
