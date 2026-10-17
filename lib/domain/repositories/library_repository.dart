/// Contrat de la bibliothèque locale (favoris, playlists, historique).
///
/// Aucune opération réseau ici : cette couche ne touche que le stockage
/// local. Les flux émettent l'état courant à chaque changement, pour que
/// l'UI réagisse sans polling.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';

/// Accès en lecture/écriture **locale** à la bibliothèque utilisateur.
abstract interface class LibraryRepository {
  /// Émet la liste courante des favoris, puis à chaque changement.
  Stream<List<Song>> watchFavorites();

  /// Ajoute ou retire [song] des favoris ; renvoie le nouvel état
  /// (`true` si [song] est désormais un favori).
  Future<Result<bool, Failure>> toggleFavorite(Song song);

  /// Émet la liste courante des playlists, puis à chaque changement.
  Stream<List<Playlist>> watchPlaylists();

  /// Historique d'écoute, du plus récent au plus ancien.
  Future<Result<List<Song>, Failure>> history();
}
