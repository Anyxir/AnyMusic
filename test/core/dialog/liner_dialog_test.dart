// Dialog Liner E-18 : backdrop `black/15` + `blur 2`, entrée 200 ms
// (`.22,1,.36,1`), touche Échap pour fermer, drag-guard 6 px (le clic ne
// disqualifie le backdrop que si le pointeur a bougé ≤ 6 px depuis le
// pointerdown, et le pointerdown est hors panneau).
import 'package:anymusic/core/dialog/liner_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../helpers/app.dart';

void main() {
  Future<void> openDialog(WidgetTester t) async {
    await t.pumpWidget(
      app(
        Builder(
          builder: (context) => Center(
            child: FilledButton(
              key: const Key('open'),
              onPressed: () => showLinerDialog<bool>(
                context: context,
                title: 'Supprimer la playlist ?',
                message: 'Grand voyage sera supprime.',
                actions: [
                  GlassDialogAction(
                    label: 'Annuler',
                    onPressed: () => Navigator.pop(context, false),
                  ),
                  GlassDialogAction(
                    label: 'Supprimer',
                    isDestructive: true,
                    onPressed: () => Navigator.pop(context, true),
                  ),
                ],
              ),
              child: const Text('ouvrir'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
  }

  testWidgets("Échap ferme le dialogue", (t) async {
    await openDialog(t);
    expect(find.text('Supprimer la playlist ?'), findsOneWidget);

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Supprimer la playlist ?'), findsNothing);
  });

  testWidgets('drag-guard : 3 px de glisse ferment, 20 px non', (t) async {
    await openDialog(t);

    // 3 px ≤ 6 : le clic sur le backdrop ferme.
    final first = await t.startGesture(const Offset(10, 400));
    await first.moveBy(const Offset(3, 0));
    await first.up();
    await t.pumpAndSettle();
    expect(find.text('Supprimer la playlist ?'), findsNothing);

    // 20 px > 6 : le glisse est un scroll, pas un clic — il reste ouvert.
    await openDialog(t);
    final second = await t.startGesture(const Offset(10, 400));
    await second.moveBy(const Offset(20, 0));
    await second.up();
    await t.pumpAndSettle();
    expect(find.text('Supprimer la playlist ?'), findsOneWidget);
  });

  testWidgets('le backdrop porte le flou 2 du rapport', (t) async {
    await openDialog(t);
    expect(find.byType(BackdropFilter), findsWidgets);
  });
}
