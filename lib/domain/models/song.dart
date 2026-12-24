/// Modèles de domaine purs : ni Flutter, ni http, ni Drift.
///
/// [Song] est le transporteur central de l'application : les catalogues en
/// produisent, la lecture en consomme, la bibliothèque en persiste. Le flux
/// résolu y est rattaché séparément ([resolvedStream]) pour que la donnée
/// venue du réseau et la donnée locale restent distinctes.
library;

/// Flux média réellement lisible, résultant de la résolution d'une [Song].
///
/// [container] est attendu `"mp4"` (audit §4) : les autres valeurs sont
/// refusées en couche d'implémentation, pas ici.
class MediaStream {
  /// Un flux résolu, prêt à être monté sur un lecteur.
  const MediaStream({
    required this.url,
    required this.qualityLabel,
    required this.bitrateKbps,
    required this.container,
  });

  /// URL directe du flux, déjà signée le cas échéant.
  final String url;

  /// Libellé de qualité tel qu'affiché (ex. `'320kbps'`).
  final String qualityLabel;

  /// Débit en kbps si connu, `null` sinon.
  final int? bitrateKbps;

  /// Conteneur du flux, attendu `"mp4"`.
  final String container;

  @override
  bool operator ==(Object other) =>
      other is MediaStream &&
      runtimeType == other.runtimeType &&
      other.url == url &&
      other.qualityLabel == qualityLabel &&
      other.bitrateKbps == bitrateKbps &&
      other.container == container;

  @override
  int get hashCode => Object.hash(url, qualityLabel, bitrateKbps, container);
}

/// Morceau : la donnée de base partagée par toutes les features.
///
/// Constructeur `const` et égalité de valeur sur **tous** les champs, y
/// compris [resolvedStream]. [hasPlayableStream] n'est `true` que si un flux
/// a été résolu et rattaché — un morceau de catalogue brut n'est pas
/// lisible en l'état.
class Song {
  /// Un morceau identifié par son [id] source.
  const Song({
    required this.id,
    required this.title,
    required this.artists,
    this.albumName,
    this.durationSeconds,
    this.coverUrl,
    this.year,
    this.artistIds = const [],
    this.resolvedStream,
  });

  /// Identifiant stable côté source.
  final String id;

  /// Titre affiché.
  final String title;

  /// Artistes crédités, dans l'ordre d'affichage.
  final List<String> artists;

  /// Album d'appartenance, si connu.
  final String? albumName;

  /// Durée en secondes, si connue.
  final int? durationSeconds;

  /// URL de la pochette, si connue.
  final String? coverUrl;

  /// Année de sortie, si fournie par la source.
  final String? year;

  /// Identifiants source des artistes crédités, **alignés par index** sur
  /// [artists] (extras de `artists.primary[].id`). Un artiste sans
  /// identifiant occupe un emplacement vide (`''`) — jamais un id inventé ;
  /// liste vide quand la source ne les fournit pas (variantes en chaîne).
  final List<String> artistIds;

  /// Flux résolu et rattaché ; `null` tant que la résolution n'a pas eu lieu.
  final MediaStream? resolvedStream;

  /// `true` uniquement si un flux a été résolu et rattaché.
  bool get hasPlayableStream => resolvedStream != null;

  /// Identifiant source de l'artiste d'index [index], ou `null` s'il n'y a
  /// pas d'identifiant exploitable : hors bornes, au-delà de la liste, ou
  /// emplacement vide (`''`). Le consommateur (lien artiste cliquable) n'a
  /// jamais à traiter une chaîne vide, donc jamais à inventer un lien.
  String? artistIdAt(int index) {
    if (index < 0 || index >= artistIds.length) return null;
    final id = artistIds[index];
    return id.isEmpty ? null : id;
  }

