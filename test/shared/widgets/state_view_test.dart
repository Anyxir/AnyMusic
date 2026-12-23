import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/shared/widgets/glass_surface.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

/// Jetons du thème standard : les composants ne lisent que par eux, le test
/// confronte les mêmes valeurs à ce que le widget a réellement peint.
AnymusicTokens tokensOfStandardTheme() =>
    buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;

void _noopAction() {}

/// Hauteur minimale du bloc de l'état (le `ConstrainedBox` qui enserre la
/// colonne) — `null` si le composant n'en pose aucun.
double? testerMinHeight(WidgetTester t) {
  final box = t.widget<ConstrainedBox>(
    find
        .descendant(
          of: find.byType(StateView),
          matching: find.byType(ConstrainedBox),
        )
        .first,
  );
  return box.constraints.minHeight;
}

void main() {
  group('États vides — géométrie du rapport §6.7', () {
    Widget wrap(Widget child) => app(child);

    testWidgets('empty sans action : min-height 300, titre h3, texte 14', (
      t,
    ) async {
      await t.pumpWidget(
        wrap(
          const StateView.empty(
            title: 'Rien ici',
            message: 'Ajoute des morceaux pour commencer.',
          ),
        ),
      );

      final constraints = testerMinHeight(t);
      expect(
        constraints,
        300,
        reason: 'min-h-300 du rapport §6.7 (empty search)',
      );

      final title = t.widget<Text>(find.text('Rien ici'));
      // Échelle AnyAnime : titre h3 (19/700), explication en secondaire 14.
      expect(title.style?.fontSize, 19);
      expect(title.style?.fontWeight, FontWeight.w700);

      final subtitle = t.widget<Text>(
        find.text('Ajoute des morceaux pour commencer.'),
      );
      expect(subtitle.style?.fontSize, 14);
      // Sous-titre centré, jamais d'une ligne infinie : max-w-320.
      final box = t.widget<ConstrainedBox>(
        find
            .ancestor(
              of: find.text('Ajoute des morceaux pour commencer.'),
              matching: find.byType(ConstrainedBox),
            )
            .first,
      );
      expect(box.constraints.maxWidth, 320);
    });

    testWidgets('empty avec action : min-height 320 et respiration xl', (
      t,
    ) async {
      await t.pumpWidget(
        wrap(
          StateView.empty(
            title: 'Vide',
            action: _noopAction,
            actionLabel: 'Actualiser',
          ),
        ),
      );

      final column = t.widget<Column>(
        find
            .descendant(
              of: find.byType(StateView),
              matching: find.byWidgetPredicate(
                (w) => w is Column && w.mainAxisSize == MainAxisSize.min,
              ),
            )
            .first,
      );
      expect(
        testerMinHeight(t),
        320,
        reason: 'min-h-320 du rapport §6.7 (empty avec CTA)',
      );
      // Respiration AppSpacing.xl entre le bloc de texte et l'action.
      final gap = column.children.whereType<SizedBox>().last;
      expect(gap.height, 24);
    });
    testWidgets('contrainte bornée < 300 : pas de débordement (feuille)', (
      t,
    ) async {
      // Une bottom sheet ne fait que ~230 px : `enforce` doit clamp le
      // min-h-300 à la place disponible — jamais de RenderFlex qui déborde.
      await t.pumpWidget(
        wrap(
          const Center(
            child: SizedBox(
              height: 230,
              child: StateView.empty(
                title: 'Rien ici',
                message: 'Ajoute des morceaux pour commencer.',
              ),
            ),
          ),
        ),
      );

      final height = t.getSize(find.byType(StateView)).height;
      expect(height, lessThanOrEqualTo(230), reason: 'jamais de débordement');
      expect(t.takeException(), isNull);
    });
  });

  testWidgets(
    'error: message non vide, onRetry invoqué une seule fois, cible >= 44px',
    (t) async {
      var calls = 0;
      await t.pumpWidget(
        app(StateView.error(message: 'No connection', onRetry: () => calls++)),
      );
      expect(find.text('No connection'), findsOneWidget);
      final btn = find.byType(OutlinedButton);
      final size = t.getSize(btn);
      expect(size.height, greaterThanOrEqualTo(44));
      await t.tap(btn);
      expect(calls, 1);
      // sémantique : le nœud du bouton est exposé, avec le rôle button.
      final semantics = t.getSemantics(btn);
      expect(semantics, isNotNull);
      expect(semantics.flagsCollection.isButton, isTrue);
    },
  );

  testWidgets('empty: titre visible, action absente si non fournie', (t) async {
    await t.pumpWidget(app(const StateView.empty(title: 'No favorites yet')));
    expect(find.text('No favorites yet'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('empty avec action: bouton >= 44 px et un seul tap attendu', (
    t,
  ) async {
    var taps = 0;
    await t.pumpWidget(
      app(
        StateView.empty(
          title: 'Empty',
          action: () => taps++,
          actionLabel: 'Refresh',
        ),
      ),
    );
    await t.tap(find.byType(FilledButton));
    expect(taps, 1);
    expect(
      t.getSize(find.byType(FilledButton)).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('sous Windows : boutons du StateView >= 44 px (erreur et vide)', (
    t,
  ) async {
    // Fix-round T6 : `tapTargetSize: padded` seul ne tient pas le plancher
    // sous Windows — la densité compacte (−8 px) rabaisse le bouton à 40 px
    // mesurés, sous les 44 exigés (rouge mesuré, capture
    // tdd-logs/t6fix-cycle1-red.txt). C'est le bouton « Réessayer » de TOUS
    // les écrans en erreur (Recherche, lecteur, téléchargements, 404).
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await t.pumpWidget(
        app(StateView.error(message: 'No connection', onRetry: () {})),
      );
      expect(
        t.getSize(find.byType(OutlinedButton)).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'bouton « Réessayer » ≥ 44 px sous Windows',
      );

      // Purgé du fondu de l'AnimatedSwitcher : un seul bouton en arbre.
      await t.pumpWidget(
        app(
          StateView.empty(
            title: 'Empty',
            action: () {},
            actionLabel: 'Refresh',
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        t.getSize(find.byType(FilledButton)).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'bouton d’action de l’état vide ≥ 44 px sous Windows',
      );
      expect(t.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'loading: indicateur animé par défaut, anneau statique si disableAnimations',
    (t) async {
      await t.pumpWidget(app(const StateView.loading(label: 'Loading…')));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Loading…'), findsOneWidget);

      await t.pumpWidget(
        app(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: StateView.loading(label: 'Loading…'),
            ),
          ),
        ),
      );
      // aucune animation sous reduced-motion
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byKey(const Key('static-loading-indicator')), findsOneWidget);
      expect(find.text('Loading…'), findsOneWidget);
    },
  );

  testWidgets(
    'reduced motion: durationFast ramenée à 0 ms par disableAnimations',
    (t) async {
      final fast = tokensOfStandardTheme().durationFast;
      final switcher = find.descendant(
        of: find.byType(StateView),
        matching: find.byType(AnimatedSwitcher),
      );

      await t.pumpWidget(app(const StateView.loading()));
      expect(t.widget<AnimatedSwitcher>(switcher).duration, fast);

      await t.pumpWidget(
        app(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: StateView.loading(),
          ),
        ),
      );
      expect(t.widget<AnimatedSwitcher>(switcher).duration, Duration.zero);
    },
  );

  testWidgets('changement d\'état en motion normale: fondu de durationFast', (
    t,
  ) async {
    Widget tree({required bool disableAnimations, required Widget child}) =>
        app(
          MediaQuery(
            data: MediaQueryData(disableAnimations: disableAnimations),
            child: child,
          ),
        );

    await t.pumpWidget(
      tree(
        disableAnimations: false,
        child: const StateView.loading(label: 'Loading…'),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await t.pumpWidget(
      tree(
        disableAnimations: false,
        child: const StateView.error(message: 'No connection'),
      ),
    );
    await t.pump(const Duration(milliseconds: 20));
    // Le fondu (durationFast = 150 ms) garde l'ancien état en vie : la
    // transition existe réellement, elle n'est pas écrêtée à zéro.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await t.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Loading…'), findsNothing);
    expect(find.text('No connection'), findsOneWidget);
  });

  testWidgets(
    'changement d\'état sous reduced motion: plus aucun résidu de transition',
    (t) async {
      Widget tree({required bool disableAnimations, required Widget child}) =>
          app(
            MediaQuery(
              data: MediaQueryData(disableAnimations: disableAnimations),
              child: child,
            ),
          );

      await t.pumpWidget(
        tree(
          disableAnimations: true,
          child: const StateView.loading(label: 'Loading…'),
        ),
      );
      // Sous reduced-motion le chargement est déjà un anneau statique.
      expect(find.byKey(const Key('static-loading-indicator')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await t.pumpWidget(
        tree(
          disableAnimations: true,
          child: const StateView.error(message: 'No connection'),
        ),
      );
      await t.pump(const Duration(milliseconds: 20));
      // Durée 0 ms : l'ancien état a disparu dans le même frame, sans fondu.
      expect(find.byKey(const Key('static-loading-indicator')), findsNothing);
      expect(find.text('Loading…'), findsNothing);
      expect(find.text('No connection'), findsOneWidget);
    },
  );

  testWidgets('GlassSurface: clip + bordure hairline, sans blur plein écran', (
    t,
  ) async {
    await t.pumpWidget(
      app(const GlassSurface(child: SizedBox(width: 40, height: 40))),
    );

    final clipFinder = find.byType(ClipRRect);
    expect(clipFinder, findsOneWidget);

    final tokens = tokensOfStandardTheme();
    final clip = t.widget<ClipRRect>(clipFinder);
    expect(clip.borderRadius, BorderRadius.circular(tokens.radiusMd));

    final box = t.widget<DecoratedBox>(
      find.descendant(of: clipFinder, matching: find.byType(DecoratedBox)),
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.border?.top.color, tokens.hairlineBorder);
    expect(decoration.border?.top.width, 1); // filet, pas un trait gras
    expect(decoration.color, tokens.surfaceGlass);

    // Pas de BackdropFilter par défaut : la surface ne floute jamais
    // l'arrière-plan de la fenêtre, a fortiori en plein écran.
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets(
    'GlassSurface blur: le flou est borné à la surface par le ClipRRect',
    (t) async {
      await t.pumpWidget(
        app(
          const GlassSurface(
            blur: true,
            child: SizedBox(width: 40, height: 40),
          ),
        ),
      );

      final filterFinder = find.byType(BackdropFilter);
      expect(filterFinder, findsOneWidget);
      expect(
        find.descendant(of: find.byType(ClipRRect), matching: filterFinder),
        findsOneWidget,
      );
    },
  );
}
