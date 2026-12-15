import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../platform/macos_network.dart';
import '../../../platform/secure_credential_store.dart';
import '../../../platform/windows_smb_connection.dart';
import '../data/network_device_repository.dart';
import 'source_providers.dart';

export '../../../domain/smb_location.dart';
export '../data/network_device_repository.dart';

final macosNetworkShareProvider = Provider<MacosNetworkShare?>(
  (_) => MacosNetworkShare.current,
);

final networkDeviceSupportedProvider = Provider<bool>(
  (ref) => supportsWindowsSmb || ref.watch(macosNetworkShareProvider) != null,
);

final networkDeviceProvider = Provider<NetworkDeviceRepository>((ref) {
  return NetworkDeviceRepository(
    sources: ref.watch(sourceRepositoryProvider),
    connectShare: connectWindowsSmb,
    stores: (id) =>
        SecureCredentialStore(key: 'io.github.user829304.reelnest.smb.$id.v1'),
  );
});
