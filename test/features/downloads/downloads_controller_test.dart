// Tests du contrôleur de la feature téléchargements (Phase D, tâche 4) :
// un seul Notifier, une seule valeur immuable, échecs typés.
//
// Montage headless (ProviderContainer) sur un dépôt factice `implements
// DownloadRepository` : ni fichier réel, ni réseau, ni Flutter material.
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

const Song kSongB = Song(id: 'B17E5CDE', title: 'Set Fire', artists: ['Adele']);

const DownloadedTrack kTrack = DownloadedTrack(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  localPath: '/tmp/WQhKX4KX.mp4',
  qualityLabel: '320kbps',
  bytes: 4096,
  bitrateKbps: 320,
  durationSeconds: 286,
);

/// Dépôt factice : chaque opération répond via [handler] et enregistre ses
/// appels — aucune exception ne s'échappe, aucune donnée n'est inventée.
class FakeDownloadRepository implements DownloadRepository {
  FakeDownloadRepository({
    this.onDownload,
    this.onList,
    this.onRemove,
    this.onBytesUsed,
  });

  Result<DownloadedTrack, Failure> Function(Song song)? onDownload;
  Result<List<DownloadedTrack>, Failure> Function()? onList;
  Result<bool, Failure> Function(String id)? onRemove;
  Result<int, Failure> Function()? onBytesUsed;

  /// Variante asynchrone de [onDownload] (transfert « en vol » piloté par le
  /// test) — prioritaire sur [onDownload] quand elle est fournie.
  Future<Result<DownloadedTrack, Failure>> Function(Song song)? onDownloadAsync;

  final downloads = <Song>[];
  final removes = <String>[];
  int listCalls = 0;

  /// Fichiers « présents sur le disque » (réponses de [list]/[bytesUsed]).
  List<DownloadedTrack> tracks = const [];

  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
  }) async {
    downloads.add(song);
    final asyncHandler = onDownloadAsync;
    if (asyncHandler != null) {
      final result = await asyncHandler(song);
      if (result case Ok(value: final track)) {
        tracks = [...tracks, track];
      }
      return result;
    }
    final handler = onDownload;
    final result =
        handler?.call(song) ?? const Ok<DownloadedTrack, Failure>(kTrack);
    if (result case Ok(value: final track)) {
      tracks = [...tracks, track];
    }
    return result;
  }

  @override
  Future<Result<DownloadedTrack?, Failure>> find(String id) async {
    for (final track in tracks) {
      if (track.id == id) return Ok<DownloadedTrack?, Failure>(track);
    }
    return const Ok<DownloadedTrack?, Failure>(null);
  }

  @override
  Future<Result<List<DownloadedTrack>, Failure>> list() async {
    listCalls += 1;
    final handler = onList;
    if (handler != null) return handler();
    return Ok<List<DownloadedTrack>, Failure>(tracks);
  }

  @override
  Future<Result<bool, Failure>> remove(String id) async {
    removes.add(id);
    final handler = onRemove;
    if (handler != null) return handler(id);
    tracks = tracks.where((t) => t.id != id).toList();
    return const Ok<bool, Failure>(true);
  }

  @override
  Future<Result<int, Failure>> bytesUsed() async {
    final handler = onBytesUsed;
    if (handler != null) return handler();
    return Ok<int, Failure>(tracks.fold(0, (sum, t) => sum + t.bytes));
  }
}

const Failure kFailure = DownloadFailure(DownloadFailureReason.unknown);
const Failure kNetworkFailure = StreamFailure(StreamFailureReason.network);

