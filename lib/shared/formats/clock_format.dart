/// Format horloge partagé de l'application (Phase D, tâche 6 — polish).
///
/// Une seule écriture du format `m:ss` pour tous les écrans qui affichent une
/// position ou une durée (recherche, lecteur complet, mini-lecteur) : mêmes
/// termes pour mêmes concepts, et aucune troisième copie du motif quand un
/// écran a besoin d'annoncer une durée à la sémantique.
///
/// Affichage seul : la valeur affichée est toujours celle du domaine, jamais
/// recalculée ni arrondie ici.
library;

/// Durée `286 s` → `'4:46'` (affichage seul, aucune logique métier).
String formatClockDuration(Duration duration) {
  final totalSeconds = duration.inSeconds;
  final minutes = totalSeconds ~/ 60;
  final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}
