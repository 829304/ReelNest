import 'dart:convert';

import '../../../../domain/media_source.dart';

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
