// Tests widget de la fiche artiste (refonte Liquid Glass 2026-10-20, tâche 9)
// : GlassScaffold de haut niveau avec retour (clé `artist-back`), en-tête
// image (repli logo) + nom + bio **si fournie** (jamais inventée), morceaux
// en [SongTile] (lecture = `setQueue` + push `/player`, téléchargement
// individuel), bouton « Télécharger les morceaux » (file + Annuler, pattern
// détail playlist), états chargement / erreur (Réessayer) / succès, cibles
// ≥ 44 px, largeurs 360 / 800 / 1440 px, reduced motion.
//
// Montage = production : catalogue surchargé par un faux (aucun réseau),
// moteur/résolveur faux, dépôts hors-ligne réels sur base mémoire.
import 'dart:async';

import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_button.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart'
    show PlaylistsScreen;
import 'package:anymusic/features/search/presentation/search_screen.dart'
    show SearchScreen;
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/main.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../player/fake_playback_engine.dart';

/// Wrapper Drift-compatible (pattern T5, player_screen_test) : démontage de
/// l'arbre puis un tour d'horloge pour les timers Drift — une erreur du corps
/// est relancée après le nettoyage.
void artistUiTest(
  String description,
  Future<void> Function(WidgetTester t) body,
) {
  testWidgets(description, (t) async {
    Object? bodyError;
    StackTrace? bodyStack;
    try {
      await body(t);
    } catch (error, stack) {
      bodyError = error;
      bodyStack = stack;
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(milliseconds: 10));
    if (bodyError != null) Error.throwWithStackTrace(bodyError, bodyStack!);
  });
}

const Duration _debounce = Duration(milliseconds: 250);

const Song _skyfall = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  albumName: 'Skyfall',
  year: '2012',
  durationSeconds: 286,
);

const Song _deep = Song(
  id: 'other-id',
  title: 'Rolling in the Deep',
  artists: ['Adele'],
  artistIds: ['a1'],
  durationSeconds: 228,
);

const ArtistDetail _kDetail = ArtistDetail(
  id: 'a1',
  name: 'Adele',
  bio: 'British singer.',
  imageUrl: 'https://cdn.test/adele.jpg',
  topSongs: [_skyfall, _deep],
);

const ArtistDetail _kDetailSansBio = ArtistDetail(
  id: 'a1',
  name: 'Adele',
  imageUrl: 'https://cdn.test/adele.jpg',
  topSongs: [_skyfall],
);

/// Catalogue factice : `artist` répond selon la carte posée par le test
/// (absent → l'appel reste en vol, chargement déterministe) ; `search` peut
/// servir la navigation bout en bout.
class _FakeCatalogRepository implements MusicCatalogRepository {
  final calls = <String>[];

  Map<String, Result<ArtistDetail, Failure>> artistResults = {};

  Result<SearchPage, Failure>? searchResult;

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
  Future<Result<SearchPage, Failure>> search(String query, {int page = 0}) {
    final result = searchResult;
    if (result == null) {
      return Completer<Result<SearchPage, Failure>>().future;
    }
    return Future.value(result);
  }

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

/// Dépôt de téléchargement au transfert **retenu** : la file reste visible
/// pendant toute l'observation ; l'annulation conclut le transfert.
class _GatedDownloadRepository extends FakeDownloadRepository {
  _GatedDownloadRepository(this.gate);

  final Completer<void> gate;

  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) async {
    await gate.future;
    return const Err<DownloadedTrack, Failure>(
      DownloadFailure(DownloadFailureReason.cancelled),
    );
  }
}

