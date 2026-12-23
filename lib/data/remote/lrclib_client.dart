/// Client HTTP en lecture seule de LRCLIB (Lot J).
///
/// `GET https://lrclib.net/api/get` avec `track_name`, `artist_name` (et la
/// durée quand elle est connue). Reponse 200 : `syncedLyrics` (format LRC)
/// et/ou `plainLyrics` (brut). Sur 404, repli sur `GET /api/search` : la
/// meilleure entrée (synchronisée de préférence, durée la plus proche).
/// Rien trouvé → [NotFoundFailure], jamais de paroles inventees.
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

  /// LRCLIB demande un agent identifiant l'application cliente.
  static const Map<String, String> _headers = {
    'User-Agent': 'AnyMusic (application personnelle)',
  };

  Future<Result<LrclibLyrics, Failure>> fetchLyrics({
    required String trackName,
    required String artistName,
    int? durationSeconds,
  }) async {
    final uri = Uri.https('lrclib.net', '/api/get', {
      'track_name': trackName,
      'artist_name': artistName,
      if (durationSeconds != null && durationSeconds > 0)
        'duration': '$durationSeconds',
    });
    try {
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(_timeout);
      if (response.statusCode == 404) {
        final found = await _search(trackName, artistName, durationSeconds);
        return found == null ? Err(NotFoundFailure(trackName)) : Ok(found);
      }
      if (response.statusCode != 200) {
        return Err(HttpFailure(response.statusCode));
      }
      final Object? decoded;
      try {
        decoded = jsonDecode(utf8.decode(response.bodyBytes));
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

  /// Repli : recherche LRCLIB, meilleure entrée ou null (jamais d'échec
  /// remonté : le 404 d'origine reste la réponse).
  Future<LrclibLyrics?> _search(
    String trackName,
    String artistName,
    int? durationSeconds,
  ) async {
    try {
      final response = await _client
          .get(
            Uri.https('lrclib.net', '/api/search', {
              'track_name': trackName,
              'artist_name': artistName,
            }),
            headers: _headers,
          )
          .timeout(_timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! List) return null;
      Map<String, dynamic>? best;
      var bestScore = -1.0;
      for (final e in decoded.whereType<Map<String, dynamic>>()) {
        if (e['instrumental'] == true) continue;
        final synced = e['syncedLyrics'] as String?;
        final plain = e['plainLyrics'] as String?;
        final hasSynced = synced != null && synced.trim().isNotEmpty;
        if (!hasSynced && (plain == null || plain.trim().isEmpty)) continue;
        var score = hasSynced ? 10.0 : 0.0;
        final d = (e['duration'] as num?)?.toDouble();
        if (durationSeconds != null && d != null) {
          final gap = (d - durationSeconds).abs();
          if (gap > 8) continue;
          score += 8 - gap;
        }
        if (score > bestScore) {
          bestScore = score;
          best = e;
        }
      }
      if (best == null) return null;
      return LrclibLyrics(
        syncedLyrics: best['syncedLyrics'] as String?,
        plainLyrics: best['plainLyrics'] as String?,
      );
    } on Object {
      return null;
    }
  }
}
