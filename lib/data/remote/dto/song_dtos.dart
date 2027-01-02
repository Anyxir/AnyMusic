/// DTO des réponses réelles ListenFree / JioSaavn (audit §3.1 et §4).
///
/// Pur Dart : ni import Flutter, ni import du domaine — les DTO ne font que
/// décrire et normaliser le JSON entrant. Tolérants aux clés absentes
/// (`null`), **stricts sur `id` et `name`** : absents ou d'un type
/// inutilisable, ils lèvent un [FormatException] que le repository convertit
/// en `incomplete_data`.
library;

/// Extraction tolérante d'une chaîne : n'accepte que `String` (et `num`
/// converti), tout le reste — y compris l'absence — donne `null`.
String? dtoString(Object? value) {
  if (value is String) return value;
  if (value is num) return value.toString();
  return null;
}

/// Nom affichable : la source échappe `&` et les guillemets en HTML
/// (`Rock &amp; Roll`).
String dtoPlainText(String value) => value
    .replaceAll('&quot;', '"')
    .replaceAll('&#039;', "'")
    .replaceAll('&amp;', '&');

/// Extraction stricte de `id` / `name` : la clé doit exister et être une
/// chaîne (ou un nombre) ; sinon [FormatException].
String dtoRequiredString(Map<String, dynamic> json, String key, String where) {
  final value = dtoString(json[key]);
  if (value == null) {
    throw FormatException("champ '$key' absent ou invalide ($where)", json);
  }
  return value;
}

/// Durée : `int`, `num` décimal ou chaîne numérique → secondes ; `null`,
/// absent ou type inconnu → `null`.
int? dtoIntOrNull(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// Cast d'un objet JSON en carte exploitable ; autre chose → [FormatException]
/// (structure corrompue).
Map<String, dynamic> dtoJsonMap(Object? value, String where) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  throw FormatException('objet JSON attendu ($where)', value);
}

/// URL de pochette : la taille `500x500` observée est préférée, sinon la
/// première entrée valide ; absence/type inconnu → `null`.
String? dtoImageUrl(Object? image) {
  if (image == null) return null;
  if (image is String) return image.isEmpty ? null : image;
  if (image is Map) {
    final url = dtoString(dtoJsonMap(image, 'image')['url']);
    return (url == null || url.isEmpty) ? null : url;
  }
  if (image is! List) return null;

  String? fallback;
  for (final item in image) {
    if (item is! Map) continue;
    final map = dtoJsonMap(item, 'image[]');
    final url = dtoString(map['url']);
    if (url == null || url.isEmpty) continue;
    // Image de remplacement de la source : l'app a la sienne.
    if (url.endsWith('/placeholder.svg')) continue;
    if (dtoString(map['quality']) == '500x500') return url;
    fallback ??= url;
  }
  return fallback;
}

/// Une entrée `downloadUrl[i]` de la réponse réelle (audit §4).
///
/// Les champs restent `null` tant qu'ils sont absents : c'est le mapper qui
/// refuse l'entrée dégradée (sans `url`, sans `quality` ou non `.mp4`).
final class DownloadUrlDto {
  /// Une entrée brute de `downloadUrl`.
  const DownloadUrlDto({this.quality, this.url});

  /// Lecture tolérante d'une entrée déjà décodée.
  factory DownloadUrlDto.fromJson(Map<String, dynamic> json) => DownloadUrlDto(
    quality: dtoString(json['quality']),
    url: dtoString(json['url']),
  );

  /// Libellé de qualité tel que renvoyé (`'320kbps'`).
  final String? quality;

  /// URL directe du flux (`.mp4` constaté, audit §4).
  final String? url;
}

/// Un morceau tel que renvoyé par `/search/songs`, `/songs`, `/albums`,
/// `/artists/{id}` et les suggestions (mêmes champs, audit §3.1).
final class SongDto {
  /// Un morceau aux champs déjà normalisés.
  const SongDto({
    required this.id,
    required this.name,
    this.year,
    this.duration,
    this.language,
    this.url,
    this.albumName,
    this.artistNames = const [],
    this.artistIds = const [],
    this.imageUrl,
    this.downloadUrl,
    this.playCount = 0,
  });

  /// Lecture depuis une entrée de `results` / `songs` / `data`.
  ///
  /// `id` et `name` sont stricts ; tout le reste est tolérant aux clés
  /// absentes et aux variantes observées (`album` objet ou chaîne,
  /// `duration` chaîne ou nombre, `artists.primary` ou `primaryArtists`).
  factory SongDto.fromJson(Map<String, dynamic> json) {
    final (artistNames, artistIds) = _primaryArtists(json);
    return SongDto(
      id: dtoRequiredString(json, 'id', 'morceau'),
      name: dtoPlainText(dtoRequiredString(json, 'name', 'morceau')),
      year: dtoString(json['year']),
      duration: dtoIntOrNull(json['duration']),
      language: dtoString(json['language']),
      url: dtoString(json['url']),
      albumName: _albumName(json['album']),
      artistNames: artistNames,
      artistIds: artistIds,
      imageUrl: dtoImageUrl(json['image']),
      downloadUrl: _downloadUrls(json['downloadUrl']),
      playCount: dtoIntOrNull(json['playCount']) ?? 0,
    );
  }

