// Tests vivants (fournisseur réel) — Phase C, tâche 7 : la recherche, la
// résolution de flux et la lecture par plage sont exercées contre l'API
// ListenFree réelle, gate par le drapeau `LIVE_TESTS` (spec §10).
//
// Sans `--dart-define=LIVE_TESTS=true`, chaque test est déclaré `skip` avec
// sa raison explicite — jamais rapporté « réussi » à vide — et **aucune**
// requête réseau n'est émise : le corps des tests n'est jamais exécuté.
//
// Budget réseau (C2, sobriété) : exactement **trois** requêtes à
// l'exécution vivante, pas une de plus :
//   (1) `GET /search/songs?query=adele&page=0&limit=10` via
//       `ListenFreeMusicCatalogRepository.search` — le repository impose sa
//       taille de page fixe (`kSearchPageSize`, identique à la production) ;
//       le paramètre `query=adele` est celui de la tâche ;
//   (2) `GET /songs/WQhKX4KX` via `ListenFreeStreamResolver` — son corps est
//       conservé par un client témoin ([_RecordingClient]), ce qui permet
//       d'observer les cinq `downloadUrl` **sans** appel supplémentaire ;
//   (3) `GET` avec `Range: bytes=0-1023` sur l'URL CDN résolue au (2),
//       réutilisée depuis le test (b) : pas de quatrième requête.
//
// Les deux exécutions (sans puis avec drapeau) sont consignées verbatim dans
// `docs/phase-c/LIVE_TESTS.md`.
import 'dart:convert';
import 'dart:math' as math;

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/remote/mappers.dart';
import 'package:anymusic/data/repositories/music_catalog_repository_impl.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Drapeau `--dart-define=LIVE_TESTS=true` : absent, aucun test vivant ne
/// s'exécute (chaque test est `skip` avec sa raison, jamais « réussi »).
const bool _live = bool.fromEnvironment('LIVE_TESTS');

/// Raison de saut affichée par la suite quand le drapeau est absent.
const String _skipReason = 'non exécuté: LIVE_TESTS absent';

/// Les cinq qualités documentées par l'audit §4 (12/48/96/160/320 kbps).
const Set<int> _documentedBitrates = {12, 48, 96, 160, 320};

/// Morceau de démonstration de l'audit (T10 : `GET /songs/WQhKX4KX` → 200).
const String _demoSongId = 'WQhKX4KX';

/// URL CDN résolue par le test (b), consommée par le test (c) : les tests de
/// ce fichier s'exécutent dans l'ordre de déclaration, dans le même isolate.
String? _resolvedUrl;

/// Client HTTP témoin : rejoue la requête/réponse du client réel à
/// l'identique tout en conservant les URLs appelées et les corps reçus. Le
/// résolveur émet donc toujours ses **seules** requêtes (budget de trois),
/// observées sans en émettre d'autres.
final class _RecordingClient extends http.BaseClient {
  _RecordingClient(this._inner);

  /// Client réel sous-jacent (aucune requête n'est créée ici).
  final http.Client _inner;

  /// Méthode et URL réellement appelées, dans l'ordre.
  final List<String> requests = [];

  /// Corps reçus, indexés sur [requests].
  final List<String> bodies = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add('${request.method} ${request.url}');
    final response = await _inner.send(request);
    // Le corps est lu une **seule** fois puis rendu au flux sous-jacent :
    // l'appelant reçoit une réponse intacte, seul son contenu est conservé.
    final bytes = await response.stream.toBytes();
    bodies.add(utf8.decode(bytes, allowMalformed: true));
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      response.statusCode,
      contentLength: response.contentLength,
      request: response.request,
      headers: response.headers,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
      reasonPhrase: response.reasonPhrase,
    );
  }
}

/// `downloadUrl` du corps de `/songs/{id}` → débits observés (audit §4).
///
/// Lit le corps conservé de la requête (2) : le résolveur ne retourne que
/// le meilleur flux, les cinq offres n'existent que dans cette réponse.
Set<int> _bitratesOf(String body) {
  final decoded = jsonDecode(body);
  final data = (decoded as Map<String, dynamic>)['data'];
  final detail = data is List && data.isNotEmpty ? data.first : data;
  final downloadUrl = detail is Map ? detail['downloadUrl'] : null;
  final bitrates = <int>{};
  for (final stream in mapMediaStreams(downloadUrl)) {
    final bitrate = stream.bitrateKbps;
    if (bitrate != null) bitrates.add(bitrate);
  }
  return bitrates;
}

