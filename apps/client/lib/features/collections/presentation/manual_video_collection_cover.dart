import 'package:flutter/material.dart';

import '../../home/domain/home_snapshot.dart';
import '../../sources/presentation/local_media_artwork.dart';

class ManualVideoCollectionCover extends StatelessWidget {
  const ManualVideoCollectionCover({
    required this.items,
    required this.size,
    required this.radius,
    required this.maxTiles,
    this.selected = false,
    super.key,
  });

  final List<HomeVideo> items;
  final double size, radius;
  final int maxTiles;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final visible = items.take(maxTiles).toList(growable: false);
    final spacing = (size * .035).clamp(1.0, 4.0);
    Widget tile(HomeVideo video) => LocalMediaArtwork(
      source: video.source,
      item: video.item,
      minimumDecodeWidth: (size * 2).round(),
      placeholder: _CollectionFallback(size: size),
    );
    Widget content;
    switch (visible.length) {
      case 1:
        content = tile(visible[0]);
      case 2:
        content = Row(
          children: [
            Expanded(child: tile(visible[0])),
            SizedBox(width: spacing),
            Expanded(child: tile(visible[1])),
          ],
        );
      case 3:
        content = Row(
          children: [
            Expanded(flex: 58, child: tile(visible[0])),
            SizedBox(width: spacing),
            Expanded(
              flex: 42,
              child: Column(
                children: [
                  Expanded(child: tile(visible[1])),
                  SizedBox(height: spacing),
                  Expanded(child: tile(visible[2])),
                ],
              ),
            ),
          ],
        );
      case 4:
        content = Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  Expanded(child: tile(visible[0])),
                  SizedBox(width: spacing),
                  Expanded(child: tile(visible[1])),
                ],
              ),
            ),
            SizedBox(height: spacing),
            Expanded(
              child: Row(
                children: [
                  Expanded(child: tile(visible[2])),
                  SizedBox(width: spacing),
                  Expanded(child: tile(visible[3])),
                ],
              ),
            ),
          ],
        );
      default:
        content = _CollectionFallback(size: size);
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Colors.white.withValues(alpha: selected ? .64 : .36),
          width: selected ? 1.2 : .8,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .16),
            blurRadius: size * .18,
            offset: Offset(0, size * .06),
          ),
        ],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [Colors.white.withValues(alpha: .20), Colors.transparent],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );
  }
}

class _CollectionFallback extends StatelessWidget {
  const _CollectionFallback({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF64B5F6), Color(0xFF7C4DFF), Color(0xFFFF7AA2)],
      ),
    ),
    child: Center(
      child: Icon(
        Icons.inventory_2_outlined,
        size: size * .38,
        color: Colors.white.withValues(alpha: .90),
      ),
    ),
  );
}
