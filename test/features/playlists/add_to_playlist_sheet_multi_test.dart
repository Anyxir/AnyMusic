// Tests de showAddSongsToPlaylistSheet (design refonte 2026-11-16) :
// feuille multi-morceaux pour ajouter plusieurs morceaux a une playlist.
//
// Montage = production : depot Drift reel sur base memoire, faux moteur et
// faux resolveur (mememe harnais que playlists_ui_test), aucun reseau.
// Les playlists sont amenrees via le depot directement : le controleur
// les voit par son watch. Un SEUL arbre par test : la feuille est ouverte
// par appel direct (mememe porte que playlists_ui_test). Cadences fixes et
// non `pumpAndSettle` (la route en verre peut ne jamais se stabiliser).
//
// Verification DB : lecture DIRECTE de la table (jamais un flux Drift) —
// un `.first` resille l'abonnement, ce qui planifie le timer de fermeture
// de Drift, et ce timer bloque le binding de test (hang jusqu'au timeout).
// Fin de test : la feuille est fermee PUIS l'arbre demonte pour resillier
// le watch Drift (timer Drift, meme discipline que uiTest).
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../player/fake_playback_engine.dart';

const Song _song1 = Song(
  id: 's1',
  title: 'Song 1',
  artists: ['Artist 1'],
  coverUrl: 'https://cdn.test/s1.jpg',
);
const Song _song2 = Song(
  id: 's2',
  title: 'Song 2',
  artists: ['Artist 2'],
  coverUrl: 'https://cdn.test/s2.jpg',
);
const Song _song3 = Song(
  id: 's3',
  title: 'Song 3',
  artists: ['Artist 3'],
  coverUrl: 'https://cdn.test/s3.jpg',
);

/// Laisse le watch du depot publier (microtaches + quelques cadres).
Future<void> flush(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 10));
  }
}

