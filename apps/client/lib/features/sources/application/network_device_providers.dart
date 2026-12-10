import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/secure_credential_store.dart';
import '../../../platform/windows_smb_connection.dart';
import '../data/network_device_repository.dart';
import 'source_providers.dart';

export '../../../domain/smb_location.dart';
export '../data/network_device_repository.dart';

final networkDeviceSupportedProvider = Provider<bool>(
  (_) => Platform.isWindows,
);

final networkDeviceProvider = Provider<NetworkDeviceRepository>((ref) {
  return NetworkDeviceRepository(
    sources: ref.watch(sourceRepositoryProvider),
    connectShare: connectWindowsSmb,
    stores: (id) =>
        SecureCredentialStore(key: 'io.github.user829304.reelnest.smb.$id.v1'),
  );
});
