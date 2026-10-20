// Tests du contrôleur de recherche (plan Phase C, tâche 5).
//
// Aucune requête réseau réelle : `searchRepositoryProvider` est surchargé
// par un faux `MusicCatalogRepository` dont les réponses sont complétées à
// la demande (Completers). C'est ce qui permet de prouver qu'une réponse
// périmée n'écrase jamais la réponse récente (Review Focus #2) et qu'une
// saisie dépassée est bien annulée.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Le debounce que les tests pincent à la milliseconde près.
const Duration _debounce = Duration(milliseconds: 250);

const Song _skyfall = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
);
const Song _rolling = Song(
  id: '1oX7BvCqE',
  title: 'Rolling in the Deep',
  artists: ['Adele'],
);

SearchPage _page(List<Song> songs) =>
    SearchPage(songs: songs, total: songs.length, page: 0);

/// Faux repository : chaque `search` enregistre la requête et renvoie un
/// [Completer] que le test résout lui-même, dans l'ordre de son choix.
class _FakeCatalogRepository implements MusicCatalogRepository {
  final queries = <String>[];
  final _pending = <Completer<Result<SearchPage, Failure>>>[];

  @override
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) {
    queries.add(query);
    final completer = Completer<Result<SearchPage, Failure>>();
    _pending.add(completer);
    return completer.future;
  }

  /// Résout la requête [index] (0-based) — permet un ordre de résolution
  /// volontairement contre-intuitif (la 1re après la 2e).
  void completeAt(int index, Result<SearchPage, Failure> result) =>
      _pending[index].complete(result);

  /// Résout la requête la plus récente.
  void completeLast(Result<SearchPage, Failure> result) =>
      completeAt(_pending.length - 1, result);

  @override
  Future<Result<Song, Failure>> song(String id) => throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) => throw UnimplementedError();

  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) =>
      throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0}) =>
      throw UnimplementedError();

  @override
  Future<Result<AlbumDetail, Failure>> album(String id) =>
      throw UnimplementedError();
}

/// Container de providers surchargé par le faux — les tests pilotent le
/// contrôleur directement, sans widget de la feature.
({ProviderContainer container, _FakeCatalogRepository fake}) _harness() {
  final fake = _FakeCatalogRepository();
  final container = ProviderContainer(
    overrides: [searchRepositoryProvider.overrideWithValue(fake)],
  );
  addTearDown(container.dispose);
  return (container: container, fake: fake);
}

void main() {
  testWidgets('query loads results', (t) async {
    await t.pumpWidget(const SizedBox.shrink());
    final (:container, :fake) = _harness();

    container.read(searchControllerProvider.notifier).query('adele');
    expect(
      container.read(searchControllerProvider).isLoading,
      isTrue,
      reason: 'chargement affiché dès la saisie',
    );

    await t.pump(_debounce);
    expect(fake.queries, ['adele'], reason: 'un seul appel après le debounce');

    fake.completeLast(Ok(_page([_skyfall])));
    await t.pump();

    final state = container.read(searchControllerProvider);
    expect(state.hasValue, isTrue);
    expect(state.requireValue.query, 'adele');
    expect(state.requireValue.page.songs, [_skyfall]);
  });

  testWidgets('empty result shows empty state data', (t) async {
    await t.pumpWidget(const SizedBox.shrink());
    final (:container, :fake) = _harness();

    container.read(searchControllerProvider.notifier).query('zzz');
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([])));
    await t.pump();

    final state = container.read(searchControllerProvider);
    expect(state.hasValue, isTrue);
    expect(state.requireValue.query, 'zzz');
    expect(state.requireValue.page.songs, isEmpty);
    expect(state.requireValue.page.total, 0);
  });

  testWidgets('failure surfaces the failure code', (t) async {
    await t.pumpWidget(const SizedBox.shrink());
    final (:container, :fake) = _harness();

    container.read(searchControllerProvider.notifier).query('adele');
    await t.pump(_debounce);
    fake.completeLast(const Err<SearchPage, Failure>(NoConnectionFailure()));
    await t.pump();

    final state = container.read(searchControllerProvider);
    expect(state.hasError, isTrue);
    expect(state.error, isA<NoConnectionFailure>());
    expect((state.error! as Failure).code, 'no_connection');
  });

  testWidgets('stale response does not overwrite newer results', (t) async {
    await t.pumpWidget(const SizedBox.shrink());
    final (:container, :fake) = _harness();
    final notifier = container.read(searchControllerProvider.notifier);

    // 1re saisie : sa réponse reste en vol (completer non résolu).
    notifier.query('ancienne');
    await t.pump(_debounce);
    // 2e saisie : elle part à son tour — deux requêtes en vol simultanées.
    notifier.query('récente');
    await t.pump(_debounce);
    expect(fake.queries, ['ancienne', 'récente']);

    // La 2e réponse arrive la première.
    fake.completeAt(1, Ok(_page([_rolling])));
    await t.pump();
    expect(container.read(searchControllerProvider).requireValue.page.songs, [
      _rolling,
    ]);

    // La réponse de la 1re saisie arrive APRÈS : elle ne doit rien écraser.
    fake.completeAt(0, Ok(_page([_skyfall])));
    await t.pump();

    final state = container.read(searchControllerProvider);
    expect(state.requireValue.query, 'récente');
    expect(state.requireValue.page.songs, [
      _rolling,
    ], reason: 'la réponse périmée ne remplace jamais les résultats récents');
  });

  testWidgets('obsolete query is cancelled', (t) async {
    await t.pumpWidget(const SizedBox.shrink());
    final (:container, :fake) = _harness();
    final notifier = container.read(searchControllerProvider.notifier);

    notifier.query('première');
    expect(notifier.activeCancelToken, isNotNull);
    final firstToken = notifier.activeCancelToken!;
    expect(firstToken.isCancelled, isFalse);
    await t.pump(_debounce); // la requête de la 1re saisie est en vol

    notifier.query('seconde');
    expect(
      firstToken.isCancelled,
      isTrue,
      reason:
          'le jetet de la génération dépassée est annulé à la nouvelle saisie',
    );
    expect(
      notifier.activeCancelToken,
      isNot(same(firstToken)),
      reason: 'chaque génération porte son propre jetet',
    );

    // Achever la 2e requête pour finir sans minuterie pendante.
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([_skyfall])));
    await t.pump();
    expect(
      container.read(searchControllerProvider).requireValue.query,
      'seconde',
    );
  });
}
