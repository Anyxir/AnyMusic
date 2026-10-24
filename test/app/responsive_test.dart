// Tests responsive T6 (refonte Liquid Glass) : la coquille adapte sa
// navigation à la largeur — barre basse en verre (+ mini-lecteur) sous
// 600 px, rail vertical en verre au-delà — sans débordement, avec libellés
// complets et clavier qui pousse le contenu.
//
// Le harnais pose la taille de la vue de test avant le montage : la taille
// logique vaut taille physique (ratio 1) pour que les largeurs du brief
// (360, 400, 800, 1440 px) soient exactes, quel que soit le ratio réel de la
// machine qui exécute les tests.
import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:anymusic/app/shell/app_navigation.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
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

/// Couleur [fg] (possiblement translucide) compositée sur l'opaque [bg] —
/// la teinte réellement perçue à l'écran.
Color _over(Color fg, Color bg) => Color.from(
  alpha: 1,
  red: fg.a * fg.r + (1 - fg.a) * bg.r,
  green: fg.a * fg.g + (1 - fg.a) * bg.g,
  blue: fg.a * fg.b + (1 - fg.a) * bg.b,
);

/// Ratio de contraste WCAG 2.2 : `(L1 + 0.05) / (L2 + 0.05)` où L est la
/// luminance relative sRGB. Helper de test — voir le même calcul dans
/// `theme_test.dart`.
double _contrast(Color a, Color b) {
  double channel(double s) =>
      s <= 0.04045 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();

  double luminance(Color c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);

  final la = luminance(a);
  final lb = luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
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

  // ─── Mesure réelle (fix revue T10) ───────────────────────────────────────

  shellTest('360 px : la barre basse rendue mesure EXACTEMENT '
      'anymusicTabBarHeight (contrat annoncé à GlassScaffold, doc honnête)', (
    t,
  ) async {
    await t.pumpWidget(appAtSize('/settings', const Size(360, 740)));
    await t.pumpAndSettle();
    final rendered = t.getSize(find.byType(GlassTabBar)).height;
    expect(
      rendered,
      anymusicTabBarHeight,
      reason:
          'la constante annoncée au scaffold doit être VRAIE au rendu — '
          'l’écart ferait glisser le corps derrière la barre',
    );
    expect(t.takeException(), isNull);
  });

  shellTest(
    '360 px : onglets icônes seules (aucun libellé visible — le titre de '
    'branche vit dans la barre du haut) mais sémantique conservée',
    (t) async {
      await t.pumpWidget(appAtSize('/settings', const Size(360, 740)));
      await t.pumpAndSettle();

      final bar = find.byType(GlassTabBar);
      for (final label in const [
        'Recherche',
        'Bibliothèque',
        'Playlists',
        'Téléchargements',
        'Réglages',
      ]) {
        expect(
          find.descendant(of: bar, matching: find.text(label)),
          findsNothing,
          reason: '$label : jamais de libellé visible dans la barre compacte',
        );
      }
      // Libellé a11y toujours présent : l'onglet reste nommé pour les
      // lecteurs d'écran (`.first` = la copie portant la sémantique, voir
      // composition_test, mode < 600 px).
      final semantics = t.getSemantics(
        find.byKey(const Key('nav-settings')).first,
      );
      expect(
        semantics.label,
        contains('Réglages'),
        reason: 'l’onglet muet reste nommé pour le lecteur d’écran',
      );
      expect(t.takeException(), isNull);
    },
  );

  shellTest('360 px : contraste de la sélection — l’icône active reste lisible '
      'sur sa pilule (deux canaux : forme + couleur)', (t) async {
    await t.pumpWidget(appAtSize('/settings', const Size(360, 740)));
    await t.pumpAndSettle();

    final bar = t.widget<GlassTabBar>(find.byType(GlassTabBar));
    final selectedIconColor = bar.selectedIconColor;
    final indicatorColor = bar.indicatorColor;
    expect(selectedIconColor, isNotNull, reason: 'couleur d’icône active');
    expect(indicatorColor, isNotNull, reason: 'couleur de pilule');
    final tokens = AnymusicTokens.of(t.element(find.byType(GlassTabBar)));
    // Ce que l'œil voit : la pilule (souvent translucide, comme la pilule du
    // rail) est composée sur le fond sombre de la barre — le contraste se
    // mesure sur la couleur COMPOSÉE, pas sur le brut à l'alpha.
    final pillOverBar = _over(indicatorColor!, tokens.backgroundDeep);
    // Contraste non-texte WCAG 2.2 : une icône active sur sa pilule doit
    // rester perceptible (≥ 3:1) — or sur or opaque (1:1) masquait l'onglet
    // courant sur l'appareil (bug 2026-10-24).
    expect(
      _contrast(selectedIconColor!, pillOverBar),
      greaterThanOrEqualTo(3.0),
      reason: 'l’onglet actif doit être lisible sur sa pilule',
    );
    // Même exigence pour les icônes inactives sur la barre (verre sombre).
    expect(
      _contrast(bar.unselectedIconColor!, tokens.backgroundDeep),
      greaterThanOrEqualTo(3.0),
      reason: 'les onglets inactifs doivent rester lisibles sur la barre',
    );
    expect(t.takeException(), isNull);
  });

  shellTest('1440 px : deux canaux de sélection du rail (revue T10) — pilule translucide '
      'dérivée du jeton ET sémantique selected', (t) async {
    await t.pumpWidget(appAtSize('/settings', const Size(1440, 900)));
    await t.pumpAndSettle();
    final tokens = AnymusicTokens.of(
      t.element(find.byKey(const Key('nav-rail'))),
    );
    final pillColor = tokens.goldAccent.withValues(
      alpha: 0.18,
    ); // valeur du canal de forme (doc de _RailDestination)

    // Canal FORME : uniquement la destination sélectionnée porte la
    // pilule (géométrie distincte, perceptible en niveaux de gris).
    final pills = find
        .byWidgetPredicate(
          (widget) =>
              widget is Container &&
              (widget.decoration as BoxDecoration?)?.color == pillColor,
        )
        .evaluate()
        .toList();
    expect(pills, hasLength(1), reason: 'UNE pilule : la sélection');
    final pill =
        t.widget<Container>(find.byWidget(pills.single.widget)).decoration!
            as BoxDecoration;
    expect(
      pill.borderRadius,
      BorderRadius.circular(tokens.radiusSm),
      reason: 'rayon JETON, jamais une valeur en dur',
    );
    expect(
      find.ancestor(
        of: find.byWidget(pills.single.widget),
        matching: find.byKey(const Key('nav-settings')),
      ),
      findsOneWidget,
      reason: 'la pilule est portée par la destination sélectionnée',
    );

    // Canal SÉMANTIQUE : l'état de sélection est exposé aux lecteurs
    // d'écran (selected combiné au bouton).
    final selected = t.getSemantics(find.byKey(const Key('nav-settings')));
    expect(
      selected.flagsCollection.isButton,
      isTrue,
      reason: 'cible de navigation annoncée en bouton',
    );
    expect(
      selected.flagsCollection.isSelected == Tristate.isTrue,
      isTrue,
      reason: 'l’onglet courant est exposé « sélectionné »',
    );
    // Le nœud fusionné porte aussi le titre d'AppBar — l'étiquette de la
    // destination y figure au moins : 'Réglages\nRéglages'.
    expect(selected.label, contains('Réglages'));
    final unselected = t.getSemantics(find.byKey(const Key('nav-search')));
    expect(
      unselected.flagsCollection.isSelected == Tristate.isFalse,
      isTrue,
      reason: 'aucune autre destination n’annonce une sélection',
    );
    // Rayon jeton aussi sur le geste (le halo d’appui dessine le même
    // rayon que la pilule).
    final inkWell = t.widget<InkWell>(find.byKey(const Key('nav-settings')));
    expect(inkWell.borderRadius, BorderRadius.circular(tokens.radiusSm));
    expect(t.takeException(), isNull);
  });

  shellTest(
    '1440 px + textScale 2 : le rail grandit (jamais FittedBox, jamais un '
    'libellé réduit), cibles ≥ 44 px tenues',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(appAtSize('/settings', const Size(1440, 900)));
      await t.pumpAndSettle();

      // AUCUNE réduction du libellé : le repli symétrique (FittedBox
      // scaleDown) est banni dans le rail — le texte grandit parce que
      // l'utilisateur le veut (spec §10).
      expect(
        find.descendant(
          of: find.byKey(const Key('nav-rail')),
          matching: find.byType(FittedBox),
        ),
        findsNothing,
        reason: 'jamais un scaleDown qui défait la taille demandée',
      );
      // Libellés toujours présents, complets.
      for (final label in const [
        'Recherche',
        'Bibliothèque',
        'Playlists',
        'Téléchargements',
        'Réglages',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      // La cellule grandit avec le textScale (plancher 64, jamais une
      // limite) et la cible ≥ 44 px reste dépassée.
      for (final key in const [
        'nav-search',
        'nav-library',
        'nav-playlists',
        'nav-downloads',
        'nav-settings',
      ]) {
        final size = t.getSize(find.byKey(Key(key)));
        expect(
          size.height,
          greaterThanOrEqualTo(44),
          reason: '$key : cible de tap sous gros texte',
        );
      }
      expect(
        t.getSize(find.byKey(const Key('nav-search'))).height,
        greaterThanOrEqualTo(64),
        reason: 'plancher de cellule du rail tenu au rendu',
      );
      expect(
        t.takeException(),
        isNull,
        reason: 'aucun débordement ne fait planter',
      );
    },
  );
}
