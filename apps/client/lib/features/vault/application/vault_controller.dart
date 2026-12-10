import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/media_source.dart';
import '../../../platform/secure_credential_store.dart';
import '../../../storage/credential_store.dart';

final vaultCredentialProvider = Provider<CredentialStore>(
  (_) => SecureCredentialStore(key: 'io.github.user829304.reelnest.vault.v1'),
);

final vaultProvider = AsyncNotifierProvider<VaultController, VaultState>(
  VaultController.new,
  retry: (_, _) => null,
);

const vaultLockedFailure = SourceFailure('请先解锁保险库。');

class VaultState {
  const VaultState({
    this.name = '保险库',
    this.configured = false,
    this.unlocked = false,
  });

  final String name;
  final bool configured;
  final bool unlocked;
}

class VaultController extends AsyncNotifier<VaultState> {
  static final _pinPattern = RegExp(r'^[0-9]{4,8}$');
  static const _storageFailure = SourceFailure('无法读取或保存保险库设置，请重试。');
  List<int>? _salt, _digest;
  Future<void> _pending = Future.value();
  int _generation = 0;

  @override
  Future<VaultState> build() async {
    _salt = null;
    _digest = null;
    try {
      final stored = await ref.watch(vaultCredentialProvider).read();
      if (stored == null) return const VaultState();
      final doc = jsonDecode(stored) as Map<String, dynamic>;
      final name = doc['name'] as String;
      final salt = doc['salt'] as String?;
      final digest = doc['digest'] as String?;
      if (doc['v'] != 1 || (salt == null) != (digest == null)) {
        throw _storageFailure;
      }
      _salt = salt == null ? null : base64Decode(salt);
      _digest = digest == null ? null : base64Decode(digest);
      if (_salt != null && (_salt!.length != 16 || _digest!.length != 32)) {
        throw _storageFailure;
      }
      return VaultState(name: name, configured: _digest != null);
    } catch (_) {
      throw _storageFailure;
    }
  }

  bool get unlocked => state.asData?.value.unlocked == true;

  void lock() {
    _generation++;
    final current = state.asData?.value;
    if (current?.unlocked == true) {
      state = AsyncData(VaultState(name: current!.name, configured: true));
    }
  }

  Future<void> unlock(String pin) => _run((current, generation) async {
    if (!current.configured ||
        !_pinPattern.hasMatch(pin) ||
        _salt == null ||
        !_equal(_hash(pin, _salt!), _digest!)) {
      throw const SourceFailure('密码不正确，请输入 4 到 8 位数字。');
    }
    if (_generation == generation) {
      state = AsyncData(
        VaultState(name: current.name, configured: true, unlocked: true),
      );
    }
  });

  Future<void> setPin(String pin, String confirmation) =>
      _run((current, generation) async {
        if (current.configured && !current.unlocked) throw vaultLockedFailure;
        if (!_pinPattern.hasMatch(pin)) {
          throw const SourceFailure('请输入 4 到 8 位数字密码。');
        }
        if (pin != confirmation) throw const SourceFailure('两次输入的密码不一致。');
        final random = Random.secure();
        final salt = List.generate(16, (_) => random.nextInt(256));
        final digest = _hash(pin, salt);
        await _write(current.name, salt, digest);
        if (!ref.mounted) return;
        _salt = salt;
        _digest = digest;
        state = AsyncData(
          VaultState(
            name: current.name,
            configured: true,
            unlocked: _generation == generation,
          ),
        );
      });

  Future<void> rename(String name) => _run((current, generation) async {
    final trimmed = name.trim();
    final next = trimmed.isEmpty ? '保险库' : trimmed;
    await _write(next, _salt, _digest);
    if (!ref.mounted) return;
    state = AsyncData(
      VaultState(
        name: next,
        configured: current.configured,
        unlocked: current.unlocked && _generation == generation,
      ),
    );
  });

  Future<void> removePin() => _run((current, _) async {
    if (!current.unlocked) throw vaultLockedFailure;
    lock();
    await _write(current.name, null, null);
    if (!ref.mounted) return;
    _salt = null;
    _digest = null;
    state = AsyncData(VaultState(name: current.name));
  });

  Future<void> _run(Future<void> Function(VaultState, int) action) {
    final generation = _generation;
    final operation = _pending.then((_) async {
      final current = await future;
      if (!ref.mounted || generation != _generation) throw vaultLockedFailure;
      await action(current, generation);
    });
    _pending = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _write(String name, List<int>? salt, List<int>? digest) async {
    try {
      await ref
          .read(vaultCredentialProvider)
          .write(
            jsonEncode({
              'v': 1,
              'name': name,
              if (salt != null) 'salt': base64Encode(salt),
              if (digest != null) 'digest': base64Encode(digest),
            }),
          );
    } catch (_) {
      throw _storageFailure;
    }
  }

  static List<int> _hash(String pin, List<int> salt) =>
      sha256.convert([...salt, ...utf8.encode(pin)]).bytes;

  static bool _equal(List<int> actual, List<int> expected) {
    var differences = 0;
    for (var i = 0; i < actual.length; i++) {
      differences |= actual[i] ^ expected[i];
    }
    return differences == 0;
  }
}
