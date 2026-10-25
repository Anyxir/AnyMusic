/// Répertoire des icônes de contrôle en références **const** (spec retours
/// 2026-10-25, P1).
///
/// Le tree-shaker d'icônes de Flutter ne détecte que les `IconData` présents
/// dans le pool de constantes du kernel : un symbole utilisé **uniquement**
/// dans un ternaire de `build()` est retiré de la police shakee du build.
/// Constaté sur le build Windows du 25/10 : `sf_speaker_wave_2_fill`,
/// `sf_speaker_slash_fill` et `sf_repeat_1` rendaient un bouton vide (l'APK,
/// shake différemment, les gardait). Ici, chaque glyphe de contrôle vit en
/// `const` statique : les deux builds le conservent. Vérification post-build
/// par script fontTools (diff des références contre la police livrée).
library;

import 'package:flutter_sficon/flutter_sficon.dart';

/// Icônes de contrôle (transport et volume) du lecteur et du mini-lecteur.
///
/// Règle d'or : aucun `SFIcons.*` dans un ternaire de `build()` — toujours
/// passer par une constante de cette classe (la compilation du contrat de
/// test prouve le contexte const).
abstract final class ControlIcons {
  /// Mélange (bascule).
  static const shuffle = SFIcons.sf_shuffle;

  /// Répétition : liste entière.
  static const repeatAll = SFIcons.sf_repeat;

  /// Répétition : morceau unique.
  static const repeatOne = SFIcons.sf_repeat_1;

  /// Volume : haut-parleur (étiquette muet).
  static const volumeOn = SFIcons.sf_speaker_wave_2_fill;

  /// Volume : haut-parleur barré (son coupé).
  static const volumeOff = SFIcons.sf_speaker_slash_fill;

  /// Lecture.
  static const play = SFIcons.sf_play_fill;

  /// Pause.
  static const pause = SFIcons.sf_pause_fill;

  /// Piste précédente.
  static const previous = SFIcons.sf_backward_fill;

  /// Piste suivante.
  static const next = SFIcons.sf_forward_fill;

  /// Poignée de déplacement d'un titre de playlist (glisser-déposer).
  static const dragHandle = SFIcons.sf_line_3_horizontal_decrease;

  /// Fenêtre : réduire dans la barre des tâches.
  static const windowMinimize = SFIcons.sf_minus;

  /// Fenêtre : agrandir.
  static const windowMaximize = SFIcons.sf_square;

  /// Fenêtre : restaurer la taille précédente.
  static const windowRestore = SFIcons.sf_arrow_down_right_and_arrow_up_left;

  /// Fenêtre : fermer.
  static const windowClose = SFIcons.sf_xmark;
}
