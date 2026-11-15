import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Mode bureau Liner : la coquille frameless (carte flottante, header 50 px
/// glissable, rail 58 px en verre) **remplace** le chrome Liquid Glass
/// existant sur les plateformes de bureau.
///
/// Choix fait AU MONTAGE, jamais à la lecture : la production surcharge ce
/// provider (bureau), le mobile garde la valeur par défaut (`false`) et les
/// tests activent le mode Liner explicitement quand ils l'éprouvent.
///
/// La décision porte sur la **plateforme** (bureau), pas sur la taille de la
/// fenêtre : la fenêtre bureau est toujours ≥ 1100 px de large (minimum
/// window Liner), donc le rail y est toujours l'affordance adaptée.
final linerDesktopModeProvider = Provider<bool>((ref) => false);
