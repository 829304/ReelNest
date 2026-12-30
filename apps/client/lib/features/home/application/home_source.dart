import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/source_providers.dart';
import '../data/home_repository.dart';
import '../domain/home_music.dart';

bool get usesDesktopShell => switch (defaultTargetPlatform) {
  TargetPlatform.windows ||
  TargetPlatform.macOS ||
  TargetPlatform.linux => true,
  _ => false,
};

bool isHomeSource(MediaSource source) =>
    HomeRepository.accepts(source) || homeAcceptsMusic(source);

final homeSourceIdProvider = NotifierProvider<HomeSourceId, String?>(
  HomeSourceId.new,
);

class HomeSourceId extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String id) => state = id;
}

/// Restrict only the home board. Search, management and the tree keep their
/// original source list, including when a selected server disappears.
final homeSourcesProvider = Provider((ref) {
  final all = ref.watch(sidebarSourcesProvider);
  if (!usesDesktopShell) return all;
  final id = ref.watch(homeSourceIdProvider);
  return all.whenData((sources) {
    final eligible = sources.where(isHomeSource);
    final current =
        eligible.where((s) => s.id == id).firstOrNull ?? eligible.firstOrNull;
    return <MediaSource>[?current];
  });
});
