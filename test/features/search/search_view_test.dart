// Tests de la vue de recherche (plan Phase C, tâche 5 ; refonte Liquid Glass
// 2026-10-20, tâche 7) : les états visibles (invite, chargement, résultats,
// vide, erreur) sur repository surchargé — jamais de réseau réel, jamais de
// contenu inventé hors ligne. Tâche 7 : résultats produits par la **SongTile
// du kit partagé** (pochette, artistes cliquables, album/année/durée,
// bouton de téléchargement), affordance d'ajout à une playlist (feuille en
// verre), états vides porteurs du logo, lecture + navigation au lecteur via
// un GoRouter de TEST (la route `/artist/:id` réelle arrive en tâche 9).
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/glass_theme.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:anymusic/features/search/search_view.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app.dart';
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../player/fake_playback_engine.dart';

/// Le debounce que les tests pincent à la milliseconde près.
const Duration _debounce = Duration(milliseconds: 250);

const Song _skyfall = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
);

/// Morceau complet : album/année/durée — vérifie la ligne de métadonnées.
const Song _complete = Song(
  id: 'song-complete',
  title: 'Complete',
  artists: ['Artist'],
  artistIds: ['x1'],
  albumName: 'Two',
  year: '2016',
  durationSeconds: 286,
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

/// Montage SANS routeur (comportement du motif d'origine) : lecture sans
/// navigation (nav conditionnée à `GoRouter.maybeOf`).
Widget _harness(MusicCatalogRepository repo) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  return ProviderScope(
    overrides: [
      searchRepositoryProvider.overrideWithValue(repo),
      downloadsRepositoryProvider.overrideWithValue(FakeDownloadRepository()),
      playlistRepositoryProvider.overrideWithValue(
        DriftPlaylistRepository(database),
      ),
    ],
    child: app(const SearchView()),
  );
}

/// Routeur de TEST : uniquement l'hôte, une route `player` factice et une
/// route `artist` factice (la vraie arrive en tâche 9 — pattern de
/// `artist_links_test.dart`).
GoRouter _testRouter(Widget host) => GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (context, state) => host),
    GoRoute(
      name: 'player',
      path: '/player',
      builder: (context, state) =>
          const Text('player', key: Key('player-screen')),
    ),
    GoRoute(
      name: 'artist',
      path: '/artist/:id',
      builder: (context, state) => Text(
        'artist:${state.pathParameters['id']}',
        key: const Key('artist-screen'),
      ),
    ),
  ],
);

/// Montage ROUTÉ : dépôts de playlists (Drift réel, mémoire) et de
/// téléchargements (faux) surchargés — la SongTile des résultats porte tous
/// deux à travers ses fondations — avec le moteur et le résolveur factices
/// de la feature lecteur.
Widget _routerHarness(
  Widget host,
  MusicCatalogRepository repo, {
  FakeDownloadRepository? downloads,
  bool withPlaylists = true,
}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final engine = FakePlaybackEngine();
  addTearDown(engine.close);
  return LiquidGlassWidgets.wrap(
    child: ProviderScope(
      overrides: [
        searchRepositoryProvider.overrideWithValue(repo),
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(
          FakeStreamResolver.resolving(kFakeStream),
        ),
        downloadsRepositoryProvider.overrideWithValue(
          downloads ?? FakeDownloadRepository(),
        ),
        if (withPlaylists)
          playlistRepositoryProvider.overrideWithValue(
            DriftPlaylistRepository(database),
          ),
      ],
      child: MaterialApp.router(
        theme: buildAnymusicTheme(AnymusicAppearance.standard),
        routerConfig: _testRouter(host),
      ),
    ),
    theme: buildAnymusicGlassTheme(quality: GlassQuality.minimal),
    brightnessResolver: Theme.maybeBrightnessOf,
  );
}

