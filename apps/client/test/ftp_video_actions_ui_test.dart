import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/application/external_playback_providers.dart';
import 'package:reelnest/features/playback/application/external_playback_service.dart';
import 'package:reelnest/features/playback/application/quick_preview_provider.dart';
import 'package:reelnest/features/playback/domain/transient_playback_target.dart';
import 'package:reelnest/features/playback/presentation/quick_preview_dialog.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/external_playback_actions.dart';
import 'package:reelnest/features/sources/presentation/local_media_detail_page.dart';
import 'package:reelnest/features/sources/presentation/marker_analysis_menu.dart';
import 'package:reelnest/storage/library_database.dart';
import 'package:reelnest/ui/widgets/source_sheet_button.dart';

import 'support/fake_video_engine.dart';

void main() {
  for (final scheme in ['ftp', 'ftps']) {
    testWidgets('${scheme.toUpperCase()} detail and context video actions', (
      tester,
    ) async {
      final repository = _VideoRepository(scheme);
      final launcher = _ExternalLauncher();
      final container = ProviderContainer(
        overrides: [
          sourceRepositoryProvider.overrideWithValue(repository),
          externalPlaybackServiceProvider.overrideWithValue(launcher),
          quickPreviewProvider.overrideWith((ref, identity) {
            final session = QuickPreviewSession(
              identity: identity,
              authorize: (_) async => false,
              resolve: (_, _) async => (
                location: 'fixture.mkv',
                renew: null,
                release: null,
                duration: const Duration(minutes: 2),
              ),
              createEngine: FakeVideoEngine.new,
            );
            ref.onDispose(session.dispose);
            return session;
          }),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await repository.close();
      });
      tester.view.physicalSize = const Size(1280, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> showDetail(MediaIdentity identity) async {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: Scaffold(body: LocalMediaDetailPage(identity: identity)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final key in [_detailPreview, _detailExternal]) {
          final button = tester.widget<SourceSheetButton>(key);
          expect(button.onPressed, isNotNull);
          expect(button.outlined, isTrue);
          expect(button.height, 34);
        }
      }

      Future<void> openMenu(MediaIdentity identity) async {
        final target = find.byWidgetPredicate(
          (widget) =>
              widget is LocalVideoContextMenu &&
              widget.item.identity == identity,
        );
        await tester.ensureVisible(target);
        await tester.tap(target, buttons: kSecondaryMouseButton);
        await tester.pumpAndSettle();
        expect(_menuPreview, findsOneWidget);
        expect(_menuExternal, findsOneWidget);
        expect(find.byType(MarkerAnalysisMenuItem), findsNothing);
      }

      Future<void> preview(Finder action, MediaIdentity expected) async {
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<QuickPreviewDialog>(find.byType(QuickPreviewDialog))
              .item
              .identity,
          expected,
        );
        expect(
          find.byKey(const ValueKey('quick-preview-surface')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('quick-preview-close')));
        await tester.pumpAndSettle();
        expect(find.byType(QuickPreviewDialog), findsNothing);
      }

      Future<void> external(Finder action, MediaIdentity expected) async {
        final count = launcher.opened.length;
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(launcher.opened.skip(count), [expected]);
      }

      await showDetail(repository.movie.identity);
      await preview(_detailPreview, repository.movie.identity);
      await external(_detailExternal, repository.movie.identity);
      await openMenu(repository.movie.identity);
      await preview(_menuPreview, repository.movie.identity);
      await openMenu(repository.movie.identity);
      await external(_menuExternal, repository.movie.identity);

      await showDetail(repository.series.identity);
      await preview(_detailPreview, repository.firstEpisode.identity);
      await external(_detailExternal, repository.firstEpisode.identity);
      await openMenu(repository.series.identity);
      await preview(_menuPreview, repository.firstEpisode.identity);
      await openMenu(repository.series.identity);
      await external(_menuExternal, repository.firstEpisode.identity);
      await openMenu(repository.secondEpisode.identity);
      await preview(_menuPreview, repository.secondEpisode.identity);
      await openMenu(repository.secondEpisode.identity);
      await external(_menuExternal, repository.secondEpisode.identity);
      expect(tester.takeException(), isNull);
    });
  }
}

final _detailPreview = find.byKey(const ValueKey('open-quick-preview'));
final _detailExternal = find.byKey(
  const ValueKey('open-library-item-externally'),
);
final _menuPreview = find.byKey(const ValueKey('quick-preview-menu-item'));
final _menuExternal = find.byKey(const ValueKey('open-local-video-externally'));

class _ExternalLauncher implements ExternalPlaybackLauncher {
  final opened = <MediaIdentity>[];

  @override
  Future<void> openLibrary(MediaIdentity identity) async =>
      opened.add(identity);

  @override
  Future<void> openTransient(TransientPlaybackTarget target) async {
    throw StateError('Expected indexed video playback');
  }
}

class _VideoRepository extends SourceRepository {
  _VideoRepository(String scheme)
    : sourceRecord = MediaSource(
        id: 'network',
        kind: MediaSourceKind.ftp,
        name: '网络设备',
        location: '$scheme://fixture.example/Media/',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
      super(database: LibraryDatabase(NativeDatabase.memory()), adapters: {});

  final MediaSource sourceRecord;

  final movie = _item('影片.mkv', 'movie');
  final series = _item('剧集', 'tvShow', isSeries: true);
  final firstEpisode = _item('剧集/第一集.mkv', 'episode', episodeNumber: 1);
  final secondEpisode = _item('剧集/第二集.mkv', 'episode', episodeNumber: 2);

  static IndexedMedia _item(
    String path,
    String type, {
    bool isSeries = false,
    int? episodeNumber,
  }) => IndexedMedia(
    identity: (sourceId: 'network', localId: path),
    title: path.split('/').last,
    type: type,
    bytes: 1,
    modified: DateTime(2026),
    isSeries: isSeries,
    parentId: episodeNumber == null ? null : '剧集',
    seasonNumber: episodeNumber == null ? null : 1,
    episodeNumber: episodeNumber,
  );

  @override
  Future<List<MediaSource>> sources({bool includeCounts = true}) async => [
    sourceRecord,
  ];

  @override
  Future<IndexedMedia> media(MediaIdentity identity) async => [
    movie,
    series,
    firstEpisode,
    secondEpisode,
  ].firstWhere((item) => item.identity == identity);

  @override
  Future<List<IndexedSeason>> seasons(MediaIdentity series) async => [
    const IndexedSeason(number: 1, episodeCount: 2),
  ];

  @override
  Future<IndexedMediaPage> episodes(
    MediaIdentity series, {
    required int? seasonNumber,
    int offset = 0,
    int limit = 60,
  }) async => IndexedMediaPage(
    items: [firstEpisode, secondEpisode].skip(offset).take(limit).toList(),
    total: 2,
  );
}