  @override
  bool operator ==(Object other) =>
      other is Song &&
      runtimeType == other.runtimeType &&
      other.id == id &&
      other.title == title &&
      _listEquals(other.artists, artists) &&
      other.albumName == albumName &&
      other.durationSeconds == durationSeconds &&
      other.coverUrl == coverUrl &&
      other.year == year &&
      _listEquals(other.artistIds, artistIds) &&
      other.resolvedStream == resolvedStream;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    Object.hashAll(artists),
    albumName,
    durationSeconds,
    coverUrl,
    year,
    Object.hashAll(artistIds),
    resolvedStream,
  );
}

/// Page de résultats de recherche.
class SearchPage {
  /// Une page de [songs] numérotée [page] sur [total] résultats.
  const SearchPage({
    required this.songs,
    required this.total,
    required this.page,
  });

  /// Morceaux de cette page.
  final List<Song> songs;

  /// Nombre total de résultats disponibles.
  final int total;

  /// Index de cette page (0-based).
  final int page;

  @override
  bool operator ==(Object other) =>
      other is SearchPage &&
      runtimeType == other.runtimeType &&
      _listEquals(other.songs, songs) &&
      other.total == total &&
      other.page == page;

  @override
  int get hashCode => Object.hash(Object.hashAll(songs), total, page);
}

/// Artiste trouvé par une recherche.
class ArtistSummary {
  const ArtistSummary({required this.id, required this.name, this.imageUrl});

  final String id;
  final String name;
  final String? imageUrl;

  @override
  bool operator ==(Object other) =>
      other is ArtistSummary &&
      other.id == id &&
      other.name == name &&
      other.imageUrl == imageUrl;

  @override
  int get hashCode => Object.hash(id, name, imageUrl);
}

/// Playlist du catalogue trouvée par une recherche, sans ses morceaux.
class PlaylistSummary {
  const PlaylistSummary({required this.id, required this.name, this.coverUrl});

  final String id;
  final String name;
  final String? coverUrl;

  @override
  bool operator ==(Object other) =>
      other is PlaylistSummary &&
      other.id == id &&
      other.name == name &&
      other.coverUrl == coverUrl;

  @override
  int get hashCode => Object.hash(id, name, coverUrl);
}

/// Fiche artiste avec ses morceaux les plus écoutés.
class ArtistDetail {
  /// La fiche de l'artiste [id].
  const ArtistDetail({
    required this.id,
    required this.name,
    this.bio,
    this.imageUrl,
    this.topSongs = const [],
  });

  /// Identifiant source de l'artiste.
  final String id;

  /// Nom affiché.
  final String name;

  /// Biographie courte, si fournie par la source.
  final String? bio;

  /// URL de la photo, si connue.
  final String? imageUrl;

  /// Morceaux vedettes de l'artiste.
  final List<Song> topSongs;

  @override
  bool operator ==(Object other) =>
      other is ArtistDetail &&
      runtimeType == other.runtimeType &&
      other.id == id &&
      other.name == name &&
      other.bio == bio &&
      other.imageUrl == imageUrl &&
      _listEquals(other.topSongs, topSongs);

  @override
  int get hashCode =>
      Object.hash(id, name, bio, imageUrl, Object.hashAll(topSongs));
}

/// Fiche album avec sa liste de morceaux dans l'ordre de l'album.
class AlbumDetail {
  /// La fiche de l'album [id].
  const AlbumDetail({
    required this.id,
    required this.title,
    this.artistName,
    this.coverUrl,
    this.songs = const [],
  });

  /// Identifiant source de l'album.
  final String id;

  /// Titre de l'album.
  final String title;

  /// Nom de l'artiste principal, si connu.
  final String? artistName;

  /// URL de la pochette, si connue.
  final String? coverUrl;

  /// Morceaux de l'album, dans l'ordre.
  final List<Song> songs;

  @override
  bool operator ==(Object other) =>
      other is AlbumDetail &&
      runtimeType == other.runtimeType &&
      other.id == id &&
      other.title == title &&
      other.artistName == artistName &&
      other.coverUrl == coverUrl &&
      _listEquals(other.songs, songs);

