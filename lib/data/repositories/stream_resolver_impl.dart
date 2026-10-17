/// Résolveur de flux lisible sur l'API ListenFree.
///
/// `resolve` effectue **une seule** opération réseau : `GET /songs/{id}`
/// (audit §3.1, ligne 5 — `data` est un tableau) via le client injecté, dont
/// le repli de bases est interne et borné. Les entrées `downloadUrl`
/// dégradées sont filtrées avant tout choix : jamais un flux que
/// l'application tenterait de lire sans le vouloir (review focus 3).
///
/// Échecs typés, jamais d'exception :
/// - 404 → [NotFoundFailure] (`not_found`) ;
/// - coupure réseau / corps corrompu → échecs du client propagés tels quels
///   (`no_connection`, `invalid_json`, `timeout`, `rate_limited`, `http_*`) ;
/// - structure de détail corrompue (mapper qui lève [FormatException]) →
///   [IncompleteDataFailure] (`incomplete_data`) ;
/// - aucune entrée `downloadUrl` exploitable →
///   [StreamFailure] `StreamFailureReason.missing` (`stream_missing`).
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/remote/mappers.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';

/// Implémentation réseau du contrat [StreamResolver].
class ListenFreeStreamResolver implements StreamResolver {
  /// Résout les flux via [client] (client HTTP injecté, MockClient en test).
  ListenFreeStreamResolver(this._client);

  /// Client d'accès réseau (GET uniquement, repli de bases borné en interne).
  final ListenFreeApiClient _client;

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) async {
    // Une seule requête réseau par résolution (C2).
    final response = await _client.getJson('/songs/${song.id}');
    return response.when(
      ok: (body) => _streamFromDetail(body),
      // 404 → ressource introuvable ; les autres échecs du client sont
      // déjà typés et sont propagés tels quels.
      err: (failure) => Err(_mapFailure(failure, song.id)),
    );
  }

  /// Corps 2xx de `/songs/{id}` → meilleur flux mp4 jouable, ou échec typé.
  Result<MediaStream, Failure> _streamFromDetail(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      // Garde défensive : le client ne retient que des enveloppes JSON.
      return const Err(InvalidJsonFailure());
    }
    if (decoded is! Map<String, dynamic>) {
      return const Err(InvalidJsonFailure());
    }

    final List<MediaStream> streams;
    try {
      // Structure stricte du détail : `id`/`name` requis (audit §3.1) — le
      // FormatException du mapper devient incomplete_data, jamais un crash.
      mapSongDetail(decoded);
      streams = mapMediaStreams(_downloadUrlOf(decoded));
    } on FormatException {
      return const Err(IncompleteDataFailure());
    }

    // Filtre puis meilleur d'abord : URL absente, invalide (non parsable ou
    // relative) ou non `.mp4` écartée ; débit inconnu ne l'emporte jamais.
    final playable = [
      for (final stream in streams)
        if (_isPlayableUrl(stream.url)) stream,
    ]..sort((a, b) => (b.bitrateKbps ?? -1).compareTo(a.bitrateKbps ?? -1));

    if (playable.isEmpty) {
      // Aucune offre de lecture active : jamais un flux illisible retourné.
      return const Err(StreamFailure(StreamFailureReason.missing));
    }
    return Ok(playable.first);
  }

  /// 404 → ressource recherchée introuvable ; sinon l'échec du client est
  /// déjà le bon (`no_connection`, `invalid_json`, `http_*`…).
  Failure _mapFailure(Failure failure, String songId) =>
      failure == const HttpFailure(404) ? NotFoundFailure(songId) : failure;

  /// `downloadUrl` du détail : `data` est un tableau dont le premier élément
  /// porte la fiche (audit §3.1, ligne 5) ; la forme objet est tolérée.
  Object? _downloadUrlOf(Map<String, dynamic> json) {
    final data = json['data'];
    final detail = data is List ? (data.isEmpty ? null : data.first) : data;
    if (detail is Map) return detail['downloadUrl'];
    return null;
  }

  /// URL réellement montable par un lecteur : parsable et absolue (schéma
  /// présent). Une chaîne corrompue ou un chemin relatif est refusé même s'il
  /// se termine par `.mp4`.
  bool _isPlayableUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.isAbsolute;
  }
}
