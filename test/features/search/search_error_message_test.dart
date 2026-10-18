// Couverture nommée du mappage erreur → message (`searchErrorMessage`) :
// chaque code `Failure` utilisé en Phase C est porté par un test, dont
// `search_cancelled` — trou d'une revue de branche Phase C (le rapport de
// phase affirmait une couverture que ce fichier rend désormais réelle).
// Fonction pure : aucun réseau, aucune dépendance de plateforme.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/features/search/search_view.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('searchErrorMessage', () {
    test('no_connection maps to an explicit offline message', () {
      expect(
        searchErrorMessage(const NoConnectionFailure()),
        'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
      );
    });

    test('timeout maps to an explicit no-answer message', () {
      expect(
        searchErrorMessage(const TimeoutFailure()),
        'Le serveur ne répond pas. Réessayez dans un instant.',
      );
    });

    test('rate_limited maps to an explicit backoff message', () {
      expect(
        searchErrorMessage(
          const RateLimitedFailure(Duration(seconds: 1)),
        ),
        'Trop de requêtes. Patientez un instant avant de réessayer.',
      );
    });

    test('http interpolates the real status code', () {
      expect(
        searchErrorMessage(const HttpFailure(503)),
        'Erreur du serveur (HTTP 503). Réessayez plus tard.',
      );
    });

    test('invalid_json maps to an unreadable-response message', () {
      expect(
        searchErrorMessage(const InvalidJsonFailure()),
        'Réponse illisible du serveur. Réessayez plus tard.',
      );
    });

    test('incomplete_data maps to an explicit message', () {
      expect(
        searchErrorMessage(const IncompleteDataFailure()),
        'Réponse incomplète du serveur. Réessayez plus tard.',
      );
    });

    test('not_found maps to an explicit missing-resource message', () {
      expect(
        searchErrorMessage(const NotFoundFailure('WQhKX4KX')),
        'Ressource introuvable.',
      );
    });

    test('search_cancelled maps to its explicit cancelled message', () {
      expect(
        searchErrorMessage(const SearchCancelledFailure()),
        'Recherche annulée.',
      );
    });

    test('unclassified object falls back to the generic message', () {
      // Repli : un objet non classé n'invente ni code ni cause.
      expect(
        searchErrorMessage(Object()),
        'Une erreur est survenue. Réessayez.',
      );
    });
  });
}
