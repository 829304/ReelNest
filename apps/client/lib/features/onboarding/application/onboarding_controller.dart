import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../features/sources/application/source_providers.dart';
import '../../../storage/preference_store.dart';

final onboardingProvider = AsyncNotifierProvider<OnboardingController, bool>(
  OnboardingController.new,
);

class OnboardingController extends AsyncNotifier<bool> {
  static const preferenceKey = 'global.hasCompletedOnboarding';
  Future<void>? _completion;

  @override
  Future<bool> build() async {
    final database = ref.watch(sourceRepositoryProvider).database;
    return await database.preferenceValue(preferenceKey) == 'true';
  }

  Future<void> complete() {
    if (state.asData?.value == true || state.isLoading) return Future.value();
    return _completion ??= _save().whenComplete(() => _completion = null);
  }

  Future<void> _save() async {
    await ref
        .read(sourceRepositoryProvider)
        .database
        .writePreference(preferenceKey, 'true');
    if (ref.mounted) state = const AsyncData(true);
  }
}
