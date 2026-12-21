import '../../../../domain/media_source.dart';

/// Route payload for the single iOS full-screen player.
class IosPlaybackRequest {
  const IosPlaybackRequest({
    required this.identity,
    required this.title,
    this.subtitle,
  });

  final MediaIdentity identity;
  final String title;
  final String? subtitle;
}
