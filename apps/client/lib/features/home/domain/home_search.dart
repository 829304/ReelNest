import 'dart:convert';

import '../../../domain/media_source.dart';
import '../../../domain/media_order.dart';
import 'home_snapshot.dart';

/// Configuration is part of the provider key: retained AsyncLoading data from
/// another account, location or library selection must never enter this search.
String homeSearchScope(MediaSource source) => jsonEncode([
  source.id,
  source.kind.name,
  source.location,
  source.mediaType.name,
  source.updatedAt.millisecondsSinceEpoch,
  source.lastScan?.millisecondsSinceEpoch,
  source.options.toJson(),
]);

enum HomeSearchGroup {
  movie('电影'),
  tvShow('电视剧'),
  anime('动漫'),
  documentary('纪录片'),
  variety('综艺'),
  other('其他');

  const HomeSearchGroup(this.title);
  final String title;
  static HomeSearchGroup of(HomeVideo video) =>
      values.where((g) => g.name == video.item.displayType).firstOrNull ??
      other;
}

class HomeSearchState {
  const HomeSearchState({
    this.groups = const {},
    this.loading = false,
    this.partial = false,
    this.errors = const {},
  });
  final Map<HomeSearchGroup, List<HomeVideo>> groups;
  final bool loading, partial;
  final Map<String, String> errors;
  int get count =>
      groups.values.fold(0, (count, items) => count + items.length);

  // Only sort keys cross the isolate boundary. Map offsets back to the same
  // cards held by the per-source index, including on partial refreshes.
  static Map<HomeSearchGroup, List<int>> Function() orderWork(
    List<HomeVideo> items,
  ) {
    final keys = [
      for (final v in items)
        (
          id: v.item.identity,
          title: v.item.title,
          group: HomeSearchGroup.of(v),
        ),
    ];
    return () {
      final groups = <HomeSearchGroup, List<int>>{};
      final unique = {for (var i = 0; i < keys.length; i++) keys[i].id: i};
      for (final i in unique.values) {
        (groups[keys[i].group] ??= []).add(i);
      }
      final compareTitles = libraryTitleSorter();
      for (final group in groups.values) {
        group.sort((i, j) {
          final a = keys[i], b = keys[j];
          final title = compareTitles(a.title, b.title);
          if (title != 0) return title;
          final source = a.id.sourceId.compareTo(b.id.sourceId);
          return source != 0 ? source : a.id.localId.compareTo(b.id.localId);
        });
      }
      return groups;
    };
  }

  static HomeSearchState merge(
    List<HomeVideo> items, {
    required bool loading,
    required bool partial,
    required Map<String, String> errors,
    Map<HomeSearchGroup, List<int>>? order,
  }) {
    final groups = order ?? orderWork(items)();
    return HomeSearchState(
      groups: Map<HomeSearchGroup, List<HomeVideo>>.unmodifiable({
        for (final type in HomeSearchGroup.values)
          if (groups.containsKey(type))
            type: List<HomeVideo>.unmodifiable(
              groups[type]!.map((i) => items[i]),
            ),
      }),
      loading: loading,
      partial: partial,
      errors: Map.unmodifiable(errors),
    );
  }
}
