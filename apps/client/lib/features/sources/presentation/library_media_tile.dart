import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../ui/theme/design_tokens.dart';
import '../../../domain/media_source.dart';
import '../../../domain/source_media_type.dart';
import '../../../domain/video_library.dart';
import '../../home/application/home_actions.dart';
import '../../home/domain/home_snapshot.dart';

/// One focus and selection surface for both the wall and the compact list.
class LibraryMediaTile extends ConsumerStatefulWidget {
  const LibraryMediaTile({
    required this.source,
    required this.entry,
    required this.artwork,
    required this.onOpen,
    required this.badges,
    required this.listView,
    required this.selected,
    required this.selecting,
    required this.suppressed,
    super.key,
  });
  final MediaSource source;
  final VideoLibraryEntry entry;
  final Widget artwork;
  final VoidCallback onOpen;
  final List<String> badges;
  final bool listView, selected, selecting, suppressed;
  @override
  ConsumerState<LibraryMediaTile> createState() => _LibraryMediaTileState();
}

class _LibraryMediaTileState extends ConsumerState<LibraryMediaTile> {
  bool hover = false, focus = false, opening = false;

  @override
  void didUpdateWidget(LibraryMediaTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.suppressed) hover = false;
  }

  Future<void> _play() async {
    if (opening || widget.selecting) return;
    setState(() => opening = true);
    try {
      await homeVideoAction(
        context,
        ref,
        HomeVideo(source: widget.source, entry: widget.entry),
        'play',
      );
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Widget _listRow(Widget poster, Widget caption) {
    final entry = widget.entry;
    final duration = entry.record.duration.inMinutes > 0
        ? entry.record.duration.inMinutes
        : (entry.item.remote?.durationMs ?? 0) ~/ 60000;
    final status =
        widget.badges.contains('已看') ||
            entry.record.watched ||
            entry.item.remote?.watched == true ||
            entry.progress >= 1
        ? '已看'
        : entry.progress > 0
        ? '已看 ${(entry.progress * 100).floor()}%'
        : '未看';
    final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
    Widget field(String value, double width) => SizedBox(
      width: width * scale,
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 13,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (_, constraints) {
        final space = constraints.maxWidth / scale;
        return Row(
          children: [
            AspectRatio(aspectRatio: 2 / 3, child: poster),
            const SizedBox(width: 14),
            Expanded(child: caption),
            if (space > 710) field(widget.source.name, 162),
            if (space > 610) field(duration > 0 ? '$duration 分钟' : '', 110),
            if (space > 440) field(status, 92),
            const SizedBox(width: 52),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final item = entry.item;
    final colors = Theme.of(context).colorScheme;
    final active = focus || (hover && !widget.suppressed);
    final selected = widget.selecting && widget.selected;
    final list = widget.listView;
    final meta = [
      if (item.year != null) '${item.year}',
      ...entry.genres.take(list ? 3 : 1),
      for (final badge in widget.badges)
        if (badge != '${item.year}' &&
            !(list && (badge == '已看' || badge == '未看')))
          badge,
      if (list && entry.score != null) '★ ${entry.score!.toStringAsFixed(1)}',
    ].join(' · ');
    final caption = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.cardTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 15,
            height: 1.3,
            color: selected || focus ? colors.primary : colors.onSurface,
          ),
        ),
        if (meta.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            meta,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.onSurfaceVariant,
              fontSize: 13,
              height: 1.3,
            ),
          ),
        ],
      ],
    );
    final poster = ClipRRect(
      borderRadius: BorderRadius.circular(list ? 7 : DesignTokens.posterRadius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.artwork,
          if (!list && entry.score != null)
            Positioned(
              top: 8,
              right: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .72),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Text(
                    '★ ${entry.score!.toStringAsFixed(1)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          if (entry.progress > 0 && entry.progress < 1)
            Positioned(
              bottom: 6,
              left: 8,
              right: 8,
              child: LinearProgressIndicator(
                value: entry.progress,
                backgroundColor: Colors.white30,
                color: colors.primary,
                minHeight: 3,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          if (selected || active)
            ColoredBox(
              color: Colors.black.withValues(alpha: selected ? .32 : .14),
            ),
          if (widget.selecting)
            Positioned(
              left: 7,
              top: 7,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  selected ? Icons.check_circle : Icons.circle_outlined,
                  color: selected ? colors.primary : Colors.white,
                  size: 23,
                ),
              ),
            ),
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: widget.selecting ? selected : null,
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => focus = value),
        child: MouseRegion(
          onEnter: widget.suppressed
              ? null
              : (_) => setState(() => hover = true),
          onExit: (_) {
            if (hover) setState(() => hover = false);
          },
          child: Material(
            color: list
                ? (selected
                      ? colors.primary.withValues(alpha: .12)
                      : active
                      ? colors.primary.withValues(alpha: .06)
                      : colors.surfaceContainerLow)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(DesignTokens.posterRadius),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Tooltip(
                  message: [
                    item.cardTitle,
                    if (meta.isNotEmpty) meta,
                  ].join('\n'),
                  child: InkWell(
                    onTap: widget.onOpen,
                    borderRadius: BorderRadius.circular(
                      DesignTokens.posterRadius,
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(
                          DesignTokens.posterRadius,
                        ),
                        border: focus || selected
                            ? Border.all(
                                color: colors.primary,
                                width: DesignTokens.focusWidth,
                              )
                            : null,
                      ),
                      position: DecorationPosition.foreground,
                      child: list
                          ? Padding(
                              padding: const EdgeInsets.all(8),
                              child: _listRow(poster, caption),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: poster),
                                const SizedBox(height: DesignTokens.space),
                                caption,
                                const SizedBox(height: 6),
                              ],
                            ),
                    ),
                  ),
                ),
                if (!widget.selecting &&
                    (active || opening) &&
                    item.type != 'music' &&
                    widget.source.mediaType !=
                        SourceMediaType.privateCollection)
                  Align(
                    alignment: list
                        ? Alignment.centerRight
                        : const Alignment(.86, .32),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 5),
                      child: IconButton.filled(
                        tooltip: '播放',
                        onPressed: opening ? null : _play,
                        icon: const Icon(Icons.play_arrow_rounded),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
