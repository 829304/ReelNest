import 'package:flutter/cupertino.dart';

import '../../../../api/emby/emby_detail.dart';
import '../../../sources/presentation/emby_detail_extras.dart';
import 'ios_movie_detail_page.dart';

/// Compact chips for the shared desktop external-link mapping (Douban,
/// IMDb, TMDB, Wikipedia). Opening is delegated to the native URL handler.
class IosDetailLinkChips extends StatelessWidget {
  const IosDetailLinkChips({
    required this.title,
    required this.detail,
    required this.colors,
    required this.onOpen,
    super.key,
  });

  final String title;
  final EmbyDetail detail;
  final IosDetailPalette colors;
  final Future<void> Function(Uri uri) onOpen;

  @override
  Widget build(BuildContext context) {
    final links = detailLinks(title, detail);
    if (links.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final entry in links.entries)
          Semantics(
            button: true,
            label: '打开${entry.key}',
            child: GestureDetector(
              key: ValueKey('ios-detail-link-${entry.key}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onOpen(entry.value),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: colors.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: colors.border.withValues(alpha: .9),
                    width: .6,
                  ),
                ),
                child: Text(
                  entry.key,
                  style: TextStyle(
                    color: colors.label,
                    fontSize: 12.5,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
