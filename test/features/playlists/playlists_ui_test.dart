// Tests widget de la feature playlists (tâche 5 puis refonte Liquid Glass
// 2026-10-20, tâche 7) : écran de liste (Liked Songs visible d'emblée,
// création/renommage via la **feuille en verre**, suppression via
// [GlassDialog]), pochettes (cœur-or Liked, cover du premier morceau,
// monogramme), écran de détail (en-tête, file de téléchargement — indicateur
// + annulation —, rangées SongTile, réordonnancement, lecture, retrait),
// feuilles d'ajout réutilisables. Cibles ≥ 44 px, sémantique (rôle +
// libellé), largeurs 360 / 800 / 1440 px sans débordement, jetons du design
// system seule source de style.
//
// Montage = production : vrai thème AnyMusic, dépôt Drift réel sur base
// **mémoire réelle**, dépôt de téléchargement remplacé par un faux
// (SongTile intègre le bouton de téléchargement), faux moteur et faux
// résolveur — aucun réseau, aucun media_kit. Chaque `pumpWidget` ouvre une
// base fraîche — les seeds d'un test ne contaminent aucun autre.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../../shared/find_icon.dart';

import 'package:flutter_mingcute/flutter_mingcute.dart';

import '../player/fake_playback_engine.dart';

const Song kSongA = Song(id: 'song-a', title: 'Skyfall', artists: ['Adele']);
const Song kSongB = Song(
  id: 'song-b',
  title: 'Rolling in the Deep',
  artists: ['Adele'],
);
const Song kSongC = Song(id: 'song-c', title: 'Chandelier', artists: ['Sia']);

/// Morceau porteur d'une pochette et d'album/année — alimente le test de
/// couverture de playlist (pochette du premier morceau).
const Song kSongCovered = Song(
  id: 'song-cov',
  title: 'Island',
  artists: ['Zed'],
  albumName: 'Two',
  year: '2016',
  coverUrl: 'https://cdn.anymusic.test/cover.jpg',
);

/// Harnais = montage production : dépôt Drift **réel** (base mémoire) +
/// dépôt de téléchargement factice + moteur/résolveur factices, refermés/à
/// disposition en fin de test. Les surcharges sont construites ici sans
/// nommer le type `Override` — `flutter_riverpod` 3.x ne l'exporte pas,
/// l'inférence de type suffit.
Widget _harness(Widget child, {FakeDownloadRepository? downloads}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final engine = FakePlaybackEngine();
  addTearDown(engine.close);
  return ProviderScope(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(
        DriftPlaylistRepository(database),
      ),
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
      downloadsRepositoryProvider.overrideWithValue(
        downloads ?? FakeDownloadRepository(),
      ),
    ],
    child: app(child),
  );
}

/// Montage sans animation : `disableAnimations` posé par le `builder` de
/// `MaterialApp` — seule porte qui l'atteint réellement sous le MaterialApp.
Widget _noMotionHarness(Widget child) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final engine = FakePlaybackEngine();
  addTearDown(engine.close);
  return ProviderScope(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(
        DriftPlaylistRepository(database),
      ),
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
      downloadsRepositoryProvider.overrideWithValue(FakeDownloadRepository()),
    ],
    child: MaterialApp(
      theme: buildAnymusicTheme(AnymusicAppearance.standard),
      builder: (context, routeChild) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: routeChild!,
      ),
      home: Directionality(textDirection: TextDirection.ltr, child: child),
    ),
  );
}

/// Conteneur Riverpod de l'écran monté.
ProviderContainer _container(WidgetTester t, Finder screen) =>
    ProviderScope.containerOf(t.element(screen));

/// Dépôt dont le watch de **chargement** échoue (flux en erreur) — cas
/// homologue de l'échec de lecture des téléchargements
/// (`StateView.error` + « Réessayer »). Les opérations CRUD ne sont pas
/// appelées par ce scénario : une implémentation qui les refuse les yeux
/// fermés empêche tout contenu d'être inventé.
class _FailingLoadRepository implements PlaylistRepository {
  @override
  Stream<List<Playlist>> watchAll() => Stream<List<Playlist>>.error(
    const PlaylistFailure(PlaylistFailureReason.unknown),
  );

  @override
  Stream<List<Song>> songs(String playlistId) =>
      const Stream<List<Song>>.empty();

  @override
  Future<Result<Playlist, Failure>> create(String name) =>
      throw UnimplementedError('hors scénario');

  @override
  Future<Result<Playlist, Failure>> rename(String id, String name) =>
      throw UnimplementedError('hors scénario');

  @override
  Future<Result<bool, Failure>> remove(String id) =>
      throw UnimplementedError('hors scénario');

  @override
  Future<Result<Playlist, Failure>> addSong(String playlistId, Song song) =>
      throw UnimplementedError('hors scénario');

  @override
  Future<Result<Playlist, Failure>> removeSong(
    String playlistId,
    String songId,
  ) => throw UnimplementedError('hors scénario');

  @override
  Future<Result<Playlist, Failure>> reorder(
    String playlistId,
    int from,
    int to,
  ) => throw UnimplementedError('hors scénario');

  @override
  Future<Result<Playlist, Failure>> getOrCreateLikedSongs() =>
      throw UnimplementedError('hors scénario');

  @override
  Future<Result<List<PlaylistTombstone>, Failure>> listTombstones() =>
      throw UnimplementedError('hors scénario');

  @override
  Future<Result<int, Failure>> putTombstone(
    String name,
    int deletedAt,
    String deletedBy,
  ) => throw UnimplementedError('hors scénario');

  @override
  Future<Result<int, Failure>> purgeTombstonesBefore(int cutoffMs) =>
      throw UnimplementedError('hors scénario');

  @override
  Future<Result<Playlist?, Failure>> applyRemoteState(
    RemoteStatePlanner planner,
  ) => throw UnimplementedError('hors scénario');
}

