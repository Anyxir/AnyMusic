// Tests widget de la feature playlists (Phase D, tâche 5 — exigence 5) :
// écran de liste (création, renommage, suppression, état vide), écran de
// détail (entrées, ajout, réordonnancement, lecture), feuille d'ajout
// réutilisable. Cibles ≥ 44 px, sémantique (rôle + libellé), largeurs
// 360 / 800 / 1440 px sans débordement, `disableAnimations` honoré, jetons du
// design system seule source de style.
//
// Montage = production : vrai thème AnyMusic, dépôt Drift réel sur base
// **mémoire réelle**, faux moteur et faux résolveur (aucun réseau, aucun
// media_kit). Chaque `pumpWidget` ouvre une base fraîche — les seeds d'un
// test ne contaminent aucun autre.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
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
import '../player/fake_playback_engine.dart';

const Song kSongA = Song(id: 'song-a', title: 'Skyfall', artists: ['Adele']);
const Song kSongB = Song(
  id: 'song-b',
  title: 'Rolling in the Deep',
  artists: ['Adele'],
);
const Song kSongC = Song(id: 'song-c', title: 'Chandelier', artists: ['Sia']);

/// Harnais = montage production : dépôt Drift **réel** (base mémoire) +
/// moteur/résolveur factices, refermés en fin de test. Les surcharges sont
/// construites ici sans nommer le type `Override` — `flutter_riverpod` 3.x
/// ne l'exporte pas, l'inférence de type suffit.
Widget _harness(Widget child) {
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
List<String> _titles(WidgetTester t) => [
  for (final element in find.byKey(const Key('playlist-song-title')).evaluate())
    (element.widget as Text).data ?? '',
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

/// Ouvre la boîte de dialogue de création et valide [name].
Future<void> _createThroughDialog(WidgetTester t, String name) async {
  await t.tap(find.byKey(const Key('playlists-create')));
  await t.pumpAndSettle();
  await t.enterText(find.byKey(const Key('playlist-name-field')), name);
  await t.tap(find.byKey(const Key('playlist-name-confirm')));
  // `pumpAndSettle` (et non quelques cadres) : la route du dialogue doit être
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
    uiTest('état vide explicite, puis création par le dialogue', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);

      expect(
        find.byKey(const Key('playlists-empty')),
        findsOneWidget,
        reason: 'dépôt vide → état vide explicite, aucun contenu inventé',
      );
      expect(find.text('Aucune playlist'), findsOneWidget);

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

      expect(find.byKey(const Key('playlists-empty')), findsNothing);
      expect(
        find.text('Road trip'),
        findsOneWidget,
        reason: 'nom normalisé affiché',
      );
      expect(t.takeException(), isNull);
    });

    uiTest(
      'échec de chargement : StateView.error + Réessayer, jamais l état vide',
      (t) async {
        // Homogénéité exigée par le brief §1 (fix-round T6) : le cas est
        // exactement celui des téléchargements — dépôt vide + échec de
        // chargement → page d'erreur avec « Réessayer ». L'état vide honnête
        // (« Aucune playlist ») ne s'affiche que si le chargement a RÉUSSI.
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

    uiTest('renommer et supprimer depuis la liste', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _createThroughDialog(t, 'Route');

      final item = find.byType(PlaylistTile);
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
          of: find.byType(PlaylistTile),
          matching: find.text('Grand voyage'),
        ),
        findsOneWidget,
        reason: 'le nom affiché vient bien de la carte, dialogue refermé',
      );

      final remove = find.descendant(
        of: find.byType(PlaylistTile),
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

      await t.tap(remove);
      await _flush(t);

      expect(
        find.byKey(const Key('playlists-empty')),
        findsOneWidget,
        reason: 'suppression → retour à l état vide, jamais un fantôme',
      );
    });

    uiTest('nom refusé par le dépôt : échec publié, dialogue ouvert', (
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
      // dialogue ouvert ET bandeau de l'écran. On lit donc chaque surface
      // par sa clé plutôt que globalement (assertion plus précise, jamais
      // affaiblie).
      expect(
        t.widget<Text>(find.byKey(const Key('playlist-name-error'))).data,
        contains('100'),
        reason: 'le dialogue affiche le message de la table',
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
        find.byKey(const Key('playlists-empty')),
        findsOneWidget,
        reason: 'aucune ligne fabriquée',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('liste chargée : jetons du design system seuls', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA]);
      await _seed(t, 'Voyage', const [kSongA, kSongB]);

      expect(find.byType(PlaylistTile), findsNWidgets(2));
      expect(
        find.text('1 morceau'),
        findsOneWidget,
        reason: 'compteur dérivé du dépôt, jamais fabriqué',
      );
      expect(find.text('2 morceaux'), findsOneWidget);

      final context = t.element(find.byType(PlaylistTile).first);
      final tokens = AnymusicTokens.of(context);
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
        tokens.surfaceGlass,
        reason: 'couleur lue dans les jetons, jamais un littéral',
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
        expect(find.byType(PlaylistTile), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      }
    });
  });

  group('écran détail d une playlist', () {
    uiTest(
      'entrées : réordonnancement, lecture, retrait (≥ 44 px, sémantique)',
      (t) async {
        await t.pumpWidget(_harness(const PlaylistsScreen()));
        await _flush(t);
        await _seed(t, 'Route', const [kSongA, kSongB, kSongC]);

        await t.tap(find.text('Route'));
        await t.pumpAndSettle();

        expect(find.byKey(const Key('playlist-detail-screen')), findsOneWidget);
        expect(find.byType(PlaylistSongTile), findsNWidgets(3));
        expect(_titles(t), ['Skyfall', 'Rolling in the Deep', 'Chandelier']);

        // Cibles et sémantique de chaque action de morceau (premier élément).
        for (final key in const [
          'song-play',
          'song-up',
          'song-down',
          'song-remove',
        ]) {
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
          t.getSemantics(find.byKey(const Key('song-remove')).first).label,
          contains('Retirer'),
          reason: 'libellé explicite, jamais une icône nue',
        );

        // Réordonnancement : un déplacement ne change que d'un cran (jamais de
        // saut de rang) — deux crans pour porter le 3e en tête.
        Finder upOn(int tileIndex) => find.descendant(
          of: find.byType(PlaylistSongTile).at(tileIndex),
          matching: find.byKey(const Key('song-up')),
        );

        await t.tap(upOn(2).first);
        await _flush(t);
        expect(_titles(t), [
          'Skyfall',
          'Chandelier',
          'Rolling in the Deep',
        ], reason: 'un cran : C passe de 3e à 2e, les autres ne bougent pas');

        await t.tap(upOn(1).first);
        await _flush(t);
        expect(_titles(t), [
          'Chandelier',
          'Skyfall',
          'Rolling in the Deep',
        ], reason: 'second cran : C en tête de playlist');

        // Lecture : la file du contrôleur existant est rechargée.
        await t.tap(find.byKey(const Key('playlist-play')));
        await _flush(t);
        final container = _container(
          t,
          find.byKey(const Key('playlist-detail-screen')),
        );
        final player = container.read(playerControllerProvider);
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
      },
    );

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

    uiTest(
      'sous Windows : actions du détail, de la liste et dialogue ≥ 44 px',
      (t) async {
        // Relecture T5 (mineur #6) étendue à toutes les cibles restantes :
        // icônes de la liste, actions de morceau du détail, boutons du dialogue
        // et FAB — sous Windows la densité compacte réduit les cibles non
        // protégées ; sous Android le thème imposerait déjà `padded`.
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
          for (final key in const [
            'song-play',
            'song-up',
            'song-down',
            'song-remove',
          ]) {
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
      },
    );

    uiTest('échec du dépôt rendu sur le détail puis sur la liste', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _seed(t, 'Route', const [kSongA]);
      await t.tap(find.text('Route'));
      await t.pumpAndSettle();

      // Réal échec du dépôt : 101 caractères → `playlist_invalid_name`,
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
          .single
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
        find.byType(PlaylistTile),
        findsOneWidget,
        reason: 'un échec ne supprime ni ne masque la playlist',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('playlist vide : état vide explicite, lecture impossible', (
      t,
    ) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);
      await _createThroughDialog(t, 'Vide');

      await t.tap(
        find.descendant(
          of: find.byType(PlaylistTile),
          matching: find.text('Vide'),
        ),
      );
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

    uiTest('disableAnimations : aucune animation ajoutée par l écran', (
      t,
    ) async {
      await t.pumpWidget(_noMotionHarness(const PlaylistsScreen()));
      await _flush(t);

      // L'état vide partagé bascule par un `AnimatedSwitcher` : sous
      // reduced-motion la transition doit s'effondre à 0 ms (jamais le jeton
      // `durationFast`, qui reste réservé aux animations assumées).
      final switcher = t.widget<AnimatedSwitcher>(
        find.descendant(
          of: find.byKey(const Key('playlists-empty')),
          matching: find.byType(AnimatedSwitcher),
        ),
      );
      expect(
        switcher.duration,
        Duration.zero,
        reason: 'disableAnimations → durée 0 ms',
      );
      expect(t.takeException(), isNull);
    });
  });

  group('feuille réutilisable : ajouter un morceau à une playlist', () {
    uiTest('ét vide explicite sans playlist, ajout sinon', (t) async {
      await t.pumpWidget(_harness(const PlaylistsScreen()));
      await _flush(t);

      // Aucune playlist : la feuille dit ce qu'il faut faire, sans inventer
      // ni proposer de fausse cible.
      var context = t.element(find.byKey(const Key('playlists-screen')));
      showAddToPlaylistSheet(context, song: kSongB);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('add-to-playlist-empty')), findsOneWidget);
      expect(find.byKey(const Key('add-to-playlist-item')), findsNothing);

      // Refermeture manuelle : aucune playlist à choisir.
      Navigator.of(t.element(find.byKey(const Key('add-to-playlist-sheet'))))
          .pop();
      await t.pumpAndSettle();

      await _seed(t, 'Route', const [kSongA]);
      context = t.element(find.byKey(const Key('playlists-screen')));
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

      final container = _container(
        t,
        find.byKey(const Key('playlists-screen')),
      );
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
      // 20 playlists vides : à 360×640 la feuille (bornée en hauteur par
      // Material 3) déborde tant que la liste de choix n'est pas
      // défilante — rouge honnête (RenderFlex overflow).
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
