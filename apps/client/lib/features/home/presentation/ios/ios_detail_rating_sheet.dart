import 'dart:async';

import 'package:flutter/cupertino.dart';

import '../../../../ui/ios/ios_components.dart';
import '../../../../ui/ios/ios_theme.dart';

class IosRatingChoice {
  const IosRatingChoice.rating(double value) : rating = value, clear = false;
  const IosRatingChoice.clear() : rating = null, clear = true;

  final double? rating;
  final bool clear;
}

/// Compact personal-rating picker for movie/series detail and bulk actions.
/// Cancelling the popup returns null; clearing is explicit and distinct from
/// cancel so a user cannot accidentally erase a rating by tapping outside.
Future<IosRatingChoice?> showIosRatingPicker({
  required BuildContext context,
  String? title,
  double? current,
}) => showCupertinoModalPopup<IosRatingChoice>(
  context: context,
  barrierColor: const Color(0x8C000000),
  builder: (_) => _IosRatingPickerSheet(title: title, current: current),
);

class _IosRatingPickerSheet extends StatelessWidget {
  const _IosRatingPickerSheet({this.title, this.current});

  final String? title;
  final double? current;

  @override
  Widget build(BuildContext context) {
    final p = IosPalette.of(context);
    final value = current == null ? 0 : current!.round().clamp(0, 5);
    final subtitle = [
      if (title != null && title!.trim().isNotEmpty) title!.trim(),
      value == 0 ? '尚未评级' : '$value 星',
    ].join(' · ');
    return IosBottomSheetPanel(
      key: const ValueKey('ios-rating-sheet'),
      title: '个人评级',
      subtitle: subtitle,
      maxHeightFactor: .62,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var star = 1; star <= 5; star++)
                  Semantics(
                    button: true,
                    label: '$star 星',
                    selected: star == value,
                    child: CupertinoButton(
                      key: ValueKey('ios-rating-star-$star'),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(44, 48),
                      onPressed: () =>
                          Navigator.of(context)
                              .pop(IosRatingChoice.rating(star.toDouble())),
                      child: Icon(
                        star <= value
                            ? CupertinoIcons.star_fill
                            : CupertinoIcons.star,
                        size: 32,
                        color: star <= value ? p.accent : p.tertiaryLabel,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (value > 0) ...[
              IosSecondaryButton(
                key: const ValueKey('ios-rating-clear'),
                label: '清除评级',
                icon: CupertinoIcons.star_slash,
                onPressed: () =>
                    Navigator.of(context).pop(const IosRatingChoice.clear()),
              ),
              const SizedBox(height: 8),
            ],
            IosSecondaryButton(
              key: const ValueKey('ios-rating-cancel'),
              label: '取消',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