  /// Identifiant source (strict).
  final String id;

  /// Titre (strict — champ `name` de la réponse).
  final String name;

  /// Année de sortie, si fournie.
  final String? year;

  /// Durée en secondes, si déchiffrable.
  final int? duration;

  /// Langue, si fournie.
  final String? language;

  /// Lien fiche JioSaavn, si fourni.
  final String? url;

  /// Album d'appartenance, si connu.
  final String? albumName;

  /// Artistes crédités, dans l'ordre (vide si absents).
  final List<String> artistNames;

  /// Identifiants source des artistes (extraits de `artists.primary[].id`),
  /// **alignés par index** sur [artistNames] : un artiste sans identifiant
  /// (ou non chaîne) occupe un emplacement vide (`''`) — jamais un id
  /// inventé. Liste vide pour les variantes en chaîne (`primaryArtists` /
  /// `singers`), qui ne portent aucun identifiant.
  final List<String> artistIds;

  /// URL de la pochette retenue, si présente.
  final String? imageUrl;

  /// Entrées `downloadUrl` encore brutes, si la clé existe et est une liste.
  final List<DownloadUrlDto>? downloadUrl;

  /// Nombre d'écoutes ; 0 si la source ne le donne pas.
  final int playCount;
}

String? _albumName(Object? album) {
  if (album == null) return null;
  final name = album is Map
      ? dtoString(dtoJsonMap(album, 'album')['name'])
      : (album is String ? album : null);
  return name == null ? null : dtoPlainText(name);
}

(List<String>, List<String>) _primaryArtists(Map<String, dynamic> json) {
  final names = <String>[];
  final ids = <String>[];
  final artists = json['artists'];
  if (artists is Map) {
    final primary = dtoJsonMap(artists, 'artists')['primary'];
    if (primary is List) {
      for (final item in primary) {
        if (item is! Map) continue;
        final map = dtoJsonMap(item, 'artists.primary[]');
        final name = dtoString(map['name']);
        if (name == null || name.isEmpty) continue;
        names.add(dtoPlainText(name));
        // Identifiant extrait de la MÊME entrée (audit §3.1) : chaîne (ou
        // num convertible) seulement, emplacement vide sinon — l'alignement
        // d'index avec [names] est conservé sans jamais inventer d'id.
        final id = dtoString(map['id']);
        ids.add((id == null || id.isEmpty) ? '' : id);
      }
    }
  } else if (artists is String) {
    // Un nom en chaîne ne porte jamais d'identifiant : liste vide.
    names.addAll(_splitNames(artists));
  }
  if (names.isNotEmpty) return (names, ids);

  // Variantes observées sur la recherche globale : `primaryArtists` /
  // `singers` en chaîne.
  for (final key in ['primaryArtists', 'singers']) {
    final value = dtoString(json[key]);
    if (value != null && value.isNotEmpty) {
      return (_splitNames(value), const []);
    }
  }
  return (const [], const []);
}

List<String> _splitNames(String value) => value
    .split(',')
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toList(growable: false);

List<DownloadUrlDto>? _downloadUrls(Object? value) {
  // Type inattendu ou absent : aucune offre de lecture, jamais de crash
  // (review focus 3).
  if (value is! List) return null;
  final entries = <DownloadUrlDto>[];
  for (final item in value) {
    if (item is! Map) continue;
    entries.add(DownloadUrlDto.fromJson(dtoJsonMap(item, 'downloadUrl[]')));
  }
  return entries;
}

/// Bloc `data` paginé de `GET /search/songs` : `{total, start, results}`.
final class SearchResultsDto {
  /// Une page de résultats brute.
  const SearchResultsDto({this.total, this.start, required this.results});

  /// Lecture depuis `data` (ou la réponse entière sans enveloppe).
  ///
  /// `results` absent ou `null` → page vide ; `results` d'un type inattendu,
  /// élément non objet ou morceau sans `id`/`name` → [FormatException].
  factory SearchResultsDto.fromJson(Map<String, dynamic> json) {
    final raw = json['results'] ?? json['songs'];
    return SearchResultsDto(
      total: dtoIntOrNull(json['total']),
      start: dtoIntOrNull(json['start']),
      results: _results(raw, json),
    );
  }

  /// Nombre total de résultats, si fourni (sinon le mapper retombe sur la
  /// longueur de la page).
  final int? total;

  /// Offset renvoyé par l'API ; `-1` observé pour les artistes (→ page 0).
  final int? start;

  /// Éléments de la page, déjà décodés.
  final List<SongDto> results;
}

List<SongDto> _results(Object? raw, Map<String, dynamic> json) {
  if (raw == null) return const [];
  if (raw is! List) {
    throw FormatException('results doit être une liste', json);
  }
  final results = <SongDto>[];
  for (final item in raw) {
    if (item is! Map) {
      throw FormatException('entrée de results non objet', item);
    }
    results.add(SongDto.fromJson(dtoJsonMap(item, 'results[]')));
  }
  return results;
}
