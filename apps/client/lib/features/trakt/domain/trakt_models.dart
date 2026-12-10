import '../../../domain/media_source.dart';

enum TraktField {
  watched('已看'),
  watchlist('想看');

  const TraktField(this.label);
  final String label;
}

enum TraktResolution { useRemote, keepLocal, ignore }

enum TraktKind { movie, show, episode }

typedef TraktMediaRef = ({
  TraktKind kind,
  int tmdbId,
  int? season,
  int? episode,
});

typedef TraktRemoteState = Map<TraktField, Set<TraktMediaRef>>;

class TraktDeviceCode {
  const TraktDeviceCode({
    required this.userCode,
    required this.verificationUrl,
    this.deviceCode = '',
    this.interval = const Duration(seconds: 5),
    this.expiresIn = const Duration(minutes: 10),
  });

  final String userCode, deviceCode;
  final Uri verificationUrl;
  final Duration interval, expiresIn;
}

class TraktState {
  const TraktState({
    this.clientId = '',
    this.configured = false,
    this.connected = false,
    this.enabled = false,
    this.connecting = false,
    this.importing = false,
    this.device,
    this.lastSyncedAt,
    this.syncError,
  });

  final String clientId;
  final bool configured, connected, enabled, connecting, importing;
  final TraktDeviceCode? device;
  final DateTime? lastSyncedAt;
  final String? syncError;
}

class TraktConflict {
  const TraktConflict({
    required this.identity,
    required this.title,
    required this.field,
    required this.localValue,
    required this.remoteValue,
    this.revision = '',
  });

  final MediaIdentity identity;
  final String title, revision;
  final TraktField field;
  final bool localValue, remoteValue;
}
