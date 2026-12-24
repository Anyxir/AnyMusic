/// Contrat de lecture du catalogue distant (spec §5.1).
///
/// **6 opérations de lecture uniquement** : toute mutation distante est
/// interdite ici (spec C1) — vérifié par test. Les implémentations réseau
/// sont portées par Plan 2.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';

/// Accès en lecture au catalogue musical distant.
abstract interface class MusicCatalogRepository {
  /// Recherche des morceaux par [query], page [page] (0-based).
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0});

  /// Détail du morceau [id], flux non résolu.
  Future<Result<Song, Failure>> song(String id);

  /// Morceaux similaires au morceau [id], au plus [limit].
  Future<Result<List<Song>, Failure>> suggestions(String id, {int limit = 10});

  /// Fiche de l'artiste [id] avec ses morceaux vedettes.
  Future<Result<ArtistDetail, Failure>> artist(String id);

  /// Morceaux de l'artiste [id], page [page] (0-based).
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0});

  /// Fiche de l'album [id] avec sa liste de morceaux.
  Future<Result<AlbumDetail, Failure>> album(String id);
}

/// Catalogue qui sait aussi chercher des artistes et des playlists (lecture
/// seule, comme le reste).
abstract interface class CatalogDiscovery implements MusicCatalogRepository {
  /// Artistes dont le nom correspond à [query].
  Future<Result<List<ArtistSummary>, Failure>> searchArtists(String query);

  /// Playlists publiques qui correspondent à [query].
  Future<Result<List<PlaylistSummary>, Failure>> searchPlaylists(String query);

  /// Playlist publique [id] avec ses morceaux.
  Future<Result<Playlist, Failure>> playlist(String id);
}
