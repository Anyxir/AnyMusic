/// Fondu audio (retour 2026-10-26) : fonctions pures d'interpolation
/// de volume, séparées de l'appel natif pour être testées sans Player.
///
/// La courbe est **quadratique** (t²) et non linéaire : l'oreille
/// perçoit le volume logarithmiquement, une variation linéaire de volume
/// perçue linéairement s'entend en saccades (grésillements). La courbe
/// t² compense la perception et donne un fondu auditivement fluide.
library;

import 'dart:math' as math;

/// Génère les valeurs de volume d'un fondu de [from] vers [to] en
/// [steps] étapes, sur une courbe quadratique t².
///
/// Une seule étape = directement la cible (pas d'interpolation).
List<double> fadeVolumeFrames({
  required double from,
  required double to,
  required int steps,
}) {
  if (steps <= 1) return [to];
  return List.generate(steps, (i) {
    final t = i / (steps - 1);
    // Courbe t² : lent au départ, rapide à la fin (fondu entrant).
    // Pour un fondu sortant (from > to), on inverse : t² ralentit la
    // décélération, ce qui est perceptuellement correct.
    final eased = from > to ? t * t : t * t;
    return from + (to - from) * eased;
  });
}

/// Pas suivant du fondu : indice [step] (0-based) → volume borné.
/// Même courbe quadratique que [fadeVolumeFrames].
double fadeVolumeAt({
  required double from,
  required double to,
  required int steps,
  required int step,
}) {
  final t = steps <= 1 ? 1.0 : math.min(1.0, step / (steps - 1));
  final eased = t * t;
  return math.max(0.0, math.min(100.0, from + (to - from) * eased));
}
