/// Fondu audio (retour 2026-10-26) : fonctions pures d'interpolation
/// de volume, séparées de l'appel natif pour être testées sans Player.
library;

import 'dart:math' as math;

/// Génère les valeurs de volume d'un fondu linéaire de [from] vers [to]
/// en [steps] étapes. [from] et [to] sont bornés [0, 100].
///
/// Une seule étape = directement la cible (pas d'interpolation).
List<double> fadeVolumeFrames({
  required double from,
  required double to,
  required int steps,
}) {
  if (steps <= 1) return [to];
  return List.generate(steps, (i) => from + (to - from) * i / (steps - 1));
}

/// Pas suivant du fondu : indice [step] (0-based) → volume borné.
double fadeVolumeAt({
  required double from,
  required double to,
  required int steps,
  required int step,
}) {
  final t = steps <= 1 ? 1.0 : step / (steps - 1);
  return math.max(0.0, math.min(100.0, from + (to - from) * t));
}