/// Harnais SANS routeur (montage de composant) : catalogue + contrôleur
/// player + dépôts hors-ligne réels, comme la production.
Widget _harness(
  _FakeCatalogRepository repo, {
  FakeDownloadRepository? downloads,
  FakePlaybackEngine? engine,
}) {
  final playback = engine ?? FakePlaybackEngine();
  addTearDown(playback.close);
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  return ProviderScope(
    overrides: [
      searchRepositoryProvider.overrideWithValue(repo),
      playbackEngineProvider.overrideWithValue(playback),
      likedArtistsRepositoryProvider.overrideWithValue(
        FakeLikedArtistsRepository(),
      ),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
      ...buildPlaylistOverrides(database: database),
      downloadsRepositoryProvider.overrideWithValue(
        downloads ?? FakeDownloadRepository(),
      ),
    ],
    child: app(const ArtistScreen(artistId: 'a1')),
  );
}

/// Montage routé bout en bout : vraie route `/artist/:id` du routeur, via
/// `AnymusicApp` (composition identique à la production, overrides de test).
Widget _routedApp(
  _FakeCatalogRepository repo, {
  String initialLocation = '/artist/a1',
  FakePlaybackEngine? engine,
}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final playback = engine ?? FakePlaybackEngine();
  addTearDown(playback.close);
  return ProviderScope(
    overrides: [
      searchRepositoryProvider.overrideWithValue(repo),
      playbackEngineProvider.overrideWithValue(playback),
      likedArtistsRepositoryProvider.overrideWithValue(
        FakeLikedArtistsRepository(),
      ),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
      ...buildPlaylistOverrides(database: database),
      downloadsRepositoryProvider.overrideWithValue(FakeDownloadRepository()),
    ],
    child: AnymusicApp(
      key: ValueKey<String>(initialLocation),
      initialLocation: initialLocation,
    ),
  );
}

Future<void> _flush(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 10));
  }
}

ProviderContainer _container(WidgetTester t, Finder scope) =>
    ProviderScope.containerOf(t.element(scope));

