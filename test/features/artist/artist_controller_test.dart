// Tests du contrôleur fiche artiste (refonte Liquid Glass 2026-10-20, tâche 9)
// : FutureProvider.family sur le provider du catalogue **déjà exposé**
// (`searchRepositoryProvider`) — aucun import `data/` ici, le faux dépôt est
// surchargé dans le container. Un échec typé est publié comme `AsyncError`
// portant la même [Failure], sans message ni contenu inventé.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/artist/artist_controller.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `ProviderException` n'est ré-exporté que par `misc.dart` (Riverpod 3.x).
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_test/flutter_test.dart';

const Song _kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  durationSeconds: 286,
);

const ArtistDetail _kDetail = ArtistDetail(
  id: 'a1',
  name: 'Adele',
  bio: 'British singer.',
  imageUrl: 'https://cdn.test/adele.jpg',
  topSongs: [_kSong],
);

/// Faux catalogue : seul `artist` marche, les autres opérations sont hors
/// propos de cette feature ; chaque appel est enregistré.
class _FakeCatalogRepository implements MusicCatalogRepository {
  final calls = <String>[];

  /// Réponse posée par identifiant ; absent → l'appel reste en vol
  /// (état de chargement observable de façon déterministe).
  final Map<String, Result<ArtistDetail, Failure>> artistResults = {};

  @override
  Future<Result<ArtistDetail, Failure>> artist(String id) {
    calls.add(id);
    final result = artistResults[id];
    if (result == null) {
      return Completer<Result<ArtistDetail, Failure>>().future;
    }
    return Future.value(result);
  }

  @override
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) =>
      throw UnimplementedError();

  @override
  Future<Result<Song, Failure>> song(String id) => throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> suggestions(
    String id, {
    int limit = 10,
  }) => throw UnimplementedError();

  @override
  Future<Result<List<Song>, Failure>> artistSongs(String id, {int page = 0}) =>
      throw UnimplementedError();

  @override
  Future<Result<AlbumDetail, Failure>> album(String id) =>
      throw UnimplementedError();
}

void main() {
  test('succès : la fiche du dépôt est publiée telle quelle', () async {
    final repo = _FakeCatalogRepository()
      ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
    final container = ProviderContainer(
      overrides: [searchRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    final detail = await container.read(artistControllerProvider('a1').future);

    expect(repo.calls, [
      'a1',
    ], reason: "l'appel passe par le dépôt du catalogue");
    expect(detail, _kDetail, reason: 'aucune transformation inventée');
  });

  test('échec typé : AsyncError portant la même Failure (jamais un message '
      'inventé)', () async {
    final repo = _FakeCatalogRepository()
      ..artistResults['a1'] = const Err<ArtistDetail, Failure>(
        NotFoundFailure('a1'),
      );
    final container = ProviderContainer(
      overrides: [searchRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(artistControllerProvider('a1').future),
      throwsA(isA<NotFoundFailure>()),
      reason: 'la Failure typée traverse telle quelle — jamais de contenu',
    );

    final published = container.read(artistControllerProvider('a1'));
    expect(published.hasError, isTrue);
    expect(published.error, isA<NotFoundFailure>());
    expect(published.isLoading, isFalse);
  });

  test(
    'provider du catalogue non configuré : AsyncError, aucun crash de zone',
    () async {
      // Aucune surcharge : le provider jetable du catalogue lève
      // UnimplementedError — Riverpod le borde dans une ProviderException :
      // la famille publie un état d'erreur lisible, l'exception ne fuit
      // jamais hors de la frontière.
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await expectLater(
        container.read(artistControllerProvider('a1').future),
        throwsA(isA<ProviderException>()),
        reason: "l'échec du dépôt traverse bordé, jamais brut",
      );

      final state = container.read(artistControllerProvider('a1'));
      expect(state.hasError, isTrue);
      final error = state.error! as ProviderException;
      expect(error.exception, isA<UnimplementedError>());
      expect(state.isLoading, isFalse);
    },
  );

  test('par identifiant : deux familles indépendantes', () async {
    final repo = _FakeCatalogRepository()
      ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail)
      ..artistResults['a2'] = const Err<ArtistDetail, Failure>(
        NotFoundFailure('a2'),
      );
    final container = ProviderContainer(
      overrides: [searchRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);

    expect(
      await container.read(artistControllerProvider('a1').future),
      _kDetail,
    );
    expect(repo.calls, ['a1'], reason: 'a2 jamais sollicité avant sa lecture');

    await expectLater(
      container.read(artistControllerProvider('a2').future),
      throwsA(isA<NotFoundFailure>()),
    );
    expect(repo.calls, ['a1', 'a2'], reason: 'chaque id a sa propre famille');

    expect(
      container.read(artistControllerProvider('a1')).requireValue,
      _kDetail,
      reason: 'la fiche a1 reste intacte',
    );
  });
}
