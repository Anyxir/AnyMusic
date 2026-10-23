// Tests de l'écouteur d'auto-téléchargement des favoris (refonte
// 2026-10-20, §6) : monté à la racine sous ProviderScope, il observe Liked
// Songs par le watch **existant** du contrôleur playlists (aucun point de
// couplage de playlists vers downloads).
//
// Contrat :
// - première émission du watch = instantané de référence, AUCUN
//   téléchargement ;
// - ensuite, pour chaque id **ajouté** : téléchargé seulement si la
//   préférence est active (relecture à chaque émission — toggle à chaud) ;
// - désactiver la préférence ne supprime jamais les fichiers existants.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/lifecycle/auto_download_listener.dart';
import 'package:anymusic/features/downloads/download_preferences.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Song kSongA = Song(
  id: 'AAA111',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);
const Song kSongB = Song(id: 'BBB222', title: 'Set Fire', artists: ['Adele']);
const Song kSongC = Song(
  id: 'CCC333',
  title: 'Rolling Deep',
  artists: ['Adele'],
);

/// Dépôt factice : compte les demandes de téléchargement et les suppressions.
class FakeDownloadRepository implements DownloadRepository {
  final downloads = <Song>[];
  final removes = <String>[];

  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) async {
    downloads.add(song);
    return Ok<DownloadedTrack, Failure>(
      DownloadedTrack(
        id: song.id,
        title: song.title,
        artists: List<String>.unmodifiable(song.artists),
        localPath: '/tmp/${song.id}.mp4',
        qualityLabel: '320kbps',
        bytes: 1024,
      ),
    );
  }

  @override
  Future<Result<DownloadedTrack?, Failure>> find(String id) async {
    if (downloads.every((s) => s.id != id)) {
      return const Ok<DownloadedTrack?, Failure>(null);
    }
    final song = downloads.firstWhere((s) => s.id == id);
    return Ok<DownloadedTrack?, Failure>(
      DownloadedTrack(
        id: song.id,
        title: song.title,
        artists: List<String>.unmodifiable(song.artists),
        localPath: '/tmp/${song.id}.mp4',
        qualityLabel: '320kbps',
        bytes: 1024,
      ),
    );
  }

  @override
  Future<Result<List<DownloadedTrack>, Failure>> list() async =>
      Ok<List<DownloadedTrack>, Failure>([
        for (final song in downloads)
          DownloadedTrack(
            id: song.id,
            title: song.title,
            artists: List<String>.unmodifiable(song.artists),
            localPath: '/tmp/${song.id}.mp4',
            qualityLabel: '320kbps',
            bytes: 1024,
          ),
      ]);

  @override
  Future<Result<bool, Failure>> remove(String id) async {
    removes.add(id);
    return const Ok<bool, Failure>(true);
  }

  @override
  Future<Result<int, Failure>> bytesUsed() async => const Ok<int, Failure>(0);
}

