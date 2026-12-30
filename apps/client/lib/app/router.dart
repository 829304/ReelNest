import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/home/presentation/home_page.dart';
import '../features/home/presentation/home_collection_page.dart';
import '../features/home/domain/home_snapshot.dart';
import '../features/home/presentation/home_detail_page.dart';
import '../features/health/presentation/library_health_page.dart';
import '../features/music/domain/music_library.dart';
import '../features/music/presentation/music_library_page.dart';
import '../features/music/presentation/music_playlists_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/vault/presentation/vault_page.dart';
import '../features/sources/presentation/sources_page.dart';
import '../features/sources/presentation/source_library_page.dart';
import '../features/sources/presentation/local_media_detail_page.dart';
import '../features/sources/application/public_video_library_providers.dart';
import '../features/sources/presentation/public_video_detail_page.dart';
import '../features/collections/presentation/manual_video_collection_detail_page.dart';
import '../features/collections/presentation/smart_video_collection_detail_page.dart';
import '../shell/app_shell.dart';
import '../features/home/application/home_source.dart';
import '../shell/desktop_toolbar.dart';
import '../features/sources/presentation/emby_task_center.dart';
import '../features/sources/domain/emby_library.dart';
import '../features/home/presentation/ios/ios_home_navigation.dart';
import '../features/home/presentation/ios/ios_home_page.dart';
import '../features/home/presentation/ios/ios_home_collection_page.dart';
import '../features/home/presentation/ios/ios_media_detail_page.dart';
import '../features/playback/presentation/ios/ios_player_page.dart';
import '../features/sources/presentation/ios/ios_library_page.dart';
import '../features/sources/presentation/ios/ios_media_browse_page.dart';
import '../features/search/presentation/ios/ios_search_page.dart';
import '../features/recent/presentation/ios/ios_recent_page.dart';
import '../features/settings/presentation/ios/ios_settings_page.dart';
import '../platform/app_platform.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = createRouter();
  ref.onDispose(router.dispose);
  return router;
});

GoRouter createRouter({String initialLocation = '/', bool? ios}) {
  final useIosRoutes = ios ?? usesIosInterface;
  return GoRouter(
    initialLocation: initialLocation,
    routes: [
      if (useIosRoutes) ...[
        _iosShellRoute(),
        _iosMediaPreviewRoute(),
        _iosCollectionRoute(),
        _iosBrowseRoute(),
        _iosPlayerRoute(),
      ] else
        _desktopShellRoute(),
    ],
  );
}

GoRoute _iosMediaPreviewRoute() => GoRoute(
  path: '/media/:sourceId/:mediaKey',
  builder: (context, state) {
    final identity = iosMediaPreviewIdentity(
      sourceId: state.pathParameters['sourceId']!,
      mediaKey: state.pathParameters['mediaKey']!,
    );
    final extra = state.extra;
    if (identity == null || extra is! HomeVideo) {
      return const IosMediaPreviewInvalidPage();
    }
    final episode = state.uri.queryParameters['episode'];
    final season = int.tryParse(state.uri.queryParameters['season'] ?? '');
    return IosMediaDetailPage(
      key: state.pageKey,
      video: extra,
      initialEpisodeId: episode == null || episode.isEmpty ? null : episode,
      initialSeasonNumber: season,
    );
  },
);

GoRoute _iosCollectionRoute() => GoRoute(
  path: '/collection/:sourceId/:collection',
  builder: (context, state) {
    final sourceId = state.pathParameters['sourceId'] ?? '';
    final collection = HomeCollection.values
        .where((value) => value.name == state.pathParameters['collection'])
        .firstOrNull;
    if (sourceId.isEmpty || collection == null) {
      return const Center(child: Text('内容列表地址无效'));
    }
    final extra = state.extra;
    final args = extra is IosCollectionArgs ? extra : null;
    final title = state.uri.queryParameters['title'];
    return IosHomeCollectionPage(
      key: state.pageKey,
      sourceId: sourceId,
      collection: collection,
      title: title == null || title.isEmpty ? collection.title : title,
      sourceName: args?.sourceName,
      initialItems: args?.initialItems,
    );
  },
);

