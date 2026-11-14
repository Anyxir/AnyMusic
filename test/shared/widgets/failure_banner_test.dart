// Tests widget du bandeau d'échec partagé (Phase D, tâche 6 — fix-round) :
// l'échec doit être **annoncé** au lecteur d'écran (région vive), pas seulement
// peint — icône et message restent la redondance visuelle (jamais la couleur
// seule), et `disableAnimations` ne retire aucune annonce (une vocalisation
// n'est pas un mouvement).
//
// Montage = production : vrai thème AnyMusic (jetons réels) via `app()`.
import 'package:anymusic/shared/widgets/failure_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../find_icon.dart';

import 'package:flutter_mingcute/flutter_mingcute.dart';

/// Nœud de sémantique du bandeau (région vive) — clé posée par le composant.
const Key kBannerSemantics = Key('failure-banner-semantics');

/// Nœud de sémantique du bandeau monté [of].
Finder _semanticsOf(Finder of) =>
    find.descendant(of: of, matching: find.byKey(kBannerSemantics));

void main() {
  testWidgets('le bandeau est une région vive : l échec est annoncé', (
    t,
  ) async {
    // Fix-round T6 : le composant n'avait aucun `Semantics`/`liveRegion` —
    // un échec qui apparaissait au-dessus du contenu n'était jamais annoncé
    // (rouge : tdd-logs/t6fix-cycle4-red.txt).
    await t.pumpWidget(
      app(
        const FailureBanner(
          message: 'Écriture impossible sur le disque local. Réessayez.',
          messageKey: Key('banner-message'),
        ),
      ),
    );

    // Visible : icône ET message (jamais la couleur seule).
    expect(findIcon(MingCuteIcons.alertLine), findsOneWidget);
    expect(find.byKey(const Key('banner-message')), findsOneWidget);

    // Sémantique : région vive portant le message — l'apparition est
    // vocalisée, jamais seulement peinte.
    final semantics = _semanticsOf(find.byType(FailureBanner));
    expect(
      semantics,
      findsOneWidget,
      reason: 'la région vive du bandeau est montée',
    );
    final node = t.getSemantics(semantics);
    expect(
      node.flagsCollection.isLiveRegion,
      isTrue,
      reason: 'liveRegion : le lecteur d’écran annonce l’apparition',
    );
    expect(
      node.label,
      contains('disque local'),
      reason: 'le message lisible porte la sémantique, sans doublon d’enfant',
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('sous reduced motion : aucune animation, région vive inchangée', (
    t,
  ) async {
    await t.pumpWidget(
      app(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: FailureBanner(
              message: 'Une erreur est survenue. Réessayez.',
            ),
          ),
        ),
      ),
    );

    expect(
      t.hasRunningAnimations,
      isFalse,
      reason: 'le bandeau n’ajoute aucune animation, reduced motion compris',
    );
    final semantics = _semanticsOf(find.byType(FailureBanner));
    expect(semantics, findsOneWidget);
    expect(
      t.getSemantics(semantics).flagsCollection.isLiveRegion,
      isTrue,
      reason: 'disableAnimations ne retire pas l’annonce vocalisée',
    );
    expect(t.takeException(), isNull);
  });
}
