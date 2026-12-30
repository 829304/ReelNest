import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/features/collections/application/manual_video_collection_providers.dart';
import 'package:reelnest/features/collections/application/manual_video_collection_ui_providers.dart';
import 'package:reelnest/features/collections/data/manual_video_collection_repository.dart';
import 'package:reelnest/features/collections/presentation/manual_video_collection_menu.dart';
import 'package:reelnest/features/collections/presentation/manual_video_collection_detail_page.dart';
import 'package:reelnest/features/home/data/home_repository.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/data/url_video_repository.dart';
import 'package:reelnest/features/sources/domain/emby_library.dart';
import 'package:reelnest/features/sources/presentation/source_library_page.dart';
import 'package:reelnest/storage/library_database.dart';

import 'support/test_database.dart';

Future<void> seedSource(
  SourceRepository sources,
  String id,
  MediaSourceKind kind,
) async {
  await sources.add(
    sourceId: id,
    kind: MediaSourceKind.emby,
    name: id,
    location: 'emby://fixture/$id',
  );
  await sources.database.customStatement(
    'UPDATE sources SET kind=? WHERE id=?',
    [kind.name, id],
  );
}

Future<MediaIdentity> seedMedia(
  SourceRepository sources,
  String source,
  String id, {
  String type = 'movie',
  String? parent,
}) async {
  await sources.database.customStatement(
    '''
    INSERT INTO media(source_id,local_id,title,type,bytes,modified,identity_kind,parent_id)
    VALUES (?,?,?,?,1,1,'video',?)
  ''',
    [source, id, id, type, parent],
  );
  return (sourceId: source, localId: id);
}

