import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../application/async_tasks.dart';
import '../../../domain/media_source.dart';
import '../../../platform/secure_credential_store.dart';
import '../../../storage/credential_store.dart';
import '../../library/data/video_preferences_repository.dart';
import '../../playback/data/playback_repository.dart';
import '../../sources/application/source_providers.dart';
import '../data/trakt_client.dart';
import '../data/trakt_library.dart';
import '../domain/trakt_models.dart';

export '../domain/trakt_models.dart';

final traktCredentialsProvider = Provider<CredentialStore>(
  (_) => SecureCredentialStore(key: 'io.github.user829304.reelnest.trakt.v1'),
);

final traktClientProvider = Provider<TraktClient>((ref) {
  final client = TraktClient();
  ref.onDispose(client.dispose);
  return client;
});

final traktProvider = AsyncNotifierProvider<TraktController, TraktState>(
  TraktController.new,
  retry: (_, _) => null,
);

final traktConflictsProvider = FutureProvider.autoDispose<List<TraktConflict>>((
  ref,
) {
  ref.watch(sourceChangesProvider);
  final connected = ref.watch(
    traktProvider.select((value) => value.asData?.value.connected == true),
  );
  if (!connected) return const [];
  return ref.read(traktProvider.notifier).conflicts();
}, retry: (_, _) => null);

class TraktController extends AsyncNotifier<TraktState> {
  final _tasks = SerialTaskQueue();
  late TraktClient _client;
  late CredentialStore _secure;
  late TraktLibrary _library;
  _Account _account = const _Account();
  Timer? _timer;
  ScanCancellation? _auth, _operation;
  TraktDeviceCode? _device;
  DateTime? _lastSynced, _retryAfter;
  String? _syncError;
  bool _enabled = false, _importing = false, _draining = false;
  bool _uncertainWrite = false, _closing = false, _drainAgain = false;

  @override
  Future<TraktState> build() async {
    _client = ref.watch(traktClientProvider);
    _secure = ref.watch(traktCredentialsProvider);
    _library = TraktLibrary(ref.watch(sourceRepositoryProvider).database);
    ref.onDispose(() {
      _timer?.cancel();
      _auth?.cancel();
      _operation?.cancel();
    });
    ref.listen(sourceChangesProvider, (_, _) => requestDrain());
    try {
      final saved = await _secure.read();
      if (!ref.mounted) return const TraktState();
      if (saved != null) _account = _Account.fromJson(jsonDecode(saved) as Map);
      final active = await _library.activeSession();
      if (!ref.mounted) return const TraktState();
      _enabled = active != null && active == _account.session;
      if (active != null && !_enabled) await _library.reset();
      if (_account.session != null) _lastSynced = await _library.lastSynced();
      if (ref.mounted && _enabled && !_closing) _startTimer();
      return _view;
    } catch (_) {
      throw const SourceFailure('无法读取 Trakt 的本机凭据，请检查便携存储后重试。');
    }
  }

  TraktState get _view => TraktState(
    clientId: _account.clientId,
    configured: _account.clientId.isNotEmpty,
    connected: _account.session != null,
    enabled: _enabled,
    connecting: _auth != null,
    importing: _importing,
    device: _device,
    lastSyncedAt: _lastSynced,
    syncError: _syncError,
  );

  void _notify() {
    if (ref.mounted) state = AsyncData(_view);
  }

  Future<void> configure(String clientId) async {
    await future;
    await _tasks.run(() async {
      final id = clientId.trim();
      if (!_key(id)) {
        throw const SourceFailure('请填写有效的 Trakt Client ID。');
      }
      if (id == _account.clientId) return;
      if (_auth != null || _account.session != null) {
        throw const SourceFailure('请先结束当前授权或断开已有的 Trakt 连接。');
      }
      await _save(_Account(clientId: id));
      _notify();
    });
  }

  static bool _key(String value) =>
      value.isNotEmpty &&
      value.length <= 512 &&
      !value.runes.any((c) => c <= 32 || c >= 127);