  @override
  int get hashCode =>
      Object.hash(id, title, artistName, coverUrl, Object.hashAll(songs));
}

/// Playlist locale : liste ordonnée de [songs] identifiée par [id].
///
/// La persistance exacte est portée par Plan 2 ; le domaine n'expose ici
/// que ce dont les features ont besoin.
class Playlist {
  /// Une playlist de [songs], identifiée par [id].
  const Playlist({
    required this.id,
    required this.name,
    this.coverUrl,
    this.songs = const [],
    this.isLikedSongs = false,
    this.updatedAt = 0,
    this.updatedBy = '',
  });

  /// Identifiant stable de la playlist.
  final String id;

  /// Nom choisi par l'utilisateur.
  final String name;

  /// URL d'une éventuelle pochette.
  final String? coverUrl;

  /// Morceaux de la playlist, dans l'ordre.
  final List<Song> songs;

  /// `true` si c'est la playlist spéciale "Liked Songs" (cœur) — unique,
  /// non supprimable, non renommable. Gérée par l'application.
  final bool isLikedSongs;

  /// Horodatage Unix ms de la **dernière modification de contenu** (ajout ou
  /// retrait de morceau, création) — l'arbitre « le plus récent gagne » de
  /// la synchro v2 (spec §2). Ne bouge **jamais** sur un renommage ni un
  /// réordonnancement. `0` = jamais bumpé (ligne léguée avant le v4).
  final int updatedAt;

  /// Identifiant de l'appareil (`deviceId`) à l'origine du dernier bump de
  /// contenu ; `''` = appareil local (le dépôt n'a pas d'identité réseau).
  /// Départage à [updatedAt] égal (spec §2).
  final String updatedBy;

  @override
  bool operator ==(Object other) =>
      other is Playlist &&
      runtimeType == other.runtimeType &&
      other.id == id &&
      other.name == name &&
      other.coverUrl == coverUrl &&
      _listEquals(other.songs, songs) &&
      other.isLikedSongs == isLikedSongs &&
      other.updatedAt == updatedAt &&
      other.updatedBy == updatedBy;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    coverUrl,
    Object.hashAll(songs),
    isLikedSongs,
    updatedAt,
    updatedBy,
  );
}

/// Tombe de suppression d'une playlist (synchro v2).
///
/// Identité = **nom** (les ids locaux sont des auto-incrémentements propres à
/// chaque base) ; c'est cette valeur qui voyage sur le fil et qui est
/// persistée dans `playlist_tombstones`. `deletedAt` est un horodatage Unix
/// ms, `deletedBy` le `deviceId` de l'appareil supprimeur (`''` = local).
///
/// Règle d'arbitrage (portée par le moteur, pas ici) : une tombe n'emporte
/// que si `deletedAt > playlist.updatedAt` **et** le contenu local est
/// inchangé depuis la baseline — sinon le contenu survit (spec §7.4).
class PlaylistTombstone {
  /// Une suppression de [name] survenue à [deletedAt] par [deletedBy].
  const PlaylistTombstone({
    required this.name,
    required this.deletedAt,
    required this.deletedBy,
  });

  /// Nom normalisé de la playlist supprimée.
  final String name;

  /// Horodatage Unix ms de la suppression.
  final int deletedAt;

  /// Appareil (`deviceId`) supprimeur ; `''` = appareil local.
  final String deletedBy;

  @override
  bool operator ==(Object other) =>
      other is PlaylistTombstone &&
      runtimeType == other.runtimeType &&
      other.name == name &&
      other.deletedAt == deletedAt &&
      other.deletedBy == deletedBy;

  @override
  int get hashCode => Object.hash(name, deletedAt, deletedBy);

  @override
  String toString() =>
      'PlaylistTombstone($name, @$deletedAt, by ${deletedBy.isEmpty ? 'local' : deletedBy})';
}

/// Égalité de contenu pour les listes immuables (pas d'import Flutter ici).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