void main() {
  /// [testWidgets] adossé à la clôture propre de l'arbre (pattern projet) :
  /// un test qui a ouvert un **watch Drift** (franchement, la feuille
  /// « ajouter à une playlist » observe le dépôt) déclenche, à la
  /// destruction, le timer zéro de `StreamQueryStore.markAsClosed` —
  /// l'invariant du harnais échoue s'il reste pendu en fin de test. On
  /// démonte DONC l'arbre dans le corps, on laisse un tour d'horloge, et une
  /// exception du corps est relancée après ce nettoyage.
  void uiTest(String description, Future<void> Function(WidgetTester t) body) {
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

  uiTest('typing shows loading then results', (t) async {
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
    expect(
      find.byKey(const Key('song-tile')),
      findsOneWidget,
      reason: 'tâche 7 : les résultats sont des SongTile du kit',
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(t.takeException(), isNull);
  });

  uiTest('recherche validée : proposée champ vide, puis relancée', (t) async {
    SharedPreferences.setMockInitialValues({});
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_harness(fake));
    await t.enterText(find.byKey(const Key('search-field')), 'adele');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([_skyfall])));
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('search-clear')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('search-history-adele')));
    await t.pump(_debounce);
    expect(fake.queries, ['adele', 'adele']);
    fake.completeLast(Ok(_page([_skyfall])));
    await t.pumpAndSettle();
    expect(find.text('Skyfall'), findsOneWidget);

    await t.tap(find.byKey(const Key('search-clear')));
    await t.pumpAndSettle();
    await t.tap(find.text('Tout effacer'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('search-history')), findsNothing);
    expect(find.text('Que voulez-vous écouter ?'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('error state shows message and retry invokes repository once', (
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

  uiTest('no results shows empty state with the AnyMusic logo', (t) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_harness(fake));

    await t.enterText(find.byKey(const Key('search-field')), 'zzz');
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([])));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('search-empty')), findsOneWidget);
    expect(
      find.byType(AppLogo),
      findsOneWidget,
      reason: 'tâche 7 : l état vide porte le logo de l app',
    );
    expect(
      find.byKey(const Key('song-tile')),
      findsNothing,
      reason: 'aucun contenu inventé',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('offline shows explicit error, never invented content', (t) async {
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
    expect(find.byKey(const Key('song-tile')), findsNothing);
    expect(find.text('Skyfall'), findsNothing, reason: 'aucun titre inventé');
    expect(t.takeException(), isNull);
  });

  uiTest(
    'avant toute saisie : invite honnête avec logo, aucun contenu fabriqué',
    (t) async {
      final fake = _FakeCatalogRepository();
      await t.pumpWidget(_harness(fake));

      expect(find.byKey(const Key('search-field')), findsOneWidget);
      expect(find.byKey(const Key('search-empty')), findsNothing);
      expect(
        find.byType(AppLogo),
        findsOneWidget,
        reason: 'tâche 7 : l invite porte le logo, jamais un écran mur',
      );
      expect(find.byKey(const Key('song-tile')), findsNothing);
      expect(fake.queries, isEmpty, reason: 'aucun appel réseau à l ouverture');
      expect(t.takeException(), isNull);
    },
  );

  uiTest('resultats : SongTile complète — métadonnées, durée et '
      'bouton de téléchargement', (t) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_routerHarness(const SearchView(), fake));

    await t.enterText(find.byKey(const Key('search-field')), 'artist');
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([_complete, _skyfall])));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('song-tile')), findsNWidgets(2));
    expect(find.text('Complete'), findsOneWidget);
    // Rangée AnyMusic : ni album ni année dans la ligne — artistes seulement.
    expect(
      find.text('Two'),
      findsNothing,
      reason: 'aucune ligne album dans la rangée (look AnyMusic)',
    );
    expect(find.text('2016'), findsNothing);
    expect(
      find.text('4:46'),
      findsOneWidget,
      reason: 'durée à droite, format m:ss unique',
    );
    expect(find.text('Skyfall'), findsOneWidget);
    // Skyfall n'a NI album NI année NI durée : segments omis, jamais des « — »
    // inventés.
    expect(
      find.descendant(
        of: find.byKey(const Key('song-tile')),
        matching: find.textContaining(' — '),
      ),
      findsNothing,
      reason: 'aucun séparateur inventé pour un segment absent',
    );
    expect(
      find.text('4:46'),
      findsOneWidget,
      reason: 'une seule durée : celle du morceau complet',
    );

    final download = find.byKey(const Key('song-download'));
    expect(
      download,
      findsNWidgets(2),
      reason: 'tâche 7 : chaque rangée de recherche porte le bouton de téléchargement',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('menu de rangée : cible ≥ 44 px, rôle button, ouvre les 4 actions '
      'puis la feuille « Ajouter à la playlist »', (t) async {
    final fake = _FakeCatalogRepository();
    final downloads = FakeDownloadRepository();
    await t.pumpWidget(
      _routerHarness(const SearchView(), fake, downloads: downloads),
    );

    await t.enterText(find.byKey(const Key('search-field')), 'adele');
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([_skyfall])));
    await t.pumpAndSettle();

    final menu = find.byKey(const Key('song-tile-menu'));
    expect(
      menu,
      findsOneWidget,
      reason: 'E-24 : chaque rangée porte le bouton ⋮',
    );
    expect(
      t.getSize(menu).shortestSide,
      greaterThanOrEqualTo(44),
      reason: 'cible tactile ≥ 44 px',
    );
    final semantics = t.getSemantics(menu);
    expect(semantics.flagsCollection.isButton, isTrue, reason: 'rôle button');

    await t.tap(menu);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Lire ensuite'), findsOneWidget);
    expect(find.text('Ajouter à la playlist'), findsOneWidget);

    await t.tap(find.text('Ajouter à la playlist'));
    // `pumpAndSettle` ne s'applique pas ici : la feuille en verre minimal
    // garde un pulse résiduel, on pousse des cadres explicites.
    await t.pump(); // ferme le menu, lance l'animation de la route
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(
      find.byKey(const Key('add-to-playlist-sheet')),
      findsOneWidget,
      reason: 'le menu ouvre la vraie feuille d ajout',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('tap sur un résultat : lecture et route /player poussee', (t) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_routerHarness(const SearchView(), fake));

    await t.enterText(find.byKey(const Key('search-field')), 'adele');
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([_skyfall])));
    await t.pumpAndSettle();

    // Le tap passe par le TITRE : le centre de la rangée tombe dans la
    // ligne de métadonnées (liens artistes), qui intercepte légitimement le
    // point au centre — le titre reste la zone « lecture ».
    await t.tap(find.text('Skyfall'));
    await t.pumpAndSettle();

    expect(
      find.byKey(const Key('player-screen')),
      findsOneWidget,
      reason: 'la route /player est poussée au-dessus de la recherche',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('les artistes d’une rangée ne sont pas cliquables', (t) async {
    final fake = _FakeCatalogRepository();
    await t.pumpWidget(_routerHarness(const SearchView(), fake));

    await t.enterText(find.byKey(const Key('search-field')), 'adele');
    await t.pump(_debounce);
    fake.completeLast(Ok(_page([_skyfall])));
    await t.pumpAndSettle();

    await t.tap(find.text('Adele'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('artist-screen')), findsNothing);
    expect(
      find.byKey(const Key('player-screen')),
      findsOneWidget,
      reason: 'toute la rangée lance le titre',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('360 / 800 / 1440 px : la vue de recherche ne déborde pas', (t) async {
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

  uiTest('champ de recherche : cible tactile >= 44 px et sémantique', (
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
