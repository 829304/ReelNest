/// Normalized external platform ratings consumed by iOS/detail UI.
class MediaRating {
  const MediaRating({
    required this.source,
    required this.value,
    this.percent = false,
    this.votes,
  });

  final String source;
  final double value;
  final bool percent;
  final int? votes;

  Map<String, dynamic> toJson() => {
    'source': source,
    'value': value,
    'percent': percent,
    'votes': votes,
  };

  factory MediaRating.fromJson(Map<String, dynamic> json) => MediaRating(
    source: json['source'] as String,
    value: (json['value'] as num).toDouble(),
    percent: json['percent'] as bool? ?? false,
    votes: (json['votes'] as num?)?.toInt(),
  );
}

class MediaRatings {
  const MediaRatings({required this.items, required this.fetchedAt});

  final List<MediaRating> items;
  final DateTime fetchedAt;

  bool get isEmpty => items.isEmpty;

  Map<String, dynamic> toJson() => {
    'items': items.map((item) => item.toJson()).toList(),
    'fetchedAt': fetchedAt.millisecondsSinceEpoch,
  };

  factory MediaRatings.fromJson(Map<String, dynamic> json) => MediaRatings(
    items: List.unmodifiable(
      ((json['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => MediaRating.fromJson(Map<String, dynamic>.from(item))),
    ),
    fetchedAt: DateTime.fromMillisecondsSinceEpoch(
      (json['fetchedAt'] as num?)?.toInt() ?? 0,
      isUtc: true,
    ),
  );
}

typedef MediaRatingsQuery = ({String mediaType, String? tmdbId, String? imdbId});
