import 'package:flutter/material.dart';

import '../../../ui/theme/source_sheet_palette.dart';
import '../domain/music_library.dart';
import 'music_artwork.dart';

MusicTrack groupArtwork(MusicGroup group) => group.tracks.firstWhere(
  (track) =>
      (track.artworkPath?.trim().isNotEmpty ?? false) ||
      (track.remoteArtworkId?.trim().isNotEmpty ?? false),
  orElse: () => group.tracks.first,
);

/// The feature and detail panels only use the source's existing artwork.
class MusicCollectionView extends StatelessWidget {
  const MusicCollectionView({
    super.key,
    required this.group,
    required this.artist,
    required this.onPlay,
    this.onOpen,
    this.trackList,
    this.playKey,
  });
  final MusicGroup group;
  final bool artist;
  final VoidCallback onPlay;
  final VoidCallback? onOpen;
  final Widget? trackList;
  final Key? playKey;

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final featured = trackList == null;
      final width = constraints.crossAxisExtent;
      final split = !featured && width >= 680;
      final vertical = split || width < 465;
      final palette = SourceSheetPalette.of(context);
      final ink = featured ? Colors.white : palette.text;
      final size = vertical
          ? (width * (split ? .27 : .48)).clamp(85.0, 330.0)
          : (width * .20).clamp(100.0, 218.0);
      final cover = SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(artist ? size : 14),
            boxShadow: const [
              BoxShadow(
                color: Colors.black26,
                blurRadius: 24,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: MusicTrackArtwork(
            track: groupArtwork(group),
            circular: artist,
          ),
        ),
      );
      final total = group.tracks.every((track) => track.duration != null)
          ? group.tracks.fold(
              Duration.zero,
              (sum, track) => sum + track.duration!,
            )
          : Duration.zero;
      final info = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (featured)
            const Text(
              '精选专辑',
              style: TextStyle(
                color: Color(0xffffd399),
                letterSpacing: 2,
                fontWeight: FontWeight.w700,
              ),
            ),
          const SizedBox(height: 8),
          InkWell(
            onTap: onOpen,
            child: Text(
              group.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: ink,
                fontSize: featured ? 32 : 24,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              if (!artist) group.subtitle,
              '${group.tracks.length} 首歌曲',
              if (!featured && total.inMinutes > 0) '${total.inMinutes} 分钟',
            ].join('  ·  '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: ink.withValues(alpha: .82)),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: playKey,
                onPressed: onPlay,
                icon: const Icon(Icons.play_arrow_rounded),
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  backgroundColor: const Color(0xffefb65c),
                  foregroundColor: const Color(0xff241704),
                ),
                label: const Text('播放全部'),
              ),
              if (onOpen != null)
                TextButton(
                  onPressed: onOpen,
                  style: TextButton.styleFrom(
                    shape: const StadiumBorder(),
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.black26,
                  ),
                  child: const Text('查看专辑'),
                ),
            ],
          ),
        ],
      );
      final panel = SliverToBoxAdapter(
        child: CustomPaint(
          painter: featured ? const _Grooves() : null,
          child: Padding(
            padding: EdgeInsets.all(width < 800 ? 18 : 28),
            child: vertical
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [cover, const SizedBox(height: 12), info],
                  )
                : Row(
                    children: [
                      cover,
                      const SizedBox(width: 28),
                      Expanded(child: info),
                    ],
                  ),
          ),
        ),
      );
      return DecoratedSliver(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: featured
              ? const RadialGradient(
                  center: Alignment(.56, .32),
                  radius: .85,
                  colors: [
                    Color(0xfff69851),
                    Color(0xff8a3730),
                    Color(0xff331b23),
                  ],
                  stops: [0, .43, 1],
                )
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [palette.iconChip, palette.page],
                ),
        ),
        sliver: featured
            ? panel
            : split
            ? SliverCrossAxisGroup(
                slivers: [
                  SliverCrossAxisExpanded(flex: 1, sliver: panel),
                  SliverCrossAxisExpanded(
                    flex: 2,
                    sliver: SliverPadding(
                      padding: const EdgeInsets.fromLTRB(0, 18, 18, 18),
                      sliver: trackList,
                    ),
                  ),
                ],
              )
            : SliverMainAxisGroup(slivers: [panel, trackList!]),
      );
    },
  );
}

class _Grooves extends CustomPainter {
  const _Grooves();
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * .78, size.height * .66);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = const Color(0x32ffdbad);
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(22)),
    );
    for (var radius = 30.0; radius < size.shortestSide * 1.45; radius += 10) {
      canvas.drawCircle(center, radius, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Grooves oldDelegate) => false;
}
