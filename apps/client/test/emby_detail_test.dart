import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/api/emby/emby_detail.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/features/playback/data/playback_repository.dart';
import 'package:reelnest/features/playback/application/playback_providers.dart';
import 'package:reelnest/features/playback/application/external_playback_service.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/artwork_decode_queue.dart';
import 'package:reelnest/features/sources/data/artwork_image_pipeline.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/emby_detail_repository.dart';
import 'package:reelnest/features/sources/data/emby_sync_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/presentation/emby_detail_extras.dart';
import 'package:reelnest/features/sources/presentation/local_media_artwork.dart';
import 'package:reelnest/features/sources/presentation/local_media_detail_page.dart';
import 'package:reelnest/platform/external_links.dart';
import 'package:reelnest/ui/widgets/pointer_inspect_tilt.dart';

import 'support/memory_credential_store.dart';
import 'support/emby_server_fixture.dart';
import 'support/test_database.dart';
import 'support/test_window.dart';
import 'support/fixture_http_client.dart';

Map<String, dynamic> fixtureDetail(String id) => {
  'Id': id,
  'Type': 'Movie',
  'Name': 'Server title',
  'Overview': '服务器简介',
  'RunTimeTicks': 900000000,
  'Status': 'Ended',
  'OfficialRating': 'PG-13',
  'ProductionLocations': ['中国', '美国'],
  'Studios': [
    {'Name': 'Studio'},
  ],
  'Genres': ['剧情', '科幻'],
  'Networks': [
    {'Name': 'bTV'},
  ],
  'PremiereDate': '2014-01-25T00:00:00Z',
  'EndDate': '2020-01-28T00:00:00Z',
  'ProviderIds': {'Tmdb': '123', 'Imdb': 'tt456'},
  'BackdropImageTags': ['first', 'second'],
  'ImageTags': {'Primary': 'poster', 'Logo': 'logo'},
  'People': [
    {
      'Id': 'director',
      'Name': '导演甲',
      'Type': 'Director',
      'PrimaryImageTag': 'tag',
    },
    {
      'Id': 'actor',
      'Name': '演员乙',
      'Type': 'Actor',
      'Role': '角色乙',
      'PrimaryImageTag': 'tag',
    },
    {'Name': '客串', 'Type': 'GuestStar'},
  ],
  'MediaSources': [
    {
      'Id': 'wrong',
      'MediaStreams': [
        {'Type': 'Video', 'Codec': 'h264'},
      ],
    },
    {
      'Id': 'resource',
      'Name': '神探蒲松龄 (2019) - 1080p.mkv',
      'Size': 987654321,
      'Bitrate': 12345678,
      'Container': 'mkv',
      'Path': 'http://server/video?api_key=SECRET',
      'MediaStreams': [
        {
          'Type': 'Video',
          'Codec': 'hevc',
          'Width': 3840,
          'Height': 2160,
          'BitRate': 10000000,
          'DisplayTitle': '4K HEVC',
          'Title': 'Main video',
          'Language': 'chi',
          'Profile': 'Main 10',
          'Level': 153,
          'RealFrameRate': 23.976,
          'VideoRange': 'HDR',
          'BitDepth': 10,
          'PixelFormat': 'yuv420p10le',
          'RefFrames': 1,
          'DeliveryUrl': '/video?api_key=SECRET',
        },
        {
          'Type': 'Audio',
          'Codec': 'aac',
          'DisplayTitle': 'Chinese AAC 5.1',
          'Language': 'chi',
          'Channels': 6,
          'ChannelLayout': '5.1',
          'SampleRate': 48000,
          'BitRate': 384000,
          'IsDefault': true,
        },
        {'Type': 'Subtitle', 'DeliveryUrl': '/sub?api_key=SECRET'},
      ],
    },
  ],
  'Ratings': [
    {'Source': 'imdb', 'Value': 7.3},
    {'Source': 'rottentomatoesCritics', 'Value': 98},
  ],
  'UserData': {'IsFavorite': true, 'Played': true},
};

