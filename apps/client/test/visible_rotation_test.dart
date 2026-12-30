import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:reelnest/ui/widgets/visible_rotation.dart';

void main() {
  testWidgets(
    'hidden branches and reduced motion pause and restart a full interval',
    (tester) async {
      var count = 0;
      Widget host({bool visible = true, bool reduced = false}) => MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: TickerMode(enabled: visible, child: _Probe(() => count++)),
      );
      await tester.pumpWidget(host());
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pumpWidget(host());
      await tester.pump(const Duration(milliseconds: 250));
      expect(count, 1);
      await tester.pumpWidget(host(visible: false));
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpWidget(host(reduced: true));
      await tester.pump(const Duration(seconds: 4));
      expect(count, 1);
      await tester.pumpWidget(host());
      await tester.pump(const Duration(milliseconds: 999));
      expect(count, 1);
      await tester.pump(const Duration(milliseconds: 1));
      expect(count, 2);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(count, 2);
    },
  );
}

class _Probe extends StatefulWidget {
  const _Probe(this.tick);
  final VoidCallback tick;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe>
    with WidgetsBindingObserver, VisibleRotation<_Probe> {
  @override
  Duration get rotationInterval => const Duration(seconds: 1);
  @override
  void advanceRotation() => widget.tick();
  @override
  Widget build(BuildContext context) {
    syncRotation(enabled: true);
    return const SizedBox();
  }
}
