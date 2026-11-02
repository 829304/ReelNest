import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/widgets/hover_lift_shadow.dart';

void main() {
  testWidgets('hover shadow is card-sized and does not darken poster or page', (
    tester,
  ) async {
    final previousDisableShadows = debugDisableShadows;
    debugDisableShadows = false;
    try {
      final boundary = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundary,
          child: const MaterialApp(
            home: Scaffold(
              backgroundColor: Colors.white,
              body: Center(
                child: HoverLiftShadow(
                  active: true,
                  child: SizedBox(
                    width: 180,
                    height: 270,
                    child: ColoredBox(color: Colors.red),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.getSize(
          find.byKey(const ValueKey('media-card-hover-overlay-shadow')),
        ),
        const Size(180, 270),
      );
      await tester.runAsync(() async {
        final image =
            await (boundary.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 1);
        final pixels = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        List<int> pixel(int x, int y) => List.generate(
          4,
          (c) => pixels.getUint8((y * image.width + x) * 4 + c),
        );
        expect(pixel(400, 300), [244, 67, 54, 255]); // Poster stays red.
        expect(pixel(700, 400), [255, 255, 255, 255]); // Page stays white.
        expect(
          pixel(500, 300).first,
          lessThan(255),
        ); // Local shadow still exists.
        image.dispose();
      });
    } finally {
      debugDisableShadows = previousDisableShadows;
    }
  });
}