/// Montage headless : dépôt surchargé, aucun moteur ni résolveur requis.
({ProviderContainer container, FakeDownloadRepository repository}) _harness({
  FakeDownloadRepository? repository,
}) {
  final repo = repository ?? FakeDownloadRepository();
  final container = ProviderContainer(
    overrides: [downloadsRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);
  return (container: container, repository: repo);
}

void main() {
  test('états initiaux : dépôt vide, aucun téléchargement en cours', () {
    final h = _harness();

    final state = h.container.read(downloadsControllerProvider);

    expect(state.tracks, isEmpty);
    expect(
      state.bytesUsed,
      isNull,
      reason: 'pas encore calculé, jamais inventé',
    );
    expect(state.isLoading, isFalse);
    expect(state.statusOf(kSong.id), SongDownloadStatus.idle);
  });

  test('load : liste et espace utilisé reflètent le dépôt', () async {
    final repo = FakeDownloadRepository()..tracks = const [kTrack];
    final h = _harness(repository: repo);

    await h.container.read(downloadsControllerProvider.notifier).load();

    final state = h.container.read(downloadsControllerProvider);
    expect(state.tracks, const [kTrack]);
    expect(state.bytesUsed, kTrack.bytes);
    expect(state.isLoading, isFalse);
    expect(state.failure, isNull);
  });

  test('load en échec : échec typé publié, liste inchangée', () async {
    final repo = FakeDownloadRepository()
      ..onList = () => const Err<List<DownloadedTrack>, Failure>(kFailure);
    final h = _harness(repository: repo);

    await h.container.read(downloadsControllerProvider.notifier).load();

    final state = h.container.read(downloadsControllerProvider);
    expect(state.failure, kFailure);
    expect(state.tracks, isEmpty);
  });

  test(
    'downloadSong : idle → downloading → succès, morceau ajouté à la liste',
    () async {
      final h = _harness();
      final notifier = h.container.read(downloadsControllerProvider.notifier);
      final statuses = <SongDownloadStatus>[];
      final sub = h.container.listen(
        downloadsControllerProvider.select((s) => s.statusOf(kSong.id)),
        (previous, next) => statuses.add(next),
        fireImmediately: true,
      );
      addTearDown(sub.close);

      await notifier.downloadSong(kSong);
      await pumpEventQueue();

      expect(statuses, [
        SongDownloadStatus.idle,
        SongDownloadStatus.downloading,
        SongDownloadStatus.downloaded,
      ], reason: 'chaque état explicite est publié, dans l’ordre');
      final state = h.container.read(downloadsControllerProvider);
      expect(state.tracks.map((t) => t.id), contains(kSong.id));
      expect(state.statusOf(kSong.id), SongDownloadStatus.downloaded);
      expect(h.repository.downloads, [kSong]);
    },
  );

  test('downloadSong en échec : échec typé, jamais d’exception', () async {
    final repo = FakeDownloadRepository()
      ..onDownload = (_) =>
          const Err<DownloadedTrack, Failure>(kNetworkFailure);
    final h = _harness(repository: repo);
    final notifier = h.container.read(downloadsControllerProvider.notifier);

    await notifier.downloadSong(kSong);
    await pumpEventQueue();

    final state = h.container.read(downloadsControllerProvider);
    expect(state.statusOf(kSong.id), SongDownloadStatus.failed);
    expect(state.errorOf(kSong.id), kNetworkFailure);
    expect(state.tracks, isEmpty);
  });

  test('succès dont le rafraîchissement échoue : le disque fait foi, jamais downloaded', () async {
    final repo = FakeDownloadRepository();
    repo.onDownload = (_) => const Ok<DownloadedTrack, Failure>(kTrack);
    repo.onList = () => const Err<List<DownloadedTrack>, Failure>(kFailure);
    final h = _harness(repository: repo);
    final notifier = h.container.read(downloadsControllerProvider.notifier);

    await notifier.downloadSong(kSong);
    await pumpEventQueue();

    final state = h.container.read(downloadsControllerProvider);
    expect(state.tracks, isEmpty, reason: 'le dépôt ne liste pas le morceau');
    expect(
      state.statusOf(kSong.id),
      SongDownloadStatus.idle,
      reason:
          'l’état explicite downloaded n’est honoré que si le morceau '
          'figure dans tracks (le disque fait foi)',
    );
  });

  test(
    'retry après échec : un second essai repart de failed vers downloading',
    () async {
      var fail = true;
      final repo = FakeDownloadRepository()
        ..onDownload = (_) => fail
            ? const Err<DownloadedTrack, Failure>(kNetworkFailure)
            : const Ok<DownloadedTrack, Failure>(kTrack);
      final h = _harness(repository: repo);
      final notifier = h.container.read(downloadsControllerProvider.notifier);

      await notifier.downloadSong(kSong);
      expect(
        h.container.read(downloadsControllerProvider).statusOf(kSong.id),
        SongDownloadStatus.failed,
      );
      fail = false;
      await notifier.downloadSong(kSong);
      await pumpEventQueue();

      final state = h.container.read(downloadsControllerProvider);
      expect(state.statusOf(kSong.id), SongDownloadStatus.downloaded);
      expect(
        state.errorOf(kSong.id),
        isNull,
        reason: 'l’échec antérieur est effacé',
      );
    },
  );

  test('removeDownload : retrait, état et espace recalculés', () async {
    final repo = FakeDownloadRepository()..tracks = const [kTrack];
    final h = _harness(repository: repo);
    final notifier = h.container.read(downloadsControllerProvider.notifier);
    await notifier.load();

    await notifier.removeDownload(kSong.id);
    await pumpEventQueue();

    final state = h.container.read(downloadsControllerProvider);
    expect(state.tracks, isEmpty);
    expect(state.statusOf(kSong.id), SongDownloadStatus.idle);
    expect(state.bytesUsed, 0, reason: 'l’espace reflète le retrait');
    expect(h.repository.removes, [kSong.id]);
  });

  test(
    'removeDownload en échec : échec typé global, liste inchangée',
    () async {
      final repo = FakeDownloadRepository()
        ..tracks = const [kTrack]
        ..onRemove = (_) => const Err<bool, Failure>(kFailure);
      final h = _harness(repository: repo);
      final notifier = h.container.read(downloadsControllerProvider.notifier);
      await notifier.load();

      await notifier.removeDownload(kSong.id);
      await pumpEventQueue();

      final state = h.container.read(downloadsControllerProvider);
      expect(state.failure, kFailure);
      expect(state.tracks, const [kTrack]);
    },
  );

  test('deux morceaux : les états sont indépendants par identifiant', () async {
    final h = _harness();
    final notifier = h.container.read(downloadsControllerProvider.notifier);

    await notifier.downloadSong(kSong);
    await pumpEventQueue();

    final state = h.container.read(downloadsControllerProvider);
    expect(state.statusOf(kSong.id), SongDownloadStatus.downloaded);
    expect(
      state.statusOf(kSongB.id),
      SongDownloadStatus.idle,
      reason: 'l’autre morceau n’est pas affecté',
    );
  });
}
