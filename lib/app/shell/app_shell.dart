import 'package:anymusic/app/liner_background_source.dart';
import 'package:anymusic/app/shell/app_navigation.dart';
import 'package:anymusic/app/shell/liner/liner_desktop_mode.dart';
import 'package:anymusic/app/shell/liner/liner_desktop_shell.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/liner_page_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ConsumerWidget, WidgetRef;
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Coquille commune des cinq branches de navigation, tout en Liquid Glass
/// (refonte 2026-10-20, spec §3) :
///
/// - le **chrome** est porté ici et nulle part ailleurs : [GlassScaffold]
///   (fond unique + barres) avec [GlassAppBar] (logo AnyMusic + titre de la
///   branche) — les écrans de branche rendent un contenu nu, sans `Scaffold`
///   ni `AppBar` ;
/// - l'affordance de navigation est une **contrainte de largeur**, jamais une
///   plateforme : une barre basse en verre sous 600 px (fenêtre compacte),
///   un rail vertical en verre au-delà — frontière Material 3, lue par
///   `MediaQuery.sizeOf` (jamais `MediaQuery.of`, jamais `Platform.is*`) ;
/// - le mini-lecteur ([bottomSlot], passé par le routeur) au-dessus de la
///   barre basse (compact) ou en bas de la zone de contenu (rail).
///
/// Les destinations (rail et barre) sont non réfractives à l'intérieur —
/// pas de verre dans verre (spec §4) ; libellés complets dans le rail,
/// **onglets icônes seules** en compact (le titre de branche ci-dessus en
/// tient lieu, sémantique conservée) et clés `nav-*` posés dans
/// [AnymusicGlassRail]/[AnymusicGlassTabBar].
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell, this.bottomSlot});

  /// Contenu de la branche courante, piloté par le routeur.
  final StatefulNavigationShell shell;

  /// Emplacement réservé au mini-lecteur : passé par le routeur ([MiniPlayer])
  /// et survit aux changements de branche. `null` (montage isolé de la
  /// coquille) → rien n'est peint — aucun faux contrôle.
  final Widget? bottomSlot;

  /// Frontière Material 3 entre fenêtre compacte (< 600 px) et medium
  /// (≥ 600 px) : au-delà, la largeur disponible permet un rail latéral.
  static const double _railBreakpoint = 600;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Bureau : le chrome Liner (carte flottante, header 50 px, rail 58 px)
    // remplace la coquille en verre. Le choix est fait AU MONTAGE (plateforme),
    // jamais sur la taille de la fenêtre.
    if (ref.watch(linerDesktopModeProvider)) {
      return LinerDesktopShell(shell: shell, bottomSlot: bottomSlot);
    }

    // Contrainte, pas plateforme : la largeur disponible (fenêtre pour la
    // coquille, qui occupe tout l'écran) décide de l'affordance.
    final useRail = MediaQuery.sizeOf(context).width >= _railBreakpoint;

    // Présence d'un morceau : la seule raison de réserver (ou non) la
    // hauteur du mini-lecteur dans la barre basse. On regarde l'état complet
    // (NotifierProvider n'a pas de select direct) : la coquille ne
    // se reconstruit que quand un morceau apparaît/disparaît — chaque
    // position de lecture ne la touche pas (spec §10).
    final hasSong = ref.watch(playerControllerProvider).song != null;

    // Le contenu de branche : la zone de contenu est poussée au-dessus du
    // clavier (`viewInsets`) — c'est elle qui monte, pas une barre. Le
    // clavier est absorbé ici ([removeViewInsets]). Les marges système
    // (haut) sont retirées du contenu : le scaffold positionne le corps
    // sous la barre titre et la barre basse — les SafeArea des écrans ne
    // voient rien à insérer (jamais le double inset).
    final content = Padding(
      key: const Key('shell-content'),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: shell,
        ),
      ),
    );

    return GlassScaffold(
      background: LinerPageBackground(
        coverUrl: ref.watch(
          linerRouteCoverUrlProvider(
            GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration.uri
                    .toString() ??
                '',
          ),
        ),
      ),
      appBar: GlassAppBar(
        leading: AppLogo(size: AppLogo.sizeInline),
        // La barre titre est un simple conteneur (transparence) : le verre
        // appartient à ses boutons éventuels, pas à sa surface (doc du
        // package) — aucun contrôle interactif n'en fait partie ici.
        title: Text(anymusicDestinations[shell.currentIndex].label),
      ),
      // Le clavier est absorbé par le padding de [content] : pas de resize
      // implicite du scaffold (aucun double décalage).
      resizeToAvoidBottomInset: false,
      body: useRail
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AnymusicGlassRail(
                  selectedIndex: shell.currentIndex,
                  onSelect: shell.goBranch,
                ),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: content),
                      // Rail : pas de barre basse ; le mini-lecteur vit en
                      // bas de la zone de contenu (spec §3).
                      if (bottomSlot != null)
                        SafeArea(top: false, child: bottomSlot!),
                    ],
                  ),
                ),
              ],
            )
          : content,
      // Barre basse (compact uniquement) = mini-lecteur + barre des
      // destinations. `extendBody: false` : le corps se termine au-dessus de
      // la barre — les listes ne passent jamais sous les commandes.
      bottomBar: useRail
          ? null
          : _NarrowBottomBar(
              miniPlayer: bottomSlot,
              // Hauteur annoncée = hauteur rendue, à la largeur de fenêtre
              // exacte (le mini-lecteur lit la même contrainte dans son
              // `LayoutBuilder` — test de mesure `mini_player_test.dart`).
              // Fenêtre compacte (< 600 px) : toujours sous le seuil 640,
              // donc layout 3 lignes.
              miniPlayerHeight: hasSong
                  ? MiniPlayer.barHeight(
                      context.linerTokens,
                      MediaQuery.sizeOf(context).width,
                    )
                  : 0,
              selectedIndex: shell.currentIndex,
              onSelect: shell.goBranch,
            ),
      extendBody: false,
    );
  }
}

/// Barre basse compacte : mini-lecteur (au-dessus) + barre en verre des
/// destinations. Implémente [PreferredSizeWidget] pour que [GlassScaffold]
/// connaisse sa hauteur exacte — la hauteur est annoncée avec le mini-
/// lecteur ([MiniPlayer.barHeight], vérifiée au rendu par un test de mesure).
class _NarrowBottomBar extends StatelessWidget implements PreferredSizeWidget {
  const _NarrowBottomBar({
    required this.miniPlayer,
    required this.miniPlayerHeight,
    required this.selectedIndex,
    required this.onSelect,
  });

  /// Mini-lecteur (`null` ou sans morceau → hauteur 0, aucune place).
  final Widget? miniPlayer;

  /// Hauteur du mini-lecteur quand un morceau est chargé (0 sinon).
  final double miniPlayerHeight;

  /// Branche courante (index).
  final int selectedIndex;

  /// Sélection d'un onglet.
  final void Function(int index) onSelect;

  @override
  Size get preferredSize =>
      Size.fromHeight(miniPlayerHeight + anymusicTabBarHeight);

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (miniPlayer != null && miniPlayerHeight > 0) miniPlayer!,
        AnymusicGlassTabBar(selectedIndex: selectedIndex, onSelect: onSelect),
      ],
    );
  }
}