void main() {
  late SourceRepository sources;
  late ManualVideoCollectionRepository repository;
  late HomeRepository home;

  setUp(() async {
    final database = memoryLibraryDatabase();
    sources = SourceRepository(database: database, adapters: {});
    repository = ManualVideoCollectionRepository(database);
    home = HomeRepository(sources);
    await seedSource(sources, 'local', MediaSourceKind.localFolder);
  });
  tearDown(() async {
    await repository.close();
    await sources.close();
  });

  test(
    'cross-source membership is ordered, deduplicated and eligibility checked',
    () async {
      await seedSource(sources, 'nas', MediaSourceKind.mountedNas);
      await seedSource(sources, 'remote', MediaSourceKind.emby);
      final movie = await seedMedia(sources, 'local', 'same');
      final nasMovie = await seedMedia(sources, 'nas', 'same');
      final episode = await seedMedia(
        sources,
        'local',
        'episode',
        type: 'episode',
        parent: 'same',
      );
      final private = await seedMedia(
        sources,
        'local',
        'vault',
        type: 'private',
      );
      final child = await seedMedia(
        sources,
        'local',
        'private-episode',
        type: 'episode',
        parent: 'vault',
      );
      final music = await seedMedia(sources, 'local', 'song', type: 'music');
      final remote = await seedMedia(sources, 'remote', 'same');
      final urls = UrlVideoRepository(sources);
      await urls.add('https://example.test/clip.mp4', title: 'URL clip');
      final url = (await urls.list()).single.identity;
      final collection = await repository.create(
        name: '  周末片单 ',
        items: [
          movie,
          remote,
          nasMovie,
          movie,
          child,
          episode,
          private,
          music,
          url,
          (sourceId: 'local', localId: 'gone'),
        ],
      );
      expect(collection.name, '周末片单');
      expect(collection.showOnHome, isFalse);
      expect(collection.itemIds, [movie, nasMovie, episode, url]);
      final cards = (await home.manualCollectionCards(
        collectionId: collection.id,
      ))[collection.id]!;
      expect(cards.map((card) => card.item.identity), collection.itemIds);
      expect(cards.last.source.kind, MediaSourceKind.url);
      await repository.ensureEntry(collection.id, episode);
      await expectLater(
        repository.ensureEntry(collection.id, remote),
        throwsA(isA<SourceFailure>()),
      );

      final duplicate = await repository.add(collection.id, [
        nasMovie,
        episode,
      ]);
      expect(duplicate.itemIds, collection.itemIds);
      await expectLater(
        repository.add(collection.id, [remote]),
        throwsA(isA<SourceFailure>()),
      );
      await expectLater(
        repository.create(name: '无效选项', items: [remote]),
        throwsA(isA<SourceFailure>()),
      );
      expect((await repository.list()).single.itemIds, collection.itemIds);
      await repository.delete(collection.id);
      expect(await repository.list(), isEmpty);
      expect((await sources.media(movie)).identity, movie);
      expect((await urls.list()).single.identity, url);
    },
  );

  testWidgets(
    'context menu creates a collection and keeps the selected item after overlay closes',
    (tester) async {
      final movie = await seedMedia(sources, 'local', 'menu-movie');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (stableContext) => Center(
                  child: MenuAnchor(
                    menuChildren: [
                      ManualVideoCollectionAddMenuItem(
                        items: [movie],
                        actionContext: stableContext,
                      ),
                    ],
                    builder: (_, controller, _) => TextButton(
                      onPressed: controller.open,
                      child: const Text('菜单'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('加入集合'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新建集合并加入'));
      await tester.pumpAndSettle();
      expect(find.text('新建集合'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('manual-collection-name')),
        '菜单片单',
      );
      await tester.tap(find.byKey(const ValueKey('manual-collection-save')));
      await tester.pumpAndSettle();

      final saved = (await repository.list()).single;
      expect(saved.name, '菜单片单');
      expect(saved.itemIds, [movie]);
    },
  );

  testWidgets('sidebar opens a manual collection in the sources branch', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final movie = await seedMedia(sources, 'local', 'sidebar-movie');
    final container = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
    );
    final collection = await container
        .read(manualVideoCollectionRepositoryProvider)
        .create(name: '侧边栏合集', items: [movie]);
    final router = createRouter();
    addTearDown(router.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('我的合集'));
    await tester.tap(find.text('我的合集'));
    await tester.pumpAndSettle();
    for (var attempt = 0; attempt < 20; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find
          .byKey(ValueKey('manual-collection-sidebar-${collection.id}'))
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }
    final sidebar = find.byKey(
      ValueKey('manual-collection-sidebar-${collection.id}'),
    );
    await tester.ensureVisible(sidebar);
    await tester.pumpAndSettle();
    for (final label in ['在首页展示', '取消首页展示']) {
      await tester.tap(
        sidebar,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(find.text('删除集合'), findsOneWidget);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('侧边栏合集'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      router.routeInformationProvider.value.uri.path,
      '/collections/manual/${collection.id}',
    );
    expect(find.textContaining('按集合顺序整理专题片单'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    container.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('collection detail route is membership guarded', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final movie = await seedMedia(sources, 'local', 'guarded-movie');
    final container = ProviderContainer(
      overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
    );
    addTearDown(container.dispose);
    final collection = await container
        .read(manualVideoCollectionRepositoryProvider)
        .create(name: '受保护合集', items: [movie]);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: ManualVideoCollectionDetailPage(
              collectionId: collection.id,
              identity: movie,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('media-detail-header')), findsOneWidget);

    await container.read(manualVideoCollectionRepositoryProvider).remove(
      collection.id,
      [movie],
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const ValueKey('manual-collection-route-error')),
      findsOneWidget,
    );
  });

  testWidgets(
    'manual collection page renders saved order and reports a deleted route',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final first = await seedMedia(sources, 'local', 'first');
      final second = await seedMedia(sources, 'local', 'second');
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      addTearDown(container.dispose);
      final collection = await container
          .read(manualVideoCollectionRepositoryProvider)
          .create(name: '周末合集', items: [second, first]);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SourceLibraryPage.manual(collectionId: collection.id),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('周末合集'), findsOneWidget);
      expect(find.textContaining('按集合顺序整理专题片单'), findsOneWidget);
      expect(find.byKey(ValueKey(second)), findsOneWidget);
      expect(find.byKey(ValueKey(first)), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(ValueKey(second))).dx,
        lessThan(tester.getTopLeft(find.byKey(ValueKey(first))).dx),
      );
      await tester.tap(find.byKey(const ValueKey('local-library-sort-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('集合顺序'));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byKey(ValueKey(first))).dx,
        lessThan(tester.getTopLeft(find.byKey(ValueKey(second))).dx),
      );

      await container
          .read(manualVideoCollectionRepositoryProvider)
          .delete(collection.id);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('manual-collection-removed')),
        findsOneWidget,
      );
      expect(find.text('此集合已删除。'), findsOneWidget);
    },
  );

  test('moves keep selection order and concurrent edits do not overwrite each other', () async {
    final ids = [
      for (final letter in ['a', 'b', 'c', 'd', 'e'])
        await seedMedia(sources, 'local', letter),
    ];
    final [a, b, c, d, e] = ids;
    final collection = await repository.create(name: '', items: ids.take(4));
    expect(collection.name, '新集合');
    expect(
      collection.reorderedItemIds([d, b], ManualVideoCollectionMove.moveToTop),
      [b, d, a, c],
    );
    expect(
      collection.reorderedItemIds([
        d,
        b,
      ], ManualVideoCollectionMove.moveToBottom),
      [a, c, b, d],
    );
    expect(
      collection.reorderedItemIds([d, b], ManualVideoCollectionMove.moveUp),
      [b, a, d, c],
    );
    expect(
      collection.reorderedItemIds([b, c], ManualVideoCollectionMove.moveDown),
      [a, d, b, c],
    );

    await Future.wait([
      repository.update(collection.id, name: '改名'),
      repository.add(collection.id, [e]),
      repository.reorder(collection.id, [
        b,
        d,
      ], ManualVideoCollectionMove.moveToTop),
      repository.update(collection.id, showOnHome: true),
    ]);
    final saved = (await repository.list()).single;
    expect(saved.name, '改名');
    expect(saved.showOnHome, isTrue);
    expect(saved.itemIds, [b, d, a, c, e]);
    expect((await repository.remove(saved.id, [b, e])).itemIds, [d, a, c]);
  });

  test('preview limit applies after visibility; published references follow source removal', () async {
    await seedSource(sources, 'other', MediaSourceKind.localFolder);
    final hiddenLater = await seedMedia(sources, 'other', 'hide-me');
    final movies = [
      for (var i = 0; i < 14; i++)
        await seedMedia(sources, 'local', 'movie-$i'),
    ];
    final shown = await repository.create(
      name: '在首页',
      items: [hiddenLater, ...movies],
      showOnHome: true,
    );
    final hidden = await repository.create(name: '仅侧栏', items: [movies.first]);
    await sources.database.customStatement(
      "UPDATE sources SET media_type='private' WHERE id='other'",
    );

    final previews = await home.manualCollectionCards(
      publishedOnly: true,
      limit: 12,
    );
    expect(previews.keys, [shown.id]);
    expect(
      previews[shown.id]!.map((card) => card.item.identity),
      movies.take(12),
    );
    expect(
      (await home.manualCollectionCards(
        limit: 1,
      ))[hidden.id]!.single.item.identity,
      movies.first,
    );
    await expectLater(
      repository.ensureEntry(shown.id, hiddenLater),
      throwsA(isA<SourceFailure>()),
    );

    await sources.remove('local');
    expect(
      await home.manualCollectionCards(publishedOnly: true, limit: 12),
      isEmpty,
    );
    expect(
      (await repository.list())
          .singleWhere((value) => value.id == hidden.id)
          .itemIds,
      isEmpty,
    );
    expect(
      (await repository.list())
          .singleWhere((value) => value.id == shown.id)
          .itemIds,
      [hiddenLater],
    );
    await sources.remove('other');
    expect(
      (await repository.list()).every((value) => value.itemIds.isEmpty),
      isTrue,
    );
  });

  test(
    'watchers refresh membership after repository edits and URL deletion',
    () async {
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      final subscription = container.listen(
        manualVideoCollectionsProvider,
        (_, _) {},
      );
      addTearDown(() {
        subscription.close();
        container.dispose();
      });
      await container.read(sidebarSourcesProvider.future);
      expect(
        await container.read(manualVideoCollectionsProvider.future),
        isEmpty,
      );
      final urls = UrlVideoRepository(sources);
      await urls.add('https://example.test/clip.mp4');
      final url = (await urls.list()).single.identity;
      final collection = await container
          .read(manualVideoCollectionRepositoryProvider)
          .create(name: 'Test', items: [url]);
      await container.pump();
      await container.read(sidebarSourcesProvider.future);
      expect(
        (await container.read(manualVideoCollectionsProvider.future)).single.id,
        collection.id,
      );
      final provider = manualVideoCollectionEntriesProvider(collection.id);
      final entries = container.listen(provider, (_, _) {});
      addTearDown(entries.close);
      expect((await container.read(provider.future)).single.item.identity, url);
      await urls.remove({url});
      await container.pump();
      await container.read(sidebarSourcesProvider.future);
      expect(
        (await container.read(manualVideoCollectionsProvider.future))
            .single
            .itemIds,
        isEmpty,
      );
      expect(await container.read(provider.future), isEmpty);
    },
  );

  test('a failed replacement keeps the previous sequence', () async {
    final a = await seedMedia(sources, 'local', 'a');
    final b = await seedMedia(sources, 'local', 'b');
    final collection = await repository.create(name: '原顺序', items: [a]);
    await sources.database.customStatement('''
      CREATE TEMP TRIGGER fail_collection_write
      BEFORE INSERT ON video_manual_collection_items WHEN NEW.local_id='b'
      BEGIN SELECT RAISE(ABORT, 'fixture failure'); END
    ''');
    await expectLater(repository.add(collection.id, [b]), throwsException);
    expect((await repository.list()).single.itemIds, [a]);
  });

  test(
    'large collection projection keeps all members in their saved order',
    () async {
      final ids = await sources.database.transaction(
        () async => [
          for (var i = 0; i < 185; i++)
            await seedMedia(sources, 'local', 'film-$i'),
        ],
      );
      final collection = await repository.create(
        name: '较大集合',
        items: ids.reversed,
      );
      final cards = await home.manualCollectionCards(
        collectionId: collection.id,
      );
      expect(
        cards[collection.id]!.map((card) => card.item.identity),
        ids.reversed,
      );
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      final query = manualVideoCollectionLibraryProvider((
        collectionId: collection.id,
        settings: const VideoLibrarySettings(reverse: true),
        collectionOrder: true,
      ));
      final subscription = container.listen(query, (_, _) {});
      addTearDown(() {
        subscription.close();
        container.dispose();
      });
      final filtered = await container.read(query.future);
      expect(filtered.map((entry) => entry.item.identity), ids);
    },
  );

  test(
    'collection order and publication persist when the database reopens',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'reelnest-collection-test-',
      );
      final file = File(p.join(directory.path, 'library.sqlite'));
      addTearDown(() async {
        await file.delete();
        await directory.delete();
      });
      final first = SourceRepository(
        database: LibraryDatabase(NativeDatabase(file)),
        adapters: {},
      );
      final writer = ManualVideoCollectionRepository(first.database);
      late ManualVideoCollection saved;
      try {
        await seedSource(first, 'files', MediaSourceKind.localFolder);
        final a = await seedMedia(first, 'files', 'a');
        final b = await seedMedia(first, 'files', 'b');
        final created = await writer.create(
          name: '片单',
          items: [a, b],
          showOnHome: true,
        );
        saved = await writer.reorder(created.id, [
          b,
        ], ManualVideoCollectionMove.moveToTop);
      } finally {
        await writer.close();
        await first.close();
      }
      final reopened = LibraryDatabase(NativeDatabase(file));
      final reader = ManualVideoCollectionRepository(reopened);
      try {
        final restored = (await reader.list()).single;
        expect(restored.id, saved.id);
        expect(restored.itemIds, saved.itemIds);
        expect(restored.showOnHome, isTrue);
      } finally {
        await reader.close();
        await reopened.close();
      }
    },
  );
}
