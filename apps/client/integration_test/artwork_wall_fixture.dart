// Deterministic, in-process catalog for macOS Release texture comparisons.
// No stored credentials, server requests, media files or playback.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:reelnest/api/emby/emby_client.dart';
import 'package:reelnest/api/emby/emby_item.dart';
import 'package:reelnest/api/emby/emby_detail.dart';
import 'package:reelnest/domain/media_source.dart';

class ArtworkWallFixture extends EmbyClient {
  ArtworkWallFixture() : super(deviceId: 'wall-fixture');
  static const address = 'https://fixture.invalid';
  late final _poster = _makePoster();

  Future<Uint8List> _makePoster() async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    const rect = ui.Rect.fromLTWH(0, 0, 512, 768);
    canvas.drawRect(
      rect,
      ui.Paint()
        ..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, const [
          ui.Color(0xff392630),
          ui.Color(0xffd8a65b),
        ]),
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(512, 768);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }

  @override
  Future<EmbySession> authenticate(
    String server,
    String username,
    String password, {
    ScanCancellation? cancellation,
    MediaSourceKind kind = MediaSourceKind.emby,
  }) async => EmbySession(
    server: Uri.parse(address),
    username: 'fixture',
    userId: 'fixture',
    token: 'fixture',
  );

  @override
  Future<RemoteMediaPolicy> validate(
    EmbySession session, {
    ScanCancellation? cancellation,
  }) async => session.policy;

  @override
  Future<List<EmbyLibrary>> libraries(
    EmbySession session, {
    ScanCancellation? cancellation,
  }) async => const [
    EmbyLibrary(id: 'movies', name: '电影', collectionType: 'movies'),
    EmbyLibrary(id: 'tvshows', name: '剧集', collectionType: 'tvshows'),
  ];

  @override
  Future<EmbyItemPage> itemPage(
    EmbySession session, {
    String? parentId,
    required int start,
    int limit = 300,
    bool videosOnly = false,
    bool episodesOnly = false,
    String? personKey,
    ScanCancellation? cancellation,
  }) async {
    final movie = parentId == 'movies';
    final total = movie ? 180 : 49;
    return EmbyItemPage([
      for (int i = start; i < start + limit && i < total; i++)
        EmbyItem.fromJson({
          'Id': '$parentId-$i',
          'Name': '样本 ${i + 1}',
          'Type': movie ? 'Movie' : 'Series',
          'ImageTags': {'Primary': 'poster-$i'},
        }),
    ], total);
  }

  @override
  Future<EmbyDetail> detail(
    EmbySession session,
    String itemId, {
    String? mediaSourceId,
    ScanCancellation? cancellation,
  }) async {
    cancellation?.check();
    return EmbyDetail.fromServer(
      {'Id': itemId, 'Type': 'Movie', 'Name': '样本'},
      itemId,
      mediaSourceId: mediaSourceId,
    );
  }

  @override
  Future<Uint8List> artwork(
    EmbySession session,
    String itemId, {
    bool backdrop = false,
    int index = 0,
    int? maxWidth,
    ScanCancellation? cancellation,
  }) => _poster;
}