  Future<void> connect() async {
    await future;
    if (_closing || _auth != null || _account.session != null) return;
    if (!_view.configured) {
      throw const SourceFailure('请先配置 Trakt Client ID。');
    }
    final cancel = _auth = ScanCancellation();
    final credentials = _account;
    _notify();
    try {
      final device = await _client.deviceCode(credentials.clientId, cancel);
      cancel.check();
      _device = device;
      _notify();
      final lifetime = Stopwatch()..start();
      var interval = device.interval;
      while (lifetime.elapsed + interval < device.expiresIn) {
        await awaitWithCancellation(
          cancel,
          () => Future<void>.delayed(interval),
        );
        cancel.check();
        TraktTokens? tokens;
        try {
          tokens = await _client.poll(
            credentials.clientId,
            device.deviceCode,
            cancel,
          );
        } on TraktHttpFailure catch (error) {
          if (error.status != 429) rethrow;
          final retry =
              error.retryAfter ?? interval + const Duration(seconds: 5);
          if (retry > interval) interval = retry;
        }
        cancel.check();
        if (tokens == null) continue;
        await _tasks.run(() async {
          cancel.check();
          final approved = credentials.withSession(_newSession(), tokens!);
          await _library.reset();
          await _save(approved);
          try {
            await _library.enable(approved.session);
          } catch (_) {
            await _save(credentials);
            rethrow;
          }
          _enabled = true;
          _syncError = null;
          _lastSynced = null;
          _restartSync();
        });
        return;
      }
      throw const SourceFailure('Trakt 授权验证码已过期，请重新连接。');
    } on ScanCancelled {
      return;
    } finally {
      if (identical(_auth, cancel)) {
        _auth = null;
        _device = null;
        _notify();
      }
    }
  }

  void cancelConnect() => _auth?.cancel();

  Future<void> disconnect() async {
    await future;
    cancelConnect();
    _operation?.cancel();
    await _tasks.run(() async {
      _enabled = false;
      _timer?.cancel();
      await _library.reset();
      await _save(_Account(clientId: _account.clientId));
      _lastSynced = null;
      _syncError = null;
      _retryAfter = null;
      _uncertainWrite = false;
      if (ref.mounted) ref.invalidate(traktConflictsProvider);
      _notify();
    });
  }

  Future<void> setEnabled(bool enabled) async {
    await future;
    if (!enabled) _operation?.cancel();
    await _tasks.run(() async {
      final session = _account.session;
      if (session == null) throw const SourceFailure('请先连接 Trakt。');
      await _library.enable(enabled ? session : null);
      _enabled = enabled;
      _restartSync();
      _notify();
    });
  }

  Future<int> importState() async {
    await future;
    if (_importing) throw const SourceFailure('Trakt 导入正在进行。');
    _importing = true;
    _notify();
    try {
      return await _tasks.run(() async {
        final session = _active();
        return _run((cancel) async {
          final remote = await _authorized(cancel, _client.readState);
          cancel.check();
          final count = await _library.importState(session, remote);
          _lastSynced = DateTime.now();
          await _library.recordSynced(_lastSynced!);
          if (ref.mounted) ref.invalidate(traktConflictsProvider);
          return count;
        });
      });
    } finally {
      _importing = false;
      _notify();
    }
  }

  Future<List<TraktConflict>> conflicts() async {
    final session = _account.session;
    return session == null ? const [] : _library.conflicts(session);
  }

