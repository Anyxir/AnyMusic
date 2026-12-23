import 'package:anymusic/shared/widgets/smooth_wheel_scroll.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _list(ScrollController controller, {bool reduced = false}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: SmoothWheelScroll(
          child: ListView.builder(
            controller: controller,
            itemCount: 100,
            itemBuilder: (_, i) => SizedBox(height: 50, child: Text('$i')),
          ),
        ),
      ),
    );

Future<void> _wheel(WidgetTester t, double dy) async {
  final center = t.getCenter(find.byType(ListView));
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(center);
  await t.sendEventToBinding(pointer.scroll(Offset(0, dy)));
}

void main() {
  testWidgets('un cran de molette anime au lieu de sauter', (t) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await t.pumpWidget(_list(controller));

    await _wheel(t, 100);
    await t.pump();
    expect(controller.offset, lessThan(100), reason: 'pas de saut direct');

    await t.pump(const Duration(milliseconds: 100));
    final mid = controller.offset;
    expect(mid, greaterThan(0));
    expect(mid, lessThan(100));

    await t.pumpAndSettle();
    expect(controller.offset, 100);
  });

  testWidgets('les crans rapprochés s\'additionnent', (t) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await t.pumpWidget(_list(controller));

    await _wheel(t, 100);
    await t.pump(const Duration(milliseconds: 60));
    await _wheel(t, 100);
    await t.pumpAndSettle();
    expect(controller.offset, 200);
  });

  testWidgets('mouvement réduit : saut natif', (t) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await t.pumpWidget(_list(controller, reduced: true));

    await _wheel(t, 100);
    await t.pump();
    expect(controller.offset, 100);
  });
}
