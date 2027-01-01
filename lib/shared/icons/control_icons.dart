/// Répertoire des icônes de contrôle en références **const** (spec retours
/// 2026-10-25, P1 ; migration MingCute + Solar 2026-11-12).
///
/// Le tree-shaker d'icônes de Flutter ne détecte que les `IconData` présents
/// dans le pool de constantes du kernel : un symbole utilisé **uniquement**
/// dans un ternaire de `build()` est retiré de la police shakee du build.
/// Constaté sur le build Windows du 25/10 : `sf_speaker_wave_2_fill`,
/// `sf_speaker_slash_fill` et `sf_repeat_1` rendaient un bouton vide (l'APK,
/// shake différemment, les gardait). Ici, chaque glyphe de contrôle vit en
/// `const` statique : les deux builds le conservent.
/// Vérification post-build : garde statique `app_icon_const_gating_test`
/// + contrôle visuel Windows final (spec décision 0).
library;

import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:solar_icons/solar_icons.dart';

/// Icônes de contrôle (transport et volume) du lecteur et du mini-lecteur.
///
/// Règle d'or : aucun `SFIcons.*` dans un ternaire de `build()` — toujours
/// passer par une constante de cette classe (la compilation du contrat de
/// test prouve le contexte const).
///
/// Familles (usage réel mesuré chez AnyMusic, F-01/F-03/E-07) :
/// - Solar Outline : transport (shuffle, repeat, repeatOne, previous, next)
/// - Solar Outline : volume (volumeOn, volumeOff)
/// - MingCute Fill : play/pause (poids visuel), dragHandle
/// - SF Symbols (conservés, D9) : windowMinimize, windowMaximize, windowRestore, windowClose
abstract final class ControlIcons {
  /// Mélange (bascule) — Solar Outline.
  static const shuffle = SolarIconsOutline.shuffle;

  /// Aléatoire intelligent et suggestions : étincelle — MingCute Fill.
  static const sparkle = MingCuteIcons.sparklesFill;

  /// Répétition : liste entière — Solar Outline.
  static const repeatAll = SolarIconsOutline.repeat;

  /// Répétition : morceau unique — Solar Outline.
  static const repeatOne = SolarIconsOutline.repeatOne;

  /// Volume : haut-parleur (étiquette muet) — Solar Outline.
  static const volumeOn = SolarIconsOutline.volumeLoud;

  /// Volume : haut-parleur barré (son coupé) — Solar Outline.
  static const volumeOff = SolarIconsOutline.volumeCross;

  /// Lecture — MingCute Fill.
  static const play = MingCuteIcons.playFill;

  /// Pause — MingCute Fill.
  static const pause = MingCuteIcons.pauseFill;

  /// Piste précédente — Solar Outline.
  static const previous = SolarIconsOutline.skipPrevious;

  /// Piste suivante — Solar Outline.
  static const next = SolarIconsOutline.skipNext;

  /// Poignée de déplacement d'un titre de playlist (glisser-déposer) — MingCute Line.
  static const dragHandle = MingCuteIcons.alignJustifyLine;

  /// Fenêtre : réduire dans la barre des tâches (D9 — conservés SF Symbols).
  static const windowMinimize = SFIcons.sf_minus;

  /// Fenêtre : agrandir (D9 — conservés SF Symbols).
  static const windowMaximize = SFIcons.sf_square;

  /// Fenêtre : restaurer la taille précédente (D9 — conservés SF Symbols).
  static const windowRestore = SFIcons.sf_arrow_down_right_and_arrow_up_left;

  /// Fenêtre : fermer (D9 — conservés SF Symbols).
  static const windowClose = SFIcons.sf_xmark;
}
