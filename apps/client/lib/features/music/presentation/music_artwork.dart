import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sources/application/emby_providers.dart';
import '../domain/music_library.dart';

class MusicTrackArtwork extends ConsumerWidget {
  const MusicTrackArtwork({
    required this.track,
    this.borderRadius = 14,
    this.circular = false,
    super.key,
  });

  final MusicTrack track;
  final double borderRadius;
  final bool circular;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final itemId = track.remoteArtworkId?.trim();
    final bytes = itemId == null || itemId.isEmpty
        ? null
        : ref
              .watch(
                embyArtworkProvider((
                  sourceId: track.identity.sourceId,
                  itemId: itemId,
                  backdrop: false,
                  revision: track.artworkRevision,
                )),
              )
              .value;
    return MusicArtwork(
      title: track.title,
      subtitle: track.displayArtist,
      path: track.artworkPath,
      bytes: bytes,
      borderRadius: borderRadius,
      circular: circular,
    );
  }
}

class MusicArtwork extends StatelessWidget {
  const MusicArtwork({
    required this.title,
    this.subtitle = '',
    this.path,
    this.bytes,
    this.borderRadius = 14,
    this.circular = false,
    this.semanticLabel,
    this.thumbnailSize,
    super.key,
  });

  final String title;
  final String subtitle;
  final String? path;
  final Uint8List? bytes;
  final double borderRadius;
  final bool circular;
  final String? semanticLabel;
  final double? thumbnailSize;

  @override
  Widget build(BuildContext context) {
    final shape = circular
        ? const BorderRadius.all(Radius.circular(999))
        : BorderRadius.circular(borderRadius);
    final fallback = _MusicArtworkFallback(
      title: title,
      subtitle: subtitle,
      circular: circular,
    );
    final cleanPath = path?.trim();
    final thumb = thumbnailSize;
    final cacheWidth = thumb == null
        ? null
        : (thumb * MediaQuery.devicePixelRatioOf(context)).ceil();
    return Semantics(
      image: true,
      label: semanticLabel ?? '$title 封面',
      child: ClipRRect(
        borderRadius: shape,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: shape,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .08),
                blurRadius: 8,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: bytes != null
              ? Image.memory(
                  bytes!,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => fallback,
                )
              : cleanPath == null || cleanPath.isEmpty
              ? fallback
              : Image.file(
                  File(cleanPath),
                  cacheWidth: cacheWidth,
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}

class _MusicArtworkFallback extends StatelessWidget {
  const _MusicArtworkFallback({
    required this.title,
    required this.subtitle,
    required this.circular,
  });

  final String title;
  final String subtitle;
  final bool circular;

  static const _palettes = <(Color, Color)>[
    (Color(0xFFA14F74), Color(0xFFF8A8D4)),
    (Color(0xFF292418), Color(0xFFCCB685)),
    (Color(0xFF0D5944), Color(0xFF85CC17)),
    (Color(0xFF4A0F61), Color(0xFFD945F0)),
    (Color(0xFF0D3B5E), Color(0xFF38BDF8)),
    (Color(0xFF1C2130), Color(0xFF7D8AA1)),
    (Color(0xFF2E90FA), Color(0xFF5C6BFF)),
    (Color(0xFF7A0F21), Color(0xFFF04444)),
  ];

  @override
  Widget build(BuildContext context) {
    final text = title.trim().isEmpty ? subtitle.trim() : title.trim();
    final hash = '$text$subtitle'.runes.fold<int>(2166136261, (value, rune) {
      return ((value ^ rune) * 16777619) & 0x7fffffff;
    });
    final colors = _palettes[hash % _palettes.length];
    final glyph = text.characters.isEmpty ? '音' : text.characters.first;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.$1, colors.$2],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(-.52, -.68),
                radius: 1.1,
                colors: [Color(0x4DFFFFFF), Colors.transparent],
              ),
            ),
          ),
          Align(
            alignment: circular ? Alignment.center : Alignment.bottomLeft,
            child: Padding(
              padding: circular
                  ? EdgeInsets.zero
                  : const EdgeInsets.only(left: 16, bottom: 13),
              child: Text(
                glyph,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: .92),
                  fontSize: circular ? 34 : 42,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
