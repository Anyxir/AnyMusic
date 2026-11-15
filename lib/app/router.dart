import 'package:anymusic/app/not_found_screen.dart';
import 'package:anymusic/app/shell/app_shell.dart';
import 'package:anymusic/app/shell/liner/liner_desktop_mode.dart';
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/features/home/presentation/liner_home_screen.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/features/search/presentation/search_screen.dart';
import 'package:anymusic/features/settings/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Routeur unique de l'application.
///
/// Une seule instance vit dans `MaterialApp.router` : toute navigation passe
/// par ici, jamais par un `Navigator` local. Cinq branches sous
/// [StatefulShellRoute.indexedStack] — l'onglet Accueil a disparu (décision
/// commanditaire, refonte 2026-10-20 §2) et l'app démarre sur **Playlists** :
/// chaque branche conserve son état (défilement, saisie) quand on change
/// d'onglet, et expose une route nommée (`search`, `library`, `playlists`,
/// `downloads`, `settings`) adressable par son chemin
/// (`/search`, `/library`, `/playlists`, `/downloads`, `/settings`).
///
/// Les écrans de haut niveau — le lecteur complet, le détail d'une playlist
/// et la fiche d'un artiste — vivent hors de la coquille avec leur propre
/// chrome en verre ; ils sont poussés par-dessus les branches (`/player`,
/// `/playlist/:id`, `/artist/:id`).
///
/// Toute URL inconnue tombe sur [NotFoundScreen] via [GoRouter.errorBuilder] :
/// un message lisible et un vrai retour aux playlists, jamais un crash ni un
/// écran blanc.
class AnymusicRouter {
  const AnymusicRouter._();

  /// Construit un routeur démarrant sur [initialLocation]. Par défaut :
  /// `/playlists` (démarrage commanditaire). `/` est de toute façon **re-
  /// dirigé** vers `/playlists` — un ancien lien profond ne tombe jamais sur
  /// un écran disparu.
  ///
  /// [navigatorKey] sert le `Navigator` racine au reste de l'app (écouteur
  /// racine des toasts de téléchargement) : une seule clé, un seul
  /// `Navigator` — celui du routeur lui-même, jamais un second empilé.
  static GoRouter create({
    String initialLocation = '/playlists',
    GlobalKey<NavigatorState>? navigatorKey,
  }) {
    return GoRouter(
      initialLocation: initialLocation,
      navigatorKey: navigatorKey,
      errorBuilder: (context, state) => const NotFoundScreen(),
      redirect: (context, state) =>
          state.matchedLocation == '/' ? '/playlists' : null,
      routes: [
        // Lecteur complet : route de haut niveau (hors coquille), poussée
        // par-dessus les branches — le retour (barre du lecteur) revient à
        // l'écran d'origine sans perdre sa branche.
        GoRoute(
          name: 'player',
          path: '/player',
          pageBuilder: (context, state) =>
              const MaterialPage(child: PlayerScreen()),
        ),
        // Détail d'une playlist : haut niveau, une seule pile pour toutes les
        // branches — la carte des playlists pousse la route nommée, le retour
        // passe par la barre (flèche) de l'écran.
        GoRoute(
          name: 'playlist',
          path: '/playlist/:id',
          pageBuilder: (context, state) => MaterialPage(
            child: PlaylistDetailScreen(
              playlistId: state.pathParameters['id']!,
            ),
          ),
        ),
        // Fiche d'un artiste : haut niveau (hors coquille, T9) — poussée
        // depuis un nom d'artiste d'une tuile du kit ; le retour revient à la
        // branche d'origine (pop) ou tombe sur les playlists en deep link.
        GoRoute(
          name: 'artist',
          path: '/artist/:id',
          pageBuilder: (context, state) => MaterialPage(
            child: ArtistScreen(artistId: state.pathParameters['id']!),
          ),
        ),
        StatefulShellRoute.indexedStack(
          // Le mini-lecteur vit dans la coquille : il suit l'utilisateur
          // d'une branche à l'autre (le provider lecteur n'est pas
          // autoDispose) et n'est jamais peint sans morceau.
          builder: (context, state, navigationShell) =>
              AppShell(shell: navigationShell, bottomSlot: const MiniPlayer()),
          branches: [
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
                  name: 'playlists',
                  path: '/playlists',
                  pageBuilder: (context, state) =>
                      const MaterialPage(child: _DesktopLanding()),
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

/// Branche de démarrage : en mode bureau, l'accueil Liner (héros + sections)
/// est posé **au-dessus** de la liste des playlists ; ailleurs, l'écran
/// Playlists seul.
///
/// Les routes ne changent pas (mêmes chemins, mêmes destinations) : seule
/// la **composition** de la branche dépend de la plateforme.
class _DesktopLanding extends ConsumerWidget {
  const _DesktopLanding();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(linerDesktopModeProvider)) {
      return const PlaylistsScreen();
    }

    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinerHomeScreen(),
        Expanded(child: PlaylistsScreen()),
      ],
    );
  }
}
