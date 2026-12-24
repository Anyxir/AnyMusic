/// Contrôleur de recherche de la feature Recherche (plan Phase C, tâche 5).
///
/// Écrit à la main (sans codegen `@riverpod`) : [SearchController] étend
/// [AsyncNotifier] et expose `query()` — une saisie utilisateur, debounce de
/// 250 ms comprise — dont l'état est un `AsyncValue<SearchResults>`.
///
/// Deux garde-fous contre les courses entre saisies (Review Focus #2) :
/// 1. **compteur de génération** — chaque `query()` incrémente la génération ;
///    la réponse d'une génération antérieure est ignorée à sa résolution ;
/// 2. **jetet d'annulation** — la génération dépassée voit son [SearchCancelToken]
///    annulé à la nouvelle saisie. Le contrat
///    `MusicCatalogRepository.search` est inchangé (aucun paramètre
///    d'annulation) : l'annulation est portée par le contrôleur, et le jetet
///    n'est exposé qu'aux tests via [SearchController.activeCancelToken].
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:flutter/foundation.dart' show immutable, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Source du catalogue de la feature Recherche.
///
/// En production, `main.dart` la surcharge avec
/// `ListenFreeMusicCatalogRepository` adossé à un vrai `http.Client` — la
/// composition vit au point d'entrée, jamais dans la feature (qui ne
/// dépend que des contrats du domaine). En test, elle est surchargée par un
/// faux : **aucune requête réseau réelle** dans les tests de cette feature.
final searchRepositoryProvider = Provider<MusicCatalogRepository>((ref) {
  throw UnimplementedError(
    'searchRepositoryProvider non configuré : surchargez-le au montage '
    '(main.dart en production, override dans les tests).',
  );
});

/// Debounce entre deux saisies : le délai réel attendu par l'utilisateur
/// avant l'appel réseau, pincé à la milliseconde par les tests
/// (`pump(Duration(milliseconds: 250))`).
const Duration kSearchDebounce = Duration(milliseconds: 250);

/// Jetet d'annulation d'une génération de recherche.
///
/// Vrai cycle de vie : créé à chaque `query()`, annulé quand une saisie plus
/// récente le remplace (ou au dispose du contrôleur). Sa seule présence
/// prouve que la génération dépassée reçoit l'ordre d'annulation — le
/// contrat réseau reste inchangé, le contrôleur ignore de toute façon la
/// réponse périmée.
class SearchCancelToken {
  bool _cancelled = false;

  /// `true` dès que la génération portée a été dépassée.
  bool get isCancelled => _cancelled;

  /// Annule la génération (idempotent).
  void cancel() => _cancelled = true;
}

/// État de recherche affiché : la requête qui l'a produit et la page reçue.
@immutable
class SearchResults {
  /// Résultats de [query] : la page [page] renvoyée par le repository.
  const SearchResults({
    required this.query,
    required this.page,
    this.artists = const AsyncData([]),
    this.playlists = const AsyncData([]),
  });

  /// Requête réellement émise (trimmée) ; `''` = aucune recherche en cours.
  final String query;

  /// Page de résultats — vide tant qu'aucune recherche n'a abouti.
  final SearchPage page;

  /// Artistes et playlists trouvés. Ils arrivent à leur rythme et leur échec
  /// ne masque pas les morceaux.
  final AsyncValue<List<ArtistSummary>> artists;
  final AsyncValue<List<PlaylistSummary>> playlists;

  @override
  bool operator ==(Object other) =>
      other is SearchResults &&
      runtimeType == other.runtimeType &&
      other.query == query &&
      other.page == page &&
      other.artists == artists &&
      other.playlists == playlists;

  @override
  int get hashCode => Object.hash(query, page, artists, playlists);
}

/// Provider du contrôleur de recherche — non autoDispose : l'état survit au
/// changement d'onglet (la branche recherche du shell conserve son contenu).
final searchControllerProvider =
    AsyncNotifierProvider<SearchController, SearchResults>(
      SearchController.new,
    );

/// Contrôleur de la recherche : debounce, génération et annulation.
class SearchController extends AsyncNotifier<SearchResults> {
  /// Minuterie du debounce en cours ; annulée à chaque nouvelle saisie.
  Timer? _debounce;

  /// Compteur de génération : toute résolution portant une génération
  /// antérieure est ignorée (anti réponse périmée).
  int _generation = 0;

  /// Jetet de la génération courante.
  SearchCancelToken? _token;

  /// Dernière requête émise (trimmée), rejouée par [retry].
  String _lastQuery = '';

  /// Jetet de la génération courante — exposé **uniquement aux tests**.
  @visibleForTesting
  SearchCancelToken? get activeCancelToken => _token;

  /// État initial : invite honnête, page vide — aucun contenu fabriqué.
  ///
  /// Synchronisation volontaire (`FutureOr`) : l'état est posé d'emblée, un
  /// `query()` appelé aussitôt ne peut pas être écrasé par la résolution
  /// différée d'une initialisation asynchrone.
  @override
  SearchResults build() {
    ref.onDispose(() {
      _debounce?.cancel();
      _token?.cancel();
    });
    return const SearchResults(
      query: '',
      page: SearchPage(songs: [], total: 0, page: 0),
    );
  }