  Future<void> resolve(
    TraktConflict conflict,
    TraktResolution resolution,
  ) async {
    await future;
    await _tasks.run(() async {
      final session = _active();
      final sources = ref.read(sourceRepositoryProvider);
      if (resolution == TraktResolution.keepLocal) {
        await _run((cancel) async {
          final current = await _library.validate(session, conflict);
          await _push(
            cancel,
            current.field,
            current.value,
            [current.reference],
            validate: () async => [
              (await _library.validate(session, conflict)).reference,
            ],
          );
          await _library.database.transaction(() async {
            await _library.validate(session, conflict);
            await _library.clearPendingField(session, conflict);
            await _library.finish(session, conflict, ignore: false);
          });
        });
      } else {
        await _library.database.transaction(() async {
          sources.requireMutationAllowed(conflict.identity.sourceId);
          final item = await _library.validate(session, conflict);
          if (resolution == TraktResolution.useRemote) {
            if (item.field == TraktField.watched) {
              final playback = PlaybackRepository(_library.database);
              if (conflict.remoteValue) {
                await playback.markWatched(
                  [item.identity],
                  true,
                  publishTrakt: false,
                );
                if (item.reference.kind == TraktKind.movie) {
                  await VideoPreferencesRepository(sources).setWatchlistMany(
                    [item.identity],
                    false,
                    publishTrakt: false,
                  );
                }
              } else {
                await playback.clearHistory([
                  item.identity,
                ], publishTrakt: false);
              }
            } else {
              await VideoPreferencesRepository(sources).setWatchlistMany(
                [item.identity],
                conflict.remoteValue,
                publishTrakt: false,
              );
            }
            await _library.clearPendingField(session, conflict);
          }
          await _library.finish(
            session,
            conflict,
            ignore: resolution == TraktResolution.ignore,
          );
        });
        sources.traceChanged(sourceIds: [conflict.identity.sourceId]);
      }
      if (ref.mounted) ref.invalidate(traktConflictsProvider);
    });
  }

  String _active() {
    final session = _account.session;
    if (_closing || !_enabled || session == null || !ref.mounted) {
      throw const SourceFailure('请先连接 Trakt 并开启同步。');
    }
    return session;
  }

