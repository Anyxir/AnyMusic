import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Coquille commune des six branches de navigation.
///
/// L'affordance de navigation est une **contrainte de largeur**, jamais une
/// plateforme : [NavigationBar] sous 600 px (fenêtre compacte),
/// [NavigationRail] au-delà — la frontière Material 3, lue par
/// `MediaQuery.sizeOf` (jamais `MediaQuery.of`, jamais `Platform.is*`).
///
/// Le contenu de branche ([StatefulNavigationShell]) occupe tout l'espace et
/// conserve son état d'un onglet à l'autre (indexedStack côté routeur).
/// [SafeArea] protège les encoques et les bords arrondis ; le clavier
/// (`viewInsets`) pousse la zone de contenu, pas la barre.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell, this.bottomSlot});

  /// Contenu de la branche courante, piloté par le routeur.
  final StatefulNavigationShell shell;

  /// Emplacement réservé au mini-lecteur (Phase D, tâche 3) : passé par le
  /// routeur ([MiniPlayer]) et peint au-dessus de la barre de navigation.
  /// `null` (montage isolé de la coquille) → rien n'est peint — aucun faux
  /// contrôle. Être ici et non dans chaque branche est ce qui rend le
  /// lecteur persistant d'un onglet à l'autre.
  final Widget? bottomSlot;

  /// Frontière Material 3 entre fenêtre compacte (< 600 px) et medium
  /// (≥ 600 px) : au-delà, la largeur disponible permet un rail latéral.
  static const double _railBreakpoint = 600;

  /// Les six destinations, dans l'ordre des branches du routeur — une
  /// seule source pour la barre **et** le rail, clés de test comprises.
  /// Téléchargements et Playlists (Phase D, tâche 7) rejoignent les quatre
  /// destinations historiques : les features hors-ligne deviennent
  /// atteignables depuis la coquille, réglages fermant la barre.
  static const List<({Key key, IconData icon, String label})> _destinations = [
    (key: Key('nav-home'), icon: Icons.home_outlined, label: 'Accueil'),
    (key: Key('nav-search'), icon: Icons.search, label: 'Recherche'),
    (
      key: Key('nav-library'),
      icon: Icons.library_music_outlined,
      label: 'Bibliothèque',
    ),
    (
      key: Key('nav-downloads'),
      icon: Icons.download_outlined,
      label: 'Téléchargements',
    ),
    (
      key: Key('nav-playlists'),
      icon: Icons.queue_music_outlined,
      label: 'Playlists',
    ),
    (
      key: Key('nav-settings'),
      icon: Icons.settings_outlined,
      label: 'Réglages',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    // Contrainte, pas plateforme : la largeur disponible (fenêtre pour la
    // coquille, qui occupe tout l'écran) décide de l'affordance.
    final useRail = MediaQuery.sizeOf(context).width >= _railBreakpoint;

    // La clé désigne la zone de contenu poussée au-dessus du clavier
    // (`viewInsets`) — c'est elle qui monte, pas la barre de nav. Le clavier
    // est donc « consommé » ici : les Scaffolds de branche reçoivent des
    // viewInsets neutralisés, sinon chacun le compenserait une seconde fois.
    final content = Padding(
      key: const Key('shell-content'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: shell,
      ),
    );

    return Scaffold(
      // Le clavier est absorbé par le padding de [content] ci-dessus : avec le
      // `resizeToAvoidBottomInset` par défaut, Scaffold compenserait en plus
      // et le contenu monterait deux fois trop.
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: useRail
                  ? Row(
                      children: [
                        NavigationRail(
                          selectedIndex: shell.currentIndex,
                          onDestinationSelected: shell.goBranch,
                          destinations: [
                            for (final destination in _destinations)
                              NavigationRailDestination(
                                icon: _NavTarget(
                                  key: destination.key,
                                  icon: destination.icon,
                                ),
                                label: Text(destination.label),
                              ),
                          ],
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: content),
                      ],
                    )
                  : content,
            ),
            // Null-aware element : sans mini-lecteur monté (`bottomSlot` nul),
            // rien n'est peint ici — aucun faux contrôle au-dessus de la barre.
            ?bottomSlot,
          ],
        ),
      ),
      bottomNavigationBar: useRail
          ? null
          : NavigationBar(
              selectedIndex: shell.currentIndex,
              onDestinationSelected: shell.goBranch,
              destinations: [
                for (final destination in _destinations)
                  NavigationDestination(
                    icon: _NavTarget(
                      key: destination.key,
                      icon: destination.icon,
                    ),
                    label: destination.label,
                  ),
              ],
            ),
    );
  }
}

/// Zone de visée d'une destination de navigation : 48 px dans les deux axes,
/// plancher de cible tactile ≥ 44 px atteint sans gonfler l'icône peinte.
/// La clé vit ici pour que tests et lecteur d'écran ciblent la destination
/// entière, pas l'image de 24 px au milieu — barre et rail partagent ce
/// widget, donc les mêmes clés servent dans les deux affordances.
class _NavTarget extends StatelessWidget {
  const _NavTarget({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: 48, child: Icon(icon));
  }
}