  /// Recherche [value] après un debounce de [kSearchDebounce].
  ///
  /// Chaque appel invalide la génération précédente (jetet annulé, réponse
  /// ignorée à la résolution) et repousse la minuterie : seul le texte
  /// stable depuis 250 ms déclenche un appel réseau. Une saisie vide
  /// (ou blanche) ramène l'état d'invite sans rien appeler.
  Future<void> query(String value) {
    _debounce?.cancel();
    final generation = ++_generation;
    _token?.cancel();
    final token = SearchCancelToken();
    _token = token;

    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      _lastQuery = '';
      state = const AsyncData(
        SearchResults(
          query: '',
          page: SearchPage(songs: [], total: 0, page: 0),
        ),
      );
      return Future<void>.value();
    }

    _lastQuery = trimmed;
    // Chargement immédiat à la saisie : jamais d'anciens résultats affichés
    // comme s'ils répondaient à la nouvelle requête.
    state = const AsyncLoading();
    _debounce = Timer(
      kSearchDebounce,
      () => _runSearch(generation, token, trimmed),
    );
    return Future<void>.value();
  }

  /// Renvoie la dernière requête émise — le bouton « Réessayer » de l'état
  /// d'erreur enchaîne sur le même chemin (debounce compris), donc
  /// exactement un nouvel appel repository.
  Future<void> retry() => query(_lastQuery);

  /// Exécute la recherche de la génération [generation] si elle est toujours
  /// la courante ; toute réponse périmée (génération dépassée ou jetet
  /// annulé) est ignorée — Review Focus #2.
  Future<void> _runSearch(
    int generation,
    SearchCancelToken token,
    String query,
  ) async {
    if (!_isCurrent(generation, token)) return;
    final MusicCatalogRepository repository;
    try {
      repository = ref.read(searchRepositoryProvider);
    } catch (error, stackTrace) {
      _setError(generation, error, stackTrace);
      return;
    }

    // Les trois recherches partent ensemble ; la page s'affiche dès que les
    // morceaux sont là et se complète ensuite.
    SearchPage? page;
    var artists = const AsyncValue<List<ArtistSummary>>.data([]);
    var playlists = const AsyncValue<List<PlaylistSummary>>.data([]);
    void publish() {
      final songs = page;
      if (songs == null || !_isCurrent(generation, token)) return;
      state = AsyncData(
        SearchResults(
          query: query,
          page: songs,
          artists: artists,
          playlists: playlists,
        ),
      );
    }

    if (repository case final CatalogDiscovery discovery) {
      artists = const AsyncLoading();
      playlists = const AsyncLoading();
      unawaited(
        _settle(() => discovery.searchArtists(query)).then((value) {
          artists = value;
          publish();
        }),
      );
      unawaited(
        _settle(() => discovery.searchPlaylists(query)).then((value) {
          playlists = value;
          publish();
        }),
      );
    }

    final Result<SearchPage, Failure> result;
    try {
      result = await repository.search(query);
    } catch (error, stackTrace) {
      _setError(generation, error, stackTrace);
      return;
    }

    if (!_isCurrent(generation, token)) return;
    switch (result) {
      case Ok<SearchPage, Failure>(:final value):
        page = value;
        publish();
      case Err<SearchPage, Failure>(:final failure):
        state = AsyncError(failure, StackTrace.current);
    }
  }

  static Future<AsyncValue<T>> _settle<T>(
    Future<Result<T, Failure>> Function() search,
  ) async {
    try {
      return switch (await search()) {
        Ok<T, Failure>(:final value) => AsyncData(value),
        Err<T, Failure>(:final failure) => AsyncError(
          failure,
          StackTrace.current,
        ),
      };
    } catch (error, stackTrace) {
      return AsyncError(error, stackTrace);
    }
  }

  /// Publie [error] si la génération est toujours la courante.
  void _setError(int generation, Object error, StackTrace stackTrace) {
    if (!_isCurrent(generation, null)) return;
    state = AsyncError<SearchResults>(error, stackTrace);
  }

  /// Une génération n'a le droit de publier que si elle est la courante,
  /// non annulée, et si le contrôleur est toujours monté.
  bool _isCurrent(int generation, SearchCancelToken? token) =>
      ref.mounted &&
      generation == _generation &&
      (token == null || !token.isCancelled);
}

/// Playlist publique du catalogue, avec ses morceaux. Pas de nouvel essai
/// automatique : seul « Réessayer » relance.
final catalogPlaylistProvider = FutureProvider.autoDispose
    .family<Playlist, String>((ref, id) async {
      final repository = ref.watch(searchRepositoryProvider);
      if (repository is! CatalogDiscovery) throw NotFoundFailure(id);
      return switch (await repository.playlist(id)) {
        Ok<Playlist, Failure>(:final value) => value,
        Err<Playlist, Failure>(:final failure) => throw failure,
      };
    }, retry: (_, _) => null);
