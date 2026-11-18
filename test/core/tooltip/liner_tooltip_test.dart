// Tooltip Liner (rapport §6.4, E-22/E-23) : délai 250 ms, re-show 40 ms,
// fermeture 350 ms, side auto (top, bascule bottom près du bord haut).
import 'package:anymusic/core/theme/liner_theme.dart';
import 'package:anymusic/core/tooltip/liner_tooltip.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget harness({required LinerTooltipSide side, required double top}) =>
      MaterialApp(
        theme: buildLinerTheme(LinerThemeMode.light),
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                top: top,
                left: 40,
                child: LinerTooltip(
                  message: 'Libellé',
                  side: side,
                  child: const SizedBox(width: 44, height: 44),
                ),
              ),
            ],
          ),
        ),
      );

  Future<TestGesture> hover(WidgetTester t) async {
    final gesture = await t.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await gesture.moveTo(t.getCenter(find.byType(SizedBox).first));
    return gesture;
  }

  testWidgets('délai 250 ms avant le premier affichage', (tester) async {
    await tester.pumpWidget(harness(side: LinerTooltipSide.right, top: 200));
    final gesture = await hover(tester);

    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Libellé'), findsNothing, reason: 'pas avant 250 ms');

    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.text('Libellé'), findsOneWidget);
    await gesture.removePointer();
  });

  testWidgets('re-show en 40 ms après un affichage (40 ms si déjà ouvert)', (
    tester,
  ) async {
    await tester.pumpWidget(harness(side: LinerTooltipSide.right, top: 200));
    final gesture = await hover(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Libellé'), findsOneWidget);

    // Sortie puis retour rapide : le second affichage n'attend pas 250 ms.
    await gesture.moveTo(Offset.zero);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('Libellé'), findsNothing);

    await gesture.moveTo(tester.getCenter(find.byType(SizedBox).first));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump();
    expect(
      find.text('Libellé'),
      findsOneWidget,
      reason: 're-show atteint en 40 ms, pas 250 ms',
    );
    await gesture.removePointer();
  });

  testWidgets('fermeture différée de 350 ms après le départ du pointeur', (
    tester,
  ) async {
    await tester.pumpWidget(harness(side: LinerTooltipSide.right, top: 200));
    final gesture = await hover(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Libellé'), findsOneWidget);

    await gesture.moveTo(Offset.zero);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.text('Libellé'),
      findsOneWidget,
      reason: 'encore visible pendant le délai de 350 ms',
    );

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(find.text('Libellé'), findsNothing, reason: 'fermé après 350 ms');
    await gesture.removePointer();
  });

  testWidgets('side auto : top par défaut, bottom si la cible est en haut', (
    tester,
  ) async {
    // Cible au milieu : la bulle est AU-DESSUS (side top).
    await tester.pumpWidget(harness(side: LinerTooltipSide.auto, top: 300));
    final gesture = await hover(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    final above = tester.widget<Positioned>(
      find
          .ancestor(
            of: find.text('Libellé'),
            matching: find.byType(Positioned),
          )
          .first,
    );
    expect(above.top, lessThan(300), reason: 'bulle au-dessus de la cible');
    await gesture.removePointer();

    // Cible collée au bord haut (top < 38) : la bulle bascule EN DESSOUS.
    await tester.pumpWidget(harness(side: LinerTooltipSide.auto, top: 10));
    final gesture2 = await hover(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    final below = tester.widget<Positioned>(
      find
          .ancestor(
            of: find.text('Libellé'),
            matching: find.byType(Positioned),
          )
          .first,
    );
    expect(
      below.top,
      greaterThan(10),
      reason: 'bascule bottom près du bord haut (top < 38)',
    );
    await gesture2.removePointer();
  });
}
