import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../domain/media_source.dart';
import '../../application/emby_providers.dart';
import '../../application/source_providers.dart';
import 'ios_add_server_sheet.dart';
import 'ios_source_sheets.dart';

/// Shared iOS add-server entry: choose Emby/Jellyfin/Plex, connect through the
/// existing validated connector flow, refresh reachability and start sync.
Future<MediaSource?> showIosAddServerFlow(BuildContext context) async {
  final kind = await showIosAddServerSheet(context);
  if (kind == null || !context.mounted) return null;
  final container = ProviderScope.containerOf(context, listen: false);
  final added = await showIosConnectionSheet(
    context: context,
    repository: container.read(embyConnectionProvider),
    kind: kind,
  );
  if (added == null) return null;
  container.invalidate(sourceReachabilityProvider);
  unawaited(container.read(sourceScansProvider.notifier).scan(added.id));
  return added;
}

/// Opens the iOS library-selection + policy sheet for a remote source.
/// Returns null when cancelled, false when saved without changing scope, and
/// true when the saved scope requires a new sync.
Future<bool?> showIosSourceSettings(
  BuildContext context,
  MediaSource source,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final scopeChanged = await showIosSourceSettingsSheet(
    context: context,
    source: source,
    repository: container.read(embyConnectionProvider),
  );
  container.invalidate(sourceReachabilityProvider);
  if (scopeChanged == true) {
    unawaited(container.read(sourceScansProvider.notifier).scan(source.id));
  }
  return scopeChanged;
}

/// Opens the iOS re-authentication sheet for a remote source.
Future<MediaSource?> showIosSourceReauthentication(
  BuildContext context,
  MediaSource source,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final updated = await showIosConnectionSheet(
    context: context,
    source: source,
    repository: container.read(embyConnectionProvider),
  );
  container.invalidate(sourceReachabilityProvider);
  return updated;
}