/// Cadences fixes : la route en verre programme son push apres une
/// microtache, `pumpAndSettle` peut s'arreter avant (feuille absente) ou
/// attendre une animation qui ne se termine jamais (hang).
Future<void> pumpFrames(WidgetTester t, {int frames = 20}) async {
  for (var i = 0; i < frames; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// [testWidgets] + fermeture de la feuille puis demontage en fin de test.
///
/// La feuille se ferme apres l'ecriture DB (asynchrone reelle) : sous
/// charge parallele cette ecriture arrive apres le corps du test — on
/// pompe tant que la feuille est encore la, puis on demonte l'arbre pour
/// resilier le watch Drift (timer Drift, meme discipline que uiTest).
/// Une exception du corps est relancee apres le nettoyage.
void sheetTest(String description, Future<void> Function(WidgetTester t) body) {
  testWidgets(description, (t) async {
    Object? bodyError;
    StackTrace? bodyStack;
    try {
      await body(t);
    } catch (error, stack) {
      bodyError = error;
      bodyStack = stack;
    }
    // Fermeture de la feuille : bornee pour ne pas boucler si elle est
    // deja absente ; chaque pump rend aussi la main a l'ecriture DB reelle.
    for (
      var i = 0;
      i < 400 && find.text('Playlist 2').evaluate().isNotEmpty;
      i++
    ) {
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(milliseconds: 10));
    if (bodyError != null) Error.throwWithStackTrace(bodyError, bodyStack!);
  });
}

void main() {
  group('showAddSongsToPlaylistSheet', () {
    late AppDatabase db;
    late DriftPlaylistRepository repo;
    late String p2Id;

    setUp(() async {
      db = AppDatabase(memoryConnection());
      repo = DriftPlaylistRepository(db);

      final likedResult = await repo.create('Titres aimes');
      if (likedResult is Err) fail('Titres aimes creation failed');
      final p2Result = await repo.create('Playlist 2');
      p2Id = switch (p2Result) {
        Ok(value: final p) => p.id,
        Err() => fail('Playlist 2 creation failed'),
      };
    });

    tearDown(() {
      db.close();
    });

    /// Harnais = montage production : depot Drift reel (base memoire) +
    /// faux moteur/resolveur/depot de telechargement (memes surcharges que
    /// playlists_ui_test). Le bouton ouvre la feuille multi-morceaux.
    Widget harness(List<Song> songs) {
      final engine = FakePlaybackEngine();
      addTearDown(engine.close);
      return ProviderScope(
        overrides: [
          playlistRepositoryProvider.overrideWithValue(repo),
          playbackEngineProvider.overrideWithValue(engine),
          streamResolverProvider.overrideWithValue(
            FakeStreamResolver.resolving(kFakeStream),
          ),
          downloadsRepositoryProvider.overrideWithValue(
            FakeDownloadRepository(),
          ),
        ],
        child: app(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showAddSongsToPlaylistSheet(
                context,
                songs: songs,
              ),
              child: const Text('Open Sheet'),
            ),
          ),
        ),
      );
    }

    /// Ouvre la feuille via l element du bouton — appel direct, sans
    /// dependre du geste (mememe porte que playlists_ui_test).
    Future<void> openSheet(WidgetTester t, List<Song> songs) async {
      showAddSongsToPlaylistSheet(
        t.element(find.byType(ElevatedButton)),
        songs: songs,
      );
      await pumpFrames(t);
    }

    /// Identifiants des songs d'une playlist : lecture directe de la
    /// table (aucun flux — voir l'en-tete du fichier).
    Future<List<String>> currentSongIds(String id) async {
      final rows =
          await (db.select(db.playlistEntries)
                ..where((t) => t.playlistId.equals(int.parse(id))))
              .get();
      return [for (final row in rows) row.songId];
    }

    sheetTest(
      'feuille multi-morceaux : choisit la playlist, ajoute tous les morceaux absents',
      (t) async {
        final songs = [_song1, _song2, _song3];

        await t.pumpWidget(harness(songs));
        await flush(t);

        await openSheet(t, songs);

        // Titre : le nombre de morceaux fournis.
        expect(find.text('Ajouter 3 morceaux a une playlist'), findsOneWidget);

        // Ajout vers Playlist 2 (la feuille se ferme apres l'ajout).
        await t.tap(find.text('Playlist 2'));
        await pumpFrames(t);

        final p2Songs = await currentSongIds(p2Id);
        expect(p2Songs, hasLength(3));
        expect(p2Songs.toSet(), {'s1', 's2', 's3'});
      },
    );

    sheetTest(
      'feuille multi-morceaux : doublons excludes (1 deja present)',
      (t) async {
        // Playlist 2 contient deja Song 1 : a l'ouverture, 2 nouveaux
        // morceaux seulement — puis ajout sans doublon (3 uniques).
        await repo.addSong(p2Id, _song1);

        await t.pumpWidget(harness([_song1, _song2, _song3]));
        await flush(t);

        await openSheet(t, [_song1, _song2, _song3]);

        expect(find.text('2 morceaux a ajouter'), findsOneWidget);
        expect(find.text('1 deja present'), findsOneWidget);

        await t.tap(find.text('Playlist 2'));
        await pumpFrames(t);

        final p2Songs = await currentSongIds(p2Id);
        expect(p2Songs, hasLength(3));
        expect(p2Songs.toSet(), {'s1', 's2', 's3'});
      },
    );

    sheetTest(
      'feuille multi-morceaux : morceau deja present signale en texte',
      (t) async {
        await repo.addSong(p2Id, _song1);

        await t.pumpWidget(harness([_song1, _song2]));
        await flush(t);

        await openSheet(t, [_song1, _song2]);

        // Playlist 2 contient deja Song 1 : 1 nouveau morceau a ajouter et
        // l'etat "deja presents" annonce en texte, jamais par la couleur seule.
        expect(find.text('1 morceau a ajouter'), findsOneWidget);
        expect(find.text('1 deja present'), findsOneWidget);

        await t.tap(find.text('Playlist 2'));
        await pumpFrames(t);

        final p2Songs = await currentSongIds(p2Id);
        expect(p2Songs.toSet(), {'s1', 's2'});
      },
    );
  });
}
