import 'dart:io';

import 'package:flutter/services.dart';

/// Match the Swift connector's display name without changing the stored ID.
Future<String> embyDeviceName() async {
  if (!Platform.isMacOS) return Platform.localHostname;
  const channel = MethodChannel('reelnest/emby_device');
  try {
    final name = await channel.invokeMethod<String>('localizedName');
    if (name != null && name.trim().isNotEmpty) return name;
  } on MissingPluginException {
    // Widget tests have no native host.
  } on PlatformException {
    // The system may be unable to resolve a localized name.
  }
  return 'Mac';
}
