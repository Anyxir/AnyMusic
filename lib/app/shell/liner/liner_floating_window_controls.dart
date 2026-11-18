/// Pastille de contrôles de fenêtre Liner montée **à la racine de l'app**
/// (superposition `Positioned` dans le Stack du builder de `MaterialApp`).
///
/// Les contrôles de fenêtre (réduire / agrandir ↔ restaurer / fermer) font
/// partie du **chrome de la fenêtre**, pas d'une page : les laisser dans la
/// coquille (`LinerDesktopShell`) les faisait disparaître dès qu'une route
/// de haut niveau (`/playlist/:id`, `/player`, `/artist/:id`) démontait la
/// coquille — la fenêtre perdait alors sa barre (bug 2026-11-18).
///
/// Position : [linerWindowPillTop] × [linerWindowPillRight] — exactement la
/// position qu'avait la pastille encastrée dans le header (marge OS 4 px +
/// centrage vertical du header 50 px pour la pastille 46 px). Seule la
/// superposition change, jamais le rendu perçu sur les pages de branche.
///
/// Comme le reste du chrome Liner, elle ne vit qu'en mode bureau
/// ([linerDesktopModeProvider]) — ailleurs : rien n'est monté et la couture
/// `windowOpsProvider` (qui jette sans surcharge) n'est jamais lue.
library;

import 'package:anymusic/app/shell/liner/liner_desktop_mode.dart';
import 'package:anymusic/app/shell/liner/liner_window_header.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Contrôles de fenêtre flottants — voir la doc de la bibliothèque.
class LinerFloatingWindowControls extends ConsumerWidget {
  const LinerFloatingWindowControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hors mode bureau : aucun chrome Liner, et surtout AUCUNE lecture de
    // `windowOpsProvider` (le provider par défaut qui jette tient la porte).
    if (!ref.watch(linerDesktopModeProvider)) {
      return const SizedBox.shrink();
    }
    final ops = ref.watch(windowOpsProvider);
    final tokens = context.linerTokens;
    // Fondu identique à la coquille : la pastille s'efface avant la
    // fermeture/réduction, au même rythme que la carte.
    final animating = ref.watch(windowAnimatingProvider);

    return AnimatedOpacity(
      opacity: animating ? 0 : 1,
      duration: tokens.durationBase,
      child: LinerWindowControls(ops: ops),
    );
  }
}
