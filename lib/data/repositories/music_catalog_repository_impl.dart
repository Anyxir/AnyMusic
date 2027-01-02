/// Repository catalogue branché sur le client ListenFree (plan Phase C).
///
/// Les 6 opérations du contrat [MusicCatalogRepository] (Phase A, inchangé)
/// sont servies par les endpoints confirmés de l'audit ListenFree §3.1.
/// Lecture seule (C1) : ce fichier ne contient aucun verbe d'écriture, il
/// n'utilise que `ListenFreeApiClient.getJson` — une seule requête réseau
/// par opération, le repli de bases borné restant interne au client.
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/remote/mappers.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';

/// Nombre d'artistes et de playlists demandés par recherche.
const int _discoveryLimit = 20;

/// Implémentation réseau du catalogue musical.
class ListenFreeMusicCatalogRepository implements CatalogDiscovery {
  /// Repository adossé au [client] fourni (MockClient en test, client HTTP
  /// réel en production — le repli de bases y est déjà borné).
  ListenFreeMusicCatalogRepository(this._client);

  /// Client ListenFree utilisé pour toutes les opérations.
  final ListenFreeApiClient _client;

  @override
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) =>
      _read(
        '/search/songs?query=${Uri.encodeQueryComponent(query)}'
        '&page=$page&limit=$kSearchPageSize',
        resourceId: query,
        parse: (json) => mapSearchSongsPage(json, query: query),
      );

  @override
  Future<Result<Song, Failure>> song(String id) => _read(
    '/songs/${Uri.encodeComponent(id)}',
    resourceId: id,
    parse: mapSongDetail,
  );

  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) => _read(
    '/songs/${Uri.encodeComponent(id)}/suggestions?limit=$limit',
    resourceId: id,
    parse: mapSongList,
  );

  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) => _read(
    '/artists/${Uri.encodeComponent(id)}',
    resourceId: id,
    // Les `topSongs` de la fiche sont mappés depuis le corps lui-même :
    // un seul appel réseau par opération.
    parse: (json) => mapArtist(json, const []),
  );

  @override
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0}) =>
      _read(
        '/artists/${Uri.encodeComponent(id)}/songs?page=$page',
        resourceId: id,
        parse: mapSongList,
      );

  @override
  Future<Result<AlbumDetail, Failure>> album(String id) => _read(
    '/albums?id=${Uri.encodeQueryComponent(id)}',
    resourceId: id,
    parse: mapAlbum,
  );

  @override
  Future<Result<List<ArtistSummary>, Failure>> searchArtists(String query) =>
      _read(
        '/search/artists?query=${Uri.encodeQueryComponent(query)}'
        '&page=0&limit=$_discoveryLimit',
        resourceId: query,
        parse: mapArtistSummaries,
      );

  @override
  Future<Result<List<PlaylistSummary>, Failure>> searchPlaylists(
    String query,
  ) => _read(
    '/search/playlists?query=${Uri.encodeQueryComponent(query)}'
    '&page=0&limit=$_discoveryLimit',
    resourceId: query,
    parse: mapPlaylistSummaries,
  );

  @override
  Future<Result<Playlist, Failure>> playlist(String id) => _read(
    // 50 : maximum servi, la source ne donne pas la suite (mesuré le
    // 2026-12-24 : page 2 vide pour une playlist de 100 morceaux).
    '/playlists?id=${Uri.encodeQueryComponent(id)}&page=0&limit=50',
    resourceId: id,
    parse: mapCatalogPlaylist,
  );

  /// Une seule requête réseau par opération :
  /// - `Err` client propagé tel quel, sauf **404 → [NotFoundFailure]** portant
  ///   l'[resourceId] demandée (code `not_found`) ;
  /// - `Ok` corps décodé (échec de décodage → `invalid_json`), puis descente
  ///   vers la vraie clé par les mappers (`data.results`, `data.songs`,
  ///   `data[0]` pour `/songs/{id}` qui renvoie un tableau) ; un
  ///   [FormatException] de mapping (structure corrompue) → `incomplete_data`.
  Future<Result<T, Failure>> _read<T>(
    String pathAndQuery, {
    required String resourceId,
    required T Function(Map<String, dynamic>) parse,
  }) async {
    final body = await _client.getJson(pathAndQuery);

    switch (body) {
      case Err<String, Failure>(:final failure):
        if (failure is HttpFailure && failure.status == 404) {
          return Err(NotFoundFailure(resourceId));
        }
        return Err(failure);
      case Ok<String, Failure>(:final value):
        final Object? decoded;
        try {
          decoded = jsonDecode(value);
        } on FormatException {
          return const Err(InvalidJsonFailure());
        }
        if (decoded is! Map<String, dynamic>) {
          return const Err(InvalidJsonFailure());
        }
        try {
          return Ok(parse(decoded));
        } on FormatException {
          return const Err(IncompleteDataFailure());
        }
    }
  }
}
