import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/remote_media_models.dart';
import '../../../domain/media_source.dart';
import '../../../domain/source_options.dart';

/// Remote video server connectors shared by the desktop wizard and the iOS
/// backend/UI. Local folders, URL and FTP are intentionally not listed.
const supportedRemoteSourceKinds = <MediaSourceKind>[
  MediaSourceKind.emby,
  MediaSourceKind.jellyfin,
  MediaSourceKind.plex,
];

/// Options applied to every newly connected remote server. Remote indexes
/// never enable local-file scanners, artwork copying or scraping implicitly.
SourceOptions remoteSourceOptions({
  bool includeInMetadataFetch = true,
  bool includeInHealthCheck = true,
  RemoteTraceSyncMode remoteTraceSyncMode = RemoteTraceSyncMode.bidirectional,
}) => SourceOptions(
  autoScan: false,
  preferLocalArtwork: false,
  networkScrapingEnabled: false,
  screenshotFallbackEnabled: false,
  includeInMetadataFetch: includeInMetadataFetch,
  includeInHealthCheck: includeInHealthCheck,
  remoteTraceSyncMode: remoteTraceSyncMode,
);

/// Input checks shared by the desktop wizard step and the iOS backend.
/// Credentials are still validated against the server by the connector.
void validateRemoteConnectionInput({
  required MediaSourceKind kind,
  required String server,
  String username = '',
  String token = '',
}) {
  if (!kind.isRemoteVideoSource) {
    throw const SourceFailure('此媒体服务器类型尚未接入。');
  }
  embyServerUri(server);
  if (kind == MediaSourceKind.plex) {
    if (token.trim().isEmpty) {
      throw const SourceFailure('请输入 Plex Token。');
    }
  } else if (username.trim().isEmpty) {
    throw const SourceFailure('请输入用户名。');
  }
}

/// Photos are outside the product scope (removed from both desktop and iOS);
/// the picker hides them even when the server reports the library.
List<EmbyLibrary> selectableEmbyLibraries(Iterable<EmbyLibrary> libraries) =>
    libraries
        .where((library) => library.collectionType?.toLowerCase() != 'photos')
        .toList(growable: false);

/// Platform overridable remote-library inclusion filter. Desktop keeps every
/// selectable library (including music). iOS has no music module, so it hides
/// and skips music libraries during sync while retaining the shared default.
typedef RemoteLibraryFilter = bool Function(EmbyLibrary library);

bool includeEveryRemoteLibrary(EmbyLibrary library) => true;

bool isIosVideoLibrary(EmbyLibrary library) {
  final type = library.collectionType?.toLowerCase();
  return type != 'music' && type != 'photos';
}

final remoteLibraryFilterProvider = Provider<RemoteLibraryFilter>(
  (_) => includeEveryRemoteLibrary,
);

List<EmbyLibrary> selectableIosVideoLibraries(
  Iterable<EmbyLibrary> libraries,
) => selectableEmbyLibraries(libraries.where(isIosVideoLibrary));

/// Whether a library-selection save changes the synced library scope.
bool remoteLibraryScopeChanged(SourceOptions previous, SourceOptions next) {
  final before = previous.selectedEmbyLibraryIDs.toSet();
  final after = next.selectedEmbyLibraryIDs.toSet();
  return before.length != after.length || !before.containsAll(after);
}