GoRoute _iosBrowseRoute() => GoRoute(
  path: '/browse/:sourceId',
  builder: (context, state) {
    final sourceId = state.pathParameters['sourceId'] ?? '';
    if (sourceId.isEmpty) {
      return const Center(child: Text('媒体库地址无效'));
    }
    final query = state.uri.queryParameters;
    final filter = LibraryWatchFilter.values
        .where((value) => value.name == query['filter'])
        .firstOrNull;
    final sort = VideoLibrarySort.values
        .where((value) => value.name == query['sort'])
        .firstOrNull;
    return IosMediaBrowsePage(
      key: state.pageKey,
      sourceId: sourceId,
      initialLibraryId: query['library'],
      title: query['title'],
      initialFilter: filter,
      initialSort: sort,
      initialGenre: query['genre'],
    );
  },
);

GoRoute _iosPlayerRoute() => GoRoute(
  path: '/player',
  builder: (context, state) {
    final extra = state.extra;
    if (extra is! IosPlaybackRequest) {
      return const IosPlayerInvalidPage();
    }
    return IosPlayerPage(key: state.pageKey, request: extra);
  },
);

StatefulShellRoute _iosShellRoute() => StatefulShellRoute.indexedStack(
  builder: (context, state, shell) => AppShell(navigationShell: shell),
  branches: [
    StatefulShellBranch(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const IosHomePage()),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/sources',
          builder: (context, state) => const IosLibraryPage(),
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/recent',
          builder: (context, state) => const IosRecentPage(),
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/settings',
          builder: (context, state) => const IosSettingsPage(),
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/search',
          builder: (context, state) => const IosSearchPage(),
        ),
      ],
    ),
  ],
);