/// Harnais sur dépôt de chargement en erreur (moteur/résolveur factices, eux
/// aussi : l'écran n'y touche pas, la coquille thématisée les exige).
Widget _failingLoadHarness(Widget child) {
  final engine = FakePlaybackEngine();
  addTearDown(engine.close);
  return ProviderScope(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(_FailingLoadRepository()),
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
    ],
    child: app(child),
  );
}

/// Laisse le watch du dépôt publier (microtâches + quelques cadres).
Future<void> _flush(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 10));
  }
}

/// Titres des morceaux affichés, dans l'ordre de l'arbre (= ordre de liste).
/// Chaque rangée est une `PlaylistSongTile` : son premier [Text] descendant
/// qui n'est **pas** un glyphe d'icône est le **titre** (SFIcon rend un
/// `Text` de glyphe privé — jamais un titre —, la ligne de métadonnées
/// suit).
List<String> _titles(WidgetTester t) => [
  for (var i = 0; i < find.byType(PlaylistSongTile).evaluate().length; i++)
    t.widget<Text>(firstRealText(find.byType(PlaylistSongTile).at(i))).data ??
        '',
];

/// Crée [name] et ajoute [songs] via le contrôleur (persistance réelle).
Future<void> _seed(WidgetTester t, String name, List<Song> songs) async {
  final container = _container(t, find.byKey(const Key('playlists-screen')));
  final notifier = container.read(playlistsControllerProvider.notifier);
  final created = await notifier.create(name);
  final id = switch (created) {
    Ok(value: final playlist) => playlist.id,
    Err() => fail('création du seed impossible'),
  };
  for (final song in songs) {
    await notifier.addSong(id, song);
  }
  await _flush(t);
}

/// Ouvre la feuille de nom **en verre** et valide [name].
Future<void> _createThroughDialog(WidgetTester t, String name) async {
  await t.tap(find.byKey(const Key('playlists-create')));
  await t.pumpAndSettle();
  await t.enterText(find.byKey(const Key('playlist-name-field')), name);
  await t.tap(find.byKey(const Key('playlist-name-confirm')));
  // `pumpAndSettle` (et non quelques cadres) : la feuille en verre doit être
  // réellement détruite avant la suite, sinon son champ contient encore le
  // texte saisi et deux trouvailles portent le même libellé.
  await t.pumpAndSettle();
}

/// [testWidgets] adossé à la clôture propre de l'arbre, indispensable dès
/// qu'un test widget garde un **watch Drift** ouvert : à la résiliation d'un
/// flux de requête, Drift programme un `Timer(Duration.zero)`
/// (`StreamQueryStore.markAsClosed` — le package invite explicitement les
/// tests widget à fermer proprement), et l'invariant du framework échoue si ce
/// timer existe encore quand le contrôle de fin de test tourne.
///
/// On démonte donc l'arbre **dans** le corps du test (ce qui résilie le
/// watch), puis on laisse un tour d'horloge : le timer tombe et l'invariant
/// reste vérifié sur une base saine. Une exception du corps est **relancée
/// après** ce nettoyage — rien n'est masqué, aucun échec n'est absorbé.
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

