/// DTO de la fiche artiste réelle : `GET /api/artists/{id}` →
/// `{"success":true,"data":{id,name,bio,image,topSongs,…}}` (audit §3.1,
/// ligne 8 ; schéma OpenAPI `docs/audit/backend-swagger-openapi.json`).
///
/// Pur Dart : ni import Flutter, ni import du domaine.
library;

import 'package:anymusic/data/remote/dto/song_dtos.dart';

/// Fiche artiste telle que renvoyée par la source.
final class ArtistDto {
  /// Une fiche aux champs déjà normalisés.
  const ArtistDto({
    required this.id,
    required this.name,
    this.bio,
    this.imageUrl,
    this.topSongs = const [],
  });

  /// Lecture depuis `data` (ou la réponse entière sans enveloppe).
  ///
  /// `id` et `name` sont stricts (schéma : `required`) ; `bio` accepte la
  /// chaîne directe ou le tableau de paragraphes `{text,title,sequence}`
  /// rencontré sur certaines variantes ; `topSongs: null` est documenté
  /// (`type: ["array","null"]`) et devient la liste vide.
  factory ArtistDto.fromJson(Map<String, dynamic> json) => ArtistDto(
    id: dtoRequiredString(json, 'id', 'artiste'),
    name: dtoRequiredString(json, 'name', 'artiste'),
    bio: dtoBioOrNull(json['bio']),
    imageUrl: dtoImageUrl(json['image']),
    topSongs: _topSongs(json['topSongs']),
  );

  /// Identifiant source de l'artiste (strict).
  final String id;

  /// Nom affiché (strict).
  final String name;

  /// Biographie normalisée en une chaîne, si fournie.
  final String? bio;

  /// URL de la photo retenue, si présente.
  final String? imageUrl;

  /// Morceaux vedettes déjà décodés (vide si absents ou `null`).
  final List<SongDto> topSongs;
}

/// `bio` : chaîne directe, objet `{text}` ou tableau de paragraphes →
/// texte ; absent ou vide → `null`.
String? dtoBioOrNull(Object? bio) {
  if (bio == null) return null;
  if (bio is String) return bio.isEmpty ? null : bio;
  if (bio is Map) {
    final text = dtoString(dtoJsonMap(bio, 'bio')['text']);
    return (text == null || text.isEmpty) ? null : text;
  }
  if (bio is List) {
    final paragraphs = <String>[];
    for (final item in bio) {
      if (item is! Map) continue;
      final text = dtoString(dtoJsonMap(item, 'bio[]')['text']);
      if (text != null && text.isNotEmpty) paragraphs.add(text);
    }
    return paragraphs.isEmpty ? null : paragraphs.join('\n');
  }
  return null;
}

List<SongDto> _topSongs(Object? value) {
  if (value == null) return const [];
  if (value is! List) {
    throw FormatException('topSongs doit être une liste', value);
  }
  final songs = <SongDto>[];
  for (final item in value) {
    if (item is! Map) {
      throw FormatException('entrée de topSongs non objet', item);
    }
    songs.add(SongDto.fromJson(dtoJsonMap(item, 'topSongs[]')));
  }
  return songs;
}
