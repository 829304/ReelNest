import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:reelnest/app/router.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/source_media_type.dart';
import 'package:reelnest/features/collections/application/manual_video_collection_providers.dart';
import 'package:reelnest/features/collections/application/smart_video_collection_providers.dart';
import 'package:reelnest/features/home/application/home_layout_provider.dart';
import 'package:reelnest/features/home/domain/home_layout.dart';
import 'package:reelnest/features/home/presentation/widgets/home_hero.dart';
import 'package:reelnest/features/home/presentation/widgets/home_layout_editor.dart';
import 'package:reelnest/features/home/presentation/widgets/home_video_row.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/sources/filesystem/file_source_adapter.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/ui/widgets/app_confirmation_dialog.dart';
import 'package:reelnest/ui/widgets/app_feedback.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('home layout and published collections survive reopening', (
    tester,
  ) async {
    await windowManager.ensureInitialized();
    await windowManager.setSize(const Size(1280, 800));
    await windowManager.show();
    final policy = binding.framePolicy;
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
    final root = await Directory.systemTemp.createTemp('reelnest-home-');
    addTearDown(() async {
      binding.framePolicy = policy;
      await root.delete(recursive: true);
    });
    final folder = await Directory('${root.path}/movies').create();
    final names = List.generate(13, (i) => 'Movie $i.mkv');
    for (final name in names) {
      await File('${folder.path}/$name').writeAsString('index only');
    }
    // Published strips and the footer can be below the sliver viewport.
    Finder key(String name) => find.byKey(ValueKey(name), skipOffstage: false);
    Future<void> waitFor(String stage, bool Function() ready) async {
      for (var i = 0; i < 160; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (ready()) return;
      }
      final labels = tester
          .widgetList<Text>(find.byType(Text))
          .map((text) => text.data)
          .whereType<String>()
          .toList();
      fail('Home timed out at $stage: $labels');
    }

    Future<void> tap(Finder target, {int buttons = kPrimaryButton}) async {
      await waitFor('$target mounted', () => target.evaluate().isNotEmpty);
      if (target.hitTestable().evaluate().isEmpty) {
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
      }
      await waitFor(
        '$target visible',
        () => target.hitTestable().evaluate().isNotEmpty,
      );
      await tester.tap(target, buttons: buttons, kind: PointerDeviceKind.mouse);
    }

    for (final reopen in [false, true]) {
      final sources = SourceRepository(
        database: LibraryDatabase(
          NativeDatabase.createInBackground(
            File('${root.path}/library.sqlite'),
            setup: LibraryDatabase.setup,
          ),
        ),
        adapters: {MediaSourceKind.localFolder: FileSourceAdapter()},
      );
      final container = ProviderContainer(
        overrides: [sourceRepositoryProvider.overrideWithValue(sources)],
      );
      final router = createRouter();
      try {
        final manual = container.read(manualVideoCollectionRepositoryProvider);
        final smart = container.read(smartVideoCollectionRepositoryProvider);
        if (!reopen) {
          final source = await sources.add(
            kind: MediaSourceKind.localFolder,
            mediaType: SourceMediaType.movie,
            name: 'Local',
            location: folder.path,
            minimumFileSize: 0,
          );
          await sources.scan(source.id);
          await manual.create(
            name: '手动片单',
            showOnHome: true,
            items: names.map((name) => (sourceId: source.id, localId: name)),
          );
          await smart.create(name: '智能片单', showOnHome: true);
        }
        final collection = (await manual.list()).single;
        expect(collection.itemIds, hasLength(names.length));
        final manualId = collection.id;
        final smartId = (await smart.list()).single.id;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(
              routerConfig: router,
              builder: (_, child) => AppFeedbackScope(child: child!),
            ),
          ),
        );
        Finder more(String id) => key('home-more-$id');
        await waitFor(
          'published rows',
          () =>
              more(manualId).evaluate().isNotEmpty &&
              more(smartId).evaluate().isNotEmpty &&
              container.read(homeLayoutProvider).ready,
        );
        final rows = tester
            .widgetList<HomeVideoRow>(
              find.byType(HomeVideoRow, skipOffstage: false),
            )
            .where(
              (row) =>
                  row.manualCollectionId != null ||
                  row.smartCollectionId != null,
            )
            .toList();
        expect(rows.first.manualCollectionId, manualId);
        expect(rows.last.smartCollectionId, smartId);
        expect(rows.map((row) => row.items.length), [12, 12]);
        final stats = find.byWidgetPredicate(
          (widget) =>
              widget is HomeEditableModule && widget.module == HomeModule.stats,
          skipOffstage: false,
        );
        if (!reopen) {
          final hero = find.byType(HomeHero);
          await waitFor('carousel', () => hero.evaluate().isNotEmpty);
          final next = tester.widget<HomeHero>(hero).board.hero[1];
          final center = tester.getCenter(hero);
          final pad = await tester.createGesture(
            kind: PointerDeviceKind.trackpad,
          );
          await pad.panZoomStart(center);
          await pad.panZoomUpdate(center, pan: const Offset(-30, 0));
          await pad.panZoomUpdate(center, pan: const Offset(-110, 2));
          await pad.panZoomEnd();
          await waitFor(
            'trackpad next slide',
            () =>
                key('home-hero-title-${next.item.identity}')
                    .evaluate()
                    .isNotEmpty,
          );
          await tap(key('home-edit'));
          await waitFor(
            'editing',
            () =>
                more(manualId).evaluate().isEmpty &&
                more(smartId).evaluate().isEmpty,
          );
          await tap(stats, buttons: kSecondaryMouseButton);
          await tap(find.text('移除媒体总览'));
          await waitFor('hidden stats', () => stats.evaluate().isEmpty);
          await tap(key('home-layout-done'));
          await waitFor('saved', () => key('home-edit').evaluate().isNotEmpty);
          continue;
        }
        expect(container.read(homeLayoutProvider).layout.hidden, {
          HomeModule.stats,
        });
        await windowManager.setSize(const Size(1088, 720));
        await waitFor(
          'compact desktop window',
          () =>
              tester.view.physicalSize.width / tester.view.devicePixelRatio <=
              1088,
        );
        await tap(key('home-edit'));
        await tap(key('home-layout-add'));
        await tap(key('home-add-stats'));
        await waitFor('restored stats', () => stats.evaluate().isNotEmpty);
        expect(
          container.read(homeLayoutProvider).layout.order.last,
          HomeModule.stats,
        );
        await tap(key('home-layout-reset'));
        await tap(key('home-layout-done'));
        await waitFor(
          'default layout',
          () => key('home-edit').evaluate().isNotEmpty,
        );
        expect(
          (await container.read(homeLayoutRepositoryProvider).load()).canReset,
          isFalse,
        );

        for (final (kind, id, hiddenLabel) in [
          ('manual', manualId, '首页展示'),
          ('smart', smartId, '发布到首页'),
        ]) {
          await tap(more(id));
          final toggle = key('$kind-collection-home-toggle');
          await waitFor(
            'all 13 entries in $kind',
            () => find.textContaining('· 13 项').evaluate().isNotEmpty,
          );
          await tester.pumpAndSettle();
          await tap(toggle);
          await waitFor(
            'collection feedback',
            () => key('app-floating-notice-card').evaluate().isNotEmpty,
          );
          await tester.pumpAndSettle();
          await tap(key('app-floating-notice-close'));
          await tester.pumpAndSettle();
          await waitFor(
            'unpublish $kind',
            () => find
                .descendant(of: toggle, matching: find.text(hiddenLabel))
                .evaluate()
                .isNotEmpty,
          );
          await tap(find.text('首页'));
          await waitFor(
            'removed $kind',
            () =>
                key('home-edit').evaluate().isNotEmpty &&
                more(id).evaluate().isEmpty,
          );
          final sidebar = key('$kind-collection-sidebar-$id');
          await tap(sidebar, buttons: kSecondaryMouseButton);
          await tap(find.text(kind == 'manual' ? '在首页展示' : '发布到首页'));
          await waitFor(
            'republish $kind',
            () => more(id).evaluate().isNotEmpty,
          );
        }
        for (final (kind, id) in [('manual', manualId), ('smart', smartId)]) {
          final sidebar = key('$kind-collection-sidebar-$id');
          await tester.pumpAndSettle(
            const Duration(milliseconds: 50),
            EnginePhase.sendSemanticsUpdate,
            const Duration(seconds: 5),
          );
          await tap(sidebar, buttons: kSecondaryMouseButton);
          await tap(find.text(kind == 'manual' ? '删除集合' : '删除'));
          await tap(
            find.descendant(
              of: find.byType(AppConfirmationDialog),
              matching: find.text(kind == 'manual' ? '删除集合' : '删除智能集合'),
            ),
          );
          await waitFor(
            'delete $kind',
            () => more(id).evaluate().isEmpty && sidebar.evaluate().isEmpty,
          );
        }
        final source = (await sources.sources()).single;
        final media = await sources.indexedSource(source.id);
        expect(
          media.map((item) => item.identity.localId),
          unorderedEquals(names),
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        router.dispose();
        container.dispose();
        await sources.close();
      }
    }
  });
}
