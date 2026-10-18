/// Adaptateur **production** de [QualityStreamSource] sur l'API ListenFree
/// (Phase D, tâche 4 — fix round, correction 1).
///
/// Le repli de qualité (320 kbps → la plus basse offerte) a besoin de la
/// **gamme complète** des flux d'un morceau, que [StreamResolver.resolve] ne
/// rend jamais (il ne rend que le meilleur). Cet adaptateur va la chercher
/// par le `GET /songs/{id}` **existant** — le même point d'entrée, le même
/// client et les mêmes mappers que le résolveur réseau
/// (`lib/data/repositories/stream_resolver_impl.dart`) — donc sans nouvel
/// endpoint (C1), sans verbe d'écriture distante et sans en-tête secret.
///
/// Discipline réseau (C2) : une seule requête par consultation, séquence de
/// repli de bases bornée portée par [ListenFreeApiClient], aucun retry en
/// boucle côté adaptateur. Échecs typés, jamais d'exception au-delà de la
/// frontière.
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/remote/mappers.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';

/// Implémentation réseau du contrat [QualityStreamSource].
class ListenFreeQualityStreamSource implements QualityStreamSource {
  /// Source des qualités lisant le détail via [client] (client HTTP injecté,
  /// MockClient en test).
  ListenFreeQualityStreamSource(this._client);

  /// Client d'accès réseau (GET uniquement, repli de bases borné en interne).
  final ListenFreeApiClient _client;

  @override
  Future<Result<List<MediaStream>, Failure>> streams(Song song) async {
    // Une seule requête par consultation (C2) : le détail existant porte
    // déjà toute la gamme `downloadUrl`.
    final response = await _client.getJson('/songs/${song.id}');
    return response.when(
      ok: (body) => _streamsFromDetail(body),
      // 404 → ressource introuvable ; les autres échecs du client sont
      // déjà typés et sont propagés tels quels.
      err: (failure) =>
          Err<List<MediaStream>, Failure>(_mapFailure(failure, song.id)),
    );
  }

  /// Corps 2xx de `/songs/{id}` → gamme jouable **du meilleur au plus bas**,
  /// ou échec typé (jamais une liste vide : c'est [StreamFailureReason.missing]).
  Result<List<MediaStream>, Failure> _streamsFromDetail(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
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

    // Filtre puis décroissant : URL absente, non parsable ou relative écartée ;
    // débit inconnu (-1) ne l'emporte jamais sur un débit connu.
    final playable = [
      for (final stream in streams)
        if (_isPlayableUrl(stream.url)) stream,
    ]..sort((a, b) => (b.bitrateKbps ?? -1).compareTo(a.bitrateKbps ?? -1));

    if (playable.isEmpty) {
      return const Err(StreamFailure(StreamFailureReason.missing));
    }
    return Ok(List<MediaStream>.unmodifiable(playable));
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

  /// Entrée réellement montable : URL parsable et absolue (schéma présent).
  /// Une chaîne corrompue ou un chemin relatif est refusé même s'il se
  /// termine par `.mp4`.
  bool _isPlayableUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.isAbsolute;
  }
}
