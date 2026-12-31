import 'package:anymusic/app/not_found_screen.dart';
import 'package:anymusic/app/shell/app_shell.dart';
import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/app/shell/lucid/lucid_shell.dart';
import 'package:anymusic/app/window/window_drag_area.dart';
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/player/presentation/music_accent.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/features/search/presentation/catalog_playlist_screen.dart';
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
/// Le lecteur complet (`/player`) vit hors coquille. Le détail d'une playlist
/// et la fiche d'un artiste (`/playlist/:id`, `/artist/:id`) sont poussés
/// par-dessus les branches : dans la coquille [LucidShell] en bureau, avec
/// leur propre chrome en verre ailleurs.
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
  ///
  /// [desktop] entoure les pages de la coquille [LucidShell].
  static GoRouter create({
    String initialLocation = '/playlists',
    GlobalKey<NavigatorState>? navigatorKey,
    bool desktop = false,
  }) {
    final pages = <RouteBase>[
      // Détail d'une playlist : haut niveau, une seule pile pour toutes les
      // branches — la carte des playlists pousse la route nommée, le retour
      // passe par la barre (flèche) de l'écran.
      GoRoute(
        name: 'playlist',
        path: '/playlist/:id',
        pageBuilder: (context, state) => _page(
          context,
          state,
          PlaylistDetailScreen(playlistId: state.pathParameters['id']!),
        ),
      ),
      // Fiche d'un artiste : haut niveau (hors coquille, T9) — poussée
      // depuis un nom d'artiste d'une tuile du kit ; le retour revient à la
      // branche d'origine (pop) ou tombe sur les playlists en deep link.
      GoRoute(
        name: 'artist',
        path: '/artist/:id',
        pageBuilder: (context, state) => _page(
          context,
          state,
          ArtistScreen(artistId: state.pathParameters['id']!),
        ),
      ),
      // Playlist publique trouvée par la recherche : sous `/search`, pour
      // que le rail garde l'onglet Recherche allumé.
      GoRoute(
        name: 'catalog-playlist',
        path: '/search/playlist/:id',
        pageBuilder: (context, state) => _page(
          context,
          state,
          CatalogPlaylistScreen(playlistId: state.pathParameters['id']!),
        ),
      ),
      StatefulShellRoute.indexedStack(
        // Le mini-lecteur vit dans la coquille : il suit l'utilisateur
        // d'une branche à l'autre (le provider lecteur n'est pas
        // autoDispose) et n'est jamais peint sans morceau.
        pageBuilder: (context, state, navigationShell) => _page(
          context,
          state,
          AppShell(shell: navigationShell, bottomSlot: const MiniPlayer()),
        ),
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
                    _page(context, state, const PlaylistsScreen()),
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
    ];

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
              _page(context, state, dragArea: true, const MusicAccent(child: PlayerScreen())),
        ),
        // Coquille de bureau (rail, « À l'écoute », lecteur) : elle entoure
        // les branches et les pages playlist et artiste, qui changent sans
        // qu'elle quitte l'écran.
        if (desktop)
          ShellRoute(
            pageBuilder: (context, state, child) => _page(
              context,
              state,
              LucidShell(location: state.uri.path, child: child),
            ),
            routes: pages,
          )
        else
          ...pages,
      ],
    );
  }

  static bool _isDesktop(BuildContext context) =>
      ProviderScope.containerOf(context).read(amDesktopModeProvider);

  static Page<void> _page(
    BuildContext context,
    GoRouterState state,
    Widget child, {
    bool dragArea = false,
  }) => amTopLevelPage(
    desktop: _isDesktop(context),
    reduceMotion: MediaQuery.disableAnimationsOf(context),
    pageKey: state.pageKey.value,
    dragArea: dragArea,
    child: child,
  );
}

/// Helper pour les pages de haut niveau en mode bureau : page-enter AnyMusic.
/// - !desktop : MaterialPage (Android inchangé)
/// - desktop && reduceMotion : CustomTransitionPage durée nulle
/// - desktop : fondu + léger zoom avant 280 ms ease-out-cubic, retour
///   200 ms ; la page quittée recule légèrement (jamais le slide Material).
@visibleForTesting
Page<void> amTopLevelPage({
  required bool desktop,
  required bool reduceMotion,
  required String pageKey,
  required Widget child,
  bool dragArea = false,
}) {
  if (!desktop) {
    return MaterialPage(key: ValueKey(pageKey), child: child);
  }
  // Fenêtre frameless : hors coquille, la bande de titre de la page (entre
  // le bouton retour et les actions) sert de poignée de déplacement.
  if (dragArea) {
    child = Stack(
      children: [
        Positioned.fill(child: child),
        const Positioned(
          top: 0,
          left: 72,
          right: 220,
          height: 52,
          child: WindowDragArea(child: SizedBox.expand()),
        ),
      ],
    );
  }
  if (reduceMotion) {
    return CustomTransitionPage<void>(
      key: ValueKey(pageKey),
      child: child,
      transitionDuration: Duration.zero,
      transitionsBuilder: (_, _, _, child) => child,
    );
  }
  return CustomTransitionPage<void>(
    key: ValueKey(pageKey),
    child: child,
    transitionDuration: const Duration(milliseconds: 280),
    transitionsBuilder: (_, animation, secondaryAnimation, child) {
      // Entrée : fondu + léger zoom avant (0,97 → 1) ; la page quittée
      // recule d'autant pendant que la suivante arrive (profondeur).
      final enter = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final behind = CurvedAnimation(
        parent: secondaryAnimation,
        curve: Curves.easeOutCubic,
      );
      final vanish = CurvedAnimation(
        parent: secondaryAnimation,
        curve: const Interval(0, 0.5, curve: Curves.easeOut),
      );
      return FadeTransition(
        opacity: enter,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(enter),
          // Les pages sont transparentes (fond commun à la racine) : la page
          // quittée s'efface, sinon les deux contenus se superposent.
          child: FadeTransition(
            opacity: Tween<double>(begin: 1, end: 0).animate(vanish),
            child: ScaleTransition(
              scale: Tween<double>(begin: 1, end: 0.98).animate(behind),
              child: child,
            ),
          ),
        ),
      );
    },
    reverseTransitionDuration: const Duration(milliseconds: 200),
  );
}
