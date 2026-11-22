/// Client HTTP en lecture seule de LRCLIB (Lot J).
///
/// Un seul endpoint : `GET https://lrclib.net/api/get` avec `track_name` et
/// `artist_name`. Reponse 200 : `syncedLyrics` (format LRC) et/ou
/// `plainLyrics` (brut). 404 = aucune parole connue pour ce morceau →
/// [NotFoundFailure], jamais de paroles inventees.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:http/http.dart' as http;

/// Paroles renvoyees par LRCLIB : synchronisees (LRC) et/ou brutes.
class LrclibLyrics {
  const LrclibLyrics({this.syncedLyrics, this.plainLyrics});

  final String? syncedLyrics;
  final String? plainLyrics;
}

/// Client GET sur LRCLIB, un appel par requete, timeout borne.
class LrclibClient {
  LrclibClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 5);

  Future<Result<LrclibLyrics, Failure>> fetchLyrics({
    required String trackName,
    required String artistName,
  }) async {
    final uri = Uri.https('lrclib.net', '/api/get', {
      'track_name': trackName,
      'artist_name': artistName,
    });
    try {
      final response = await _client.get(uri).timeout(_timeout);
      if (response.statusCode == 404) {
        return Err(NotFoundFailure(trackName));
      }
      if (response.statusCode != 200) {
        return Err(HttpFailure(response.statusCode));
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(response.body);
      } on FormatException {
        return const Err(InvalidJsonFailure());
      }
      if (decoded is! Map<String, dynamic>) {
        return const Err(InvalidJsonFailure());
      }
      return Ok(
        LrclibLyrics(
          syncedLyrics: decoded['syncedLyrics'] as String?,
          plainLyrics: decoded['plainLyrics'] as String?,
        ),
      );
    } on TimeoutException {
      return const Err(TimeoutFailure());
    } on SocketException {
      return const Err(NoConnectionFailure());
    }
  }
}
