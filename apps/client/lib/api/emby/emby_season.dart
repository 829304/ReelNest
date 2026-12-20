/// Token-free season metadata returned by the remote server.
///
/// Seasons are not part of the playable library index; they only supply
/// display metadata and image identities for the iOS work detail page.
class EmbySeason {
  const EmbySeason({
    required this.id,
    required this.name,
    this.indexNumber,
    this.overview,
    this.premiereDate,
    this.endDate,
    this.hasPoster = false,
    this.hasBackdrop = false,
    this.hasLogo = false,
  });

  final String id;
  final String name;
  final int? indexNumber;
  final String? overview, premiereDate, endDate;
  final bool hasPoster, hasBackdrop, hasLogo;

  factory EmbySeason.fromServer(Map raw) {
    final id = raw['Id'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Season without Id');
    }
    final tags = raw['ImageTags'];
    String? text(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    int? index;
    final rawIndex = raw['IndexNumber'];
    if (rawIndex is int) {
      index = rawIndex;
    } else if (rawIndex is num) {
      index = rawIndex.toInt();
    } else if (rawIndex != null) {
      index = int.tryParse(rawIndex.toString());
    }
    return EmbySeason(
      id: id.trim(),
      name: text(raw['Name']) ?? '',
      indexNumber: index,
      overview: text(raw['Overview']),
      premiereDate: text(raw['PremiereDate']),
      endDate: text(raw['EndDate']),
      hasPoster: tags is Map && tags['Primary'] != null,
      hasBackdrop:
          raw['BackdropImageTags'] is List &&
          (raw['BackdropImageTags'] as List).isNotEmpty,
      hasLogo: tags is Map && tags['Logo'] != null,
    );
  }
}

/// Minimal display data for one similar title. No server paths or URLs are
/// retained; posters are fetched through the normal authenticated image API.
class EmbySimilarItem {
  const EmbySimilarItem({
    required this.id,
    required this.name,
    required this.type,
    this.year,
    this.rating,
    this.hasPoster = false,
    this.hasBackdrop = false,
  });

  final String id, name, type;
  final int? year;
  final double? rating;
  final bool hasPoster, hasBackdrop;

  factory EmbySimilarItem.fromServer(Map raw) {
    final id = raw['Id'];
    if (id is! String || id.trim().isEmpty) {
      throw const FormatException('Similar item without Id');
    }
    String? text(Object? value) =>
        value is String && value.trim().isNotEmpty ? value.trim() : null;
    final rawType = (text(raw['Type']) ?? '').toLowerCase();
    final type = switch (rawType) {
      'series' || 'tvshow' || 'show' => 'tvShow',
      'movie' => 'movie',
      _ => rawType,
    };
    final rawYear = raw['ProductionYear'];
    final rawRating = raw['CommunityRating'];
    final tags = raw['ImageTags'];
    return EmbySimilarItem(
      id: id.trim(),
      name: text(raw['Name']) ?? '',
      type: type,
      year: rawYear is num ? rawYear.toInt() : null,
      rating: rawRating is num && rawRating > 0 ? rawRating.toDouble() : null,
      hasPoster: tags is Map && tags['Primary'] != null,
      hasBackdrop:
          raw['BackdropImageTags'] is List &&
          (raw['BackdropImageTags'] as List).isNotEmpty,
    );
  }
}
