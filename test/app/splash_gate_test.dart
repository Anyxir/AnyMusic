// Tests du SplashGate (tâche 2, plan refonte Liquid Glass 2026-10-20).
// TDD : tests écrits AVANT lib/app/splash_gate.dart.
//
// Couverture : logo + titre au-dessus de l'app (l'app reste montée dessous —
// le splash ne ment pas sur un travail inexistant, il couvre l'initialisation
// réelle), révélation au terme des ~600 ms (Timer), fondu de sortie annulé
// sous reduced motion (AUCUN widget d'animation dans l'arbre). Montage de
// COMPOSANT via `pumpGlass` — jamais l'app complète : le SplashGate
// production n'est branché que dans `main()`, le harnais reste déterministe.
import 'package:anymusic/app/splash_gate.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

AnymusicTokens tokensOfStandardTheme() =>
    buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;

Widget splashHarness(Widget child, {bool disableAnimations = false}) =>
    MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: child,
    );

void main() {
  group('gate de splash', () {
    testWidgets(
      'durée imposée par la spec (~600 ms) exposée en constante testée',
      (tester) async {
        expect(SplashGate.gateDuration, const Duration(milliseconds: 600));
      },
    );

    testWidgets('pendant le délai : logo + titre, app déjà montée dessous', (
      tester,
    ) async {
      await tester.pumpWidget(
        splashHarness(app(SplashGate(child: const Text('contenu app')))),
      );

      // L'enfant est réellement construit sous le splash (l'initialisation
      // réelle avance pendant le splash).
      expect(find.text('contenu app'), findsOneWidget);
      expect(find.byType(AppLogo), findsOneWidget);
      // Splash : le logo est rendu à la taille d’identité agrandie
      // (agrandissement 2026-10-24), pas à l’ancienne taille.
      expect(
        tester.getSize(find.byType(AppLogo)).shortestSide,
        AppLogo.sizeSplash,
        reason: 'splash : logo à la taille d’identité agrandie',
      );
      expect(find.text('AnyMusic'), findsOneWidget);
      // Le titre est l'UNIQUE autre Text de l'arbre (ni libellé semantique
      // dupliqué en widget, ni texte fantôme).
      expect(find.byType(Text), findsNWidgets(2));
    });

    testWidgets('le style du titre vient des jetons (pas de valeur en dur)', (
      tester,
    ) async {
      await tester.pumpWidget(
        splashHarness(app(SplashGate(child: const SizedBox.shrink()))),
      );

      final tokens = tokensOfStandardTheme();
      final title = tester.widget<Text>(find.text('AnyMusic'));
      expect(title.style?.color, tokens.textPrimary);
    });

    testWidgets('au terme du délai : fondu de sortie puis splash retiré', (
      tester,
    ) async {
      await tester.pumpWidget(
        splashHarness(app(SplashGate(child: const Text('contenu app')))),
      );

      // Le Timer expire pendant cette frame de test (pump = horloge
      // d'essai, pas d'attente réelle).
      await tester.pump(SplashGate.gateDuration);

      // Fondu de sortie amorcé : le splash est encore en arbre…
      expect(find.text('AnyMusic'), findsOneWidget);
      // …et le fondu dure tokens.durationBase, à opacité 0.
      final opacity = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(opacity.opacity, 0.0);
      expect(opacity.duration, tokensOfStandardTheme().durationBase);
      // puis le splash est retiré de l'arbre, l'app reste en place.
      await tester.pumpAndSettle();
      expect(find.text('AnyMusic'), findsNothing);
      expect(find.text('contenu app'), findsOneWidget);
    });
  });

  group('reduced motion', () {
    testWidgets('aucun widget d animation — ni avant, ni au terme du délai', (
      tester,
    ) async {
      await tester.pumpWidget(
        splashHarness(
          app(SplashGate(child: const Text('contenu app'))),
          disableAnimations: true,
        ),
      );

      // Avant le délai : splash statique, pas d'animation montée.
      expect(find.byType(AnimatedOpacity), findsNothing);
      expect(find.text('AnyMusic'), findsOneWidget);

      // À l'expiration : retrait immédiat, même frame, aucune transition
      // à terminer (pumpAndSettle ne changerait plus rien).
      await tester.pump(SplashGate.gateDuration);
      expect(find.text('AnyMusic'), findsNothing);
      expect(find.byType(AnimatedOpacity), findsNothing);
      expect(find.text('contenu app'), findsOneWidget);
    });
  });
}