void main() {
  test('live: search returns a real song', () async {
    final client = _RecordingClient(http.Client());
    addTearDown(client.close);
    final repository = ListenFreeMusicCatalogRepository(
      ListenFreeApiClient(client: client),
    );

    final result = await repository.search('adele');

    final page = result.when(
      ok: (page) => page,
      err: (failure) => fail('recherche vivante en échec: ${failure.code}'),
    );

    // Preuve du budget : la séquence réelle de requêtes est journalisée.
    // ignore: avoid_print
    print('[live:search] requêtes: ${client.requests}');

    expect(
      client.requests,
      hasLength(1),
      reason: 'une seule requête réseau par opération (C2)',
    );
    expect(
      client.requests.single,
      contains('/search/songs?query=adele'),
      reason: 'endpoint et paramètre de la tâche',
    );
    // Taille de page délibérée et désormais assertée : la note de tâche
    // évoquait `limit=1`, mais le chemin repository impose sa taille de
    // page fixe (`kSearchPageSize` = 10, identique à la production).
    expect(
      client.requests.single,
      contains('limit=10'),
      reason: 'taille de page fixe du repository (kSearchPageSize = 10)',
    );

    expect(page.songs, isNotEmpty, reason: 'au moins une chanson Adele');
    final song = page.songs.first;
    expect(song.id, isNotEmpty, reason: 'id réel attendu');
    expect(song.title, isNotEmpty, reason: 'nom réel attendu');
    // ignore: avoid_print
    print(
      '[live:search] total=${page.total}, première chanson: '
      '${song.id} "${song.title}" ${song.artists}',
    );
  }, skip: !_live ? _skipReason : false);

  test('live: resolve yields five mp4 bitrates', () async {
    final client = _RecordingClient(http.Client());
    addTearDown(client.close);
    final resolver = ListenFreeStreamResolver(
      ListenFreeApiClient(client: client),
    );

    final result = await resolver.resolve(
      const Song(id: _demoSongId, title: 'Skyfall', artists: ['Adele']),
    );

    final stream = result.when(
      ok: (stream) => stream,
      err: (failure) => fail('résolution vivante en échec: ${failure.code}'),
    );

    // ignore: avoid_print
    print('[live:resolve] requêtes: ${client.requests}');

    expect(
      client.requests,
      hasLength(1),
      reason: 'une seule requête /songs/{id} (C2)',
    );
    expect(client.requests.single, contains('/songs/$_demoSongId'));

    expect(
      stream.container,
      'mp4',
      reason: 'conteneur documenté audio/mp4 (audit §4)',
    );
    // ignore: avoid_print
    print(
      '[live:resolve] flux retenu: ${stream.qualityLabel} '
      '(${stream.bitrateKbps} kbps, ${stream.container})',
    );

    // Les cinq offres `downloadUrl` sont lues sur le corps conservé de
    // CETTE requête (aucun appel supplémentaire) : le résolveur ne
    // retourne que la meilleure.
    final bitrates = _bitratesOf(client.bodies.single);
    // ignore: avoid_print
    print(
      '[live:resolve] débits observés: $bitrates '
      '(audit §4: $_documentedBitrates)',
    );

    expect(
      bitrates.difference(_documentedBitrates),
      isEmpty,
      reason: 'aucun débit hors audit §4 : $bitrates',
    );
    expect(bitrates, isNotEmpty, reason: 'au moins une qualité exploitable');
    // Égalité STRICTE et inconditionnelle (revue) : la branche de tolérance
    // « sous-ensemble si length < 5 » a été supprimée — toute dérive de
    // schéma (débit manquant, débit inconnu) fait échouer le test. Le
    // constat de l'ensemble observé est imprimé ci-dessus AVANT l'assertion
    // pour rester lisible en cas d'échec.
    expect(
      bitrates,
      _documentedBitrates,
      reason:
          'les cinq débits documentés (audit §4) sont présents, '
          'exactement: observé $bitrates',
    );
    expect(
      stream.bitrateKbps,
      bitrates.reduce(math.max),
      reason: 'le résolveur retient le meilleur débit observé',
    );

    // URL transmise au test (c) : ni re-résolution, ni quatrième requête.
    _resolvedUrl = stream.url;
  }, skip: !_live ? _skipReason : false);

  test('live: range request returns 206 audio/mp4', () async {
    final url = _resolvedUrl;
    expect(
      url,
      isNotNull,
      reason:
          'URL résolue par le test « live: resolve … » '
          '(ordre de déclaration dans ce fichier)',
    );

    final client = http.Client();
    addTearDown(client.close);
    final response = await client.get(
      Uri.parse(url!),
      headers: const {'Range': 'bytes=0-1023'},
    );

    // ignore: avoid_print
    print(
      '[live:range] GET Range: bytes=0-1023 → ${response.statusCode}, '
      'content-type: ${response.headers['content-type']}, '
      'accept-ranges: ${response.headers['accept-ranges']}, '
      'corps: ${response.bodyBytes.length} octets',
    );

    expect(
      response.statusCode,
      206,
      reason: 'plage honorée par le CDN (audit T18)',
    );
    expect(
      response.headers['content-type'],
      contains('audio/mp4'),
      reason: 'MIME du flux documenté (audit §4)',
    );
    expect(
      response.headers['accept-ranges'],
      'bytes',
      reason: 'plage annoncée par le CDN',
    );
    expect(
      response.bodyBytes.length,
      equals(1024),
      reason:
          'corps exact de la plage demandée (audit T18 : '
          'content-length 1024 pour Range: bytes=0-1023), jamais le '
          'fichier entier',
    );
  }, skip: !_live ? _skipReason : false);
}
