import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Destinations de navigation AnyMusic — la source unique des clés `nav-*`,
/// des icônes et des libellés français (spec §3, tâche 6).
///
/// L'onglet Accueil a été supprimé (décision commanditaire, refonte
/// 2026-10-20) : cinq destinations dans l'ordre des branches du routeur,
/// une seule source pour le rail **et** la barre basse.
const List<({Key key, IconData icon, String label})> anymusicDestinations = [
  (key: Key('nav-search'), icon: MingCuteIcons.searchLine, label: 'Recherche'),
  (
    key: Key('nav-library'),
    icon: MingCuteIcons.albumLine,
    label: 'Bibliothèque',
  ),
  (
    key: Key('nav-playlists'),
    icon: MingCuteIcons.playlistLine,
    label: 'Playlists',
  ),
  (
    key: Key('nav-downloads'),
    icon: MingCuteIcons.downloadLine,
    label: 'Téléchargements',
  ),
  (
    key: Key('nav-settings'),
    icon: MingCuteIcons.settings1Line,
    label: 'Réglages',
  ),
];

/// Hauteur de la barre basse annoncée à `GlassScaffold` : la barre basse
/// icônes seules ([AnymusicGlassTabBar]) mesure 56 px (`barHeight`) + 2 × 8 px
/// (`verticalPadding`), paramètres passés au `GlassTabBar.bottom`. La
/// constance doit être vraie au rendu : c'est le test de mesure de
/// `responsive_test.dart` qui mesure le `GlassTabBar` rendu à 360 px et
/// échoue au moindre écart avec cette valeur.
const double anymusicTabBarHeight = 72;

/// Largeur du rail vertical (≥ 600 px) : une colonne d'icônes + libellés,
/// posée à gauche du contenu.
const double _railWidth = 96;

/// Hauteur une destination du rail : la cellule fait **au minimum** 64 px de
/// haut (le plancher de cible de spec §10, ≥ 44 px, est dépassé) et grandit
/// avec le textScale — c'est un plancher, pas une limite.
const double _railDestinationHeight = 64;

/// Rail vertical en verre (fenêtres ≥ 600 px) : un seul composant en verre
/// ([GlassContainer]) et, DEDANS, des destinations **non réfractives**
/// ([Icon]/[Text]/[InkWell]) — jamais de verre dans verre (spec §4). Chaque
/// destination est une cible entière (clé `nav-*` sur l'[InkWell]) ≥ 44 px.
class AnymusicGlassRail extends StatelessWidget {
  const AnymusicGlassRail({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Branche courante (index) — pilote l'état visuel de sélection.
  final int selectedIndex;

  /// Sélection d'une destination : garantit la branche au routeur
  /// ([StatefulNavigationShell.goBranch]).
  final void Function(int index) onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    return GlassContainer(
      key: const Key('nav-rail'),
      width: _railWidth,
      margin: EdgeInsets.all(tokens.spaceMd),
      padding: EdgeInsets.symmetric(
        vertical: tokens.spaceSm,
        horizontal: tokens.spaceXs,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (index, destination) in anymusicDestinations.indexed)
            _RailDestination(
              destination: destination,
              selected: index == selectedIndex,
              onTap: () => onSelect(index),
            ),
        ],
      ),
    );
  }
}

