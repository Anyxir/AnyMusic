/// Mapping DTO → domaine pour les réponses réelles ListenFree / JioSaavn
/// (formes documentées dans `docs/LISTENFREE_AUDIT.md` §3.1 et §4).
///
/// Pur Dart : ni import Flutter, ni I/O — uniquement des DTO et les modèles
/// de domaine Phase A, inchangés.
///
/// Contrat d'erreur : toute structure corrompue (objet absent, liste
/// d'objets, `id`/`name` manquants) lève un [FormatException] ; le
/// repository le convertit en `invalid_json` / `incomplete_data`. Les
/// champs optionnels absents deviennent `null` (ou la valeur vide équivalente)
/// sans lever d'erreur, et les entrées `downloadUrl` dégradées sont
/// simplement écartées — jamais de crash (review focus 3).
library;

import 'package:anymusic/core/utils/search_text.dart';
import 'package:anymusic/data/remote/dto/album_dtos.dart';
import 'package:anymusic/data/remote/dto/artist_dtos.dart';
import 'package:anymusic/data/remote/dto/song_dtos.dart';
import 'package:anymusic/domain/models/song.dart';

/// Taille de page attendue par la couche repository : `start` de la réponse
/// vaut `page × limit`, et la reconnexion page ← `start ~/ kSearchPageSize`
/// n'est exacte que si la requête demande elle aussi `limit=kSearchPageSize`.
///
/// La source ne classe pas par écoutes et répète un titre pour chacun de ses
/// albums : il en faut assez pour que le plus connu soit dans le lot.
const int kSearchPageSize = 40;

/// Page de `GET /search/songs` (`{success,data:{total,start,results}}`) →
/// [SearchPage].
///
/// Accepte la réponse entière ou le seul bloc `data`. `start` négatif
/// (constaté `-1` sur les artistes) → page 0 ; `total` absent → longueur de
/// la page. Lève [FormatException] sur une structure corrompue.
SearchPage mapSearchSongsPage(Map<String, dynamic> json, {String query = ''}) {
  final dto = SearchResultsDto.fromJson(_bodyData(json));
  final start = dto.start;
  final page = (start == null || start < 0) ? 0 : start ~/ kSearchPageSize;
  return SearchPage(
    songs: [
      for (final song in _bestKnown(dto.results, query)) _songFromDto(song),
    ],
    total: dto.total ?? dto.results.length,
    page: page,
  );
}

/// [songs] du plus au moins écouté, chaque enregistrement une seule fois. Ceux
/// où [query] ne se lit ni dans le titre ni chez les artistes passent après,
/// si connus soient-ils.
List<SongDto> _bestKnown(List<SongDto> songs, String query) {
  final ranked =
      [
        for (final (at, song) in songs.indexed)
          (
            song: song,
            at: at,
            off: matchesSearch(query, [song.name, ...song.artistNames]) ? 0 : 1,
          ),
      ]..sort((a, b) {
        if (a.off != b.off) return a.off - b.off;
        final plays = b.song.playCount.compareTo(a.song.playCount);
        // À égalité, l'ordre de la source : le tri de Dart ne le garde pas.
        return plays != 0 ? plays : a.at - b.at;
      });
  final kept = <SongDto>[];
  for (final (:song, at: _, off: _) in ranked) {
    if (!kept.any((other) => _sameRecording(other, song))) kept.add(song);
  }
  return kept;
}

/// Même titre, mêmes artistes, même durée à 3 s près : le même enregistrement,
/// publié sur plusieurs albums.
bool _sameRecording(SongDto a, SongDto b) =>
    a.artistNames.isNotEmpty &&
    foldText(a.name) == foldText(b.name) &&
    foldText(a.artistNames.join()) == foldText(b.artistNames.join()) &&
    ((a.duration ?? 0) - (b.duration ?? 0)).abs() <= 3;

/// Une entrée de morceau → [Song].
///
/// Accepte l'entrée brute ou une enveloppe `{success,data}` (`data` objet ou
/// tableau). `id`/`name` manquants → [FormatException] ; tout le reste est
/// tolérant. **Résolution différée** : [Song.resolvedStream] reste `null` —
/// un morceau de catalogue n'est jamais présenté comme lisible en l'état ;
/// le choix du flux est porté par `StreamResolver.resolve` (spec §5.1), qui
/// consomme [mapMediaStreams] sur une réponse de détail fraîche.
Song mapSong(Map<String, dynamic> json) =>
    _songFromDto(SongDto.fromJson(_songEntry(json)));

