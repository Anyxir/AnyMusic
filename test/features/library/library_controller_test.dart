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
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/library/library_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;

// La conversion `DownloadedTrack → Song` est désormais l'extension partagée
// `toSong()` du domaine (helper unique bibliothèque + téléchargements).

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

ProviderContainer _container({
  FakeDownloadRepository? downloads,
  PlaylistRepository? playlistRepository,
}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  return ProviderContainer(
    overrides: [
      playlistRepositoryProvider.overrideWithValue(
        playlistRepository ?? DriftPlaylistRepository(database),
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

/// Contexte du « red » visé (correction revue T10) : avant le fix, `load()`
/// ne re-souscrivait que downloads ; un échec d'origine playlists restait
/// affiché derrière un « Réessayer » qui ne rejouait que le disque. Ici, le
/// test échoue tant que `load()` n'invalide pas `playlistsControllerProvider`.
class FlakyPlaylistRepository implements PlaylistRepository {
  /// Nombre de tentatives de watch consommées (1re = échec, suivantes OK).
  int watchAttempts = 0;

  static const _failure = PlaylistFailure(PlaylistFailureReason.unknown);

  @override
  Stream<List<Playlist>> watchAll() {
    watchAttempts += 1;
    if (watchAttempts == 1) {
      // Première souscription : le flux meurt d'un échec typé.
      return Stream<List<Playlist>>.error(_failure);
    }
    return Stream.value(const []);
  }

  @override
  Future<Result<Playlist, Failure>> create(String name) async =>
      const Err<Playlist, Failure>(_failure);

  @override
  Future<Result<Playlist, Failure>> rename(String id, String name) async =>
      const Err<Playlist, Failure>(_failure);

  @override
  Future<Result<bool, Failure>> remove(String id) async =>
      const Ok<bool, Failure>(false);

  @override
  Future<Result<Playlist, Failure>> addSong(
    String playlistId,
    Song song,
  ) async => const Err<Playlist, Failure>(_failure);

  @override
  Future<Result<Playlist, Failure>> removeSong(
    String playlistId,
    String songId,
  ) async => const Err<Playlist, Failure>(_failure);

  @override
  Future<Result<Playlist, Failure>> reorder(
    String playlistId,
    int from,
    int to,
  ) async => const Err<Playlist, Failure>(_failure);

  @override
  Future<Result<Playlist, Failure>> getOrCreateLikedSongs() async =>
      const Err<Playlist, Failure>(_failure);

  @override
  Stream<List<Song>> songs(String playlistId) => Stream.value(const []);

  @override
  Future<Result<List<PlaylistTombstone>, Failure>> listTombstones() async =>
      const Ok<List<PlaylistTombstone>, Failure>([]);

  @override
  Future<Result<int, Failure>> putTombstone(
    String name,
    int deletedAt,
    String deletedBy,
  ) async => const Ok<int, Failure>(0);

  @override
  Future<Result<int, Failure>> purgeTombstonesBefore(int cutoffMs) async =>
      const Ok<int, Failure>(0);

  @override
  Future<Result<Playlist?, Failure>> applyRemoteState(
    RemoteStatePlanner planner,
  ) async => const Ok<Playlist?, Failure>(null);
}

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
        final song = kDownloaded.toSong();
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
      expect(state.downloaded, [kDownloaded.toSong()]);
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

  group('« Réessayer » rejoue le watch playlists (revue T10)', () {
    test('load() invalide le watch playlists : un échec d’origine playlists '
        'devient résoluble, jamais insoluble', () async {
      final flaky = FlakyPlaylistRepository();
      final container = _container(playlistRepository: flaky);
      final library = container.read(libraryControllerProvider.notifier);

      // Premier passage : le watch playlists meurt d'un échec typé —
      // dérivé tel quel (l'écran le rend en erreur plein écran). L'échec
      // est lu AVANT toute relance : load() invalide le watch et
      // consommerait déjà la 2e tentative (réussie) du dépôt instable.
      await pumpEventQueue();
      final failed = container.read(libraryControllerProvider);
      expect(
        failed.failure?.code,
        'playlist_unknown',
        reason: 'l’échec playlists est dérivé, jamais avalé',
      );
      expect(failed.isLoading, isFalse);

      // « Réessayer » : load() doit rejouer le watch playlists (même
      // chemin que l'écran Playlists onRetry), pas seulement le disque —
      // la 2e souscription du dépôt instable réussit alors.
      await library.load();
      // Le rebuild du provider invalidé est LAZY : il ne court qu'à la
      // prochaine souscription — les drains s'intercalent donc d'une
      // lecture (pattern `pumpFirstEmission` des tests du listener).
      var tours = 0;
      while (container.read(playlistsControllerProvider).isLoading) {
        await pumpEventQueue();
        tours += 1;
        expect(
          tours,
          lessThan(50),
          reason: 'la 2e émission du watch doit arriver',
        );
      }
      await pumpEventQueue();

      final state = container.read(libraryControllerProvider);
      expect(
        state.failure,
        isNull,
        reason: 'le « Réessayer » rejoue le watch playlists',
      );
      expect(
        state.isLoading,
        isFalse,
        reason: 'la 2e émission du watch est une vraie émission',
      );
      expect(state.liked, isEmpty);
      // Le « Réessayer » a bien REJOUÉ le watch (2e souscription), pas un
      // simple refresh inerte du disque.
      expect(flaky.watchAttempts, 2);
    });
  });
}
