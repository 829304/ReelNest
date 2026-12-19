import 'package:flutter/cupertino.dart';

import '../../../ratings/domain/media_rating.dart';

/// Shared rating badges for detail and hero surfaces. Missing sources are
/// omitted upstream; unknown sources are ignored here.
class IosRatingsRow extends StatelessWidget {
  const IosRatingsRow({
    required this.ratings,
    required this.labelColor,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
    super.key,
  });

  final List<MediaRating> ratings;
  final Color labelColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final visible = ratings.where((r) => r.value > 0).toList(growable: false);
    if (visible.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 6,
        children: [
          for (final rating in visible)
            _IosRatingItem(rating: rating, labelColor: labelColor),
        ],
      ),
    );
  }
}

class _IosRatingItem extends StatelessWidget {
  const _IosRatingItem({required this.rating, required this.labelColor});

  final MediaRating rating;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    final key = rating.source.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    final Widget? badge = switch (key) {
      'imdb' => Container(
        height: 12,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFFF5C518),
          borderRadius: BorderRadius.circular(2.5),
        ),
        child: const Text(
          'IMDb',
          style: TextStyle(
            color: Color(0xFF101010),
            fontSize: 9.5,
            height: 1,
            fontWeight: FontWeight.w800,
            letterSpacing: -.2,
          ),
        ),
      ),
      'trakt' => Container(
        width: 12,
        height: 12,
        decoration: const BoxDecoration(
          color: Color(0xFF7B5CFA),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: const Icon(
          CupertinoIcons.checkmark,
          size: 7.5,
          color: Color(0xFFFFFFFF),
        ),
      ),
      'rottentomatoescritics' ||
      'rottentomatoes' ||
      'tomato' => const Text('🍅', style: TextStyle(fontSize: 12, height: 1)),
      'rottentomatoesaudience' ||
      'popcorn' => const Text('🍿', style: TextStyle(fontSize: 12, height: 1)),
      'tmdb' ||
      'themoviedb' => Container(
        height: 12,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF01B4E4),
          borderRadius: BorderRadius.circular(3),
        ),
        child: const Text(
          'TMDB',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 8.5,
            height: 1,
            fontWeight: FontWeight.w800,
            letterSpacing: -.1,
          ),
        ),
      ),
      'douban' || '豆瓣' => Container(
        height: 12,
        padding: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF2E963D),
          borderRadius: BorderRadius.circular(3),
        ),
        child: const Text(
          '豆瓣',
          style: TextStyle(
            color: Color(0xFFFFFFFF),
            fontSize: 8.5,
            height: 1,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      _ => null,
    };
    if (badge == null) return const SizedBox.shrink();
    final percentValue = rating.percent
        ? (rating.value <= 10 && key.contains('tomato')
              ? rating.value * 10
              : rating.value)
              .clamp(0, 100)
              .round()
        : null;
    final label = percentValue != null
        ? '$percentValue%'
        : rating.value.toStringAsFixed(1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        badge,
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            color: labelColor,
            fontSize: 13,
            height: 1.1,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
