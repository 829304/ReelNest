import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/media_source.dart';
import '../../application/emby_providers.dart';
import '../../application/source_providers.dart';
import '../emby_sheets.dart';
import 'ios_add_server_sheet.dart';

/// Shared iOS add-server entry: choose Emby/Jellyfin/Plex, connect through the
/// existing validated connector flow, refresh reachability and start sync.
///
/// The connection sheet is reused from the shared source module in this P2
/// skeleton; P3 replaces the connection chrome with an iOS-native flow while
/// keeping the same repository and sync contracts.
Future<MediaSource?> showIosAddServerFlow(BuildContext context) async {
  final kind = await showIosAddServerSheet(context);
  if (kind == null || !context.mounted) return null;
  final container = ProviderScope.containerOf(context, listen: false);
  final added = await showCupertinoDialog<MediaSource>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EmbyConnectionSheet(
      repository: container.read(embyConnectionProvider),
      kind: kind,
    ),
  );
  if (added == null) return null;
  container.invalidate(sourceReachabilityProvider);
  unawaited(container.read(sourceScansProvider.notifier).scan(added.id));
  return added;
}

/// Opens the existing library-selection + policy sheet for a remote source.
Future<bool> showIosSourceSettings(
  BuildContext context,
  MediaSource source,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final scopeChanged = await showCupertinoDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EmbyLibrarySheet(
      source: source,
      repository: container.read(embyConnectionProvider),
    ),
  );
  container.invalidate(sourceReachabilityProvider);
  if (scopeChanged == true) {
    unawaited(container.read(sourceScansProvider.notifier).scan(source.id));
  }
  return scopeChanged == true;
}

/// Opens the existing re-authentication sheet for a remote source.
Future<MediaSource?> showIosSourceReauthentication(
  BuildContext context,
  MediaSource source,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final updated = await showCupertinoDialog<MediaSource>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EmbyConnectionSheet(
      source: source,
      repository: container.read(embyConnectionProvider),
    ),
  );
  container.invalidate(sourceReachabilityProvider);
  return updated;
}