StatefulShellRoute _desktopShellRoute() => StatefulShellRoute.indexedStack(
  builder: (context, state, shell) => AppShell(navigationShell: shell),
  branches: [
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const HomePage(),
          routes: [
            if (usesDesktopShell)
              GoRoute(
                path: 'search',
                builder: (_, _) => const DesktopSearchResults(),
              ),
            GoRoute(
              path: 'home/collection/:collection',
              builder: (context, state) {
                final collection = HomeCollection.values
                    .where((c) => c.name == state.pathParameters['collection'])
                    .firstOrNull;
                return collection == null
                    ? const Center(child: Text('首页分类无效。'))
                    : HomeCollectionPage(
                        key: state.pageKey,
                        collection: collection,
                        global: state.uri.queryParameters['scope'] == 'global',
                      );
              },
            ),
            GoRoute(
              path: 'home/media/:sourceId/:mediaKey',
              builder: (context, state) {
                try {
                  final localId = utf8.decode(
                    base64Url.decode(
                      base64Url.normalize(state.pathParameters['mediaKey']!),
                    ),
                  );
                  return HomeDetailPage(
                    key: state.pageKey,
                    identity: (
                      sourceId: state.pathParameters['sourceId']!,
                      localId: localId,
                    ),
                  );
                } on FormatException {
                  return const Center(child: Text('媒体地址无效。'));
                }
              },
            ),
          ],
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/sources',
          builder: (context, state) => const SourcesPage(),
          routes: [
            GoRoute(
              path: 'vault',
              builder: (context, state) => const VaultPage(),
            ),
            GoRoute(
              path: ':sourceId',
              builder: (context, state) => SourceLibraryPage(
                key: state.pageKey,
                sourceId: state.pathParameters['sourceId']!,
                libraryId: state.uri.queryParameters['library'],
                musicSection: _musicSection(state),
                section:
                    EmbyVideoSection.values
                        .where(
                          (s) => s.name == state.uri.queryParameters['section'],
                        )
                        .firstOrNull ??
                    EmbyVideoSection.videos,
              ),
              routes: [
                GoRoute(
                  path: 'music',
                  builder: (context, state) => EmbyMusicLibraryPage(
                    key: state.pageKey,
                    sourceId: state.pathParameters['sourceId']!,
                    initialSection: _musicSection(state),
                  ),
                ),
                GoRoute(
                  name: 'local-media-detail',
                  path: 'media/:mediaKey',
                  builder: (context, state) {
                    try {
                      final localId = utf8.decode(
                        base64Url.decode(
                          base64Url.normalize(
                            state.pathParameters['mediaKey']!,
                          ),
                        ),
                      );
                      return LocalMediaDetailPage(
                        key: state.pageKey,
                        identity: (
                          sourceId: state.pathParameters['sourceId']!,
                          localId: localId,
                        ),
                      );
                    } on FormatException {
                      return const Center(child: Text('媒体地址无效。'));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
        GoRoute(
          path: '/library/:category',
          builder: (context, state) {
            final category = PublicVideoCategory.values
                .where(
                  (value) => value.name == state.pathParameters['category'],
                )
                .firstOrNull;
            return category == null
                ? const InvalidPublicVideoRoutePage()
                : SourceLibraryPage.public(
                    key: state.pageKey,
                    category: category,
                  );
          },
          routes: [
            GoRoute(
              name: 'public-media-detail',
              path: 'media/:sourceId/:mediaKey',
              builder: (context, state) {
                try {
                  final category = PublicVideoCategory.values
                      .where(
                        (value) =>
                            value.name == state.pathParameters['category'],
                      )
                      .firstOrNull;
                  if (category == null) {
                    return const InvalidPublicVideoRoutePage();
                  }
                  final localId = utf8.decode(
                    base64Url.decode(
                      base64Url.normalize(state.pathParameters['mediaKey']!),
                    ),
                  );
                  return PublicVideoDetailPage(
                    key: state.pageKey,
                    category: category,
                    identity: (
                      sourceId: state.pathParameters['sourceId']!,
                      localId: localId,
                    ),
                  );
                } on FormatException {
                  return const Center(child: Text('媒体地址无效。'));
                }
              },
            ),
          ],
        ),
        GoRoute(
          path: '/collections/manual/:collectionId',
          builder: (context, state) => SourceLibraryPage.manual(
            key: state.pageKey,
            collectionId: state.pathParameters['collectionId']!,
          ),
          routes: [
            GoRoute(
              name: 'manual-collection-media-detail',
              path: 'media/:sourceId/:mediaKey',
              builder: (context, state) {
                try {
                  final localId = utf8.decode(
                    base64Url.decode(
                      base64Url.normalize(state.pathParameters['mediaKey']!),
                    ),
                  );
                  return ManualVideoCollectionDetailPage(
                    key: state.pageKey,
                    collectionId: state.pathParameters['collectionId']!,
                    identity: (
                      sourceId: state.pathParameters['sourceId']!,
                      localId: localId,
                    ),
                  );
                } on FormatException {
                  return const Center(child: Text('媒体地址无效。'));
                }
              },
            ),
          ],
        ),
        GoRoute(
          path: '/collections/smart/:collectionId',
          builder: (context, state) => SourceLibraryPage.smart(
            key: state.pageKey,
            collectionId: state.pathParameters['collectionId']!,
          ),
          routes: [
            GoRoute(
              name: 'smart-collection-media-detail',
              path: 'media/:sourceId/:mediaKey',
              builder: (context, state) {
                try {
                  final localId = utf8.decode(
                    base64Url.decode(
                      base64Url.normalize(state.pathParameters['mediaKey']!),
                    ),
                  );
                  return SmartVideoCollectionDetailPage(
                    key: state.pageKey,
                    collectionId: state.pathParameters['collectionId']!,
                    identity: (
                      sourceId: state.pathParameters['sourceId']!,
                      localId: localId,
                    ),
                  );
                } on FormatException {
                  return const Center(child: Text('媒体地址无效。'));
                }
              },
            ),
          ],
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/music',
          builder: (context, state) =>
              const MusicLibraryPage(section: MusicLibrarySection.songs),
          routes: [
            GoRoute(
              path: 'playlists',
              builder: (context, state) => const MusicPlaylistsPage(),
            ),
            GoRoute(
              path: ':section',
              builder: (context, state) {
                final section = MusicLibrarySection.values
                    .where(
                      (value) => value.name == state.pathParameters['section'],
                    )
                    .firstOrNull;
                return section == null
                    ? const Center(child: Text('音乐分类无效。'))
                    : MusicLibraryPage(key: state.pageKey, section: section);
              },
            ),
          ],
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/health',
          builder: (context, state) => const LibraryHealthPage(),
          routes: [
            GoRoute(
              path: 'tasks',
              builder: (context, state) => const EmbyTaskCenterPage(),
            ),
          ],
        ),
      ],
    ),
    StatefulShellBranch(
      routes: [
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsPage(),
        ),
      ],
    ),
  ],
);

MusicLibrarySection _musicSection(GoRouterState state) =>
    MusicLibrarySection.values
        .where(
          (section) => section.name == state.uri.queryParameters['section'],
        )
        .firstOrNull ??
    MusicLibrarySection.songs;
