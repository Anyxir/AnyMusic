import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'helpers/app.dart';

void main() {
  shellTest("l'app démarre sur Playlists, sans onglet Accueil", (tester) async {
    await tester.pumpWidget(app());

    // Surface de test par défaut : 800 px de large → la coquille montre le
    // rail vertical en verre (barre basse réservée aux fenêtres < 600 px).
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(find.byKey(const Key('nav-rail')), findsOneWidget);
    expect(find.byType(GlassTabBar), findsNothing);

    // L'onglet Accueil n'existe plus : cinq destinations, une seule fois.
    expect(find.byKey(const Key('nav-home')), findsNothing);
    for (final key in const [
      'nav-search',
      'nav-library',
      'nav-playlists',
      'nav-downloads',
      'nav-settings',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(find.text('Accueil'), findsNothing);

    // Aucun mini-lecteur tant que le lecteur ne porte pas de morceau.
    expect(find.byKey(const Key('mini-player')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