void main() {
  /// Id de la playlist des favoris — [Result] déconstruit, jamais forcé
  /// (l'échec du dépôt interromprerait le test explicitement, sans `.value`).
  String playlistId(Result<Playlist, Failure> result) => switch (result) {
    Ok(:final value) => value.id,
    Err(:final failure) => throw StateError(
      'getOrCreateLikedSongs a échoué : $failure',
    ),
  };

  /// Montage garanti : l'arbre est démonté et la base fermée DANS le test
  /// (pattern `shellTest` — sans lui, l'annulation de l'abonnement drift
  /// planifie un timer zéro détecté à la fin du testWidgets).
  Future<
    ({
      ProviderContainer container,
      FakeDownloadRepository downloads,
      DriftPlaylistRepository playlists,
    })
  >
  mount(WidgetTester tester, {required Map<String, Object> prefs}) async {
    SharedPreferences.setMockInitialValues(prefs);
    final database = AppDatabase(memoryConnection());
    final playlists = DriftPlaylistRepository(database);
    final downloads = FakeDownloadRepository();
    final container = ProviderContainer(
      overrides: [
        playlistRepositoryProvider.overrideWithValue(playlists),
        downloadsRepositoryProvider.overrideWithValue(downloads),
      ],
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
      container.dispose();
      await database.close();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const AutoDownloadListener(child: SizedBox.shrink()),
      ),
    );
    return (container: container, downloads: downloads, playlists: playlists);
  }

  /// Attend la **première émission** du watch playlists (la baseline se
  /// prend sur cette émission-là, jamais sur l'état initial de montée).
  Future<void> pumpFirstEmission(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    var attempts = 0;
    while (container.read(playlistsControllerProvider).isLoading) {
      attempts += 1;
      expect(
        attempts,
        lessThan(200),
        reason: 'la première émission doit arriver',
      );
      await tester.pump();
    }
    await tester.pump();
  }

  testWidgets('première émission = instantané : aucun téléchargement', (
    tester,
  ) async {
    final h = await mount(tester, prefs: {'downloads.autoDownloadLikes': true});
    await pumpFirstEmission(tester, h.container);

    // Un favori qui arrive après la baseline n'est pas encore ajouté ici :
    // la baseline seule (première émission) ne déclenche jamais rien.
    await h.playlists.getOrCreateLikedSongs();
    await tester.pumpAndSettle();
    expect(
      h.downloads.downloads,
      isEmpty,
      reason: 'l’instantané initial ne télécharge jamais',
    );
  });

  testWidgets(
    'ajouts côté Liked Songs : téléchargés seulement si la préférence '
    'est active ; toggle à hot pris en compte ; rien n’est supprimé',
    (tester) async {
      final h = await mount(
        tester,
        prefs: {'downloads.autoDownloadLikes': false},
      );
      await pumpFirstEmission(tester, h.container);

      var liked = await h.playlists.getOrCreateLikedSongs();
      await h.playlists.addSong(playlistId(liked), kSongA);
      await tester.pumpAndSettle();
      expect(
        h.downloads.downloads,
        isEmpty,
        reason: 'préférence inactive : l’ajout ne déclenche rien',
      );

      // Toggle à chaud : la préférence est relue à chaque émission.
      await h.container
          .read(downloadPreferencesProvider.notifier)
          .setAutoDownloadLikes(true);
      liked = await h.playlists.getOrCreateLikedSongs();
      await h.playlists.addSong(playlistId(liked), kSongB);
      await tester.pumpAndSettle();
      expect(h.downloads.downloads.map((song) => song.id), [
        'BBB222',
      ], reason: 'l’ajout suivant est téléchargé (seulement le nouveau venu)');

      // Désactiver : rien de plus, et surtout aucune suppression de fichier.
      await h.container
          .read(downloadPreferencesProvider.notifier)
          .setAutoDownloadLikes(false);
      liked = await h.playlists.getOrCreateLikedSongs();
      await h.playlists.addSong(playlistId(liked), kSongC);
      await tester.pumpAndSettle();
      expect(h.downloads.downloads.map((song) => song.id), [
        'BBB222',
      ], reason: 'préférence re-éteinte : l’ajout ne déclenche plus rien');
      expect(
        h.downloads.removes,
        isEmpty,
        reason: 'désactiver la préférence ne supprime JAMAIS les fichiers',
      );
    },
  );

  testWidgets('retrait d’un favori : jamais de suppression de fichier', (
    tester,
  ) async {
    final h = await mount(tester, prefs: {'downloads.autoDownloadLikes': true});
    await pumpFirstEmission(tester, h.container);

    final liked = await h.playlists.getOrCreateLikedSongs();
    await h.playlists.addSong(playlistId(liked), kSongA);
    await tester.pumpAndSettle();
    expect(h.downloads.downloads.map((song) => song.id), ['AAA111']);

    await h.playlists.removeSong(playlistId(liked), kSongA.id);
    await tester.pumpAndSettle();

    expect(
      h.downloads.removes,
      isEmpty,
      reason: 'le retrait côté Liked Songs ne touche pas le disque',
    );
  });

  testWidgets(
    'favori retiré puis remis : JAMAIS de retéléchargement (le disque '
    'fait foi — sous-clic de revue T9)',
    (tester) async {
      final h = await mount(
        tester,
        prefs: {'downloads.autoDownloadLikes': true},
      );
      await pumpFirstEmission(tester, h.container);

      final liked = await h.playlists.getOrCreateLikedSongs();
      await h.playlists.addSong(playlistId(liked), kSongA);
      await tester.pumpAndSettle();
      expect(h.downloads.downloads.map((song) => song.id), ['AAA111']);

      // Retrait puis remise du MÊME favori : le fichier existe déjà sur le
      // disque (`tracks`), la remise ne doit jamais relancer le transfert.
      await h.playlists.removeSong(playlistId(liked), kSongA.id);
      await tester.pumpAndSettle();
      await h.playlists.addSong(playlistId(liked), kSongA);
      await tester.pumpAndSettle();

      expect(h.downloads.downloads.map((song) => song.id), [
        'AAA111',
      ], reason: 'un morceau déjà sur le disque n’est jamais retéléchargé');
    },
  );
}
