// Tests du contrôleur de la Bibliothèque (refonte 2026-10-20, tâche 8) :
// un seul Notifier qui **dérive** son état des providers existants
// (playlistsControllerProvider pour la playlist Liked Songs,
// downloadsControllerProvider pour le disque) — jamais de stockage
// dupliqué, jamais de recomptage à la main.
//
// Tests purs (`ProviderContainer`, aucun widget) sur des dépôts réels :
// dépôt Drift mémoire **réel** (règle projet), dépôt de téléchargement
// factice `implements DownloadRepository` (aucun fichier, aucun réseau) —
// le contrôleur ne touche ni Drift, ni `dart:io`. Montage headless.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/local/drift_playlist_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/library/library_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;

const Song kLiked = Song(
  id: 'liked-a',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['adele-1'],
  albumName: 'Skyfall',
  durationSeconds: 286,
  coverUrl: 'https://cdn.test/skyfall.jpg',
  year: '2012',
);

const DownloadedTrack kDownloaded = DownloadedTrack(
  id: 'down-a',
  title: 'Rolling in the Deep',
  artists: ['Adele', 'Vinyl Band'],
  artistIds: ['adele-1', 'vinyl-1'],
  albumName: '21',
  durationSeconds: 228,
  coverUrl: 'https://cdn.test/deep.jpg',
  localPath: '/tmp/deep.mp4',
  qualityLabel: '320kbps',
  bytes: 4096,
  year: '2010',
);

ProviderContainer _container({FakeDownloadRepository? downloads}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  return ProviderContainer(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(
        DriftPlaylistRepository(database),
      ),
      downloadsRepositoryProvider.overrideWithValue(
        downloads ?? FakeDownloadRepository(),
      ),
    ],
  );
}

/// Déballage d'un succès ; un échec inattendu casse le test avec son code
/// (pattern des tests du dépôt Drift).
T ok<T>(Result<T, Failure> source) => switch (source) {
  Ok<T, Failure>(:final value) => value,
  Err<T, Failure>(:final failure) => fail('échec inattendu : ${failure.code}'),
};

void main() {
  group('dérivation (aucun stockage dupliqué)', () {
    test('aimés = playlist Liked Songs du dépôt, téléchargés = disque', () async {
      final container = _container(
        downloads: FakeDownloadRepository()..tracks = const [kDownloaded],
      );
      final library = container.read(libraryControllerProvider.notifier);
      await library.load();

      // Liked Songs est créé via le dépôt (comme le fait un onglet Playlists
      // au montage), puis garni : la bibliothèque ne fait que DÉRIVER.
      final playlists = ok(
        await container
            .read(playlistsControllerProvider.notifier)
            .getLikedSongs(),
      );
      await container
          .read(playlistsControllerProvider.notifier)
          .addSong(playlists.id, kLiked);
      await pumpEventQueue();

      final state = container.read(libraryControllerProvider);
      expect(state.liked, [kLiked]);
      expect(state.downloaded.map((s) => s.id), [
        'down-a',
      ], reason: 'le disque fait foi');
      expect(state.isLoading, isFalse);
      expect(state.failure, isNull);

      // Le retrait du favori passe par la source (playlists) : l'état dérivé
      // suit sans aucune écriture côté bibliothèque (aucun stockage dupliqué).
      await container
          .read(playlistsControllerProvider.notifier)
          .removeSong(playlists.id, kLiked.id);
      await pumpEventQueue();
      expect(container.read(libraryControllerProvider).liked, isEmpty);
    });

    test(
      'aimés sans playlist Liked : liste vide, jamais de création',
      () async {
        // Ni getLikedSongs(), ni load() ne créent la playlist : seuls les
        // écrans (Playlists au montage) la garantissent — la bibliothèque
        // n'écrit JAMAIS de playlist (cible : pas de course, pas de crash).
        final container = _container();
        final library = container.read(libraryControllerProvider.notifier);
        await library.load();
        await library.load();
        await pumpEventQueue();

        expect(container.read(libraryControllerProvider).liked, isEmpty);
        // Aucune playlist n'apparaît du côté dépôt.
        expect(container.read(playlistsControllerProvider).playlists, isEmpty);
      },
    );
  });

  group('conversion DownloadedTrack → Song', () {
    test(
      'porte pochette, artistes, album, année, durée, ids — jamais dérivés',
      () {
        final song = downloadedTrackToSong(kDownloaded);
        expect(
          song,
          const Song(
            id: 'down-a',
            title: 'Rolling in the Deep',
            artists: ['Adele', 'Vinyl Band'],
            artistIds: ['adele-1', 'vinyl-1'],
            albumName: '21',
            durationSeconds: 228,
            coverUrl: 'https://cdn.test/deep.jpg',
            year: '2010',
          ),
          reason:
              'aucun flux résolu ici : la lecture repasse par le résolveur '
              'local-d’abord',
        );
      },
    );

    test('dérivation : index de téléchargements convertis et reliés', () async {
      final container = _container(
        downloads: FakeDownloadRepository()..tracks = const [kDownloaded],
      );
      await container.read(libraryControllerProvider.notifier).load();
      await pumpEventQueue();

      final state = container.read(libraryControllerProvider);
      expect(state.downloaded, [downloadedTrackToSong(kDownloaded)]);
    });
  });

  group('loading et échecs typés', () {
    test(
      'échec de lecture downloads : échec typé publié, listes intactes',
      () async {
        final container = _container(
          downloads: FakeDownloadRepository()
            ..onList = () => const Err<List<DownloadedTrack>, Failure>(
              DownloadFailure(DownloadFailureReason.storage),
            ),
        );
        final library = container.read(libraryControllerProvider.notifier);
        await library.load();
        await pumpEventQueue();

        final state = container.read(libraryControllerProvider);
        expect(
          state.failure?.code,
          'download_storage',
          reason: 'échec typé avec code stable',
        );
        expect(
          state.downloaded,
          isEmpty,
          reason: 'jamais de données inventées',
        );
      },
    );

    test('load() pilote la lecture du dépôt downloads (et lui seul) ; l échec '
        'se tait dès qu une relecture réussit', () async {
      var fail = true;
      final downloads = FakeDownloadRepository()
        ..onList = () {
          final result = fail
              ? const Err<List<DownloadedTrack>, Failure>(
                  DownloadFailure(DownloadFailureReason.unknown),
                )
              : const Ok<List<DownloadedTrack>, Failure>([kDownloaded]);
          return result;
        };
      final container = _container(downloads: downloads);
      final library = container.read(libraryControllerProvider.notifier);

      await library.load();
      await pumpEventQueue();
      expect(
        container.read(libraryControllerProvider).failure?.code,
        'download_unknown',
      );

      fail = false;
      await library.load();
      await pumpEventQueue();
      final state = container.read(libraryControllerProvider);
      expect(state.failure, isNull);
      expect(state.downloaded.map((s) => s.id), ['down-a']);
    });
  });
}
