/// DTO de l'album réel : `GET /api/albums?id=…` →
/// `{"success":true,"data":{id,name,artists,image,songs,…}}` (audit §3.1,
/// ligne 7 ; schéma OpenAPI `docs/audit/backend-swagger-openapi.json`).
///
/// Pur Dart : ni import Flutter, ni import du domaine.
library;

import 'package:anymusic/data/remote/dto/song_dtos.dart';

/// Fiche album telle que renvoyée par la source.
final class AlbumDto {
  /// Une fiche aux champs déjà normalisés.
  const AlbumDto({
    required this.id,
    required this.name,
    this.artistName,
    this.imageUrl,
    this.songs = const [],
  });

  /// Lecture depuis `data` (ou la réponse entière sans enveloppe).
  ///
  /// `id` et `name` sont stricts ; `songs: null` est documenté
  /// (`type: ["array","null"]`) et devient la liste vide.
  factory AlbumDto.fromJson(Map<String, dynamic> json) => AlbumDto(
    id: dtoRequiredString(json, 'id', 'album'),
    name: dtoRequiredString(json, 'name', 'album'),
    artistName: _artistName(json),
    imageUrl: dtoImageUrl(json['image']),
    songs: _songs(json['songs']),
  );

  /// Identifiant source de l'album (strict).
  final String id;

  /// Titre de l'album (strict — champ `name` de la réponse).
  final String name;

  /// Nom de l'artiste principal, si connu.
  final String? artistName;

  /// URL de la pochette retenue, si présente.
  final String? imageUrl;

  /// Morceaux de l'album, dans l'ordre (vide si absents ou `null`).
  final List<SongDto> songs;
}

String? _artistName(Map<String, dynamic> json) {
  final artists = json['artists'];
  if (artists is Map) {
    final primary = dtoJsonMap(artists, 'artists')['primary'];
    if (primary is List && primary.isNotEmpty) {
      final first = primary.first;
      if (first is Map) {
        final name = dtoString(
          dtoJsonMap(first, 'artists.primary[]')['name'],
        );
        if (name != null && name.isNotEmpty) return name;
      }
    }
  }
  // Variantes observées sur la recherche globale.
  return dtoString(json['primaryArtists']) ?? dtoString(json['artist']);
}

List<SongDto> _songs(Object? value) {
  if (value == null) return const [];
  if (value is! List) {
    throw FormatException('songs doit être une liste', value);
  }
  final songs = <SongDto>[];
  for (final item in value) {
    if (item is! Map) {
      throw FormatException('entrée de songs non objet', item);
    }
    songs.add(SongDto.fromJson(dtoJsonMap(item, 'songs[]')));
  }
  return songs;
}
