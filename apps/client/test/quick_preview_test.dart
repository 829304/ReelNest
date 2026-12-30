import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/api/emby/emby_detail.dart';
import 'package:reelnest/api/emby/emby_playback.dart';
import 'package:reelnest/api/emby/emby_quality.dart';
import 'package:reelnest/domain/media_source.dart';
import 'package:reelnest/domain/remote_media_metadata.dart';
import 'package:reelnest/features/playback/application/quick_preview_provider.dart';
import 'package:reelnest/features/playback/application/quick_preview_session.dart';
import 'package:reelnest/features/sources/application/emby_providers.dart';
import 'package:reelnest/features/sources/application/source_providers.dart';
import 'package:reelnest/features/sources/data/emby_connection_repository.dart';
import 'package:reelnest/features/sources/data/source_repository.dart';
import 'package:reelnest/features/sources/data/url_video_repository.dart';
import 'package:reelnest/features/vault/application/vault_controller.dart';

import 'support/fake_video_engine.dart';
import 'support/test_directories.dart';
import 'support/test_database.dart';

const identity = (sourceId: 'fixture', localId: 'one.mkv');

void main() {
  test('preview seeks and mutes before starting, then closes once', () async {
    final engine = FakeVideoEngine();
    final released = <String>[];
    final session = QuickPreviewSession(
      identity: identity,
      authorize: (_) async => false,
      resolve: (_, _) async => (
        location: 'fixture.mkv',
        renew: () async {},
        release: () async => released.add('lease'),
        duration: null,
      ),
      createEngine: () => engine,
    );
    addTearDown(session.dispose);
    await session.ready;
    expect(engine.clock.position, const Duration(seconds: 10));
    expect(engine.clock.volume, 0);
    expect(engine.clock.playing, isTrue);
    expect(session.surface(), isNotNull);
    await Future.wait([session.close(), session.close()]);
    expect(session.surface(), isNull);
    expect(engine.disposals, 1);
    expect(released, ['lease']);
  });

  test(
    'closing cancels resolution and releases a lease returned afterwards',
    () async {
      final resolving = Completer<void>();
      final response = Completer<QuickPreviewResource>();
      final released = <String>[];
      late ScanCancellation token;
      final session = QuickPreviewSession(
        identity: identity,
        authorize: (_) async => false,
        resolve: (_, cancellation) {
          token = cancellation;
          resolving.complete();
          return response.future;
        },
        createEngine: () =>
            throw StateError('Closed preview must not create an engine'),
      );
      addTearDown(session.dispose);
      await resolving.future;
      final closing = session.close();
      expect(token.isCancelled, isTrue);
      response.complete((
        location: 'fixture.mkv',
        renew: null,
        release: () async => released.add('late'),
        duration: null,
      ));
      await closing;
      expect(released, ['late']);
      expect(session.error, isNull);
    },
  );

  test('vault denial and revocation never leave a video surface', () async {
    var unlocked = false;
    final engine = FakeVideoEngine();
    QuickPreviewSession open() => QuickPreviewSession(
      identity: identity,
      authorize: (_) async {
        if (!unlocked) throw vaultLockedFailure;
        return true;
      },
      resolve: (_, _) async =>
          (location: 'private.mkv', renew: null, release: null, duration: null),
      createEngine: () => engine,
    );

    final locked = open();
    addTearDown(locked.dispose);
    await locked.ready;
    expect(locked.revoked, isTrue);
    expect(locked.surface(), isNull);
    expect(engine.openedPath, isNull);

    unlocked = true;
    final active = open();
    addTearDown(active.dispose);
    await active.ready;
    expect(active.surface(), isNotNull);
    active.onVaultLocked();
    expect(active.revoked, isTrue);
    expect(active.surface(), isNull);
    await active.close();
    expect(engine.disposals, 1);
  });

  test('provider resolves local, URL and all three servers without playback writes', () async {
    final folder = await testTempRoot.createTemp('reelnest-preview-test-');
    addTearDown(() async {
      expect(p.isWithin(testTempRoot.path, folder.path), isTrue);
      expect(p.basename(folder.path), startsWith('reelnest-preview-test-'));
      await folder.delete(recursive: true);
    });
    final sources = localMemorySources();
    addTearDown(sources.close);
    final connections = _PreviewConnections(sources);
    addTearDown(connections.dispose);
    final engines = <FakeVideoEngine>[];
    final container = ProviderContainer(
      overrides: [
        sourceRepositoryProvider.overrideWithValue(sources),
        embyConnectionProvider.overrideWithValue(connections),
        quickPreviewEngineProvider.overrideWithValue(() {
          final engine = FakeVideoEngine();
          engines.add(engine);
          return engine;
        }),
      ],
    );
    addTearDown(container.dispose);

    Future<List<List<Map<String, Object?>>>> playbackState() async => [
      for (final table in [
        'playback_states',
        'media_activity',
        'player_preferences',
      ])
        (await sources.database.customSelect('SELECT * FROM $table').get())
            .map((row) => row.data)
            .toList(),
    ];

    Future<FakeVideoEngine> preview(MediaIdentity id, {String? version}) async {
      final before = await playbackState();
      final provider = version == null
          ? quickPreviewProvider(id)
          : versionPreviewProvider((id, version));
      final listener = container.listen(provider, (_, _) {});
      final session = listener.read();
      await session.ready;
      expect(session.error, isNull);
      await session.close();
      listener.close();
      expect(await playbackState(), before);
      return engines.last;
    }

    final file = await File(p.join(folder.path, 'Film.mkv'))
        .writeAsString('fixture');
    final local = await sources.add(
      kind: MediaSourceKind.localFolder,
      name: 'Local',
      location: folder.path,
      minimumFileSize: 0,
    );
    await sources.scan(local.id);
    final localItem = (await sources.browse(local.id)).items.single;
    expect((await preview(localItem.identity)).openedPath, file.path);

    final urls = UrlVideoRepository(sources);
    const url = 'https://test.invalid/fixture.mp4';
    await urls.add(url);
    expect(
      (await preview((await urls.list()).single.identity)).openedPath,
      url,
    );

    for (final kind in [
      MediaSourceKind.emby,
      MediaSourceKind.jellyfin,
      MediaSourceKind.plex,
    ]) {
      final source = await sources.add(
        kind: kind,
        name: kind.name,
        location: '${kind.name}://fixture/source',
      );
      final id = (sourceId: source.id, localId: 'remote');
      await sources.cacheRemoteItems(source, [
        IndexedMedia(
          identity: id,
          title: 'Fixture',
          type: 'movie',
          bytes: 0,
          modified: DateTime.utc(2026),
          remote: const RemoteMediaMetadata(externalId: 'remote'),
        ),
      ], cancellation: ScanCancellation());
      final engine = await preview(id);
      expect(engine.openedPath, 'https://test.invalid/${kind.name}.mp4');
      if (kind == MediaSourceKind.emby) {
        final detail = EmbyDetail.fromServer({
          'Id': 'remote',
          'MediaSources': [
            {'Id': 'a'},
            {'Id': 'b'},
          ],
        }, 'remote');
        await sources.database.customStatement(
          'INSERT INTO remote_media_details(source_id,local_id,value,fetched_at) VALUES (?,?,?,0)',
          [source.id, id.localId, jsonEncode(detail.toJson())],
        );
        final selected = await preview(id, version: 'b');
        expect(selected.openedPath, 'https://test.invalid/b.mp4');
      }
    }
    expect(connections.prepared, [
      MediaSourceKind.emby,
      MediaSourceKind.emby,
      MediaSourceKind.jellyfin,
      MediaSourceKind.plex,
    ]);
  });
}

class _PreviewConnections extends EmbyConnectionRepository {
  _PreviewConnections(SourceRepository sources)
    : super(
        sources: sources,
        client: Completer<EmbyClient>().future,
        stores: (_) => throw StateError('Fixture requires no credentials'),
      );

  final prepared = <MediaSourceKind>[];

  @override
  Future<EmbyPlaybackResource> preparePlayback(
    IndexedMedia item, {
    EmbyVideoQuality quality = EmbyVideoQuality.source,
    Duration start = Duration.zero,
    String? playSessionId,
    ScanCancellation? cancellation,
  }) async {
    cancellation?.check();
    final kind = (await sources.source(item.identity.sourceId)).kind;
    prepared.add(kind);
    return EmbyPlaybackResource(
      Uri.parse(
        'https://test.invalid/${item.remote?.mediaSourceId ?? kind.name}.mp4',
      ),
      'fixture',
    );
  }
}