/// Détail de `GET /songs/{id}` → [Song] : la réponse réelle renvoie un
/// **tableau** sous `data` (audit §3.1, ligne 5) ; le premier élément est
/// retenu. Mêmes règles que [mapSong].
Song mapSongDetail(Map<String, dynamic> json) => mapSong(json);

/// Liste de morceaux depuis la valeur `data` d'une réponse → [List]<[Song]>.
///
/// Accepte une liste, `{songs: […]}`, `{results: […]}`, une réponse
/// entière `{data: […]}` ou un objet morceau isolé. `null` à l'intérieur
/// d'une clé de collection (forme documentée `array|null`) → liste vide.
/// Argument `null`, type inattendu ou entrée sans `id`/`name` →
/// [FormatException] (structure corrompue).
List<Song> mapSongList(dynamic data) {
  if (data == null) {
    throw FormatException('liste de morceaux absente', null);
  }
  if (data is List) {
    return [for (final item in data) _songFromItem(item)];
  }
  if (data is Map) {
    final map = dtoJsonMap(data, 'liste de morceaux');
    for (final key in ['songs', 'results', 'data']) {
      if (map.containsKey(key)) {
        final value = map[key];
        if (value == null) return const [];
        return mapSongList(value);
      }
    }
    if (map.containsKey('id') || map.containsKey('name')) {
      return [mapSong(map)];
    }
    throw FormatException('aucune liste de morceaux trouvée', map);
  }
  throw FormatException('liste de morceaux attendue', data);
}

/// `GET /artists/{id}` (`{success,data:{id,name,bio,image,topSongs,…}}`) →
/// [ArtistDetail].
///
/// [topSongs] est la liste déjà mappée par l'appelant ; si elle est vide et
/// que la réponse porte ses propres `topSongs`, ces derniers sont mappés
/// depuis le corps. `id`/`name` manquants → [FormatException].
ArtistDetail mapArtist(Map<String, dynamic> json, List<Song> topSongs) {
  final dto = ArtistDto.fromJson(_bodyData(json));
  final songs = topSongs.isNotEmpty
      ? topSongs
      : [for (final song in dto.topSongs) _songFromDto(song)];
  return ArtistDetail(
    id: dto.id,
    name: dto.name,
    bio: dto.bio,
    imageUrl: dto.imageUrl,
    topSongs: songs,
  );
}

/// `GET /albums` (`{success,data:{id,name,artists,image,songs,…}}`) →
/// [AlbumDetail].
///
/// `id`/`name` manquants → [FormatException] ; `songs` absent ou `null` →
/// liste vide.
AlbumDetail mapAlbum(Map<String, dynamic> json) {
  final dto = AlbumDto.fromJson(_bodyData(json));
  return AlbumDetail(
    id: dto.id,
    title: dto.name,
    artistName: dto.artistName,
    coverUrl: dto.imageUrl,
    songs: [for (final song in dto.songs) _songFromDto(song)],
  );
}

/// `GET /search/artists` → artistes trouvés.
List<ArtistSummary> mapArtistSummaries(Map<String, dynamic> json) => [
  for (final entry in _resultEntries(json))
    ArtistSummary(
      id: dtoRequiredString(entry, 'id', 'artiste'),
      name: dtoPlainText(dtoRequiredString(entry, 'name', 'artiste')),
      imageUrl: dtoImageUrl(entry['image']),
    ),
];

/// `GET /search/playlists` → playlists trouvées.
List<PlaylistSummary> mapPlaylistSummaries(Map<String, dynamic> json) => [
  for (final entry in _resultEntries(json))
    PlaylistSummary(
      id: dtoRequiredString(entry, 'id', 'playlist'),
      name: dtoPlainText(dtoRequiredString(entry, 'name', 'playlist')),
      coverUrl: dtoImageUrl(entry['image']),
    ),
];

