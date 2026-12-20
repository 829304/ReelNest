import 'dart:convert';

import '../../../../domain/media_source.dart';
import '../../domain/home_snapshot.dart';

/// iOS media detail location. The local id is base64url-encoded so remote ids
/// containing slashes or reserved characters stay a single path segment.
String iosMediaPreviewLocation(MediaIdentity identity) => Uri(
  pathSegments: [
    '',
    'media',
    identity.sourceId,
    base64Url.encode(utf8.encode(identity.localId)),
  ],
).toString();

/// Canonical work-detail location for any card/movie/episode. Episodes point at
/// their parent work and carry the selected episode/season as query state so
/// all entries converge on one detail page.
String iosWorkDetailLocation(HomeVideo video) {
  final item = video.item;
  final isEpisode = item.type == 'episode' && item.parentId != null;
  final workId = isEpisode ? item.parentId! : item.identity.localId;
  return Uri(
    pathSegments: [
      '',
      'media',
      item.identity.sourceId,
      base64Url.encode(utf8.encode(workId)),
    ],
    queryParameters: {
      if (isEpisode) 'episode': item.identity.localId,
      if (isEpisode && item.seasonNumber != null)
        'season': '${item.seasonNumber}',
    },
  ).toString();
}

MediaIdentity? iosMediaPreviewIdentity({
  required String sourceId,
  required String mediaKey,
}) {
  if (sourceId.isEmpty || mediaKey.isEmpty) return null;
  try {
    final localId = utf8.decode(
      base64Url.decode(base64Url.normalize(mediaKey)),
    );
    if (localId.isEmpty) return null;
    return (sourceId: sourceId, localId: localId);
  } on FormatException {
    return null;
  }
}