/// Une destination du rail : icône + libellé complet — jamais d'ellipsis sur
/// un nom de destination (spec §10) ; **pas de [FittedBox] `scaleDown`
/// symmétrique** : il rétrécirait le libellé juste sous gros textScale, en
/// défaisant le choix de l'utilisateur (le texte grandit parce qu'il le
/// veut). À la place : `maxLines: 2` + `overflow: visible` — le libellé peut
/// passer sur deux lignes (jamais de troncature écrite) et la cellule grandit
/// avec le textScale, de sorte à garder au-dessus du plancher de hauteur, la
/// sous-cible reste ≥ 44 px.
///
/// Deux canaux de sélection (jamais la couleur seule, revue T6/T10) :
/// 1. **forme** — pilule translucide derrière l'item sélectionné (géométrie
///    distincte d'une rangée non sélectionnée, perceptible en niveaux de
///    gris) ;
/// 2. **couleur** — icône et libellé passent à l'or.
class _RailDestination extends StatelessWidget {
  const _RailDestination({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final ({Key key, IconData icon, String label}) destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final accent = selected ? tokens.goldAccent : tokens.textSecondary;

    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: destination.label,
      child: InkWell(
        key: destination.key,
        borderRadius: BorderRadius.circular(tokens.radiusSm),
        // Survoll E-16 : `hover:bg-border-alpha-14`.
        hoverColor: context.linerTokens.borderWhiteAlpha14,
        onTap: onTap,
        child: SizedBox(
          // La cellule grandit avec le textScale (jamais d'ellipsis ni de
          // réduction du libellé, spec §10) ; 64 px restent un plancher
          // (`_railDestinationHeight`), jamais une limite de plafond — la
          // cible ≥ 44 px reste tenue et dépassée.
          child: Container(
            constraints: const BoxConstraints(
              minHeight: _railDestinationHeight,
            ),
            // Canal de FORME : pilule translucide de sélection — la teinte
            // or 18 % est dérivée du jeton (`goldAccent.withValues`),
            // aucune couleur littérale ici.
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(tokens.radiusSm),
              color: selected
                  ? tokens.goldAccent.withValues(alpha: 0.18)
                  : null,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(destination.icon, color: accent),
                SizedBox(height: tokens.spaceXs),
                Text(
                  destination.label,
                  maxLines: 2,
                  softWrap: true,
                  overflow: TextOverflow.visible,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: accent),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Barre basse en verre (fenêtres < 600 px) : [GlassTabBar.bottom] du package
/// avec les cinq destinations, **icônes seules** (décision commanditaire
/// 2026-10-24) : aucun libellé visible — le titre de la branche courante est
/// déjà affiché par la [GlassAppBar] du shell, jamais le texte en double —
/// mais chaque onglet garde son `semanticLabel` (le lecteur d'écran nomme
/// toujours la cible). Les clés `nav-*` vivent sur l'icône emballée :
/// `GlassTab` n'expose pas de clé — l'emballage [KeyedSubtree] garde la clé
/// dans l'arbre et le geste remonte à l'onglet entier (cible 56 px de haut).
class AnymusicGlassTabBar extends StatelessWidget {
  const AnymusicGlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Branche courante (index).
  final int selectedIndex;

  /// Sélection d'un onglet.
  final void Function(int index) onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    return GlassTabBar.bottom(
      tabs: [
        for (final destination in anymusicDestinations)
          GlassTab(
            icon: KeyedSubtree(
              key: destination.key,
              child: AppIcon(destination.icon),
            ),
            // Canal a11y : l'onglet muet reste nommé pour les lecteurs
            // d'écran (le package l'applique à l'icône : `semanticLabel`
            // prime sur `label` — jamais d'onglet anonyme).
            semanticLabel: destination.label,
          ),
      ],
      selectedIndex: selectedIndex,
      onTabSelected: onSelect,
      // Icônes seules : la barre n'a plus à porter deux lignes de texte —
      // 56 px de cellule (≥ 44 px de cible, spec §10) + 2 × 8 px de marge.
      // Somme = [anymusicTabBarHeight] (72 px), mesurée au rendu par
      // `responsive_test.dart`.
      barHeight: 56,
      verticalPadding: 8,
      // Canal de FORME + canal de COULEUR, dans le langage du rail (revue
      // T6/T10) : pilule **translucide** or 18 % (dérivée du jeton) sur le
      // verre sombre, icône active en or — l'onglet courant reste lisible
      // (contraste non-texte ≥ 3:1 mesuré par responsive_test) au lieu d'une
      // icône or posée sur une pilule or opaque (bug 2026-10-24 : l'onglet
      // actif disparaissait sous sa pilule).
      indicatorColor: tokens.goldAccent.withValues(alpha: 0.18),
      selectedIconColor: tokens.goldAccent,
      unselectedIconColor: tokens.textSecondary,
    );
  }
}
