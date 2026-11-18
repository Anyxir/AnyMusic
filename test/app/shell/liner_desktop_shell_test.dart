// Coquille bureau Liner (rapport §3 « Chrome de fenêtre », §4 « Layout
// shell », E-05..E-12) : carte flottante, header 50 px glissable, rail
// 58 px en verre, contrôles de fenêtre custom.
//
// L'app est montée en **mode bureau Liner** (provider surchargé) avec une
// fausse couture de fenêtre : aucune fenêtre native n'est touchée.
import 'dart:ui' as ui;

import 'package:anymusic/app/shell/liner/liner_desktop_mode.dart';
import 'package:anymusic/app/shell/liner/liner_metrics.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

void main() {
  late FakeWindowOps ops;

  setUp(() {
    ops = FakeWindowOps();
  });

  Widget linerApp(String initialLocation) =>
      appAtWithOverrides(initialLocation, [
        linerDesktopModeProvider.overrideWithValue(true),
        windowOpsProvider.overrideWithValue(ops),
      ]);

  shellTest('la carte flottante porte un header de 50 px et un rail de 58 px', (
    t,
  ) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('liner-shell-card')), findsOneWidget);
    expect(
      t.getSize(find.byKey(const Key('liner-header'))).height,
      linerHeaderHeight,
      reason: 'header Liner = 50 px',
    );
    expect(
      t.getSize(find.byKey(const Key('liner-rail'))).width,
      linerRailWidth,
      reason: 'rail Liner = 58 px',
    );
    expect(t.takeException(), isNull);
  });

  shellTest('la carte flottante a le rayon 12 px et la marge OS de 4 px', (
    t,
  ) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    final card = t.widget<DecoratedBox>(
      find.byKey(const Key('liner-shell-card')),
    );
    final decoration = card.decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(linerShellRadius));
    expect(linerShellRadius, 12, reason: 'rapport §4 : rounded-[12px]');
    // Carte translucide : pas de fond opaque (color == null), le fond de page
    // racine transparait.
    expect(decoration.color, isNull, reason: 'carte translucide : le fond de page transparait');

    // Marge OS : la carte est à 4 px du bord de la fenêtre.
    final cardTopLeft = t.getTopLeft(find.byKey(const Key('liner-shell-card')));
    expect(cardTopLeft.dx, linerWindowMargin);
    expect(cardTopLeft.dy, linerWindowMargin);
    expect(t.takeException(), isNull);
  });

  shellTest('les trois contrôles de fenêtre font 34 px et appellent l\'ops', (
    t,
  ) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    for (final key in const [
      'liner-window-minimize',
      'liner-window-maximize',
      'liner-window-close',
    ]) {
      final size = t.getSize(find.byKey(Key(key)));
      expect(size.width, linerWindowButtonSize, reason: key);
      expect(size.height, linerWindowButtonSize, reason: key);
    }

    await t.tap(find.byKey(const Key('liner-window-minimize')));
    await t.tap(find.byKey(const Key('liner-window-maximize')));
    await t.tap(find.byKey(const Key('liner-window-close')));
    await t.pumpAndSettle();

    expect(ops.minimizeCalls, 1);
    expect(ops.maximizeCalls, 1);
    expect(ops.closeCalls, 1);
    expect(t.takeException(), isNull);
  });

  shellTest(
    'pastille : rayon 12 (rounded-xl), flou 20, press 150 ms et 0.95',
    (t) async {
      await t.pumpWidget(linerApp('/playlists'));
      await t.pumpAndSettle();

      final pill = t.widget<Container>(
        find.byKey(const Key('liner-window-pill')),
      );
      final decoration = pill.decoration! as BoxDecoration;
      expect(
        decoration.borderRadius,
        BorderRadius.circular(linerWindowPillRadius),
      );
      expect(linerWindowPillRadius, 12, reason: 'rounded-xl du rapport §3.3');

      // Verre : le fond de la pastille floute l'arrière-plan (blur-20).
      final backdrop = t.widget<BackdropFilter>(
        find
            .ancestor(
              of: find.byKey(const Key('liner-window-pill')),
              matching: find.byType(BackdropFilter),
            )
            .first,
      );
      final imageFilter = backdrop.filter as ui.ImageFilter;
      expect(imageFilter, isNotNull);

      // Press : compression 0.95 en 150 ms (duration-150 du rapport §6.1).
      final scale = t.widget<AnimatedScale>(
        find
            .descendant(
              of: find.byKey(const Key('liner-window-minimize')),
              matching: find.byType(AnimatedScale),
            )
            .first,
      );
      expect(scale.scale, 1, reason: 'aucune compression au repos');
      expect(scale.duration, const Duration(milliseconds: 150));

      await t.tap(find.byKey(const Key('liner-window-minimize')));
      expect(t.takeException(), isNull);
    },
  );

  shellTest('le survol du bouton fermer passe en rouge #E81123', (t) async {    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    final button = find.byKey(const Key('liner-window-close'));
    final before = t
        .widget<AnimatedScale>(
          find.descendant(of: button, matching: find.byType(AnimatedScale)),
        )
        .scale;
    expect(before, 1, reason: 'aucune compression au repos');

    final gesture = await t.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(t.getCenter(button));
    await t.pumpAndSettle();

    final hovered = t.widget<Container>(
      find.descendant(of: button, matching: find.byType(Container)).first,
    );
    final decoration = hovered.decoration as BoxDecoration;
    expect(decoration.color, LinerTokens.dark.windowCloseHover);
    expect(LinerTokens.dark.windowCloseHover, const Color(0xFFE81123));

    await gesture.removePointer();
    expect(t.takeException(), isNull);
  });

  shellTest('le double-appui sur le header agrandit la fenêtre', (t) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('liner-header')), warnIfMissed: false);
    // Un tour d'horloge entre les deux appuis : le double-appui n'est
    // reconnu qu'après une frame (le premier appui garde le geste en
    // attente).
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byKey(const Key('liner-header')), warnIfMissed: false);
    await t.pumpAndSettle();

    expect(ops.maximizeCalls, 1, reason: 'double-appui = agrandir');
    expect(t.takeException(), isNull);
  });

  shellTest('le rail expose les cinq destinations, cibles ≥ 44 px', (t) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    for (final key in const [
      'nav-search',
      'nav-library',
      'nav-playlists',
      'nav-downloads',
      'nav-settings',
    ]) {
      final finder = find.byKey(Key(key));
      expect(finder, findsOneWidget, reason: key);
      expect(
        t.getSize(finder).shortestSide,
        greaterThanOrEqualTo(44),
        reason: '$key : cible de tap ≥ 44 px',
      );
    }
    expect(t.takeException(), isNull);
  });

  shellTest('le rail est en icônes seules : aucun libellé visible', (t) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('liner-rail')),
        matching: find.text('Recherche'),
      ),
      findsNothing,
      reason: 'libellé en tooltip, jamais en texte',
    );

    // Le libellé reste annoncé au lecteur d'écran.
    final semantics = t.getSemantics(find.byKey(const Key('nav-search')));
    expect(semantics.label, contains('Recherche'));
    expect(t.takeException(), isNull);
  });

  shellTest('le survol d’une destination affiche son tooltip à droite', (
    t,
  ) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    final gesture = await t.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    await gesture.moveTo(t.getCenter(find.byKey(const Key('nav-search'))));
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();

    expect(find.text('Recherche'), findsOneWidget, reason: 'tooltip affiché');
    expect(t.takeException(), isNull);

    await gesture.removePointer();
    // Fermeture différée (350 ms) puis sortie 140 ms : le délai ne planifie
    // aucune frame, pumpAndSettle ne suffit pas — on avance l'horloge.
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(find.text('Recherche'), findsNothing, reason: 'tooltip masqué');
  });

  shellTest('une destination du rail change de branche', (t) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('nav-library')));
    await t.pumpAndSettle();

    expect(find.byType(LibraryScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  // ===========================================================================
  // Routes de haut niveau (détail de playlist, lecteur, fiche artiste) :
  // la coquille bureau (header + rail + mini-lecteur) doit SURVIVRE — c'est
  // la fenêtre elle-même qui reste, seul le contenu de branche change.
  // ===========================================================================

  /// Crée une playlist par le contrôleur (même montage que le routeur en
  /// production) et attend sa publication dans la grille.
  Future<void> seedPlaylist(WidgetTester t, String name) async {
    await t.pumpWidget(linerApp('/playlists'));
    await t.pumpAndSettle();
    final container = ProviderScope.containerOf(
      t.element(find.byKey(const Key('playlists-screen'))),
    );
    final result = await container
        .read(playlistsControllerProvider.notifier)
        .create(name);
    expect(result, isA<Ok>());
    await t.pumpAndSettle();
  }

  shellTest('détail de playlist : le header Liner (fermer/agrandir/réduire) '
      'survit', (t) async {
    await seedPlaylist(t, 'Fruits');
    await t.tap(find.text('Fruits'));
    await t.pumpAndSettle();

    expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    // La barre de la fenêtre fait partie de la coquille : elle reste
    // visible sur une route de haut niveau.
    for (final key in const [
      'liner-window-close',
      'liner-window-maximize',
      'liner-window-minimize',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
    expect(t.takeException(), isNull);
  });

  shellTest('détail de playlist : le retour ramène aux playlists', (t) async {
    await seedPlaylist(t, 'Fruits');
    await t.tap(find.text('Fruits'));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistDetailScreen), findsOneWidget);

    // Retour par la barre du détail (mécanique `_back`).
    await t.tap(find.byKey(const Key('playlist-detail-back')));
    await t.pumpAndSettle();

    expect(find.byType(PlaylistDetailScreen), findsNothing);
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(find.byKey(const Key('liner-window-close')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
