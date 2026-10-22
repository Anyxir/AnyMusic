// Tests responsive T6 (refonte Liquid Glass) : la coquille adapte sa
// navigation à la largeur — barre basse en verre (+ mini-lecteur) sous
// 600 px, rail vertical en verre au-delà — sans débordement, avec libellés
// complets et clavier qui pousse le contenu.
//
// Le harnais pose la taille de la vue de test avant le montage : la taille
// logique vaut taille physique (ratio 1) pour que les largeurs du brief
// (360, 400, 800, 1440 px) soient exactes, quel que soit le ratio réel de la
// machine qui exécute les tests.
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../helpers/app.dart';

void setLogicalSize(
  Size logicalSize, {
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  final view = TestWidgetsFlutterBinding.ensureInitialized()
      .platformDispatcher
      .implicitView!;
  view
    ..devicePixelRatio = 1.0
    ..physicalSize = logicalSize
    ..viewInsets = FakeViewPadding(
      left: viewInsets.left,
      top: viewInsets.top,
      right: viewInsets.right,
      bottom: viewInsets.bottom,
    );
  addTearDown(view.reset);
}

Widget appAtSize(
  String initialLocation,
  Size logicalSize, {
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  setLogicalSize(logicalSize, viewInsets: viewInsets);
  return appAt(initialLocation);
}

extension on WidgetTester {
  /// Lit le `padding.bottom` d'un widget [Padding] — ici la zone de contenu
  /// poussée au-dessus du clavier par la coquille.
  double getBottomPadding(Finder finder) {
    final padding = widget<Padding>(finder).padding;
    assert(padding is EdgeInsets, 'shell-content doit porter un EdgeInsets.');
    return (padding as EdgeInsets).bottom;
  }
}

Future<void> _playSkyfall(WidgetTester t) async {
  final container = ProviderScope.containerOf(
    t.element(find.byType(PlaylistsScreen)),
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
}

void main() {
  shellTest('360 px : barre basse en verre, aucun débordement', (t) async {
    await t.pumpWidget(appAtSize('/settings', const Size(360, 740)));
    expect(find.byType(GlassTabBar), findsOneWidget);
    // Le rail est réservé aux fenêtres larges (≥ 600 px) ; la NavigationBar
    // matérielle n'existe plus.
    expect(find.byKey(const Key('nav-rail')), findsNothing);
    expect(t.takeException(), isNull);
  });

  shellTest('800 px : rail vertical en verre, pas de barre basse', (t) async {
    await t.pumpWidget(appAtSize('/playlists', const Size(800, 900)));
    expect(find.byKey(const Key('nav-rail')), findsOneWidget);
    expect(find.byType(GlassTabBar), findsNothing);
    expect(t.takeException(), isNull);
  });

  shellTest('1440 px : rail (affordance ≥ 600 px), aucun débordement', (
    t,
  ) async {
    await t.pumpWidget(appAtSize('/settings', const Size(1440, 900)));
    expect(find.byKey(const Key('nav-rail')), findsOneWidget);
    expect(find.byType(GlassTabBar), findsNothing);
    // Les cinq libellés complets annoncés, jamais d'ellipsis (spec §10).
    for (final label in const [
      'Recherche',
      'Bibliothèque',
      'Playlists',
      'Téléchargements',
      'Réglages',
    ]) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(t.takeException(), isNull);
  });

  shellTest('360 px : titre long intact au-dessus, aucune troncature', (
    t,
  ) async {
    // Titre délibérément long, nettement plus large que la surface utile à
    // 360 px : le mode d'échec visé est un `maxLines` + ellipsis coupant le
    // titre. Le composant partagé (`StateView`) porte le texte ; le test
    // exige la chaîne complète ET aucun dépassement de lignes au rendu.
    const longTitle =
        'Une chanson au titre délibérément très long pour éprouver la troncature '
        'à 360 px — Live at Wembley Stadium (2026 Remaster Deluxe)';
    setLogicalSize(const Size(360, 740));
    await t.pumpWidget(app(const StateView.empty(title: longTitle)));
    expect(find.text(longTitle), findsOneWidget);
    expect(
      t.renderObject<RenderParagraph>(find.text(longTitle)).didExceedMaxLines,
      isFalse,
      reason: "titre long tronqué par ellipsis à l'affichage",
    );
    expect(t.takeException(), isNull);
  });

  shellTest('clavier ouvert : le contenu est poussé au-dessus du clavier', (
    t,
  ) async {
    await t.pumpWidget(
      appAtSize(
        '/search',
        const Size(400, 800),
        viewInsets: const EdgeInsets.only(bottom: 300),
      ),
    );
    expect(
      t.getBottomPadding(find.byKey(const Key('shell-content'))),
      300,
    ); // lit viewInsetsOf
    expect(t.takeException(), isNull);
  });

  shellTest('360 px avec morceau : mini-lecteur au-dessus de la barre', (
    t,
  ) async {
    await t.pumpWidget(appAtSize('/playlists', const Size(360, 740)));
    await t.pumpAndSettle();
    await _playSkyfall(t);

    // Le mini-lecteur vit au-dessus de la barre basse.
    expect(find.byKey(const Key('mini-player')), findsOneWidget);
    expect(find.byType(GlassTabBar), findsOneWidget);
    expect(find.byKey(const Key('mini-player-title')), findsOneWidget);
    expect(t.takeException(), isNull, reason: 'aucun débordement à 360 px');
  });

  shellTest('360 px avec morceau : navigation toujours atteignable', (t) async {
    await t.pumpWidget(appAtSize('/playlists', const Size(360, 740)));
    await t.pumpAndSettle();
    await _playSkyfall(t);

    // TAP sur barre en verre : sélection positionnelle, copie d'onglet unique
    // en sémantique visée par `.first` (voir composition_test, mode < 600 px).
    await t.tap(find.byKey(const Key('nav-search')).first);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('search-field')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