void main() {
  artistUiTest(
    'succès : en-tête image + nom, tuiles morceau avec téléchargement',
    (t) async {
      final repo = _FakeCatalogRepository()
        ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
      await t.pumpWidget(_harness(repo));
      await _flush(t);

      expect(find.byKey(const Key('artist-screen')), findsOneWidget);
      expect(find.byKey(const Key('artist-name')), findsOneWidget);
      expect(find.byKey(const Key('artist-name')), findsOneWidget);
      expect(
        find.text('Adele'),
        findsWidgets,
        reason: 'nom + liens des tuiles',
      );
      expect(find.byKey(const Key('artist-image')), findsOneWidget);
      expect(
        find.byKey(const Key('artist-back')),
        findsOneWidget,
        reason: 'retour contextuel accessible',
      );
      // Les morceaux portent la tuile du kit : pochette, métadonnées,
      // téléchargement individuel.
      expect(find.byType(SongTile), findsNWidgets(2));
      expect(find.byType(DownloadButton), findsNWidgets(2));
      // « Skyfall » est porté une seule fois par la tuile du kit : le titre
      // seul (rangée AnyMusic, sans ligne album) ; « Rolling in the Deep »
      // (sans album) une seule fois aussi.
      expect(find.text('Skyfall'), findsOneWidget);
      expect(find.text('Rolling in the Deep'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  artistUiTest('menu de rangée E-24 : bouton ⋮ par tuile, 4 actions réelles', (
    t,
  ) async {
    final repo = _FakeCatalogRepository()
      ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
    await t.pumpWidget(_harness(repo));
    await _flush(t);

    final menus = find.byKey(const Key('song-tile-menu'));
    expect(menus, findsNWidgets(2), reason: 'un ⋮ par tuile morceau');

    await t.tap(menus.first);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Lire ensuite'), findsOneWidget);
    expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
    expect(find.text("J'aime"), findsOneWidget);
    expect(find.text('Ajouter à la playlist'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  artistUiTest(
    'mini-lecteur : absent sans morceau, présent avec un morceau en lecture',
    (t) async {
      // Le mini-lecteur doit suivre l'utilisateur SUR les écrans poussés
      // (spec mini-lecteur 2026-10-25 : partout sauf /player) — la fiche
      // artiste est hors coquille, comme le détail de playlist.
      final repo = _FakeCatalogRepository()
        ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
      await t.pumpWidget(_harness(repo));
      await _flush(t);

      expect(
        find.byKey(const Key('mini-player')),
        findsNothing,
        reason: 'aucun morceau en lecture : pas de barre fantôme',
      );

      final container = _container(t, find.byType(ArtistScreen));
      await container
          .read(playerControllerProvider.notifier)
          .playSong(_skyfall);
      final engine = container.read(playbackEngineProvider);
      engine as FakePlaybackEngine;
      engine.emitProcessingState(PlaybackProcessingState.ready);
      engine.emitPlaying(true);
      await _flush(t);

      expect(
        find.byKey(const Key('mini-player')),
        findsOneWidget,
        reason: 'le mini-lecteur est monté sur la fiche artiste',
      );
      expect(t.takeException(), isNull, reason: 'aucun débordement');
    },
  );

  artistUiTest('image manquante : repli logo (jamais une case blanche)', (
    t,
  ) async {
    final repo = _FakeCatalogRepository()
      ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(
        ArtistDetail(id: 'a1', name: 'Adele', topSongs: [_skyfall]),
      );
    await t.pumpWidget(_harness(repo));
    await _flush(t);
    expect(find.byType(AppLogo), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  artistUiTest('bio fournie : affichée ; bio absente : rien inventé', (
    t,
  ) async {
    final repo = _FakeCatalogRepository()
      ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
    await t.pumpWidget(_harness(repo));
    await _flush(t);
    expect(find.byKey(const Key('artist-bio')), findsOneWidget);
    expect(find.text('British singer.'), findsOneWidget);

    final sansBio = _FakeCatalogRepository()
      ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetailSansBio);
    await t.pumpWidget(_harness(sansBio));
    await _flush(t);
    expect(find.byKey(const Key('artist-bio')), findsNothing);
    expect(t.takeException(), isNull);
  });

  artistUiTest('chargement : état visible, aucun contenu fantôme', (t) async {
    final repo = _FakeCatalogRepository();
    await t.pumpWidget(_harness(repo));
    await t.pump();
    expect(find.byKey(const Key('artist-loading')), findsOneWidget);
    expect(find.byKey(const Key('artist-name')), findsNothing);
    expect(t.takeException(), isNull);
  });

  artistUiTest('échec typé : état erreur + Réessayer ramène le contenu', (
    t,
  ) async {
    final repo = _FakeCatalogRepository()
      ..artistResults['a1'] = const Err<ArtistDetail, Failure>(
        NoConnectionFailure(),
      );
    await t.pumpWidget(_harness(repo));
    await _flush(t);

    expect(find.byKey(const Key('artist-error')), findsOneWidget);
    expect(
      find.textContaining('Aucune connexion'),
      findsOneWidget,
      reason: 'message issu de la table déclarée (aucun texte inventé ici)',
    );

    // Le catalogue répond désormais : « Réessayer » invalide la famille,
    // le nouvel appel porte la vraie fiche.
    repo.artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
    await t.tap(find.text('Réessayer'));
    await _flush(t);
    expect(find.byKey(const Key('artist-error')), findsNothing);
    expect(find.byKey(const Key('artist-name')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  artistUiTest(
    'lecture : tap sur la deuxième tuile lance setQueue(tout, départ à l index)',
    (t) async {
      final engine = FakePlaybackEngine();
      final repo = _FakeCatalogRepository()
        ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
      await t.pumpWidget(_harness(repo, engine: engine));
      await _flush(t);

      // Le tap passe par le titre : la ligne d'artistes du kit est
      // cliquable elle-même (elle pousserait /artist — hors propos de ce
      // test, et ce harnais n'a pas de routeur).
      final secondTitle = find
          .descendant(
            of: find.byType(SongTile).at(1),
            matching: find.text('Rolling in the Deep'),
          )
          .first;
      await t.tap(secondTitle);
      await _flush(t);

      final container = _container(t, find.byType(ArtistScreen));
      final player = container.read(playerControllerProvider);
      expect(player.queue.map((s) => s.id), const ['WQhKX4KX', 'other-id']);
      expect(
        player.currentIndex,
        1,
        reason: 'la tuile touchée démarre la file',
      );
      expect(t.takeException(), isNull);
    },
  );

  artistUiTest(
    '« Télécharger les morceaux » : file annoncée (fait/total) + annulation',
    (t) async {
      final repo = _FakeCatalogRepository()
        ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(
          _kDetailSansBio,
        );
      // Transfert retenu : la file reste observée pendant le test.
      final gate = Completer<void>();
      final downloads = _GatedDownloadRepository(gate);
      await t.pumpWidget(_harness(repo, downloads: downloads));
      await _flush(t);

      expect(find.byKey(const Key('artist-download')), findsOneWidget);
      await t.tap(find.byKey(const Key('artist-download')));
      await _flush(t);

      expect(
        find.byKey(const Key('artist-queue-status')),
        findsOneWidget,
        reason: 'file indiquée par un compteur réel (fait/total)',
      );
      expect(
        find.byKey(const Key('artist-queue-cancel')),
        findsOneWidget,
        reason: 'annulation de la file accessible',
      );

      await t.tap(find.byKey(const Key('artist-queue-cancel')));
      gate.complete();
      await _flush(t);
      expect(
        find.byKey(const Key('artist-queue-status')),
        findsNothing,
        reason: 'la file levée disparaît — jamais un indicateur résiduel',
      );
      expect(t.takeException(), isNull);
    },
  );

  artistUiTest(
    'aucun morceau : état vide honnête, aucune promesse de lecture',
    (t) async {
      final repo = _FakeCatalogRepository()
        ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(
          ArtistDetail(id: 'a1', name: 'Adele'),
        );
      await t.pumpWidget(_harness(repo));
      await _flush(t);
      expect(find.byKey(const Key('artist-empty')), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  artistUiTest(
    'cible retour et cible file d attente ≥ 44 px (Windows → densité compacte)',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        final repo = _FakeCatalogRepository()
          ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
        await t.pumpWidget(_harness(repo));
        await _flush(t);

        expect(
          t.getSize(find.byKey(const Key('artist-back'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'retour ≥ 44 px sous Windows',
        );
        expect(
          t.getSize(find.byKey(const Key('artist-download'))).height,
          greaterThanOrEqualTo(44),
          reason: 'télécharger les morceaux ≥ 44 px',
        );
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  for (final size in const [(360.0, 640.0), (800.0, 900.0), (1440.0, 900.0)]) {
    artistUiTest('fiche artiste à ${size.$1.toInt()} px : aucun débordement', (
      t,
    ) async {
      t.view.physicalSize = Size(size.$1, size.$2);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);

      final repo = _FakeCatalogRepository()
        ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
      await t.pumpWidget(_harness(repo));
      await _flush(t);

      expect(
        t.takeException(),
        isNull,
        reason: 'aucun débordement à la largeur ${size.$1}',
      );
    });
  }

  artistUiTest(
    'reduced motion : chargement statique, zéro animation en attente',
    (t) async {
      final repo = _FakeCatalogRepository();
      // Le moteur est surchargé comme partout ailleurs : `ArtistScreen`
      // observe l'état lecture (mini-lecteur) et le contrôleur lit son
      // moteur dès sa construction — en production il est toujours monté
      // (`main.dart`), un montage sans surcharge n'est pas représentatif.
      final engine = FakePlaybackEngine();
      addTearDown(engine.close);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            searchRepositoryProvider.overrideWithValue(repo),
            playbackEngineProvider.overrideWithValue(engine),
          ],
          child: app(
            const MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: ArtistScreen(artistId: 'a1'),
            ),
          ),
        ),
      );
      // Le catalogue n'a rien répondu : l'état de chargement est stable.
      await t.pump();
      expect(find.byKey(const Key('static-loading-indicator')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(t.hasRunningAnimations, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  group('routée bout en bout (route /artist/:id réelle, pas de stub)', () {
    artistUiTest(
      'depuis une tuile de recherche : la route réelle est poussée, le lecteur '
      'l est depuis la fiche',
      (t) async {
        final engine = FakePlaybackEngine();
        final repo = _FakeCatalogRepository()
          ..searchResult = const Ok<SearchPage, Failure>(
            SearchPage(songs: [_skyfall], total: 1, page: 0),
          )
          ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
        await t.pumpWidget(
          _routedApp(repo, engine: engine, initialLocation: '/search'),
        );
        await _flush(t);

        // Recherche remplie jusqu'au résultat (debounce réel).
        await t.enterText(find.byKey(const Key('search-field')), 'adele');
        await t.pump(_debounce);
        await t.pumpAndSettle();
        // « Skyfall » est porté une seule fois par la tuile du kit : le
        // titre seul (rangée AnyMusic, sans ligne album).
        expect(find.text('Skyfall'), findsOneWidget);

        // Le lien artiste pousse la VRAIE route (aucun stub).
        final link = find.byKey(const Key('artist-link-Adele'));
        expect(link, findsOneWidget);
        await t.tap(link);
        await t.pumpAndSettle();
        expect(find.byType(ArtistScreen), findsOneWidget);

        // Tap sur la première tuile → file + écran lecteur poussé. Le tap
        // passe par le titre (premier Text du morceau dans la fiche) : la
        // ligne d'artistes de la tuile est cliquable de son côté (elle
        // pousserait /artist, et son propre « Skyfall » texte ferait
        // ambiguity).
        final firstTitle = find
            .descendant(
              of: find.byType(ArtistScreen),
              matching: find.text('Skyfall'),
            )
            .first;
        await t.tap(firstTitle);
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        expect(
          find.byType(PlayerScreen),
          findsOneWidget,
          reason: 'la route /player est poussée par-dessus la fiche',
        );

        // Retour par la barre du lecteur : la fiche est rendue à nouveau.
        await t.tap(find.byKey(const Key('player-back')));
        await t.pumpAndSettle();
        expect(find.byType(ArtistScreen), findsOneWidget);

        // Retour par la barre de la fiche : pop vers la recherche, résultats
        // conservés (branche d'origine intacte).
        await t.tap(find.byKey(const Key('artist-back')));
        await t.pumpAndSettle();
        expect(find.byType(ArtistScreen), findsNothing);
        expect(
          find.descendant(
            of: find.byType(SearchScreen),
            matching: find.text('Skyfall'),
          ),
          findsOneWidget,
          reason: "la branche d'origine a gardé ses résultats (titre seul)",
        );
        expect(t.takeException(), isNull);
      },
    );

    artistUiTest(
      'deep link /artist/a1 sans page au-dessus : le retour ramène aux '
      'playlists (jamais un cul-de-sac)',
      (t) async {
        final repo = _FakeCatalogRepository()
          ..artistResults['a1'] = const Ok<ArtistDetail, Failure>(_kDetail);
        await t.pumpWidget(_routedApp(repo, initialLocation: '/artist/a1'));
        await _flush(t);
        expect(find.byType(ArtistScreen), findsOneWidget);

        await t.tap(find.byKey(const Key('artist-back')));
        await t.pumpAndSettle();
        expect(find.byType(PlaylistsScreen), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    artistUiTest(
      'deep link /artist avec erreur catalogue : état erreur rendu, écran '
      'jamais blanc',
      (t) async {
        final repo = _FakeCatalogRepository()
          ..artistResults['inconnu'] = const Err<ArtistDetail, Failure>(
            NotFoundFailure('inconnu'),
          );
        await t.pumpWidget(
          _routedApp(repo, initialLocation: '/artist/inconnu'),
        );
        await _flush(t);
        expect(find.byType(ArtistScreen), findsOneWidget);
        expect(find.byKey(const Key('artist-error')), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  });
}
