/// Table de messages lisible de la Bibliothèque (refonte 2026-10-20, tâche 8).
///
/// La Bibliothèque ne publie aucun échec qui lui soit propre : elle **dérive**
/// celui de ses sources (téléchargements d'abord — gestion du disque — puis
/// playlists). Chaque échec est donc traduit par la table de la feature
/// source, jamais un texte fabriqué de ce côté ; le repli ne cache jamais un
/// échec inconnu. Aucun texte n'est fabriqué hors des tables.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';

/// Message affichable pour un échec dérivé de la Bibliothèque.
String libraryErrorMessage(Object error) => switch (error) {
  DownloadFailure() => downloadErrorMessage(error),
  PlaylistFailure() => playlistErrorMessage(error),
  _ => 'Une erreur est survenue. Réessayez.',
};
