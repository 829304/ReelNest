import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../sources/application/source_providers.dart';
import '../../vault/application/vault_controller.dart';
import '../data/metadata_history_repository.dart';
import '../domain/metadata_history.dart';

export '../domain/metadata_history.dart';

final metadataHistoryRepositoryProvider = Provider<MetadataHistoryRepository>(
  (ref) => MetadataHistoryRepository(
    ref.watch(sourceRepositoryProvider),
    vaultUnlocked: () =>
        ref.mounted && ref.read(vaultProvider).asData?.value.unlocked == true,
  ),
);

final metadataHistoryProvider = FutureProvider.autoDispose<MetadataHistory>((
  ref,
) {
  ref.watch(sourceChangesProvider);
  ref.watch(
    vaultProvider.select((value) => value.asData?.value.unlocked == true),
  );
  return ref.watch(metadataHistoryRepositoryProvider).load();
}, retry: (_, _) => null);

final latestMetadataCorrectionProvider = FutureProvider.autoDispose
    .family<MetadataCorrectionBatch?, MediaIdentity>((ref, identity) {
      ref.watch(sourceChangesProvider);
      ref.watch(
        vaultProvider.select((value) => value.asData?.value.unlocked == true),
      );
      return ref.watch(metadataHistoryRepositoryProvider).latest(identity);
    }, retry: (_, _) => null);
