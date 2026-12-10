import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/application/source_providers.dart';
import '../data/local_cover_settings_store.dart';
import '../domain/local_cover_settings.dart';

export '../domain/local_cover_settings.dart';

final localCoverSettingsStoreProvider = Provider<LocalCoverSettingsStore>(
  (ref) =>
      LocalCoverSettingsStore(ref.watch(sourceRepositoryProvider).database),
);

final localCoverSettingsProvider =
    AsyncNotifierProvider<LocalCoverSettingsController, LocalCoverSettings>(
      LocalCoverSettingsController.new,
      retry: (_, _) => null,
    );

class LocalCoverSettingsController extends AsyncNotifier<LocalCoverSettings> {
  Future<void> _pending = Future.value();

  @override
  Future<LocalCoverSettings> build() =>
      ref.watch(localCoverSettingsStoreProvider).read();

  Future<void> setMode(LocalCoverMode value) =>
      _change((settings) => settings.copyWith(mode: value));

  Future<void> setAvoidBlackFrames(bool value) =>
      _change((settings) => settings.copyWith(avoidBlackFrames: value));

  Future<void> setCapturePercent(int value) =>
      _change((settings) => settings.copyWith(capturePercent: value));

  Future<void> setConcurrency(int value) =>
      _change((settings) => settings.copyWith(concurrency: value));

  Future<void> _change(LocalCoverSettings Function(LocalCoverSettings) update) {
    final store = ref.read(localCoverSettingsStoreProvider);
    final initial = future;
    final operation = _pending.then((_) async {
      try {
        await initial;
      } catch (_) {
        // Allow a user edit to retry a failed read.
      }
      if (!ref.mounted) return;
      final next = await store.update(update);
      if (ref.mounted) state = AsyncData(next);
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }
}