  void _restartSync() {
    _timer?.cancel();
    _retryAfter = null;
    if (_enabled && !_closing) _startTimer();
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => requestDrain());
    requestDrain();
  }

  void requestDrain() {
    if (_closing ||
        !_enabled ||
        !ref.mounted ||
        (_retryAfter?.isAfter(DateTime.now()) ?? false)) {
      return;
    }
    if (_draining) {
      _drainAgain = true;
      return;
    }
    _draining = true;
    unawaited(
      _tasks
          .run(() async {
            if (_closing || !_enabled || !ref.mounted) return;
            final session = _active();
            try {
              await _run((cancel) async {
                var changes = await _library.pending(session);
                if (changes.isEmpty) return;
                if (_uncertainWrite) {
                  final remote = await _authorized(cancel, _client.readState);
                  for (final job in changes) {
                    final item = job.change;
                    if (remote[item.field]!.contains(item.reference) ==
                        item.value) {
                      await _library.removePending(session, job.revision);
                    }
                  }
                  _uncertainWrite = false;
                  changes = await _library.pending(session);
                }
                // Combine consecutive compatible jobs without reordering opposing intents.
                String? rejection;
                while (changes.isNotEmpty) {
                  cancel.check();
                  final first = changes.first.change;
                  final batch = changes
                      .take(50)
                      .takeWhile(
                        (job) =>
                            job.change.field == first.field &&
                            job.change.value == first.value,
                      )
                      .toList();
                  try {
                    await _push(
                      cancel,
                      first.field,
                      first.value,
                      batch.map((job) => job.change.reference),
                      validate: () async {
                        final valid = <TraktMediaRef>{};
                        for (final job in batch) {
                          final change = job.change;
                          final current = await _library.current(
                            change.identity,
                            change.field,
                          );
                          if (current?.value == change.value &&
                              current?.reference == change.reference) {
                            valid.add(change.reference);
                          }
                        }
                        return valid;
                      },
                    );
                  } on TraktItemsNotFound catch (error) {
                    // A successful API response lists permanent item rejections.
                    // Retrying this batch would hold unrelated changes behind it.
                    rejection = error.message;
                  }
                  for (final job in batch) {
                    await _library.removePending(session, job.revision);
                  }
                  changes = changes.skip(batch.length).toList();
                }
                _syncError = rejection;
                if (rejection == null) {
                  _lastSynced = DateTime.now();
                  await _library.recordSynced(_lastSynced!);
                }
                _notify();
              });
            } on ScanCancelled {
              return;
            } catch (error) {
              final wait = error is TraktHttpFailure ? error.retryAfter : null;
              _retryAfter = DateTime.now().add(
                wait ?? const Duration(minutes: 2),
              );
              _syncError = error is SourceFailure
                  ? error.message
                  : 'Trakt 同步失败，请稍后重试。';
              _notify();
            }
          })
          .whenComplete(() {
            _draining = false;
            if (_drainAgain) {
              _drainAgain = false;
              requestDrain();
            }
          }),
    );
  }

  Future<void> _push(
    ScanCancellation cancel,
    TraktField field,
    bool value,
    Iterable<TraktMediaRef> items, {
    required Future<Iterable<TraktMediaRef>> Function() validate,
  }) async {
    try {
      await _authorized(cancel, (id, access, token) async {
        final distinct = items.toSet();
        if (field == TraktField.watched && value) {
          final watched = await _client.readWatched(
            id,
            access,
            token,
            movies: distinct.any((item) => item.kind == TraktKind.movie),
            episodes: distinct.any((item) => item.kind == TraktKind.episode),
          );
          distinct.removeAll(watched);
        }
        distinct.retainAll(await validate());
        token.check();
        await _client.push(id, access, field, value, distinct, token);
      });
    } on TraktItemsNotFound {
      rethrow;
    } catch (_) {
      _uncertainWrite = true;
      rethrow;
    }
  }

  Future<T> _run<T>(Future<T> Function(ScanCancellation) work) async {
    final token = _operation = ScanCancellation();
    try {
      return await work(token);
    } finally {
      if (_operation == token) _operation = null;
    }
  }

  Future<T> _authorized<T>(
    ScanCancellation cancel,
    Future<T> Function(String clientId, String access, ScanCancellation cancel)
    work,
  ) async {
    cancel.check();
    final account = _account;
    if (account.tokens == null) throw const SourceFailure('请先连接 Trakt。');
    final tokens = account.tokens!;
    try {
      return await work(account.clientId, tokens.access, cancel);
    } on TraktHttpFailure catch (error) {
      if (error.status != 401) rethrow;
      cancel.check();
      final refreshed = await _client.refresh(
        account.clientId,
        tokens.refresh,
        cancel,
      );
      // The refresh token was consumed by the server. Save both new tokens
      // while the queue still owns this account.
      await _save(account.withSession(account.session!, refreshed));
      cancel.check();
      return work(account.clientId, refreshed.access, cancel);
    }
  }

  Future<void> _save(_Account account) async {
    try {
      await _secure.write(jsonEncode(account.toJson()));
    } catch (_) {
      throw const SourceFailure('无法保存 Trakt 凭据，请检查本机便携存储。');
    }
    _account = account;
  }

  Future<void> close() {
    _closing = true;
    _timer?.cancel();
    _auth?.cancel();
    _operation?.cancel();
    _client.dispose();
    return _tasks.run(() async {});
  }

  static String _newSession() {
    final random = Random.secure();
    return base64UrlEncode(List<int>.generate(24, (_) => random.nextInt(256)));
  }
}

class _Account {
  const _Account({this.clientId = '', this.session, this.tokens});

  factory _Account.fromJson(Map data) {
    final session = data['session'] as String?;
    return _Account(
      clientId: data['clientId'] as String,
      session: session,
      tokens: session == null
          ? null
          : (
              access: data['access'] as String,
              refresh: data['refresh'] as String,
            ),
    );
  }

  final String clientId;
  final String? session;
  final TraktTokens? tokens;

  _Account withSession(String session, TraktTokens tokens) =>
      _Account(clientId: clientId, session: session, tokens: tokens);

  Map<String, Object?> toJson() => {
    'clientId': clientId,
    'session': session,
    'access': tokens?.access,
    'refresh': tokens?.refresh,
  };
}
