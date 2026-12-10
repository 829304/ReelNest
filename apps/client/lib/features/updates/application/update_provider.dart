import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../storage/library_database.dart';
import '../../../storage/preference_store.dart';
import '../../sources/application/source_providers.dart';
import '../data/github_release_client.dart';
import '../domain/app_update.dart';

export '../domain/app_update.dart';

final appVersionProvider = FutureProvider<AppVersion>((ref) async {
  const override = String.fromEnvironment('REELNEST_VERSION');
  final String input;
  if (override.isNotEmpty) {
    input = override;
  } else {
    final manifest = await rootBundle.loadString('pubspec.yaml');
    input =
        RegExp(
          r'^version:[ \t]*([^\s#]+)',
          multiLine: true,
        ).firstMatch(manifest)?.group(1) ??
        '';
  }
  return AppVersion.parse(input) ??
      (throw const SourceFailure('无法读取此 ReelNest 构建的版本号。'));
}, retry: (_, _) => null);

final githubReleaseClientProvider = Provider<GitHubReleaseClient>((ref) {
  final client = GitHubReleaseClient();
  ref.onDispose(client.close);
  return client;
});

final updateClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final appUpdateProvider =
    AsyncNotifierProvider<AppUpdateController, AppUpdateState>(
      AppUpdateController.new,
      retry: (_, _) => null,
    );

class AppUpdateController extends AsyncNotifier<AppUpdateState> {
  static const _skipped = 'app.update.skipped';
  static const _lastSuccess = 'app.update.last.success';
  static const _lastAttempt = 'app.update.last.attempt';
  static const _failureInterval = Duration(hours: 4);

  late LibraryDatabase _database;
  ScanCancellation? _cancel;
  bool _stopping = false;

  void stop() {
    _stopping = true;
    _cancel?.cancel();
  }

  @override
  Future<AppUpdateState> build() async {
    _database = ref.read(sourceRepositoryProvider).database;
    ref.onDispose(() => _cancel?.cancel());
    return AppUpdateState(
      skippedTag: await _database.preferenceValue(_skipped),
    );
  }

  Future<UpdateCheckResult> check({bool manual = true}) async {
    await future;
    if (_stopping || _cancel != null || !ref.mounted) {
      return UpdateCheckResult.inProgress;
    }
    final cancel = _cancel = ScanCancellation();
    try {
      if (!manual && !await _claimBackgroundCheck()) {
        return UpdateCheckResult.inProgress;
      }
      cancel.check();
      _setChecking(true);
      final current = await ref.read(appVersionProvider.future);
      cancel.check();
      final next = await ref
          .read(githubReleaseClientProvider)
          .latest(current, cancel, platform: Platform.operatingSystem);
      cancel.check();
      final now = ref.read(updateClockProvider)();
      await _database.writePreference(_lastSuccess, now.toIso8601String());
      var skippedTag = await _database.preferenceValue(_skipped);
      if (next == null) return UpdateCheckResult.unpublished;
      if (AppVersion.parse(next.version)!.compareTo(current) <= 0) {
        return UpdateCheckResult.current;
      }
      if (!manual && next.tag == skippedTag) return UpdateCheckResult.current;
      if (skippedTag != null && skippedTag != next.tag) {
        await _database.writePreference(_skipped, null);
        skippedTag = null;
      }
      if (ref.mounted) {
        state = AsyncData(
          AppUpdateState(checking: true, release: next, skippedTag: skippedTag),
        );
      }
      return UpdateCheckResult.available;
    } on ScanCancelled {
      return UpdateCheckResult.inProgress;
    } finally {
      _cancel = null;
      if (ref.mounted) _setChecking(false);
    }
  }

  Future<bool> _claimBackgroundCheck() async {
    final now = ref.read(updateClockProvider)();
    return _database.transaction(() async {
      final success = await _savedDate(_lastSuccess);
      if (success != null &&
          (success.isAfter(now) ||
              (success.year == now.year &&
                  success.month == now.month &&
                  success.day == now.day))) {
        return false;
      }
      final attempt = await _savedDate(_lastAttempt);
      if (attempt != null &&
          now.difference(attempt) < _failureInterval &&
          !attempt.isAfter(now)) {
        return false;
      }
      await _database.writePreference(_lastAttempt, now.toIso8601String());
      return true;
    });
  }

  Future<DateTime?> _savedDate(String key) async =>
      DateTime.tryParse(await _database.preferenceValue(key) ?? '')?.toLocal();

  Future<void> skip(String tag) async {
    if (state.value?.release?.tag != tag) return;
    await _database.writePreference(_skipped, tag);
    if (!ref.mounted) return;
    final current = state.requireValue;
    state = AsyncData(
      AppUpdateState(
        checking: current.checking,
        release: current.release?.tag == tag ? null : current.release,
        skippedTag: tag,
      ),
    );
  }

  Future<void> restoreReminder() async {
    await _database.writePreference(_skipped, null);
    if (!ref.mounted) return;
    final current = state.requireValue;
    state = AsyncData(
      AppUpdateState(checking: current.checking, release: current.release),
    );
  }

  void dismiss(String tag) {
    final current = state.value;
    if (current?.release?.tag != tag) return;
    state = AsyncData(
      AppUpdateState(
        checking: current!.checking,
        skippedTag: current.skippedTag,
      ),
    );
  }

  void _setChecking(bool checking) {
    final current = state.value;
    if (current == null || current.checking == checking) return;
    state = AsyncData(
      AppUpdateState(
        checking: checking,
        release: current.release,
        skippedTag: current.skippedTag,
      ),
    );
  }
}