void main() {
  group('écran des playlists', () {
    uiTest(
      'Liked Songs visible d emblée : cœur-or, compteur zéro, sans actions '
      'de renommage ni suppression',
      (t) async {
        await t.pumpWidget(_harness(const PlaylistsScreen()));
        await _flush(t);

        // Un seul contenu inventé toléré (spec §2) : Liked Songs, demandé au
        // montage (`getOrCreateLikedSongs`, idempotent). Aucun état vide.
        expect(
          find.byKey(const Key('playlists-empty')),
          findsNothing,
          reason: 'la présence du cœur d emblée exclut un état vide inventé',
        );
        expect(find.byType(PlaylistTile), findsOneWidget);

        final likedTile = find.ancestor(
          of: find.text('Liked Songs'),
          matching: find.byType(PlaylistTile),
        );
        expect(likedTile, findsOneWidget);
        expect(
          find.descendant(
            of: likedTile,
            matching: find.byKey(const Key('playlist-count')),
          ),
          findsOneWidget,
        );
        expect(
          t
              .widget<Text>(
                find.descendant(
                  of: likedTile,
                  matching: find.byKey(const Key('playlist-count')),
                ),
              )
              .data,
          '0 morceau',
        );
        expect(
          find.descendant(
            of: likedTile,
            matching: findIcon(MingCuteIcons.heartFill),
          ),
          findsOneWidget,
          reason: 'Liked Songs sans pochette → cœur doré (spec §5)',
        );
        expect(
          find.descendant(of: likedTile, matching: find.text('Liked Songs')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: likedTile,
            matching: find.byKey(const Key('playlist-rename')),
          ),
          findsNothing,
          reason: 'actions refusées par le dépôt → jamais montrées',
        );
        expect(
          find.descendant(
            of: likedTile,
            matching: find.byKey(const Key('playlist-delete')),
          ),
          findsNothing,
          reason: 'actions refusées par le dépôt → jamais montrées',
        );
        expect(t.takeException(), isNull);
      },
    );

    uiTest('création par la feuille en verre : nom normalisé affiché', (
      t,
    ) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);

      final create = find.byKey(const Key('playlists-create'));
      expect(
        t.getSize(create).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'cible tactile ≥ 44 px',
      );
      final createSemantics = t.getSemantics(create);
      expect(
        createSemantics.flagsCollection.isButton,
        isTrue,
        reason: 'rôle button',
      );
      expect(createSemantics.label, contains('Créer'));

      await _createThroughDialog(t, '  Road trip  ');

      expect(find.text('Road trip'), findsOneWidget, reason: 'nom normalisé');
      expect(
        find.byType(PlaylistTile),
        findsNWidgets(2),
        reason: 'Liked + Road',
      );
      expect(t.takeException(), isNull);
    });

    uiTest(
      'échec de chargement : StateView.error + Réessayer, jamais l état vide',
      (t) async {
        // Homogénéité exigée par le brief §1 (fix-round T6) : le cas est
        // exactement celui des téléchargements — échec de chargement → page
        // d'erreur avec « Réessayer ». Curieusement, Liked Songs est alors
        // aussi refusé (même dépôt) : aucune donnée n'est inventée, la page
        // d'erreur seule reste affichée.
        await t.pumpWidget(_failingLoadHarness(const PlaylistsScreen()));
        await _flush(t);

        expect(
          find.byKey(const Key('playlists-error')),
          findsOneWidget,
          reason: 'flux de chargement en erreur → page d erreur, jamais un état vide',
        );
        expect(
          find.byKey(const Key('playlists-empty')),
          findsNothing,
          reason: 'l état vide honnête suppose un chargement réussi',
        );
        expect(
          find.text('Réessayer'),
          findsOneWidget,
          reason: 'action de nouvelle tentative explicite',
        );
        expect(
          find.textContaining('erreur'),
          findsWidgets,
          reason: 'message lisible depuis la table de la feature',
        );

        await t.tap(find.text('Réessayer'));
        await _flush(t);

        expect(
          find.byKey(const Key('playlists-error')),
          findsOneWidget,
          reason: 'la nouvelle tentative re-subcrit au flux, toujours en erreur ici',
        );
        expect(t.takeException(), isNull);
      },
    );

    uiTest('renommer et supprimer depuis la liste (verre)', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _createThroughDialog(t, 'Route');

      final item = find.ancestor(
        of: find.text('Route'),
        matching: find.byType(PlaylistTile),
      );
      expect(item, findsOneWidget);

      final rename = find.descendant(
        of: item,
        matching: find.byKey(const Key('playlist-rename')),
      );
      expect(
        t.getSize(rename).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'cible ≥ 44 px',
      );
      final renameSemantics = t.getSemantics(rename);
      expect(
        renameSemantics.flagsCollection.isButton,
        isTrue,
        reason: 'rôle button',
      );
      expect(renameSemantics.label, contains('Renommer'));

      await t.tap(rename);
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('playlist-name-field')),
        'Grand voyage',
      );
      await t.tap(find.byKey(const Key('playlist-name-confirm')));
      await t.pumpAndSettle();

      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Grand voyage'),
            matching: find.byType(PlaylistTile),
          ),
          matching: find.text('Grand voyage'),
        ),
        findsOneWidget,
        reason: 'le nom affiché vient bien de la carte, feuille refermée',
      );

      final remove = find.descendant(
        of: find.ancestor(
          of: find.text('Grand voyage'),
          matching: find.byType(PlaylistTile),
        ),
        matching: find.byKey(const Key('playlist-delete')),
      );
      expect(
        t.getSize(remove).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'cible ≥ 44 px',
      );
      expect(
        t.getSemantics(remove).label,
        contains('Supprimer'),
        reason: 'libellé = action + cible',
      );

      // Suppression avec confirmation en verre : l'appui ne supprime PAS —
      // c'est l'action « Supprimer » du [GlassDialog] qui le fait.
      await t.tap(remove);
      await t.pumpAndSettle();
      expect(
        find.text('Supprimer la playlist ?'),
        findsOneWidget,
        reason: 'GlassDialog de confirmation',
      );
      expect(
        find.descendant(
          of: find.text('Supprimer la playlist ?'),
          matching: find.textContaining('Grand voyage'),
        ),
        findsNothing,
      );

      // Annuler d'abord : jamais de suppression sans validation.
      await t.tap(find.text('Annuler'));
      await t.pumpAndSettle();
      expect(
        find.ancestor(
          of: find.text('Grand voyage'),
          matching: find.byType(PlaylistTile),
        ),
        findsOneWidget,
        reason: 'la carte survit à l annulation',
      );

      await t.tap(find.byKey(const Key('playlist-delete')));
      await t.pumpAndSettle();
      await t.tap(find.text('Supprimer'));
      await _flush(t);

      expect(
        find.ancestor(
          of: find.text('Grand voyage'),
          matching: find.byType(PlaylistTile),
        ),
        findsNothing,
        reason: 'suppression confirmée → la carte disparaît',
      );
      expect(
        find.byType(PlaylistTile),
        findsOneWidget,
        reason: 'Liked Songs reste, jamais un fantôme',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('nom refusé par le dépôt : échec publié, feuille ouverte', (
      t,
    ) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);

      // 101 caractères : au-delà de la borne du schéma → `invalid_name`
      // remonté par le dépôt et affiché, jamais un crash ni un nom tronqué.
      await t.tap(find.byKey(const Key('playlists-create')));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const Key('playlist-name-field')),
        'x' * 101,
      );
      await t.tap(find.byKey(const Key('playlist-name-confirm')));
      await _flush(t);

      expect(
        find.byKey(const Key('playlist-name-error')),
        findsOneWidget,
        reason: 'message lisible depuis la table de la feature',
      );
      // Depuis le correctif « échec rendu », ce message existe en double —
      // feuille ouverte ET bandeau de l'écran. On lit donc chaque surface
      // par sa clé plutôt que globalement (assertion plus précise, jamais
      // affaiblie).
      expect(
        t.widget<Text>(find.byKey(const Key('playlist-name-error'))).data,
        contains('100'),
        reason: 'la feuille affiche le message de la table',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('playlists-screen')),
          matching: find.textContaining('100'),
        ),
        findsOneWidget,
        reason: 'et l écran rend aussi l échec (bandeau), jamais silencieux',
      );
      expect(
        find.byType(PlaylistTile),
        findsOneWidget,
        reason: 'aucune ligne fabriquée (seul Liked Songs, légitime)',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('liste chargée : jetons du design system seuls', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA]);
      await _seed(t, 'Voyage', const [kSongA, kSongB]);

      expect(find.byType(PlaylistTile), findsNWidgets(3), reason: 'Liked + 2');
      expect(
        find.text('1 morceau'),
        findsOneWidget,
        reason: 'compteur dérivé du dépôt, jamais fabriqué',
      );
      expect(find.text('2 morceaux'), findsOneWidget);
      expect(find.text('0 morceau'), findsOneWidget, reason: 'Liked Songs');

      final tokens = AmTokens.dark;
      final card = t.widget<Card>(
        find
            .descendant(
              of: find.byType(PlaylistTile).first,
              matching: find.byType(Card),
            )
            .first,
      );
      expect(
        card.color,
        tokens.bgGlass,
        reason: 'couleur lue dans les jetons, jamais un littéral',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('pochette : monogramme à défaut, cover du premier morceau sinon', (
      t,
    ) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const []);
      await _seed(t, 'Discographie', const [kSongCovered]);

      final monogramTile = find.ancestor(
        of: find.text('Route'),
        matching: find.byType(PlaylistTile),
      );
      expect(
        find.descendant(of: monogramTile, matching: find.text('R')),
        findsOneWidget,
        reason: 'monogramme = première lettre du nom (jamais de case vide)',
      );

      final coverTile = find.ancestor(
        of: find.text('Discographie'),
        matching: find.byType(PlaylistTile),
      );
      expect(
        find.descendant(of: coverTile, matching: find.byType(Image)),
        findsOneWidget,
        reason: 'coverUrl du premier morceau portée par la playlist',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('360 / 800 / 1440 px : aucune liste ne déborde', (t) async {
      for (final width in const [360.0, 800.0, 1440.0]) {
        t.view.physicalSize = Size(width, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(_harness(const PlaylistsScreen()));
        await _flush(t);
        await _seed(
          t,
          'Une playlist au nom relativement long pour tester le flux',
          const [kSongA, kSongB],
        );

        expect(
          t.takeException(),
          isNull,
          reason: 'largeur $width : aucun débordement RenderFlex',
        );
        expect(find.byType(PlaylistTile), findsNWidgets(2));
        await t.pumpWidget(const SizedBox.shrink());
      }
    });
  });

  group('écran détail d une playlist', () {
    uiTest('mini-lecteur : absent sans morceau, présent dès la lecture', (
      t,
    ) async {
      // Le mini-lecteur doit suivre l'utilisateur SUR les écrans poussés
      // (spec mini-lecteur 2026-10-25 : partout sauf /player) — il ne vit
      // plus seulement dans la coquille des branches.
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA, kSongB]);

      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      expect(
        find.byKey(const Key('mini-player')),
        findsNothing,
        reason: 'aucun morceau en lecture : pas de barre fantôme',
      );

      // Lancement de la lecture depuis la première tuile (pattern T7).
      await t.tap(
        find.descendant(
          of: find.byType(PlaylistSongTile).first,
          matching: find.byKey(const Key('song-tile')),
        ),
      );
      await t.pumpAndSettle();

      expect(
        find.byKey(const Key('mini-player')),
        findsOneWidget,
        reason: 'le mini-lecteur est monté sur le détail de playlist',
      );
      expect(t.takeException(), isNull, reason: 'aucun débordement');
    });

    uiTest('menu de rangée E-24 : bouton ⋮ par entrée, 4 actions réelles', (
      t,
    ) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA, kSongB]);

      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      final menus = find.byKey(const Key('song-tile-menu'));
      expect(menus, findsNWidgets(2), reason: 'un ⋮ par entrée de playlist');

      await t.tap(menus.first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Lire ensuite'), findsOneWidget);
      expect(find.text('Ajouter à la file d\'attente'), findsOneWidget);
      expect(find.text("J'aime"), findsOneWidget);
      expect(find.text('Ajouter à la playlist'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    uiTest('entrées : rangées SongTile, lecture par tuile et par bandeau, '
        'réordonnancement et retrait (≥ 44 px, sémantique)', (t) async {
      // Le mini-lecteur chargé dès la lecture par tuile réduit la hauteur du
      // corps d'autant (~76 px) : fenêtre 800×760 pour que les 3 rangées
      // restent construites dans le cache du scrollable (à 600 px la 3e
      // sortirait du cache, `ensureVisible` n'aurait plus rien à ramener).
      t.view.physicalSize = const Size(800, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA, kSongB, kSongC]);

      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      expect(find.byKey(const Key('playlist-detail-screen')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('playlist-detail-screen')),
          matching: find.byKey(const Key('playlist-detail-name')),
        ),
        findsOneWidget,
      );
      expect(find.byType(PlaylistSongTile), findsNWidgets(3));
      expect(_titles(t), ['Skyfall', 'Rolling in the Deep', 'Chandelier']);

      // Cibles et sémantique de chaque action de morceau (premier élément) :
      // poignée de déplacement à gauche + retrait — plus aucune flèche
      // monter/descendre (retour 2026-10-25, glisser-déposer partout).
      expect(
        find.byKey(const Key('song-up')),
        findsNothing,
        reason: 'les flèches monter ont été remplacées par la poignée',
      );
      expect(
        find.byKey(const Key('song-down')),
        findsNothing,
        reason: 'les flèches descendre ont été remplacées par la poignée',
      );
      expect(
        find.byKey(const Key('song-drag-handle')),
        findsNWidgets(3),
        reason: 'une poignée par titre',
      );
      for (final key in const ['song-drag-handle', 'song-remove']) {
        final target = find.byKey(Key(key)).first;
        expect(
          t.getSize(target).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'cible ≥ 44 px pour $key',
        );
        expect(
          t.getSemantics(target).flagsCollection.isButton,
          isTrue,
          reason: 'rôle button pour $key',
        );
      }
      expect(
        t.getSemantics(find.byKey(const Key('song-drag-handle')).first).label,
        contains('Déplacer'),
        reason: 'poignée nommée, jamais une icône nue',
      );
      expect(
        t.getSemantics(find.byKey(const Key('song-remove')).first).label,
        contains('Retirer'),
        reason: 'libellé explicite, jamais une icône nue',
      );

      // Lecture par la TUILE : la file du contrôleur existant repart à la
      // position touchée — `song-play` n'existe plus, le tap de la ligne
      // porte (revue T7, clé honnête).
      Finder tileSongOf(int index) => find.descendant(
        of: find.byType(PlaylistSongTile).at(index),
        matching: find.byKey(const Key('song-tile')),
      );

      await t.tap(tileSongOf(1));
      await _flush(t);
      final screen = find.byKey(const Key('playlist-detail-screen'));
      final container = _container(t, screen);
      var player = container.read(playerControllerProvider);
      expect(player.queue.map((s) => s.id), ['song-a', 'song-b', 'song-c']);
      expect(player.currentIndex, 1, reason: 'départ à la position touchée');

      // Réordonnancement par poignée de glisser-déposer (retour 2026-10-25) :
      // un déplacement ne change que d'un cran (jamais de saut de rang) —
      // deux crans pour porter le 3e en tête. La fenêtre de test (800×760)
      // tasse la 3e rangée sous le pli du scrollable : `ensureVisible` la
      // ramène à l'écran avant chaque glisser.
      Finder handleOn(int tileIndex) => find.descendant(
        of: find.byType(PlaylistSongTile).at(tileIndex),
        matching: find.byKey(const Key('song-drag-handle')),
      );
      // Distance de glisser = exactement une tuile : le framework calcule
      // l'index d'insertion avec l'item encore en place, la fenêtre d'un
      // cran est donc [0.5E ; E[ (E = tuile + gouttière haute) — au-delà,
      // l'insertion retombe sur la position d'origine et le déplacement
      // est ignoré.
      final tileHeight = t.getSize(find.byType(PlaylistSongTile).first).height;

      await t.ensureVisible(handleOn(2));
      await t.pumpAndSettle();
      await t.drag(handleOn(2), Offset(0, -tileHeight));
      await _flush(t);
      await t.pumpAndSettle();
      expect(_titles(t), [
        'Skyfall',
        'Chandelier',
        'Rolling in the Deep',
      ], reason: 'un cran : C passe de 3e à 2e, les autres ne bougent pas');

      await t.ensureVisible(handleOn(1));
      await t.pumpAndSettle();
      await t.drag(handleOn(1), Offset(0, -tileHeight));
      await _flush(t);
      await t.pumpAndSettle();
      expect(_titles(t), [
        'Chandelier',
        'Skyfall',
        'Rolling in the Deep',
      ], reason: 'second cran : C en tête de playlist');

      // Lecture par le bandeau : toute la playlist, du début.
      await t.tap(find.byKey(const Key('playlist-play')));
      await _flush(t);
      player = container.read(playerControllerProvider);
      expect(player.queue.map((s) => s.id), ['song-c', 'song-a', 'song-b']);
      expect(player.currentIndex, 0);

      // Retrait du premier morceau.
      await t.tap(find.byKey(const Key('song-remove')).first);
      await _flush(t);
      expect(find.byType(PlaylistSongTile), findsNWidgets(2));
      expect(_titles(t), [
        'Skyfall',
        'Rolling in the Deep',
      ], reason: 'retrait re-densé, lu depuis le dépôt');
      expect(t.takeException(), isNull);
    });

    uiTest('poignée : glisser vers le bas déplace d’un cran', (t) async {
      // Contrat de glisser-déposer (retour 2026-10-25) côté descendant :
      // la poignée du premier titre le porte d'une position, jamais plus.
      t.view.physicalSize = const Size(800, 760);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA, kSongB, kSongC]);
      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      final handle = find.descendant(
        of: find.byType(PlaylistSongTile).at(0),
        matching: find.byKey(const Key('song-drag-handle')),
      );
      final tileHeight = t.getSize(find.byType(PlaylistSongTile).first).height;
      await t.ensureVisible(handle);
      await t.pumpAndSettle();
      await t.drag(handle, Offset(0, tileHeight));
      await _flush(t);
      await t.pumpAndSettle();
      expect(_titles(t), [
        'Rolling in the Deep',
        'Skyfall',
        'Chandelier',
      ], reason: 'vers le bas : un cran exact, jamais de saut de rang');
      expect(t.takeException(), isNull);
    });

    uiTest('cibles « Lire » et « Ajouter » ≥ 44 px (Windows shrinkWrap)', (
      t,
    ) async {
      // Condition de production visée par le correctif : la cible Windows fait
      // passer `materialTapTargetSize` en `shrinkWrap` — sous Android (défaut
      // des tests widget) le thème impose déjà `padded` (48 px) et masquerait
      // la régression. Réinitialisé en `finally` : l'invariant du framework
      // refuse tout variable debug modifiée en fin de test.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await t.pumpWidget(_harness(const PlaylistsScreen()));
        await _flush(t);
        await _seed(t, 'Route', const [kSongA]);
        await t.tap(find.text('Route'));
        await t.pumpAndSettle();

        // Sans `minimumSize`, `materialTapTargetSize: shrinkWrap` (desktop)
        // fait mesurer ≈ 40 px à ces deux boutons : la cible de 44 px devient
        // une contrainte de style, pas une note d'intention.
        for (final key in const ['playlist-play', 'playlist-add-from-player']) {
          final target = find.byKey(Key(key));
          expect(target, findsOneWidget, reason: 'la cible $key est montée');
          expect(
            t.getSize(target).shortestSide,
            greaterThanOrEqualTo(44),
            reason: 'cible ≥ 44 px pour $key',
          );
        }
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    uiTest('sous Windows : actions du détail, de la liste et feuille ≥ 44 px', (
      t,
    ) async {
      // Relecture T5 (mineur #6) étendue à toutes les cibles restantes :
      // icônes de la liste, actions de morceau du détail, boutons de la
      // feuille et FAB — sous Windows la densité compacte réduit les cibles
      // non protégées ; sous Android le thème imposerait déjà `padded`.
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await t.pumpWidget(_harness(const PlaylistsScreen()));
        await _flush(t);

        expect(
          t.getSize(find.byKey(const Key('playlists-create'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'FAB de création ≥ 44 px sous Windows',
        );

        await _seed(t, 'Route', const [kSongA, kSongB]);
        for (final key in const ['playlist-rename', 'playlist-delete']) {
          expect(
            t.getSize(find.byKey(Key(key))).shortestSide,
            greaterThanOrEqualTo(44),
            reason: '$key ≥ 44 px sous Windows',
          );
        }

        await t.tap(find.text('Route'));
        await t.pumpAndSettle();
        for (final key in const ['song-drag-handle', 'song-remove']) {
          expect(
            t.getSize(find.byKey(Key(key)).first).shortestSide,
            greaterThanOrEqualTo(44),
            reason: '$key ≥ 44 px sous Windows',
          );
        }

        await t.tap(find.byKey(const Key('playlist-detail-rename')));
        await t.pumpAndSettle();
        for (final key in const [
          'playlist-name-cancel',
          'playlist-name-confirm',
        ]) {
          expect(
            t.getSize(find.byKey(Key(key))).shortestSide,
            greaterThanOrEqualTo(44),
            reason: '$key ≥ 44 px sous Windows',
          );
        }
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    uiTest('échec du dépôt rendu sur le détail puis sur la liste', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA]);
      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      // Réel échec du dépôt : 101 caractères → `playlist_invalid_name`,
      // publié dans l'état du contrôleur. Avant ce correctif, les deux écrans
      // le laissaient silencieux (commentaire promettant un bandeau absent).
      final container = _container(
        t,
        find.byKey(const Key('playlist-detail-screen')),
      );
      final notifier = container.read(playlistsControllerProvider.notifier);
      final id = container
          .read(playlistsControllerProvider)
          .playlists
          .where((playlist) => playlist.name == 'Route')
          .first
          .id;
      final failed = await notifier.rename(id, 'x' * 101);
      expect(
        failed,
        isA<Err<Playlist, Failure>>(),
        reason: 'le dépôt réel refuse bien le nom',
      );
      await _flush(t);

      expect(
        find.descendant(
          of: find.byKey(const Key('playlist-detail-screen')),
          matching: find.textContaining('100'),
        ),
        findsOneWidget,
        reason: 'l échec est RENDU sur le détail, jamais silencieux',
      );

      Navigator.of(t.element(find.byKey(const Key('playlist-detail-screen'))))
          .pop();
      await t.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('playlists-screen')),
          matching: find.textContaining('100'),
        ),
        findsOneWidget,
        reason: 'l échec est RENDU sur la liste, jamais silencieux',
      );
      expect(
        find.ancestor(
          of: find.text('Route'),
          matching: find.byType(PlaylistTile),
        ),
        findsOneWidget,
        reason: 'un échec ne supprime ni ne masque la playlist',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('en-tête : chip compte + durée, lecture en bouton blanc', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Voyage', [
        const Song(
          id: 'song-dur',
          title: 'Chandelier',
          artists: ['Sia'],
          durationSeconds: 90,
        ),
      ]);
      await _flush(t);
      await t.tap(find.text('Voyage'));
      await t.pumpAndSettle();

      // Chip métadonnée AnyMusic : compte + durée totale dérivée des sources.
      final count = t
          .widget<Text>(find.byKey(const Key('playlist-detail-count')))
          .data;
      expect(count, contains('1 morceau'), reason: 'compteur réel du dépôt');
      expect(
        count,
        contains('1:30'),
        reason: 'durée totale = somme des durées réelles, jamais inventée',
      );

      // Bouton de lecture : variante `primary` AnyMusic (fond clair, texte
      // noir), jamais l'accent rouge sur une action de lecture.
      final am = AmTokens.dark;
      final play = t.widget<FilledButton>(
        find.descendant(
          of: find.byKey(const Key('playlist-play')),
          matching: find.byType(FilledButton),
        ),
      );
      expect(
        play.style?.backgroundColor?.resolve(const <WidgetState>{}),
        am.btnPrimaryBg,
        reason: 'lecture = bouton primary (E-17), pas accent',
      );
      expect(
        play.style?.foregroundColor?.resolve(const <WidgetState>{}),
        am.btnPrimaryText,
      );

      // Actions secondaires : texte secondary, jamais l'accent.
      final add = t.widget<OutlinedButton>(
        find.descendant(
          of: find.byKey(const Key('playlist-add-from-player')),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(
        add.style?.foregroundColor?.resolve(const <WidgetState>{}),
        am.textSecondary,
        reason: 'action secondaire en texte secondary (AnyMusic)',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('Liked Songs : en-tête cœur, sans renommer ni supprimer', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);

      await t.tap(find.text('Liked Songs'));
      await t.pumpAndSettle();

      final screen = find.byKey(const Key('playlist-detail-screen'));
      expect(screen, findsOneWidget);
      expect(
        find.descendant(
          of: screen,
          matching: findIcon(MingCuteIcons.heartFill),
        ),
        findsOneWidget,
        reason: 'en-tête Liked : cœur-or ( jamais de case vide )',
      );
      final name = find.byKey(const Key('playlist-detail-name'));
      expect(
        t.widget<Text>(name).data,
        'Liked Songs',
        reason: 'le nom vient du dépôt',
      );
      expect(
        t.widget<Text>(find.byKey(const Key('playlist-detail-count'))).data,
        '0 morceau',
      );
      expect(
        find.descendant(
          of: screen,
          matching: find.byKey(const Key('playlist-detail-rename')),
        ),
        findsNothing,
        reason: 'action refusée par le dépôt → jamais montrée',
      );
      expect(
        find.descendant(
          of: screen,
          matching: find.byKey(const Key('playlist-detail-delete')),
        ),
        findsNothing,
        reason: 'action refusée par le dépôt → jamais montrée',
      );
      expect(find.byKey(const Key('playlist-empty')), findsOneWidget);
      expect(
        find.byKey(const Key('playlist-play')),
        findsNothing,
        reason: 'aucune promesse de lecture sur une playlist vide',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('playlist vide : état vide explicite, lecture impossible', (
      t,
    ) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _createThroughDialog(t, 'Vide');

      await t.tap(find.text('Vide'));
      await t.pumpAndSettle();

      expect(find.byKey(const Key('playlist-empty')), findsOneWidget);
      expect(find.textContaining('Aucun morceau'), findsWidgets);
      expect(
        find.byKey(const Key('playlist-play')),
        findsNothing,
        reason: 'aucune promesse de lecture sur une playlist vide',
      );
      expect(
        find.byKey(const Key('playlist-add-from-player')),
        findsOneWidget,
        reason: 'l ajout reste possible depuis le lecteur',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('télécharger la playlist : file visée par le bouton d en-tête, '
        '« En attente » pour la suite, indicateur d avancement et annulation', (
      t,
    ) async {
      final gate = Completer<void>();
      final downloads = FakeDownloadRepository()
        ..onDownloadAsync = (song, {cancelToken, onProgress}) async {
          await gate.future;
          return const Err<DownloadedTrack, Failure>(
            DownloadFailure(DownloadFailureReason.cancelled),
          );
        };
      await t.pumpWidget(
        _harness(const PlaylistsScreen(), downloads: downloads),
      );
      await _flush(t);
      await _seed(t, 'Route', const [kSongA, kSongB, kSongC]);
      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      expect(
        find.byKey(const Key('playlist-queue')),
        findsNothing,
        reason: 'aucune file tant qu elle n est pas demandée',
      );

      await t.tap(find.byKey(const Key('playlist-download')));
      await t.pump();

      final queue = find.byKey(const Key('playlist-queue'));
      expect(queue, findsOneWidget, reason: 'la file demandée est RENDUE');
      await _flush(t);

      expect(
        find.textContaining('sur 3'),
        findsOneWidget,
        reason:
            'compteur réels : fait / demandés — jamais de pourcentage inventé',
      );
      expect(
        find.byTooltip('En attente de téléchargement'),
        findsWidgets,
        reason: 'morceaux suivants explicitement en queue',
      );
      expect(
        t.getSize(find.byKey(const Key('playlist-queue-cancel'))).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'annulation ≥ 44 px',
      );

      await t.tap(find.byKey(const Key('playlist-queue-cancel')));
      await t.pump();
      gate.complete();
      await t.pumpAndSettle();

      expect(
        find.byKey(const Key('playlist-queue')),
        findsNothing,
        reason: 'annulation → plus d indicateur',
      );
      expect(
        find.byTooltip('En attente de téléchargement'),
        findsNothing,
        reason: 'les restants repassent à idle, jamais figés en queue',
      );
      expect(
        downloads.downloads,
        hasLength(1),
        reason: 'un seul transfert à la fois, la suite annulée',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('télécharger la playlist : transferts séquentiels puis succès', (
      t,
    ) async {
      // Défaut : un faux qui rend un track **par morceau** (id du track = id
      // du morceau) — sinon `statusOf` (le disque fait foi) ne dérive jamais
      // « téléchargé » pour ces ids de test.
      final downloads = FakeDownloadRepository()
        ..onDownload = (song) => Ok<DownloadedTrack, Failure>(
          DownloadedTrack(
            id: song.id,
            title: song.title,
            artists: song.artists,
            localPath: '/tmp/on-device/${song.id}.mp4',
            qualityLabel: '320kbps',
            bytes: 1024,
          ),
        );
      await t.pumpWidget(
        _harness(const PlaylistsScreen(), downloads: downloads),
      );
      await _flush(t);
      await _seed(t, 'Route', const [kSongA, kSongB]);
      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('playlist-download')));
      await t.pumpAndSettle();
      final containerD = _container(
        t,
        find.byKey(const Key('playlist-detail-screen')),
      );
      final stateAfter = containerD.read(downloadsControllerProvider);
      expect(
        stateAfter.statusOf('song-a'),
        SongDownloadStatus.downloaded,
        reason: 'disque = vérité : morceau listé → téléchargé',
      );
      expect(
        stateAfter.statusOf('song-b'),
        SongDownloadStatus.downloaded,
        reason: 'disque = vérité : morceau listé → téléchargé',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('playlist-detail-screen')),
          matching: find.byTooltip('Disponible hors ligne'),
        ),
        findsNWidgets(2),
        reason: 'deux morceaux marqués téléchargés, jamais un tiers inventé',
      );

      expect(
        find.byKey(const Key('playlist-queue')),
        findsNothing,
        reason: 'file achevée → indicateur retiré',
      );
      expect(downloads.downloads.map((song) => song.id), [
        'song-a',
        'song-b',
      ], reason: 'transferts passés par downloadAll dans l ordre');
      expect(t.takeException(), isNull);
    });

    uiTest('ajout depuis le lecteur : file en cours vers la playlist', (
      t,
    ) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA]);
      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      // La file du lecteur porte deux morceaux absents de la playlist.
      final container = _container(
        t,
        find.byKey(const Key('playlist-detail-screen')),
      );
      await container.read(playerControllerProvider.notifier).setQueue(const [
        kSongA,
        kSongB,
        kSongC,
      ]);
      await _flush(t);

      await t.tap(find.byKey(const Key('playlist-add-from-player')));
      await t.pumpAndSettle();

      expect(find.byKey(const Key('add-to-playlist-sheet')), findsOneWidget);
      // Déjà présent : jamais proposé en doublon (recherche **dans la
      // feuille** — l'écran de détail reste affiché derrière).
      expect(
        find.descendant(
          of: find.byKey(const Key('add-to-playlist-sheet')),
          matching: find.text('Skyfall'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('add-to-playlist-sheet')),
          matching: find.text('Rolling in the Deep'),
        ),
        findsOneWidget,
      );

      await t.tap(find.byKey(const Key('add-to-playlist-item')).first);
      await _flush(t);

      expect(
        find.byType(PlaylistSongTile),
        findsNWidgets(2),
        reason: 'le morceau choisi est entré dans la playlist',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('360 / 800 / 1440 px : le détail ne déborde pas', (t) async {
      for (final width in const [360.0, 800.0, 1440.0]) {
        t.view.physicalSize = Size(width, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(_harness(const PlaylistsScreen()));
        await _flush(t);
        await _seed(t, 'Route', const [kSongA, kSongB, kSongC]);
        await t.tap(find.text('Route'));
        await t.pumpAndSettle();

        expect(
          t.takeException(),
          isNull,
          reason: 'largeur $width : aucun débordement',
        );
        expect(find.byType(PlaylistSongTile), findsNWidgets(3));
        await t.pumpWidget(const SizedBox.shrink());
      }
    });

    uiTest('disableAnimations : liste et feuille se rendent sans surcharge', (
      t,
    ) async {
      await t.pumpWidget(_noMotionHarness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA]);

      // La feuille propose les morceaux de la file du lecteur absents de la
      // playlist : sans file, son état vide est légitime. On la peuple d'abord.
      final container = _container(
        t,
        find.byKey(const Key('playlists-screen')),
      );
      await container.read(playerControllerProvider.notifier).setQueue(const [
        kSongA,
        kSongB,
      ]);
      await _flush(t);

      await t.tap(find.text('Route'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('playlist-add-from-player')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-to-playlist-sheet')), findsOneWidget);
      await t.tap(find.byKey(const Key('add-to-playlist-item')).first);
      await t.pumpAndSettle();

      expect(
        find.byType(PlaylistSongTile),
        findsNWidgets(2),
        reason: 'l ajout a bien eu lieu sous reduced-motion',
      );
      expect(t.takeException(), isNull);
    });
  });

  group('feuille réutilisable : ajouter un morceau à une playlist', () {
    uiTest('état vide explicite sans playlist, ajout sinon', (t) async {
      // Montage **sans** l'écran de liste : Liked Songs n'est PAS demandé au
      // montage ici — le dépôt commence réellement vide, la feuille doit le
      // dire sans inventer de fausse cible.
      await t.pumpWidget(
        _harness(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showAddToPlaylistSheet(context, song: kSongB),
              child: const Text('ouvrir la feuille'),
            ),
          ),
        ),
      );
      await _flush(t);

      var context = t.element(find.byType(TextButton));
      showAddToPlaylistSheet(context, song: kSongB);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-to-playlist-empty')), findsOneWidget);
      expect(find.byKey(const Key('add-to-playlist-item')), findsNothing);

      // Refermeture manuelle : aucune playlist à choisir.
      Navigator.of(t.element(find.byKey(const Key('add-to-playlist-sheet'))))
          .pop();
      await t.pumpAndSettle();

      final container = _container(t, find.byType(TextButton));
      final notifier = container.read(playlistsControllerProvider.notifier);
      final created = await notifier.create('Route');
      switch (created) {
        case Ok(value: final playlist):
          await notifier.addSong(playlist.id, kSongA);
        case Err():
          fail('création du seed impossible');
      }
      await _flush(t);

      context = t.element(find.byType(TextButton));
      showAddToPlaylistSheet(context, song: kSongB);
      await t.pumpAndSettle();

      expect(find.byKey(const Key('add-to-playlist-sheet')), findsOneWidget);

      // Ligne sans sous-titre (nom de playlist seul) : sous 44 px elle ferait
      // ≈ 40 px sur desktop (shrinkWrap) — cible trop courte.
      final choice = find.descendant(
        of: find.byKey(const Key('add-to-playlist-sheet')),
        matching: find.byKey(const Key('add-to-playlist-item')),
      );
      expect(
        t.getSize(choice).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'ligne de choix ≥ 44 px, même sans sous-titre',
      );

      await t.tap(
        find.descendant(
          of: find.byKey(const Key('add-to-playlist-sheet')),
          matching: find.text('Route'),
        ),
      );
      await _flush(t);

      final state = container.read(playlistsControllerProvider);
      expect(state.playlists.single.songs.map((s) => s.id), [
        'song-a',
        'song-b',
      ], reason: 'le morceau choisi est entré dans la playlist');
      expect(t.takeException(), isNull);
    });

    uiTest('feuille « ajouter » sans débordement à 360 px, liste longue', (
      t,
    ) async {
      // 20 playlists (avec Liked Songs, 21 lignes) : à 360×640 la feuille
      // (bornée en hauteur par Material 3) déborde tant que la liste de choix
      // n'est pas défilante — rouge honnête (RenderFlex overflow).
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      final container = _container(
        t,
        find.byKey(const Key('playlists-screen')),
      );
      final notifier = container.read(playlistsControllerProvider.notifier);
      for (var i = 0; i < 20; i++) {
        await notifier.create('Playlist $i');
      }
      await _flush(t);

      final context = t.element(find.byKey(const Key('playlists-screen')));
      showAddToPlaylistSheet(context, song: kSongB);
      await t.pumpAndSettle();

      expect(find.byKey(const Key('add-to-playlist-sheet')), findsOneWidget);
      expect(
        t.takeException(),
        isNull,
        reason: 'liste longue : la feuille défile, jamais de débordement',
      );
    });

    uiTest('feuille « ajouter depuis le lecteur » sans débordement à 360 px', (
      t,
    ) async {
      // File de 20 morceaux vers une playlist vide : même garde que la
      // feuille précédente, même composant de ligne.
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _createThroughDialog(t, 'Route');
      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      final container = _container(
        t,
        find.byKey(const Key('playlist-detail-screen')),
      );
      await container.read(playerControllerProvider.notifier).setQueue([
        for (var i = 0; i < 20; i++)
          Song(id: 'song-$i', title: 'Morceau $i', artists: ['Artiste']),
      ]);
      await _flush(t);

      await t.tap(find.byKey(const Key('playlist-add-from-player')));
      await t.pumpAndSettle();

      expect(find.byKey(const Key('add-to-playlist-sheet')), findsOneWidget);
      expect(
        t.takeException(),
        isNull,
        reason: 'file longue : la feuille défile, jamais de débordement',
      );
    });
  });
}
