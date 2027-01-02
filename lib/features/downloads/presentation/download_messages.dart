/// Table de messages lisible de la feature téléchargements (Phase D, tâche 4).
///
/// Même discipline que `playerErrorMessage` (lecteur) et
/// `searchErrorMessage` (recherche) : chaque [Failure] typée a son message
/// en clair, et le repli n'en cache jamais le code. Aucun texte n'est
/// fabriqué hors de cette table.
library;

import 'package:anymusic/core/errors/failures.dart';

/// Message affichable pour un échec de téléchargement ou de gestion.
String downloadErrorMessage(Object error) => switch (error) {
  DownloadFailure(:final reason) => switch (reason) {
    DownloadFailureReason.storage => 'Espace de stockage insuffisant ou dossier inaccessible. Réessayez après avoir libéré de la place.',
    DownloadFailureReason.empty => 'Le fichier téléchargé est vide. Réessayez.',
    DownloadFailureReason.unknown => 'Le téléchargement a échoué. Réessayez.',
    DownloadFailureReason.cancelled => 'Téléchargement annulé.',
  },
  NoConnectionFailure() =>
    'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
  TimeoutFailure() => 'Le serveur ne répond pas. Réessayez dans un instant.',
  RateLimitedFailure() =>
    'Trop de requêtes. Patientez un instant avant de réessayer.',
  HttpFailure(:final status) =>
    'Erreur du serveur (HTTP $status). Réessayez plus tard.',
  StreamFailure(:final reason) => switch (reason) {
    StreamFailureReason.expired =>
      'Le lien de lecture a expiré. Réessayez pour en obtenir un nouveau.',
    StreamFailureReason.missing => 'Aucun flux lisible pour ce morceau.',
    StreamFailureReason.unsupportedCodec => 'Format audio non pris en charge.',
    StreamFailureReason.network =>
      'Panne réseau pendant le téléchargement. Réessayez.',
  },
  InvalidJsonFailure() => 'Réponse illisible du serveur. Réessayez plus tard.',
  IncompleteDataFailure() =>
    'Réponse incomplète du serveur. Réessayez plus tard.',
  NotFoundFailure() => 'Ce morceau est introuvable.',
  SearchCancelledFailure() => 'Opération annulée.',
  _ => 'Une erreur est survenue. Réessayez.',
};

/// Note de confidentialité du stockage (refonte 2026-10-20, tâche 8) :
/// affichée telle quelle sur l'écran de gestion et sur les Réglages — un
/// seul texte, jamais une reformulation divergente.
const String downloadPrivateStorageNote =
    'Les fichiers restent dans l’espace privé de l’application.';

/// Taille en octets → libellé lisible (`'0 o'`, `'4 ko'`, `'1,5 Mo'`) —
/// affichage seul, la valeur affichée reste celle mesurée sur le disque.
String formatDownloadBytes(int bytes) {
  if (bytes < 1024) return '$bytes o';
  if (bytes < 1024 * 1024) return '${_trimDecimal(bytes / 1024)} ko';
  if (bytes >= 1024 * 1024 * 1024) {
    return '${_trimDecimal(bytes / (1024 * 1024 * 1024))} Go';
  }
  return '${_trimDecimal(bytes / (1024 * 1024))} Mo';
}

/// Un décimal maximum, séparateur virgule (français), sans zéro inutile.
String _trimDecimal(double value) {
  final rounded = (value * 10).roundToDouble() / 10;
  final text = rounded.toStringAsFixed(1);
  return text.endsWith('0')
      ? text.substring(0, text.length - 2)
      : text.replaceAll('.', ',');
}
