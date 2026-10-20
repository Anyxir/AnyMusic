import 'package:anymusic/app/not_found_screen.dart';
import 'package:anymusic/app/shell/app_shell.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/features/home/presentation/home_screen.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/search/presentation/search_screen.dart';
import 'package:anymusic/features/settings/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Routeur unique de l'application.
///
/// Une seule instance vit dans `MaterialApp.router` : toute navigation passe
/// par ici, jamais par un `Navigator` local. Six branches sous
/// [StatefulShellRoute.indexedStack] : chaque branche conserve son état
/// (défilement, saisie) quand on change d'onglet, et chaque branche expose une
/// route nommée (`home`, `search`, `library`, `downloads`, `playlists`,
/// `settings`) adressable par son chemin
/// (`/`, `/search`, `/library`, `/downloads`, `/playlists`, `/settings`).
///
/// Toute URL inconnue tombe sur [NotFoundScreen] via [GoRouter.errorBuilder] :
/// un message lisible et un vrai retour à l'accueil, jamais un crash ni un
/// écran blanc.
class AnymusicRouter {
  const AnymusicRouter._();

  /// Construit un routeur démarrant sur [initialLocation] (`/` = accueil).
  static GoRouter create({String initialLocation = '/'}) {
    return GoRouter(
      initialLocation: initialLocation,
      errorBuilder: (context, state) => const NotFoundScreen(),
      routes: [
        // Lecteur complet : route haute niveau (hors coquille), poussée par-
        // dessus les branches — le retour (flèche du `AppBar`) revient à
        // l'écran d'origine (résultats de recherche) sans perdre sa branche.
        GoRoute(
          name: 'player',
          path: '/player',
          pageBuilder: (context, state) =>
              const MaterialPage(child: PlayerScreen()),
        ),
        StatefulShellRoute.indexedStack(
          // Le mini-lecteur vit dans l'emplacement bas de la coquille : il
          // suit l'utilisateur d'une branche à l'autre (le provider lecteur
          // n'est pas autoDispose) et n'est jamais peint sans morceau.
          builder: (context, state, navigationShell) =>
              AppShell(shell: navigationShell, bottomSlot: const MiniPlayer()),
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  name: 'home',
                  path: '/',
                  pageBuilder: (context, state) =>
                      const MaterialPage(child: HomeScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  name: 'search',
                  path: '/search',
                  pageBuilder: (context, state) =>
                      const MaterialPage(child: SearchScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  name: 'library',
                  path: '/library',
                  pageBuilder: (context, state) =>
                      const MaterialPage(child: LibraryScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  name: 'downloads',
                  path: '/downloads',
                  pageBuilder: (context, state) =>
                      const MaterialPage(child: DownloadsScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  name: 'playlists',
                  path: '/playlists',
                  pageBuilder: (context, state) =>
                      const MaterialPage(child: PlaylistsScreen()),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  name: 'settings',
                  path: '/settings',
                  pageBuilder: (context, state) =>
                      const MaterialPage(child: SettingsScreen()),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
