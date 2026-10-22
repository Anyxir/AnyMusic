import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Destinations de navigation AnyMusic — la source unique des clés `nav-*`,
/// des icônes et des libellés français (spec §3, tâche 6).
///
/// L'onglet Accueil a été supprimé (décision commanditaire, refonte
/// 2026-10-20) : cinq destinations dans l'ordre des branches du routeur,
/// une seule source pour le rail **et** la barre basse.
const List<({Key key, IconData icon, String label})> anymusicDestinations = [
  (key: Key('nav-search'), icon: Icons.search, label: 'Recherche'),
  (
    key: Key('nav-library'),
    icon: Icons.library_music_outlined,
    label: 'Bibliothèque',
  ),
  (
    key: Key('nav-playlists'),
    icon: Icons.queue_music_outlined,
    label: 'Playlists',
  ),
  (
    key: Key('nav-downloads'),
    icon: Icons.download_outlined,
    label: 'Téléchargements',
  ),
  (key: Key('nav-settings'), icon: Icons.settings_outlined, label: 'Réglages'),
];

const int anymusicDestinationCount = 5;
// anymusicDestinations.length dans une expression const refuse un accès
// `.length` : un compteur redondant à jour du tableau ci-dessus, gardé
// cohérant par le test routeur (cinquede destinations).

/// Hauteur de la barre basse annoncée à `GlassScaffold` : la barre basse
/// (`GlassTabBar.bottom`) mesure 64 px (`barHeight`) + 2 × 20 px
/// (`verticalPadding`), valeurs par défaut du package 1.14.0 — maintenues
/// en phase par le test de mesure de `responsive_test.dart`.
const double anymusicTabBarHeight = 104;

/// Largeur du rail vertical (≥ 600 px) : une colonne d'icônes + libellés,
/// posée à gauche du contenu.
const double _railWidth = 96;

/// Hauteur d'une destination du rail : le plancher de cible (spec §10, ≥ 44 px)
/// est largement dépassé par une cellule 64 px de haut.
const double _railDestinationHeight = 64;

/// Rail vertical en verre (fenêtres ≥ 600 px) : un seul composant en verre
/// ([GlassContainer]) et, DEDANS, des destinations **non réfractives**
/// ([Icon]/[Text]/[InkWell]) — jamais de verre dans verre (spec §4). Chaque
/// destination est une cible entière (clé `nav-*` sur l' InkWell) ≥ 44 px.
class AnymusicGlassRail extends StatelessWidget {
  const AnymusicGlassRail({
    super.key,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Branche courante (index) — pilote l'état visuel de sélection.
  final int selectedIndex;

  /// Sélection d'une destination : [switche leStatefulNavigationShell.goBranch].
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
/// un nom de destination (spec §10) ; [FittedBox] réduit le texte seulement
/// s'il dépasse réellement la cellule, sans le couper.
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
        onTap: onTap,
        child: SizedBox(
          height: _railDestinationHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(destination.icon, color: accent),
              SizedBox(height: tokens.spaceXs),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Text(
                  destination.label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: accent),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barre basse en verre (fenêtres < 600 px) : [GlassTabBar.bottom] du package
/// avec les cinq destinations. Les clés `nav-*` vivent sur l'icône emballée :
/// `GlassTab` n'expose pas de clé — l'emballage [KeyedSubtree] garde la clé
/// dans l'arbre et le geste remonte à l'onglet entier (cible 64 px de haut).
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
              child: Icon(destination.icon),
            ),
            label: destination.label,
            semanticLabel: destination.label,
          ),
      ],
      selectedIndex: selectedIndex,
      onTabSelected: onSelect,
      // Or du design system pour la pilule de sélection et le glow — les
      // couleurs de la navigation suivent les jetons du thème.
      indicatorColor: tokens.goldAccent,
      selectedIconColor: tokens.goldAccent,
      unselectedIconColor: tokens.textSecondary,
      selectedLabelColor: tokens.goldAccent,
      unselectedLabelColor: tokens.textSecondary,
    );
  }
}
