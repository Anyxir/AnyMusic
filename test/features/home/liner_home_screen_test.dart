// Accueil Liner (rapport §7.1, E-16 ; §8 pattern 3 « anti-flash ») :
// squelette de 400 ms, héros du morceau courant, sections horizontales
// issues des dépôts (aimés, téléchargés) — jamais de contenu inventé.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

void main() {
  Widget linerApp() =>
      appAtWithOverrides('/playlists', linerDesktopOverrides());

  shellTest('anti-flash : un squelette tient 400 ms avant le contenu', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(linerApp());
    await t.pump();

    expect(find.byKey(const Key('liner-home-skeleton')), findsOneWidget);
    expect(find.byKey(const Key('liner-home')), findsNothing);

    await t.pump(const Duration(milliseconds: 400));
    await t.pump();

    expect(find.byKey(const Key('liner-home')), findsOneWidget);
    expect(find.byKey(const Key('liner-home-skeleton')), findsNothing);
    expect(t.takeException(), isNull);
  });

  shellTest('le héros annonce le morceau en cours', (t) async {
    t.view.physicalSize = const Size(800, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(linerApp());
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();

    // Rien en lecture : état vide honnête, jamais une pochette fantôme.
    expect(find.byKey(const Key('liner-home-hero-empty')), findsOneWidget);
    expect(find.text('Aucun morceau en lecture'), findsOneWidget);

    final container = ProviderScope.containerOf(
      t.element(find.byKey(const Key('liner-home'))),
    );
    await container
        .read(playerControllerProvider.notifier)
        .playSong(
          const Song(
            id: 'sky',
            title: 'Skyfall',
            artists: ['Adele'],
            durationSeconds: 286,
          ),
        );
    await t.pumpAndSettle();

    expect(find.byKey(const Key('liner-home-hero')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('liner-home-hero')),
        matching: find.text('Skyfall'),
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  shellTest('les sections vides sont annoncées (aucune action fantôme)', (
    t,
  ) async {
    t.view.physicalSize = const Size(800, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(linerApp());
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();

    expect(
      find.byKey(const Key('liner-home-empty-Titres aimés')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('liner-home-empty-Téléchargés')),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
  });

  shellTest('la liste des playlists reste présente sous l\'accueil', (t) async {
    t.view.physicalSize = const Size(800, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(linerApp());
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();

    // La branche de démarrage garde son contenu : rien n'est perdu.
    expect(find.byKey(const Key('liner-home')), findsOneWidget);
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
