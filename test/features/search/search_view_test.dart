// Tests de la vue de recherche (plan Phase C, tâche 5) : les états visibles
// (invite, chargement, résultats, vide, erreur) sur repository surchargé —
// jamais de réseau réel, jamais de contenu inventé hors ligne
// (Review Focus #5 : l'erreur est explicite, aucun titre fabriqué).
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/features/search/search_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

/// Le debounce que les tests pincent à la milliseconde près.
const Duration _debounce = Duration(milliseconds: 250);

const Song _skyfall = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
);

SearchPage _page(List<Song> songs) =>
    SearchPage(songs: songs, total: songs.length, page: 0);

/// Faux repository (même dispositive que le test du contrôleur) : chaque
/// `search` enregistre la requête et renvoie un [Completer] que le test
/// résout lui-même.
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

  void completeLast(Result<SearchPage, Failure> result) =>
      _pending.last.complete(result);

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

/// La feature montée dans le vrai thème AnyMusic (jetons de
/// `AnymusicTokens` inclus — jamais un repli fabriqué), repository
/// surchargé : le montage de test est celui de la production.
Widget _harness(MusicCatalogRepository repo) => ProviderScope(
  overrides: [searchRepositoryProvider.overrideWithValue(repo)],
  child: app(const SearchView()),
);

void main() {
  testWidgets('typing shows loading then results', (t) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_harness(fake));

    await t.enterText(find.byKey(const Key('search-field')), 'adele');
    await t.pump();
    expect(
      find.byType(CircularProgressIndicator),
      findsOneWidget,
      reason: 'chargement visible pendant le debounce',
    );
    expect(fake.queries, isEmpty, reason: 'aucun appel réseau avant 250 ms');

    await t.pump(_debounce);
    expect(fake.queries, ['adele']);

    fake.completeLast(Ok(_page([_skyfall])));
    await t.pumpAndSettle();

    expect(find.text('Skyfall'), findsOneWidget);
    expect(find.text('Adele'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('error state shows message and retry invokes repository once', (
    t,
  ) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_harness(fake));

    await t.enterText(find.byKey(const Key('search-field')), 'adele');
    await t.pump(_debounce);
    fake.completeLast(const Err<SearchPage, Failure>(NoConnectionFailure()));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('search-error')), findsOneWidget);
    expect(find.textContaining('Aucune connexion'), findsOneWidget);

    await t.tap(find.text('Réessayer'));
    await t.pump();
    await t.pump(_debounce);
    expect(
      fake.queries,
      ['adele', 'adele'],
      reason: 'la nouvelle tentative invoque le repository exactement une fois',
    );

    fake.completeLast(Ok(_page([_skyfall])));
    await t.pumpAndSettle();
    expect(find.text('Skyfall'), findsOneWidget);
    expect(find.byKey(const Key('search-error')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('no results shows empty state', (t) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_harness(fake));

    await t.enterText(find.byKey(const Key('search-field')), 'zzz');
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([])));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('search-empty')), findsOneWidget);
    expect(
      find.byType(ListTile),
      findsNothing,
      reason: 'aucun contenu inventé',
    );
    expect(t.takeException(), isNull);
  });

  testWidgets('offline shows explicit error, never invented content', (
    t,
  ) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_harness(fake));

    await t.enterText(find.byKey(const Key('search-field')), 'adele');
    await t.pump(_debounce);
    fake.completeLast(const Err<SearchPage, Failure>(NoConnectionFailure()));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('search-error')), findsOneWidget);
    expect(
      find.text(
        'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
      ),
      findsOneWidget,
    );
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('Skyfall'), findsNothing, reason: 'aucun titre inventé');
    expect(t.takeException(), isNull);
  });

  testWidgets('avant toute saisie : invite honnête, aucun contenu fabriqué', (
    t,
  ) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_harness(fake));

    expect(find.byKey(const Key('search-field')), findsOneWidget);
    expect(find.byKey(const Key('search-empty')), findsNothing);
    expect(find.byType(ListTile), findsNothing);
    expect(fake.queries, isEmpty, reason: 'aucun appel réseau à l\'ouverture');
    expect(t.takeException(), isNull);
  });

  testWidgets('360 / 800 / 1440 px : la vue de recherche ne déborde pas', (
    t,
  ) async {
    // Couverture ajoutée au polish T6 : la Recherche était le seul écran du
    // périmètre sans test de largeur (les autres en avaient un depuis leurs
    // tâches). Titres volontairement longs pour éprouver les lignes.
    for (final width in const [360.0, 800.0, 1440.0]) {
      t.view.physicalSize = Size(width, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      final fake = _FakeCatalogRepository();
      await t.pumpWidget(_harness(fake));
      await t.enterText(find.byKey(const Key('search-field')), 'adele');
      await t.pump(_debounce);
      fake.completeLast(
        Ok(
          _page([
            const Song(
              id: 'long-title',
              title: 'Un morceau au titre délibérément long pour éprouver la mise en page',
              artists: ['Adele', 'Et un second artiste tout aussi long'],
            ),
            _skyfall,
          ]),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Skyfall'), findsOneWidget);
      expect(
        t.takeException(),
        isNull,
        reason: 'largeur $width : aucun débordement',
      );
      await t.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('champ de recherche : cible tactile >= 44 px et sémantique', (
    t,
  ) async {
    // `testWidgets` active la sémantique par défaut (semanticsEnabled).
    await t.pumpWidget(_harness(_FakeCatalogRepository()));

    final field = find.byKey(const Key('search-field'));
    expect(t.getSize(field).height, greaterThanOrEqualTo(44));
    expect(t.getSemantics(field), isNotNull);
    expect(t.takeException(), isNull);
  });
}
