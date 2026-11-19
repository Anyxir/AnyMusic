/// Confirmation de suppression d'une playlist (tâche 7, refonte Liquid
/// Glass 2026-10-20, spec §4 ; refonte Liner E-18) : les dialogues de
/// confirmation sortent en [showLinerDialog] — route Liner (backdrop voilé,
/// entrée 200 ms, Échap, drag-guard 6 px) autour du panneau `GlassDialog`
/// du package — jamais un `AlertDialog` nu.
///
/// Les actions du package (`GlassDialogAction`) restent les seules cibles ;
/// la suppression est libellée **destructive** (variante `glassAction`,
/// accent du token, distincte du fond, texte + rôle). La question nomme la
/// playlist exactement : jamais de confirmation générique.
library;

import 'package:anymusic/core/dialog/liner_dialog.dart';
import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Demande la confirmation de suppression de la playlist [name].
///
/// Renvoie `true` seulement si l'action « Supprimer » est validée — le
/// backdrop, « Annuler », Échap ou le retour system renvoient `false`.
Future<bool> confirmPlaylistDeletion(
  BuildContext context, {
  required String name,
}) async {
  final confirmed = await showLinerDialog<bool>(
    context: context,
    title: 'Supprimer la playlist ?',
    message:
        '« $name » et ses morceaux enregistrés seront supprimés. '
        'Cette action est définitive.',
    actions: [
      GlassDialogAction(
        label: 'Annuler',
        onPressed: () => Navigator.of(context).pop(false),
      ),
      GlassDialogAction(
        label: 'Supprimer',
        isDestructive: true,
        onPressed: () => Navigator.of(context).pop(true),
      ),
    ],
  );
  return confirmed ?? false;
}
