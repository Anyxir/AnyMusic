/// Pastille de contrôles de fenêtre AnyMusic montée **à la racine de l'app**
/// (superposition `Positioned` dans le Stack du builder de `MaterialApp`).
///
/// Les contrôles de fenêtre (réduire / agrandir ↔ restaurer / fermer) font
/// partie du **chrome de la fenêtre**, pas d'une page : les laisser dans la
/// coquille (`AmDesktopShell`) les faisait disparaître dès qu'une route
/// de haut niveau (`/playlist/:id`, `/player`, `/artist/:id`) démontait la
/// coquille — la fenêtre perdait alors sa barre (bug 2026-11-18).
///
/// Position : [amWindowPillTop] × [amWindowPillRight] — exactement la
/// position qu'avait la pastille encastrée dans le header (marge OS 4 px +
/// centrage vertical du header 50 px pour la pastille 46 px). Seule la
/// superposition change, jamais le rendu perçu sur les pages de branche.
///
/// Comme le reste du chrome AnyMusic, elle ne vit qu'en mode bureau
/// ([amDesktopModeProvider]) — ailleurs : rien n'est monté et la couture
/// `windowOpsProvider` (qui jette sans surcharge) n'est jamais lue.
library;

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/app/shell/desktop/am_window_header.dart';
import 'package:anymusic/app/window/window_fullscreen.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Contrôles de fenêtre flottants — voir la doc de la bibliothèque.
class AmFloatingWindowControls extends ConsumerWidget {
  const AmFloatingWindowControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Hors mode bureau : aucun chrome AnyMusic, et surtout AUCUNE lecture de
    // `windowOpsProvider` (le provider par défaut qui jette tient la porte).
    if (!ref.watch(amDesktopModeProvider)) {
      return const SizedBox.shrink();
    }
    final ops = ref.watch(windowOpsProvider);

    // Aucun fondu d'animation (retour 2026-11-18) : la fermeture et la
    // réduction sont des opérations natives Windows, jouées par le système.
    // Plein écran : aucun chrome (sortie par F11, Échap ou le bouton).
    return WindowFullscreenBuilder(
      ops: ops,
      builder: (context, fullscreen) =>
          fullscreen ? const SizedBox.shrink() : AmWindowControls(ops: ops),
    );
  }
}
