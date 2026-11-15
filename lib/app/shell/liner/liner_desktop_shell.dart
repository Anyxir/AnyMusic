/// Coquille bureau Liner (rapport §4 « Layout shell », E-07..E-11).
///
/// Remplace la coquille Liquid Glass sur les plateformes de bureau :
///
/// ```text
/// carte flottante (rayon 12, fond canvas)
/// ├─ header 50 px  (glisser + contrôles de fenêtre)
/// └─ rail 58 px │ contenu de branche (+ mini-lecteur)
/// ```
///
/// La carte flotte avec 4 px de marge OS (le fond de la fenêtre est
/// transparent) ; l'intérieur est margé de 6 px avec 6 px d'écart entre le
/// rail et le contenu (rapport §4).
library;

import 'package:anymusic/app/shell/app_navigation.dart';
import 'package:anymusic/app/shell/liner/liner_metrics.dart';
import 'package:anymusic/app/shell/liner/liner_rail.dart';
import 'package:anymusic/app/shell/liner/liner_window_header.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/backdrop/liner_backdrop.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Coquille bureau Liner : header glissable, rail en verre, contenu de
/// branche.
class LinerDesktopShell extends ConsumerWidget {
  const LinerDesktopShell({super.key, required this.shell, this.bottomSlot});

  /// Contenu de la branche courante, piloté par le routeur.
  final StatefulNavigationShell shell;

  /// Emplacement réservé au mini-lecteur (survit aux changements de
  /// branche) ; `null` → rien n'est peint.
  final Widget? bottomSlot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.linerTokens;
    // Fondu de fermeture/réduction (mécanique Windows existante) : la
    // fenêtre s'efface avant l'opération native.
    final animating = ref.watch(windowAnimatingProvider);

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

    // Marge basse accrue pour laisser de la place aux FABs des branches
    // (playlists import/créer) et éviter le rognage par le ClipRRect (rayon 12).
    const double linerContentBottomPadding = 100;

    return ColoredBox(
      color: const Color(0x00000000),
      child: Padding(
        padding: const EdgeInsets.all(linerWindowMargin),
        child: AnimatedOpacity(
          opacity: animating ? 0 : 1,
          duration: tokens.durationBase,
          child: DecoratedBox(
            key: const Key('liner-shell-card'),
            decoration: BoxDecoration(
              // La carte est **plus claire** que le fond de la fenêtre
              // (opaque) : son rayon 12 se lit sans transparence système.
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(linerShellRadius),
              border: Border.all(color: tokens.borderPrimary),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(linerShellRadius),
              child: Column(
                children: [
                  LinerWindowHeader(
                    title: anymusicDestinations[shell.currentIndex].label,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        linerShellPadding,
                        0,
                        linerShellPadding,
                        linerContentBottomPadding,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LinerRail(
                            selectedIndex: shell.currentIndex,
                            onSelect: shell.goBranch,
                          ),
                          const SizedBox(width: linerShellGap),
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  // Fond Liner : pochette du morceau courant
                                  // floutée (56) et voilée (22 %) sous le
                                  // contenu de la branche (rapport §7.1).
                                  child: LinerBackdrop(
                                    coverUrl: ref
                                        .watch(playerControllerProvider)
                                        .song
                                        ?.coverUrl,
                                    child: content,
                                  ),
                                ),
                                ?bottomSlot,
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
