import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// ThumbnailGenerator.defaultArtworkImage, drawn in top-left coordinates.
Future<Uint8List?> drawDefaultLocalCover({
  required String title,
  required String category,
  double? aspect,
}) async {
  final ratio = (aspect ?? 16 / 9).clamp(.68, 1.78);
  final width = ratio >= 1 ? 1280 : (1380 * ratio).round();
  final height = ratio >= 1 ? (1280 / ratio).round() : 1380;
  final w = width.toDouble();
  final h = height.toDouble();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final rect = Rect.fromLTWH(0, 0, w, h);
  final radius = math.min(w, h) * .065;
  final paint = Paint();
  canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
  const angle = 34 * math.pi / 180;
  final direction = Offset(math.cos(angle), math.sin(angle));
  final extent = (w * direction.dx + h * direction.dy) / 2;
  canvas.drawRect(
    rect,
    paint
      ..shader = ui.Gradient.linear(
        rect.center - direction * extent,
        rect.center + direction * extent,
        const [Color(0xff14368c), Color(0xff572eb8), Color(0xff0f8fd1)],
        const [0, .5, 1],
      ),
  );
  paint.shader = null;
  canvas.drawOval(
    Rect.fromLTWH(-w * .18, -h * .16, w * .55, h * .68),
    paint..color = const Color(0x38ffffff),
  );
  canvas.drawOval(
    Rect.fromLTWH(w * .55, h * .53, w * .55, h * .55),
    paint..color = const Color(0x3dff6b9e),
  );
  final card = Rect.fromLTRB(w * .105, h * .16, w * .895, h * .84);
  final rounded = RRect.fromRectAndRadius(card, Radius.circular(radius * .72));
  canvas.drawRRect(rounded, paint..color = const Color(0xbdffffff));
  canvas.drawRRect(
    rounded,
    paint
      ..color = const Color(0x8cffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2, math.min(w, h) * .006),
  );
  paint.style = PaintingStyle.fill;
  final stripe = math.max(18.0, card.width * .055);
  final holeHeight = math.min(stripe, card.height * .105);
  for (final left in [
    card.left + card.width * .065,
    card.right - card.width * .065 - stripe,
  ]) {
    for (var i = 0; i < 4; i++) {
      final hole = Rect.fromLTWH(
        left,
        card.bottom - card.height * (.21 + i * .18) - holeHeight,
        stripe,
        holeHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(hole, Radius.circular(holeHeight * .28)),
        paint..color = const Color(0x476170b8),
      );
    }
  }
  final dim = math.min(card.width, card.height) * .28;
  final play = Rect.fromLTWH(
    card.center.dx - dim * .42,
    card.center.dy - dim * .5,
    dim,
    dim,
  );
  canvas.drawPath(
    Path()
      ..moveTo(play.left, play.bottom)
      ..lineTo(play.right, play.center.dy)
      ..lineTo(play.left, play.top)
      ..close(),
    paint
      ..shader = const LinearGradient(
        colors: [Color(0xeb2980ff), Color(0xdbb85cff)],
      ).createShader(play),
  );
  void text(String value, Rect box, double size, Color color, TextAlign align) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: FontWeight.w600,
        ),
      ),
      textAlign: align,
      textDirection: TextDirection.ltr,
      ellipsis: '…',
      maxLines: 1,
    )..layout(minWidth: box.width, maxWidth: box.width);
    try {
      painter.paint(canvas, box.topLeft);
    } finally {
      painter.dispose();
    }
  }

  text(
    category,
    Rect.fromLTWH(w * .08, h * .07, w * .42, h * .06),
    math.max(22, h * .038),
    const Color(0xe6ffffff),
    TextAlign.start,
  );
  text(
    title,
    Rect.fromLTWH(w * .08, h * .825, w * .84, h * .12),
    math.max(30, math.min(w, h) * .066),
    const Color(0xf5ffffff),
    TextAlign.center,
  );
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))?.buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
