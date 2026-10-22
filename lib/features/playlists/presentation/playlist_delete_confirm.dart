/// Confirmation de suppression d'une playlist (tâche 7, refonte Liquid
/// Glass 2026-10-20, spec §4) : les dialogues de confirmation sorte en
/// [GlassDialog.show] du package — jamais un `AlertDialog` nu.
///
/// Les actions du package (`GlassDialogAction`) restent les seules cibles ;
/// la suppression est libellée **destructive** (rouge du package, distinct
/// de l'or, texte + rôle). La question nomme la playlist exactement : jamais
/// de confirmation générique.
library;

import 'package:anymusic/shared/widgets/glass_quality_resolver.dart';
import 'package:flutter/widgets.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Demande la confirmation de suppression de la playlist [name].
///
/// Renvoie `true` seulement si l'action « Supprimer » est validée — la
/// barrière, « Annuler » ou le retour system renvoient `false`.
Future<bool> confirmPlaylistDeletion(
  BuildContext context, {
  required String name,
}) async {
  final confirmed = await GlassDialog.show<bool>(
    context: context,
    // Qualité résolue depuis le thème de verre courant (le défaut du
    // package est `standard` figé au niveau widget — aurait forcé le
    // shader même dans le harnais de test en `minimal`, voir
    // [anymusicGlassQualityOf]).
    quality: anymusicGlassQualityOf(context),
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
