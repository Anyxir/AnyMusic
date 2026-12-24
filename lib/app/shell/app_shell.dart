import 'package:anymusic/app/shell/app_navigation.dart';
import 'package:anymusic/app/window/window_drag_area.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/app_page.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Coquille commune des cinq branches de navigation — refonte noir et or
/// 2026-12, reprise d'AnyAnime.
///
/// - Large (≥ [AppBreakpoints.rail]) : rail flottant en panneau de verre
///   ([AnymusicSideRail], logo en tête, pastille dorée sur l'onglet actif,
///   libellés à droite dès [AppBreakpoints.extendedRail]),
///   grand titre de la branche au-dessus du contenu, mini-lecteur en bas de
///   la zone de contenu.
/// - Étroit : grand titre, contenu, puis mini-lecteur et barre basse en
///   liquid glass ([AnymusicGlassTabBar], icônes seules).
///
/// La coquille ne peint aucun fond : le fond d'ambiance est posé à la racine
/// de l'app, derrière toutes les routes. Le grand titre sert aussi de
/// poignée de la fenêtre frameless sous Windows ([WindowDragArea]).
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.shell, this.bottomSlot});

  /// Contenu de la branche courante, piloté par le routeur.
  final StatefulNavigationShell shell;

  /// Emplacement réservé au mini-lecteur : passé par le routeur et survit aux
  /// changements de branche. `null` (montage isolé de la coquille) → rien.
  final Widget? bottomSlot;

  void _go(int index) {
    // Retap sur l'onglet actif : retour à sa racine.
    shell.goBranch(index, initialLocation: index == shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= AppBreakpoints.rail;
    final title = anymusicDestinations[shell.currentIndex].label;

    // Le contenu de branche est poussé au-dessus du clavier (`viewInsets`) :
    // c'est lui qui monte, pas une barre. Les marges système hautes sont
    // consommées par l'en-tête : les SafeArea des écrans n'insèrent rien.
    // Marges de page (AnyAnime) : les écrans portent déjà 16 px de marge
    // propre ; la coquille complète jusqu'à la gouttière de la largeur
    // courante, pour que le contenu s'aligne sur le grand titre.
    final gutter = AppSpacing.pageGutter(width) - AppSpacing.lg;
    final content = Padding(
      key: const Key('shell-content'),
      padding: EdgeInsets.only(
        left: gutter,
        right: gutter,
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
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

    final header = WindowDragArea(
      child: SafeArea(
        bottom: false,
        left: !useRail,
        // Le grand titre de branche remplace la barre d'application.
        child: PageHeader(key: const Key('shell-header'), title: title),
      ),
    );

    // Bureau : [LucidShell] porte déjà le rail, le panneau et le lecteur.
    if (LucidShellScope.isActive(context)) {
      return Material(
        type: MaterialType.transparency,
        child: AmBranchFade(
          index: shell.currentIndex,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: content),
            ],
          ),
        ),
      );
    }

    // Large : en-tête et contenu vivent dans un panneau « Lucid » flottant
    // (surface à 30 %, liseré 1 px, rayon 16, écart de 8 px) posé sur la
    // pochette floutée. Pas de flou ici : l'arrière-plan l'est déjà.
    final mainView = useRail
        ? Padding(
            padding: EdgeInsets.fromLTRB(
              AppGlass.panelGap,
              AppGlass.panelGap,
              AppGlass.panelGap,
              bottomSlot == null ? AppGlass.panelGap : 0,
            ),
            child: DecoratedBox(
              key: const Key('shell-main-panel'),
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: AppRadius.brLg,
                border: Border.all(color: AppGlass.rim),
              ),
              child: ClipRRect(
                borderRadius: AppRadius.brLg,
                child: ColoredBox(
                  color: AppGlass.mainBg,
                  // Changement d'onglet : fondu + glissement, sans remonter
                  // les branches (états conservés).
                  child: AmBranchFade(
                    index: shell.currentIndex,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        Expanded(child: content),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        : null;

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (mainView != null)
          Expanded(child: mainView)
        else ...[
          header,
          Expanded(
            child: AmBranchFade(index: shell.currentIndex, child: content),
          ),
        ],
        if (useRail && bottomSlot != null)
          const SizedBox(height: AppGlass.panelGap),
        if (bottomSlot != null)
          SafeArea(top: false, bottom: useRail, child: bottomSlot!),
        if (!useRail)
          SafeArea(
            top: false,
            child: AnymusicGlassTabBar(
              selectedIndex: shell.currentIndex,
              onSelect: _go,
            ),
          ),
      ],
    );

    return Material(
      type: MaterialType.transparency,
      child: useRail
          ? Row(
              // Pleine hauteur : sinon le rail est centré et le logo descend.
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AnymusicSideRail(
                  extended: width >= AppBreakpoints.extendedRail,
                  selectedIndex: shell.currentIndex,
                  onSelect: _go,
                ),
                Expanded(child: column),
              ],
            )
          : column,
    );
  }
}
