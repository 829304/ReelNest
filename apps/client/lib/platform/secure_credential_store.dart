import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/app_failure.dart';
import '../storage/credential_store.dart';
import '../storage/portable_credential_store.dart';
import '../storage/runtime_storage_paths.dart';

class SecureCredentialStore implements CredentialStore {
  SecureCredentialStore({FlutterSecureStorage? storage, required this.key})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            // No Keychain sharing or app group is needed by the macOS client.
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
            // iOS credentials stay in the device-only Keychain: available after
            // the first unlock, excluded from backups/other devices.
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
              synchronizable: false,
            ),
          );

  final FlutterSecureStorage _storage;
  final String key;
  late final CredentialStore? _portable = Platform.isWindows
      ? PortableCredentialStore(
          directory: RuntimeStoragePaths.current.credentials,
          key: key,
        )
      : null;

  @override
  Future<String?> read() async {
    if (_portable != null) return _portable.read();
    try {
      return await _storage.read(key: key);
    } catch (_) {
      throw AppFailure.storage;
    }
  }

  @override
  Future<void> write(String value) async {
    if (_portable != null) return _portable.write(value);
    try {
      await _storage.write(key: key, value: value);
      if (await _storage.read(key: key) != value) {
        throw AppFailure.storage;
      }
    } catch (_) {
      throw AppFailure.storage;
    }
  }

  @override
  Future<void> clear() async {
    if (_portable != null) return _portable.clear();
    try {
      await _storage.delete(key: key);
      if (await _storage.read(key: key) != null) {
        throw AppFailure.storage;
      }
    } catch (_) {
      throw AppFailure.storage;
    }
  }
}
