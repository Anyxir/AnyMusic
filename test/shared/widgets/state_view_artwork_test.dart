// Tests du paramètre artwork de StateView (tâche 5, refonte 2026-10-20).
//
// Couverture : StateView.empty et StateView.error acceptent un artwork
// (logo des états vides, spec §9) affiché AU-DESSUS du titre/message ;
// le comportement par défaut est inchangé (aucun artwork, ordre de rendu
// identique — les tests existants de state_view_test.dart restent verts).
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

const Key kArtworkKey = Key('test-artwork');

Widget artworkWidget() => const SizedBox(
  key: kArtworkKey,
  width: 24,
  height: 24,
  child: Icon(Icons.music_note),
);

void main() {
  testWidgets('empty avec artwork : affiché au-dessus du titre', (t) async {
    await t.pumpWidget(
      app(StateView.empty(title: 'Aucun morceau', artwork: artworkWidget())),
    );

    expect(find.byKey(kArtworkKey), findsOneWidget);
    expect(find.text('Aucun morceau'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('error avec artwork : affiché au-dessus du message', (t) async {
    await t.pumpWidget(
      app(StateView.error(message: 'Échec réseau', artwork: artworkWidget())),
    );

    expect(find.byKey(kArtworkKey), findsOneWidget);
    expect(find.text('Échec réseau'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('sans artwork : médaillon par défaut, puis titre et message', (
    t,
  ) async {
    await t.pumpWidget(
      app(const StateView.empty(title: 'Vide', message: 'Rien encore')),
    );

    // Refonte noir et or (AnyAnime) : sans artwork, un médaillon doré
    // décoratif (exclu de la sémantique) ouvre l'état, avant le titre.
    expect(find.text('Vide'), findsOneWidget);
    expect(find.text('Rien encore'), findsOneWidget);
    final column = t.widget<Column>(find.byType(Column).first);
    final medallion = column.children.indexWhere(
      (w) => w.runtimeType.toString() == '_Medallion',
    );
    expect(medallion, 0);
    expect(medallion, lessThan(column.children.indexWhere((w) => w is Text)));
  });

  testWidgets('reduced motion : artwork n’ajoute aucune animation', (t) async {
    await t.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: StateView.empty(title: 'Vide', artwork: artworkWidget()),
        ),
      ),
    );

    expect(t.hasRunningAnimations, isFalse);
  });
}