/// `GET /playlists?id=…` → playlist avec ses morceaux.
Playlist mapCatalogPlaylist(Map<String, dynamic> json) {
  final data = _bodyData(json);
  final songs = data['songs'];
  return Playlist(
    id: dtoRequiredString(data, 'id', 'playlist'),
    name: dtoPlainText(dtoRequiredString(data, 'name', 'playlist')),
    coverUrl: dtoImageUrl(data['image']),
    songs: songs == null ? const [] : mapSongList(songs),
  );
}

List<Map<String, dynamic>> _resultEntries(Map<String, dynamic> json) {
  final results = _bodyData(json)['results'];
  if (results == null) return const [];
  if (results is! List) {
    throw FormatException('results doit être une liste', json);
  }
  return [for (final item in results) dtoJsonMap(item, 'results[]')];
}

/// `downloadUrl` brut → flux exploitables, dans l'ordre de la réponse
/// (audit §4 : 12/48/96/160/320 kbps, URLs `.mp4`).
///
/// Tolérant au maximum, jamais de crash : clé absente ou de type
/// inattendu → liste vide ; chaque entrée sans `url`, sans `quality` ou
/// dont l'URL n'est pas `.mp4` est écartée (review focus 3). `bitrateKbps`
/// est lu dans le libellé (`"320kbps"` → 320), `container` est toujours
/// `'mp4'` (constaté `audio/mp4`, audit §4).
List<MediaStream> mapMediaStreams(dynamic downloadUrl) {
  final streams = <MediaStream>[];
  for (final entry in _streamDtos(downloadUrl)) {
    final url = entry.url;
    final label = entry.quality;
    if (url == null || url.isEmpty) continue;
    if (label == null || label.isEmpty) continue;
    if (!_isMp4Url(url)) continue;
    streams.add(
      MediaStream(
        url: url,
        qualityLabel: label,
        bitrateKbps: int.tryParse(
          label.replaceAll(RegExp(r'kbps', caseSensitive: false), '').trim(),
        ),
        container: 'mp4',
      ),
    );
  }
  return streams;
}

/// Descend dans la clé `data` si elle existe (réponse entière) ; sinon le
/// bloc fourni est déjà le `data` attendu.
Map<String, dynamic> _bodyData(Map<String, dynamic> json) {
  if (!json.containsKey('data')) return json;
  return dtoJsonMap(json['data'], 'data');
}

/// Localise l'entrée morceau : objet seul, `{data:{…}}` ou
/// `{data:[{…}]}` (détail, tableau).
Map<String, dynamic> _songEntry(Map<String, dynamic> json) {
  if (!json.containsKey('data')) return json;
  final data = json['data'];
  if (data is Map) return dtoJsonMap(data, 'data');
  if (data is List && data.isNotEmpty) {
    final first = data.first;
    if (first is Map) return dtoJsonMap(first, 'data[0]');
    throw FormatException('entrée de data non objet', first);
  }
  throw FormatException('data ne contient aucun morceau', data);
}

Song _songFromItem(dynamic item) {
  if (item is Map) return mapSong(dtoJsonMap(item, 'liste de morceaux'));
  throw FormatException('entrée de morceau non objet', item);
}

Song _songFromDto(SongDto dto) => Song(
  id: dto.id,
  title: dto.name,
  artists: dto.artistNames,
  albumName: dto.albumName,
  durationSeconds: dto.duration,
  coverUrl: dto.imageUrl,
  year: dto.year,
  artistIds: dto.artistIds,
  // Résolution différée (contrat Phase A) : aucun flux rattaché au mapping
  // de catalogue, sous peine de court-circuiter StreamResolver.resolve sur
  // des URLs CDN déjà expirées.
);

Iterable<DownloadUrlDto> _streamDtos(dynamic downloadUrl) sync* {
  if (downloadUrl is! List) return;
  for (final item in downloadUrl) {
    if (item is DownloadUrlDto) {
      yield item;
    } else if (item is Map) {
      yield DownloadUrlDto.fromJson(dtoJsonMap(item, 'downloadUrl[]'));
    }
  }
}

bool _isMp4Url(String url) {
  final path = Uri.tryParse(url)?.path ?? url;
  return path.toLowerCase().endsWith('.mp4');
}
