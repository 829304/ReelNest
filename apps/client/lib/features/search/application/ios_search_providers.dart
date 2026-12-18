import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../home/application/home_search_providers.dart';
import '../../home/data/home_search_worker.dart';
import '../../home/domain/home_search.dart';
import '../../home/domain/home_snapshot.dart';
import '../../sources/application/source_providers.dart';

typedef IosSearchKey = ({String query, String scope});

/// Stable scope fingerprint for the iOS cross-source search. Only remote video
/// sources supported on iOS participate; local, URL, FTP and music rows never
/// enter the search.
String iosSearchScope(Iterable<MediaSource> sources) => sources
    .where((source) => source.kind.isRemoteVideoSource)
    .map(homeSearchScope)
    .join('\n');

final iosSearchProvider = FutureProvider.autoDispose
    .family<HomeSearchState, IosSearchKey>((ref, key) async {
      final cancellation = ScanCancellation();
      ref.onDispose(cancellation.cancel);
      final query = key.query;
      if (query.trim().isEmpty) return const HomeSearchState();
      final sources = ref.watch(sidebarSourcesProvider);
      final remote = (sources.value ?? const <MediaSource>[]).where(
        (source) => source.kind.isRemoteVideoSource,
      );
      final items = <HomeVideo>[];
      final errors = <String, String>{};
      var loading = sources.isLoading, partial = false;
      if (sources.hasError) {
        errors['sources'] = sourceErrorMessage(sources.error!);
      }
      for (final source in remote) {
        // Matching desktop behavior: a not-yet-complete remote snapshot can
        // still return loaded rows, flagged as partial.
        partial |= source.lastScan == null;
        final result = ref.watch(
          homeSearchSourceProvider((
            sourceId: source.id,
            scope: homeSearchScope(source),
            query: query,
          )),
        );
        loading |= result.isLoading;
        items.addAll(result.value ?? const []);
        if (result.hasError) {
          errors[source.id] =
              '${source.name}：${sourceErrorMessage(result.error!)}';
        }
      }
      final order = items.length > 180
          ? await runHomeSearchWorker(
              HomeSearchState.orderWork(items),
              cancellation,
            )
          : null;
      return HomeSearchState.merge(
        items,
        order: order,
        loading: loading,
        partial: partial,
        errors: errors,
      );
    }, retry: (_, _) => null);
