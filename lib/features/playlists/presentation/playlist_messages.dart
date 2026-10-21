/// Table de messages lisible de la feature playlists (Phase D, tâche 5).
///
/// Même discipline que `download_messages` (téléchargements),
/// `playerErrorMessage` (lecteur) et `searchErrorMessage` (recherche) :
/// chaque [Failure] typée a son message en clair, et le repli n'en cache
/// jamais le code. Aucun texte n'est fabriqué hors de cette table.
library;

import 'package:anymusic/core/errors/failures.dart';

/// Message affichable pour un échec de playlist (CRUD, entrées, lecture).
String playlistErrorMessage(Object error) => switch (error) {
  PlaylistFailure(:final reason) => switch (reason) {
    PlaylistFailureReason.invalidName =>
      'Le nom doit contenir entre 1 et 100 caractères.',
    PlaylistFailureReason.invalidIndex =>
      'Cette position n\'existe pas dans la playlist.',
    PlaylistFailureReason.storage =>
      'Écriture impossible sur le disque local. Réessayez.',
    PlaylistFailureReason.likedSongsCreationFailed =>
      'Impossible de créer la playlist "Liked Songs". Réessayez.',
    PlaylistFailureReason.unknown => 'Une erreur est survenue. Réessayez.',
  },
  NotFoundFailure() => 'Cette playlist n\'existe plus.',
  NoConnectionFailure() =>
    'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
  TimeoutFailure() => 'Le serveur ne répond pas. Réessayez dans un instant.',
  RateLimitedFailure() => 'Trop de requêtes. Patientez avant de réessayer.',
  HttpFailure(:final status) => 'Erreur du serveur (HTTP $status).',
  StreamFailure(:final reason) => switch (reason) {
    StreamFailureReason.expired => 'Le lien de lecture a expiré.',
    StreamFailureReason.missing => 'Aucun flux lisible pour ce morceau.',
    StreamFailureReason.unsupportedCodec => 'Format audio non pris en charge.',
    StreamFailureReason.network => 'Panne réseau pendant la lecture.',
  },
  InvalidJsonFailure() => 'Réponse illisible. Réessayez plus tard.',
  IncompleteDataFailure() => 'Réponse incomplète. Réessayez plus tard.',
  DownloadFailure(:final reason) => switch (reason) {
    DownloadFailureReason.storage =>
      'Écriture impossible sur le disque local. Réessayez.',
    DownloadFailureReason.empty => 'Fichier local vide. Réessayez.',
    DownloadFailureReason.unknown => 'Une erreur est survenue. Réessayez.',
    DownloadFailureReason.cancelled => 'Téléchargement annulé.',
  },
  SearchCancelledFailure() => 'Opération annulée.',
  _ => 'Une erreur est survenue. Réessayez.',
};
