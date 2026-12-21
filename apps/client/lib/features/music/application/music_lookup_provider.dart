import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/music_lookup_client.dart';

export '../data/music_lookup_client.dart' show MusicLookupClient;

final musicLookupClientProvider = Provider<MusicLookupClient>((ref) {
  final client = MusicLookupClient();
  if (client case final MusicLookupClientLifecycle lifecycle) {
    ref.onDispose(lifecycle.close);
  }
  return client;
});