class _DetailLauncher implements PlaybackLauncher, VersionPlaybackLauncher {
  final requests = <(MediaIdentity, String?)>[];
  @override
  Future<void> open(MediaIdentity identity) async =>
      requests.add((identity, null));
  @override
  Future<void> openVersion(MediaIdentity identity, String version) async =>
      requests.add((identity, version));
}

void main() {
  late EmbyServerFixture server;
  late EmbyClient client;
  late SourceRepository sources;
  late EmbyConnectionRepository connections;
  late EmbySyncRepository sync;
  late EmbyDetailRepository details;
  late MediaSource source;
  final stores = <String, MemoryCredentialStore>{};
  var time = DateTime.utc(2026, 10, 9);
  MediaIdentity id(String key) => (sourceId: source.id, localId: key);
  int getRequests() =>
      server.requests.where((r) => r.uri.path.endsWith('/Items/film')).length;
  setUp(() async {
    time = DateTime.utc(2026, 10, 9);
    stores.clear();
    server = EmbyServerFixture();
    await server.start();
    client = EmbyClient(deviceId: 'details-test', http: fixtureHttpClient());
    sources = memorySources();
    connections = EmbyConnectionRepository(
      sources: sources,
      client: Future.value(client),
      stores: (id) => stores.putIfAbsent(id, MemoryCredentialStore.new),
    );
    source = await connections.connect(server.address, 'tester', 'fixture');
    server.catalog['movies'] = [
      {
        'Id': 'film',
        'Name': '本地片名',
        'Type': 'Movie',
        'ProductionYear': 2024,
        'Overview': '基础简介',
        'RunTimeTicks': 900000000,
        'MediaSources': [
          {
            'Id': 'resource',
            'Container': 'mkv',
            'MediaStreams': [
              {'Type': 'Video', 'Codec': 'hevc', 'Width': 3840, 'Height': 2160},
              {'Type': 'Audio', 'Codec': 'aac'},
            ],
          },
        ],
        'UserData': {
          'PlaybackPositionTicks': 200000000,
          'Played': false,
          'IsFavorite': false,
        },
      },
    ];
    sync = EmbySyncRepository(sources: sources, connections: connections);
    await sync.synchronize(source.id);
    details = EmbyDetailRepository(
      sources: sources,
      connections: connections,
      now: () => time,
    );
    server.detailHandler = (r) async {
      r.response.write(jsonEncode(fixtureDetail(r.uri.pathSegments.last)));
      await r.response.close();
    };
  });
  tearDown(() async {
    connections.dispose();
    client.close();
    await sources.close();
    await server.close();
  });
  test('detail authenticates, requests extras fields, caches sanitized identity-only data', () async {
    server.validToken = 'expired';
    final snapshot = await details.load(id('film'));
    expect(server.loginCount, 2);
    expect(snapshot.detail.cast.map((p) => p.name), ['演员乙', '客串']);
    expect(snapshot.detail.crew.single.role, '导演');
    expect(snapshot.detail.technical.resolution, '3840x2160');
    expect(snapshot.detail.technical.videoCodec, 'hevc');
    expect(snapshot.detail.technical.audioCodec, 'aac');
    expect(snapshot.detail.technical.bitrate, 12345678);
    expect(snapshot.detail.mediaFileName, '神探蒲松龄 (2019) - 1080p.mkv');
    expect(snapshot.detail.streams.map((s) => s.type), [
      'video',
      'audio',
      'subtitle',
    ]);
    expect(snapshot.detail.streams.first.displayTitle, '4K HEVC');
    expect(snapshot.detail.streams.first.language, 'chi');
    expect(snapshot.detail.streams.first.frameRate, 23.976);
    expect(snapshot.detail.streams[1].channels, 6);
    expect(snapshot.detail.streams[1].isDefault, isTrue);
    expect(snapshot.detail.ratings.map((r) => r.source), [
      'imdb',
      'rottentomatoescritics',
    ]);
    expect(snapshot.detail.ratings.first.value, 7.3);
    expect(snapshot.detail.ratings.last.percent, isTrue);
    expect(snapshot.detail.backdropCount, 2);
    expect(snapshot.detail.hasPoster, isTrue);
    expect(snapshot.detail.hasLogo, isTrue);
    final request = server.requests.last;
    expect(request.uri.path, '/proxy/emby/Users/user-1/Items/film');
    expect(request.uri.queryParameters['Fields'], contains('People'));
    expect(request.uri.queryParameters['Fields'], contains('PremiereDate'));
    expect(request.uri.queryParameters['Fields'], contains('EndDate'));
    expect(request.uri.queryParameters['Fields'], contains('Networks'));
    expect(snapshot.detail.networks, ['bTV']);
    expect(snapshot.detail.firstAirDate, '2014-01-25T00:00:00Z');
    expect(snapshot.detail.endDate, '2020-01-28T00:00:00Z');
    final raw =
        (await sources.database
                .customSelect('SELECT value FROM remote_media_details')
                .getSingle())
            .read<String>('value');
    expect(raw, isNot(contains('SECRET')));
    expect(raw, isNot(contains('api_key')));
    expect(raw, isNot(contains(server.address)));
    expect(raw, isNot(contains('token-')));
    expect(
      (await details.read(id('film')))!.detail.technical.resolution,
      '3840x2160',
    );
  });
  test(
    'detail never replaces title, scope, favorite or playback trace',
    () async {
      final before = await PlaybackRepository(sources.database)
          .read(id('film'));
      await details.load(id('film'));
      final item = await sources.media(id('film'));
      final after = await PlaybackRepository(sources.database).read(id('film'));
      expect(item.title, '本地片名');
      expect(item.remote!.favorite, isFalse);
      expect(item.remote!.libraryId, 'movies');
      expect(after.watched, isFalse);
      expect(after.position, before.position);
      expect(item.remote!.videoCodec, 'hevc');
      expect(item.remote!.resolution, '3840x2160');
    },
  );
  test('30-day cache persists and force refresh bypasses it', () async {
    await details.load(id('film'));
    expect(getRequests(), 1);
    final restarted = EmbyDetailRepository(
      sources: sources,
      connections: connections,
      now: () => time,
    );
    time = time.add(const Duration(days: 29));
    await restarted.load(id('film'));
    expect(getRequests(), 1);
    time = time.add(const Duration(days: 1));
    await restarted.load(id('film'));
    expect(getRequests(), 2);
    await restarted.load(id('film'), force: true);
    expect(getRequests(), 3);
  });
  test('failed refresh preserves previous snapshot and timestamp', () async {
    final first = await details.load(id('film'));
    server.detailHandler = (r) async {
      r.response.statusCode = 503;
      await r.response.close();
    };
    final fallback = await details.load(id('film'), force: true);
    expect(fallback.refreshError, isNotNull);
    expect(fallback.detail.cast.first.name, '演员乙');
    expect(fallback.fetchedAt, first.fetchedAt);
    expect((await details.read(id('film')))!.refreshError, isNull);
  });
  test('mismatched or malformed detail does not overwrite cache', () async {
    await details.load(id('film'));
    server.detailHandler = (r) async {
      r.response.write(
        jsonEncode({...fixtureDetail('other'), 'People': 'invalid'}),
      );
      await r.response.close();
    };
    expect(
      (await details.load(id('film'), force: true)).refreshError,
      isNotNull,
    );
    expect((await details.read(id('film')))!.detail.itemId, 'film');
  });
  test('empty optional fields are supported; invalid image URLs never become links', () {
    final empty = EmbyDetail.fromServer({'Id': 'film'}, 'film');
    expect(empty.people, isEmpty);
    expect(empty.backdropCount, 0);
    expect(empty.technical.resolution, isNull);
    final malicious = EmbyDetail.fromServer({
      ...fixtureDetail('film'),
      'ProviderIds': {
        'Tmdb': '../x?api_key=SECRET',
        'Imdb': 'https://evil.invalid',
      },
    }, 'film');
    expect(detailLinks('A&B 中文', malicious).length, 2);
    expect(
      detailLinks('A&B 中文', malicious)['豆瓣']!.queryParameters['search_text'],
      'A&B 中文',
    );
  });
  test('people capped before filtering; countries/studios capped, fallback roles stable', () {
    final dto = {
      ...fixtureDetail('film'),
      'People': [
        for (var n = 0; n < 35; n++) {'Name': 'Person$n', 'Type': 'Writer'},
      ],
      'ProductionLocations': List.generate(12, (i) => 'Country$i'),
      'Studios': List.generate(12, (i) => {'Name': 'Studio$i'}),
    };
    final detail = EmbyDetail.fromServer(dto, 'film');
    expect(detail.people.length, 28);
    expect(detail.crew.first.role, '编剧');
    expect(detail.countries.length, 8);
    expect(detail.companies.length, 8);
    expect(
      EmbyDetail.fromServer(dto, 'film').people.first.key,
      detail.people.first.key,
    );
  });
  test('image endpoints support person portrait, indexed backdrop, bounds and live auth', () async {
    await connections.artwork(source.id, 'actor', maxWidth: 185);
    expect(
      server.requests.last.uri.path,
      endsWith('/Items/actor/Images/Primary'),
    );
    expect(server.requests.last.uri.queryParameters['maxWidth'], '185');
    await connections.artwork(
      source.id,
      'film',
      backdrop: true,
      index: 1,
      maxWidth: 500,
    );
    expect(server.requests.last.uri.path, endsWith('/Images/Backdrop/1'));
    expect(server.requests.last.uri.queryParameters['maxWidth'], '500');
    server.validToken = 'expired';
    await connections.artwork(source.id, 'film', maxWidth: 100000);
    expect(server.requests.last.uri.queryParameters['maxWidth'], '2048');
    expect(server.requests.last.uri.queryParameters['api_key'], 'token-2');
  });
  test('credential-refresh queue cancellation exits promptly and never retries or caches later', () async {
    final entered = Completer<void>(), release = Completer<void>();
    server.viewsHandler = (r) async {
      entered.complete();
      await release.future;
      r.response.write(jsonEncode(server.views));
      await r.response.close();
    };
    final blocker = connections.libraries(source.id);
    await entered.future;
    // Wait for the rejected request, not an assumed SQLite/HTTP latency.
    final rejected = Completer<void>();
    server.detailHandler = (r) async {
      server.validToken = 'expired';
      r.response.statusCode = HttpStatus.unauthorized;
      await r.response.close();
      rejected.complete();
    };
    final token = ScanCancellation();
    final request = details.load(id('film'), cancellation: token);
    final expected = expectLater(request, throwsA(isA<ScanCancelled>()));
    try {
      await rejected.future.timeout(const Duration(seconds: 5));
      token.cancel();
      await expected.timeout(const Duration(milliseconds: 200));
    } finally {
      release.complete();
      await blocker;
    }
    expect(getRequests(), 1);
    expect(await details.read(id('film')), isNull);
  });
  test('credential-refresh queue timeout returns cache and obsolete retry never sends', () async {
    await details.load(id('film'));
    final entered = Completer<void>(), release = Completer<void>();
    server.viewsHandler = (r) async {
      entered.complete();
      await release.future;
      r.response.write(jsonEncode(server.views));
      await r.response.close();
    };
    final blocker = connections.libraries(source.id);
    await entered.future;
    server.validToken = 'expired';
    final bounded = EmbyDetailRepository(
      sources: sources,
      connections: connections,
      timeout: const Duration(milliseconds: 40),
      now: () => time,
    );
    final result = await bounded.load(id('film'), force: true);
    expect(result.refreshError, isNotNull);
    release.complete();
    await blocker;
    await connections.session(source.id);
    expect(getRequests(), 2);
  });
  test('removing item during fetch prevents caching and foreign keys clean snapshots', () async {
    await details.load(id('film'));
    final entered = Completer<void>(), release = Completer<void>();
    server.detailHandler = (r) async {
      entered.complete();
      await release.future;
      r.response.write(jsonEncode(fixtureDetail('film')));
      await r.response.close();
    };
    final request = details.load(id('film'), force: true);
    await entered.future;
    await sources.database.customStatement(
      'DELETE FROM media WHERE source_id = ? AND local_id = ?',
      [source.id, 'film'],
    );
    release.complete();
    await request;
    expect(await details.read(id('film')), isNull);
  });
  test('same IDs from another account remain isolated; person works use cached credits', () async {
    await details.load(id('film'));
    final other = await connections.connect(
      server.address,
      'tester',
      'fixture',
    );
    await sync.synchronize(other.id);
    expect(await details.read((sourceId: other.id, localId: 'film')), isNull);
    expect(
      (await details.cachedPersonWorks(source.id, 'actor')).single.identity,
      id('film'),
    );
    expect(await details.cachedPersonWorks(other.id, 'actor'), isEmpty);
  });

  testWidgets(
    'desktop detail renders metadata, people, artwork, collapse and browser links',
    (tester) async {
      setTestWindow(tester, const Size(1088, 900));
      await tester.runAsync(() async {
        final current = await sources.source(source.id);
        time = current.lastScan!.add(const Duration(days: 1));
        await sources.database.customStatement(
          "UPDATE media SET poster_path='film' WHERE source_id=? AND local_id='film'",
          [source.id],
        );
      });
      final snapshot = await tester.runAsync(() => details.load(id('film')));
      final opened = <Uri>[];
      final launcher = _DetailLauncher();
      final posterRevisions = <int>[];
      final png = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            playbackLauncherProvider.overrideWithValue(launcher),
            sourceRepositoryProvider.overrideWithValue(sources),
            embyConnectionProvider.overrideWithValue(connections),
            embyDetailRepositoryProvider.overrideWithValue(details),
            embyDetailProvider.overrideWith(
              (ref, key) => Stream.value(snapshot!),
            ),
            embyDetailImageProvider.overrideWith((ref, key) async {
              if (!key.backdrop && key.width == 700) {
                posterRevisions.add(key.revision);
              }
              return png;
            }),
            externalLinkOpenerProvider.overrideWithValue((uri) async {
              opened.add(uri);
            }),
          ],
          child: MaterialApp(
            home: Scaffold(body: LocalMediaDetailPage(identity: id('film'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-detail-header')), findsOneWidget);
      final hero = find.byKey(const ValueKey('media-detail-hero'));
      expect(hero, findsOneWidget);
      expect(tester.widget(hero), isA<KeyedSubtree>());
      final artworkSurface = find.descendant(
        of: hero,
        matching: find.byKey(const ValueKey('media-detail-artwork-surface')),
      );
      expect(artworkSurface, findsOneWidget);
      expect(
        tester.widget<PointerInspectTilt>(artworkSurface).cornerRadius,
        12,
      );
      expect(
        tester
            .widget<ClipRRect>(
              find.byKey(const ValueKey('media-detail-artwork-clip')),
            )
            .borderRadius,
        BorderRadius.circular(12),
      );
      expect(
        tester
            .widget<LocalMediaArtwork>(
              find.descendant(
                of: artworkSurface,
                matching: find.byType(LocalMediaArtwork),
              ),
            )
            .minimumDecodeWidth,
        posterGridDecodeWidth,
      );
      expect(
        find.byKey(const ValueKey('media-detail-actions')),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(680, 382);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-detail-hero')), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(1088, 900);
      await tester.pumpAndSettle();
      expect(find.text('服务器简介'), findsOneWidget);
      expect(
        find.descendant(of: hero, matching: find.text('3840x2160')),
        findsOneWidget,
      );
      final versions = find.byKey(const ValueKey('detail-version'));
      await tester.tap(versions);
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.textContaining('版本 1').last,
          matching: find.byType(CheckedPopupMenuItem<String>),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: hero, matching: find.text('3840x2160')),
        findsNothing,
      );
      await tester.tap(
        find.descendant(of: hero, matching: find.textContaining('播放')).first,
      );
      await tester.pumpAndSettle();
      expect(launcher.requests, [(id('film'), 'wrong')]);
      await tester.tap(versions);
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.textContaining('版本 2').last,
          matching: find.byType(CheckedPopupMenuItem<String>),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: hero, matching: find.text('3840x2160')),
        findsOneWidget,
      );
      expect(posterRevisions, isNotEmpty);
      expect(posterRevisions.toSet(), {
        (await tester.runAsync(() => sources.source(source.id)))!
            .lastScan!
            .millisecondsSinceEpoch,
      });
      await tester.scrollUntilVisible(
        find.text('演员').first,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('导演甲'), findsOneWidget);
      expect(find.text('演员乙'), findsOneWidget);
      await tester.tap(find.text('演员乙'));
      await tester.pumpAndSettle();
      expect(find.text('人物'), findsOneWidget);
      expect(find.text('库中作品'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(EmbyPersonPage),
          matching: find.text('本地片名'),
        ),
        findsWidgets,
      );
      await tester.tap(find.text('返回'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('IMDb'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('IMDb'));
      await tester.pumpAndSettle();
      expect(opened.single.toString(), 'https://www.imdb.com/title/tt456/');
      final detailsToggle = find.descendant(
        of: find.byType(TextButton),
        matching: find.text('详情'),
      );
      // This sliver is taller than the viewport: scroll its header into view,
      // rather than ensureVisible aligning the entire extras sliver.
      while (tester.getCenter(detailsToggle).dy < 40) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 220));
        await tester.pumpAndSettle();
      }
      await tester.tap(detailsToggle);
      await tester.pumpAndSettle();
      expect(find.text('演员'), findsNothing);
      expect(tester.takeException(), isNull);
      client.close();
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('artwork viewer pages, zooms and closes with Escape', (
    tester,
  ) async {
    final detail = EmbyDetail.fromServer(fixtureDetail('film'), 'film');
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          embyDetailImageProvider.overrideWith((ref, key) async => png),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => EmbyArtworkViewer(
                    source: source,
                    title: 'Film',
                    detail: detail,
                    initialIndex: 0,
                    revision: 1,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.tap(find.byType(InteractiveViewer));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byType(InteractiveViewer));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value
          .getMaxScaleOnAxis(),
      2,
    );
    await tester.tap(find.byTooltip('下一张'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.text('3 / 3'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(EmbyArtworkViewer), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('larger detail artwork keeps a cached preview while decoding', (
    tester,
  ) async {
    final queue = ArtworkDecodeQueue();
    final pipeline = ArtworkImagePipeline(decodes: queue);
    final fullReady = Completer<Uint8List>();
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    addTearDown(() {
      pipeline.dispose();
      queue.dispose();
    });

    Widget artwork(int width) => ProviderScope(
      overrides: [
        embyImagePipelineProvider.overrideWithValue(pipeline),
        embyDetailImageProvider.overrideWith((ref, key) async {
          if (key.width == 1280) return fullReady.future;
          return png;
        }),
      ],
      child: MaterialApp(
        home: SizedBox(
          width: 220,
          height: 140,
          child: EmbyDetailImage(
            sourceId: 'source',
            itemId: 'artwork',
            width: width,
            revision: 1,
            backdrop: true,
          ),
        ),
      ),
    );

    await tester.pumpWidget(artwork(500));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump();
    expect(
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((image) => image.image != null),
      isTrue,
    );

    await tester.pumpWidget(artwork(1280));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('detail-artwork-preview')),
      findsOneWidget,
    );
    expect(
      tester
          .widgetList<RawImage>(find.byType(RawImage))
          .any((image) => image.image != null),
      isTrue,
    );
    fullReady.complete(png);
    await tester.pumpWidget(const SizedBox());
  });
  test('seasons and similar requests return token-free metadata', () async {
    server.seasonsHandler = (r) async {
      r.response.write(
        jsonEncode({
          'Items': [
            {
              'Id': 'season-1',
              'Name': '第1季',
              'IndexNumber': 1,
              'Overview': '第一季简介',
              'PremiereDate': '2023-01-01T00:00:00Z',
              'ImageTags': {'Primary': 'poster', 'Logo': 'logo'},
              'BackdropImageTags': ['backdrop'],
              'Path': 'http://secret/season',
            },
            {'Id': 'broken', 'Name': 'Missing index'},
          ],
        }),
      );
      await r.response.close();
    };
    server.similarHandler = (r) async {
      r.response.write(
        jsonEncode({
          'Items': [
            {
              'Id': 'similar-movie',
              'Name': '相似电影',
              'Type': 'Movie',
              'ProductionYear': 2024,
              'CommunityRating': 8.1,
              'ImageTags': {'Primary': 'poster'},
              'Path': 'http://secret/similar',
            },
            {
              'Id': 'similar-series',
              'Name': '相似剧集',
              'Type': 'Series',
              'BackdropImageTags': ['backdrop'],
            },
            {'Id': 'similar-audio', 'Name': '忽略音频', 'Type': 'Audio'},
          ],
        }),
      );
      await r.response.close();
    };
    final item = await sources.media(id('film'));
    final seasons = await connections.seasons(item);
    expect(seasons, hasLength(2));
    expect(seasons.first.id, 'season-1');
    expect(seasons.first.indexNumber, 1);
    expect(seasons.first.overview, '第一季简介');
    expect(seasons.first.hasPoster, isTrue);
    expect(seasons.first.hasLogo, isTrue);
    expect(seasons.first.hasBackdrop, isTrue);
    final seasonRequest = server.requests.last;
    expect(seasonRequest.uri.path, '/proxy/emby/Shows/film/Seasons');
    expect(seasonRequest.uri.queryParameters['UserId'], 'user-1');
    expect(seasonRequest.uri.queryParameters['Fields'], contains('Overview'));

    final similar = await connections.similar(item);
    expect(similar.map((s) => s.id), ['similar-movie', 'similar-series']);
    expect(similar.first.type, 'movie');
    expect(similar.first.year, 2024);
    expect(similar.first.rating, 8.1);
    expect(similar.last.type, 'tvShow');
    expect(server.requests.last.uri.path, '/proxy/emby/Items/film/Similar');
  });

  test('media sources retain selectable technical summaries without paths', () {
    final detail = EmbyDetail.fromServer(
      fixtureDetail('film'),
      'film',
      mediaSourceId: 'resource',
    );
    expect(detail.mediaSources.map((source) => source.id), [
      'wrong',
      'resource',
    ]);
    final selected = detail.mediaSources.last;
    expect(selected.name, '神探蒲松龄 (2019) - 1080p.mkv');
    expect(selected.container, 'mkv');
    expect(selected.width, 3840);
    expect(selected.height, 2160);
    expect(selected.videoCodec, 'hevc');
    expect(selected.audioCodec, 'aac');
    expect(selected.size, 987654321);
    expect(selected.bitrate, 12345678);
    expect(detail.mediaSources.first.videoCodec, 'h264');
    expect(detail.toJson().toString(), isNot(contains('SECRET')));
    final round = EmbyDetail.fromJson(detail.toJson());
    expect(round.mediaSources.length, 2);
    expect(round.mediaSources.last.width, 3840);
    expect(round.mediaSources.last.container, 'mkv');
    final unsafe = EmbyDetail.fromServer({
      ...fixtureDetail('film'),
      'MediaSources': [
        {'Id': 'unsafe', 'Name': 'http://secret/name.mkv'},
      ],
    }, 'film');
    expect(unsafe.mediaSources.single.name, isNull);
  });
}
