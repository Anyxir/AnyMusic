/// Client HTTP en lecture seule des endpoints ListenFree.
///
/// Politique (plan Phase C, C1/C2) : uniquement `GET`, un seul appel par base,
/// séquence de repli bornée aux [kListenFreeBases] (4 au maximum), aucune
/// boucle de retry, timeout de 8 secondes par tentative et backoff
/// `1 s x (n+1)` strictement réservé au 429 avant de passer à la base suivante.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:http/http.dart' as http;

/// Les quatre bases ListenFree, dans l'ordre exact de l'audit (§6.1).
///
/// La première réponse 2xx JSON gagne ; sinon on avance dans cette liste,
/// une seule fois.
const List<String> kListenFreeBases = [
  'https://backend2.listenfree.in/api',
  'https://music-api2.albatross0071.workers.dev/api',
  'https://backend.listenfree.in/api',
  'https://music-api.albatross0071.workers.dev/api',
];

/// Client GET sur les bases [kListenFreeBases], avec repli borné et timeout.
class ListenFreeApiClient {
  /// [client] est injecté (MockClient en test) ; [timeout] s'applique à
  /// chaque tentative individuellement (8 s par défaut).
  ListenFreeApiClient({
    required this.client,
    this.timeout = const Duration(seconds: 8),
  });

  /// Client HTTP réel ou simulé (aucune requête réseau n'est créée ici).
  final http.Client client;

  /// Timeout appliqué à chaque tentative.
  final Duration timeout;

  /// Récupère [pathAndQuery] (ex. `/search/songs?query=adele`) en enchaînant
  /// les bases [kListenFreeBases].
  ///
  /// Retourne le corps JSON brut en [Ok] (objet JSON d'enveloppe valide) ou le
  /// [Failure] le plus spécifique collecté en [Err] :
  /// - `SocketException` / `ClientException` → [NoConnectionFailure] immédiat
  ///   (la coupure réseau est globale, les autres bases ne sont pas testées) ;
  /// - timeout → [TimeoutFailure] puis base suivante ;
  /// - statut 429 → [RateLimitedFailure] + backoff `1 s x (n+1)` puis base
  ///   suivante ;
  /// - autre statut hors 2xx → [HttpFailure] puis base suivante ;
  /// - corps 2xx non JSON ou enveloppe `success != true` → [InvalidJsonFailure]
  ///   puis base suivante (un HTML en 200 n'est jamais de la donnée).
  Future<Result<String, Failure>> getJson(String pathAndQuery) async {
    final path = pathAndQuery.startsWith('/') ? pathAndQuery : '/$pathAndQuery';
    Failure? collected;

    // Séquence unique : pas de boucle de retry, 4 bases au maximum.
    for (var i = 0; i < kListenFreeBases.length; i++) {
      final uri = Uri.parse('${kListenFreeBases[i]}$path');
      final http.Response response;
      try {
        // Un seul appel réseau par base, timeout borné par tentative.
        response = await client.get(uri).timeout(timeout);
      } on SocketException {
        return const Err(NoConnectionFailure());
      } on http.ClientException {
        return const Err(NoConnectionFailure());
      } on TimeoutException {
        collected = _mostSpecific(collected, const TimeoutFailure());
        continue;
      }

      if (response.statusCode < 200 || response.statusCode > 299) {
        if (response.statusCode == 429) {
          final backoff = _backoffFor(i);
          collected = _mostSpecific(
            collected,
            RateLimitedFailure(_retryAfterOf(response, backoff)),
          );
          // Backoff unique, uniquement sur 429, puis base suivante.
          if (i < kListenFreeBases.length - 1) {
            await Future<void>.delayed(backoff);
          }
        } else {
          collected = _mostSpecific(collected, HttpFailure(response.statusCode));
        }
        continue;
      }

      if (!_isJsonEnvelope(response.body)) {
        collected = _mostSpecific(collected, const InvalidJsonFailure());
        continue;
      }
      return Ok(response.body);
    }

    // Inatteignable en théorie : chaque itération enregistre une panne avant
    // de continuer.
    return Err(collected!);
  }

  /// Backoff `1 s x (n+1)` indexé sur la position de la base (0-based).
  Duration _backoffFor(int baseIndex) => Duration(seconds: 1) * (baseIndex + 1);

  /// Délai 429 : `Retry-After` du serveur si exploitable, sinon le backoff.
  Duration _retryAfterOf(http.Response response, Duration fallback) {
    String? raw;
    for (final entry in response.headers.entries) {
      if (entry.key.toLowerCase() == 'retry-after') {
        raw = entry.value;
        break;
      }
    }
    final seconds = raw == null ? null : int.tryParse(raw.trim());
    if (seconds != null && seconds >= 0) return Duration(seconds: seconds);
    return fallback;
  }

  /// Un 2xx n'est de la donnée que s'il contient un objet JSON d'enveloppe ;
  /// un corps HTML (cas réel `listenfree.in`) ou `success != true` est rejeté.
  bool _isJsonEnvelope(String body) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return false;
    }
    if (decoded is! Map<String, dynamic>) return false;
    if (decoded.containsKey('success') && decoded['success'] != true) {
      return false;
    }
    return true;
  }

  /// Garde l'échec le plus spécifique collecté (premier conservé en cas
  /// d'égalité) : verdict serveur > throttling > panne serveur > corps
  /// inexploitable > absence de réponse.
  Failure _mostSpecific(Failure? current, Failure candidate) {
    if (current == null) return candidate;
    return _specificity(candidate) > _specificity(current) ? candidate : current;
  }

  int _specificity(Failure failure) => switch (failure) {
    // Coupure réseau : retournée immédiatement, jamais collectée.
    NoConnectionFailure() => 100,
    // Verdict définitif du serveur sur la requête (404, 403, 401…).
    HttpFailure(:final status) when status != 429 && status < 500 => 80,
    // 429 explicite, avec son délai de reprise.
    RateLimitedFailure() => 70,
    // Panne côté serveur (5xx et redirect hors 2xx).
    HttpFailure() => 60,
    // 2xx reçu mais corps inexploitable.
    InvalidJsonFailure() => 40,
    // Aucune réponse : le moins spécifique de tous.
    TimeoutFailure() => 20,
    _ => 0,
  };
}
