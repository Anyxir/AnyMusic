import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Coquille commune des quatre branches de navigation.
///
/// Le contenu de branche ([StatefulNavigationShell]) occupe tout l'espace et
/// conserve son état d'un onglet à l'autre (indexedStack côté routeur) ; la
/// barre de navigation reste fixe en bas.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell, this.bottomSlot});

  /// Contenu de la branche courante, piloté par le routeur.
  final StatefulNavigationShell shell;

  /// Emplacement réservé au mini-lecteur (Phase D) : `null` aujourd'hui,
  /// donc rien n'est peint — aucun faux contrôle tant que le lecteur n'existe
  /// pas.
  final Widget? bottomSlot;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Padding(
              // La clé désigne la zone de contenu poussée au-dessus du clavier
              // (`viewInsets`) — c'est elle qui monte, pas la barre de nav.
              key: const Key('shell-content'),
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              child: shell,
            ),
          ),
          // Null-aware element : `null` aujourd'hui, donc rien n'est peint.
          ?bottomSlot,
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: shell.goBranch,
        destinations: const [
          NavigationDestination(
            icon: _NavTarget(key: Key('nav-home'), icon: Icons.home_outlined),
            label: 'Accueil',
          ),
          NavigationDestination(
            icon: _NavTarget(key: Key('nav-search'), icon: Icons.search),
            label: 'Recherche',
          ),
          NavigationDestination(
            icon: _NavTarget(
              key: Key('nav-library'),
              icon: Icons.library_music_outlined,
            ),
            label: 'Bibliothèque',
          ),
          NavigationDestination(
            icon: _NavTarget(
              key: Key('nav-settings'),
              icon: Icons.settings_outlined,
            ),
            label: 'Réglages',
          ),
        ],
      ),
    );
  }
}

/// Zone de visée d'une destination de navigation : 48 px dans les deux axes,
/// plancher de cible tactile ≥ 44 px atteint sans gonfler l'icône peinte.
/// La clé vit ici pour que tests et lecteur d'écran ciblent la destination
/// entière, pas l'image de 24 px au milieu.
class _NavTarget extends StatelessWidget {
  const _NavTarget({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(dimension: 48, child: Icon(icon));
  }
}
