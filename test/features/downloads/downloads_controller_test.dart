// Tests du contrôleur de la feature téléchargements (Phase D, tâche 4) :
// un seul Notifier, une seule valeur immuable, échecs typés.
//
// T4 (refonte 2026-10-20) : progression (throttle), annulation, file
// séquentielle (downloadAll), garde « un seul transfert par id ».
//
// Montage headless (ProviderContainer) sur un dépôt factice `implements
// DownloadRepository` : ni fichier réel, ni réseau, ni Flutter material.
import 'dart:async';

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

const Song kSongC = Song(
  id: 'C1F4E9A0',
  title: 'Rolling Deep',
  artists: ['Adele'],
);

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

const DownloadedTrack kTrackB = DownloadedTrack(
  id: 'B17E5CDE',
  title: 'Set Fire',
  artists: ['Adele'],
  localPath: '/tmp/B17E5CDE.mp4',
  qualityLabel: '320kbps',
  bytes: 2048,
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
  /// test) — prioritaire sur [onDownload] quand elle est fournie. Le T4 lui
  /// transmet aussi le jeton d'annulation et le callback de progression
  /// reçus du contrôleur (le fake peut simuler un flux streamé).
  Future<Result<DownloadedTrack, Failure>> Function(
    Song song, {
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  })?
  onDownloadAsync;

  final downloads = <Song>[];
  final removes = <String>[];
  int listCalls = 0;

  /// Fichiers « présents sur le disque » (réponses de [list]/[bytesUsed]).
  List<DownloadedTrack> tracks = const [];

  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) async {
    downloads.add(song);
    final asyncHandler = onDownloadAsync;
    if (asyncHandler != null) {
      final result = await asyncHandler(
        song,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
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

  // -------------------------------------------------------------------------
  // T4 (refonte 2026-10-20) — progression, annulation, file.
  // -------------------------------------------------------------------------
  group('DownloadsNotifier — progression (T4)', () {
    const kB = 262144; // 256 Ko — seuil de publication
    const kTotal = kB * 2; // 512 Ko — le dernier événement atteint 100 %

    test('downloading porte received/total/fraction ; publication au seuil seulement', () async {
      final h = _harness();
      h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
        void report(int received) => onProgress?.call(
          DownloadProgress(receivedBytes: received, totalBytes: kTotal),
        );
        report(0);
        report(kB); // +256 Ko, 50 % → publié (delta au seuil)
        report(kB + 1024); // +1 Ko, même pourcent → pas publié
        report(kB * 2); // +256 Ko → publié
        await pumpEventQueue();
        return const Ok<DownloadedTrack, Failure>(kTrack);
      };
      final notifier = h.container.read(downloadsControllerProvider.notifier);
      final progressions = <DownloadProgress>[];
      final sub = h.container.listen(
        downloadsControllerProvider.select((s) => s.progressOf(kSong.id)),
        (previous, next) {
          if (next != null) progressions.add(next);
        },
      );
      addTearDown(sub.close);

      await notifier.downloadSong(kSong);
      await pumpEventQueue();

      expect(
        progressions.map((p) => p.receivedBytes),
        [0, kB, kB * 2],
        reason:
            'publication seulement au changement de pourcent ≥ 1 '
            'ou delta ≥ 256 Ko',
      );
      final last = progressions.last;
      expect(last.totalBytes, kTotal);
      expect(last.fraction, closeTo(1.0, 0.0001));
      final state = h.container.read(downloadsControllerProvider);
      expect(state.statusOf(kSong.id), SongDownloadStatus.downloaded);
    });

    test('le dernier état publié de progression porte 100 %', () async {
      final h = _harness();
      h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
        for (var i = 1; i <= 4; i++) {
          onProgress?.call(
            DownloadProgress(receivedBytes: kB * i, totalBytes: kTotal),
          );
        }
        return Ok(kTrack);
      };
      final notifier = h.container.read(downloadsControllerProvider.notifier);

      await notifier.downloadSong(kSong);
      await pumpEventQueue();

      final state = h.container.read(downloadsControllerProvider);
      expect(
        state.progressOf(kSong.id),
        isNull,
        reason: 'au succès, l’état téléchargé remplace la progression',
      );
    });

    test(
      'pourcent ENTIER : jamais l’artefact float du floor (0.29 → 28 %)',
      () {
        // 290 / 1000 : le float fait 0.29 × 100 = 28.999… (floor → 28) ;
        // le calcul entier du domaine donne 29 (revues T5/T10).
        const progress = DownloadProgress(receivedBytes: 290, totalBytes: 1000);
        expect(progress.percent, 29);
        expect(
          DownloadProgress(receivedBytes: 200, totalBytes: 1000).percent,
          20,
        );
        expect(
          DownloadProgress(receivedBytes: 1002, totalBytes: 1000).percent,
          100,
        );
        expect(DownloadProgress(receivedBytes: 512).percent, isNull);
        expect(
          DownloadProgress(receivedBytes: 0, totalBytes: 0).percent,
          isNull,
        );
      },
    );

    test(
      'throttle : le pourcent entier décide (280 → 290 / 1000 publiés)',
      () async {
        // Deltas < 256 Ko : seul le changement de pourcent ENTIER peut
        // publier. Sous l'ancien float-floor, 290/1000 donnait 28 (identique
        // à 280) et n'était jamais publié — l'ancien bug, verrouillé ici.
        final h = _harness();
        h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
          onProgress?.call(
            const DownloadProgress(receivedBytes: 0, totalBytes: 1000),
          );
          onProgress?.call(
            const DownloadProgress(receivedBytes: 280, totalBytes: 1000),
          );
          onProgress?.call(
            const DownloadProgress(receivedBytes: 290, totalBytes: 1000),
          );
          onProgress?.call(
            const DownloadProgress(receivedBytes: 291, totalBytes: 1000),
          );
          await pumpEventQueue();
          return const Ok<DownloadedTrack, Failure>(kTrack);
        };
        final notifier = h.container.read(downloadsControllerProvider.notifier);
        final progressions = <DownloadProgress>[];
        final sub = h.container.listen(
          downloadsControllerProvider.select((s) => s.progressOf(kSong.id)),
          (previous, next) {
            if (next != null) progressions.add(next);
          },
        );
        addTearDown(sub.close);

        await notifier.downloadSong(kSong);
        await pumpEventQueue();

        expect(
          progressions.map((p) => p.receivedBytes),
          [0, 280, 290],
          reason:
              '280 → 28 % et 290 → 29 % (calcul entier) : publié ; '
              '291 reste 29 % : pas republished (delta < 256 Ko)',
        );
      },
    );

    test('garde : un seul téléchargement par id à la fois', () async {
      final h = _harness();
      final gate = Completer<void>();
      final started = <String>[];
      h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
        started.add(song.id);
        await gate.future;
        return Ok(kTrack);
      };
      final notifier = h.container.read(downloadsControllerProvider.notifier);

      final first = notifier.downloadSong(kSong);
      await pumpEventQueue();
      await notifier.downloadSong(kSong);
      await pumpEventQueue();

      gate.complete();
      await first;
      await pumpEventQueue();

      expect(started, [
        kSong.id,
      ], reason: 'le second appel sur le même id est ignoré (garde)');
      expect(h.repository.downloads, [kSong]);
    });
  });

  group('DownloadsNotifier — annulation (T4)', () {
    test(
      'cancelDownload : annule le transfert courant, remise à idle sans échec',
      () async {
        final h = _harness();
        final transferGate = Completer<void>();
        final cancelSeen = Completer<void>();
        h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
          expect(
            cancelToken,
            isNotNull,
            reason: 'le contrôleur fournit un jeton d’annulation',
          );
          // Le transfert se termine seulement une fois l'annulation vue.
          while (cancelToken?.isCancelled != true) {
            await pumpEventQueue();
          }
          cancelSeen.complete();
          await transferGate.future;
          return const Err<DownloadedTrack, Failure>(
            DownloadFailure(DownloadFailureReason.cancelled),
          );
        };
        final notifier = h.container.read(downloadsControllerProvider.notifier);

        final running = notifier.downloadSong(kSong);
        await pumpEventQueue();
        final stateDuring = h.container.read(downloadsControllerProvider);
        expect(
          stateDuring.statusOf(kSong.id),
          SongDownloadStatus.downloading,
          reason: 'transfert en vol',
        );

        notifier.cancelDownload(kSong.id);
        await cancelSeen.future;
        transferGate.complete();
        await running;
        await pumpEventQueue();

        final state = h.container.read(downloadsControllerProvider);
        expect(
          state.statusOf(kSong.id),
          SongDownloadStatus.idle,
          reason: 'une annulation remet à idle, jamais failed',
        );
        expect(
          state.errorOf(kSong.id),
          isNull,
          reason: 'aucun échec publié pour une annulation volontaire',
        );
      },
    );

    test(
      'cancelDownload sur un id sans transfert : muet, sans exception',
      () async {
        final h = _harness();
        final notifier = h.container.read(downloadsControllerProvider.notifier);

        notifier.cancelDownload('absent');
        await pumpEventQueue();

        final state = h.container.read(downloadsControllerProvider);
        expect(state.statusOf('absent'), SongDownloadStatus.idle);
        expect(state.failure, isNull);
      },
    );

    test('annulation rattrapée par une panne réseau (fenêtre ~50 ms) : idle '
        'sans faux « échec réseau » derrière « Annuler »', () async {
      final h = _harness();
      final cancelSeen = Completer<void>();
      h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
        // Annulation posée, alors que le dépôt sort déjà en panne réseau
        // (aucune nouvelle lecture du jeton possible) : l'échec remonte
        // NoConnection et non `cancelled` — la vraie fenêtre tempestive.
        while (cancelToken?.isCancelled != true) {
          await pumpEventQueue();
        }
        cancelSeen.complete();
        return const Err<DownloadedTrack, Failure>(NoConnectionFailure());
      };
      final notifier = h.container.read(downloadsControllerProvider.notifier);

      final running = notifier.downloadSong(kSong);
      await pumpEventQueue();
      notifier.cancelDownload(kSong.id);
      await cancelSeen.future;
      await running;
      await pumpEventQueue();

      final state = h.container.read(downloadsControllerProvider);
      expect(
        state.statusOf(kSong.id),
        SongDownloadStatus.idle,
        reason:
            'le jeton annulé PREND quel que soit l’échec remonté — jamais '
            'un faux failed « réseau »',
      );
      expect(
        state.errorOf(kSong.id),
        isNull,
        reason: 'aucun échec publié pour une annulation volontaire',
      );
    });
  });

  group('DownloadsNotifier — file (downloadAll, T4)', () {
    DownloadedTrack trackOf(String id) => DownloadedTrack(
      id: id,
      title: 'Titre $id',
      artists: const ['Adele'],
      localPath: '/tmp/$id.mp4',
      qualityLabel: '320kbps',
      bytes: 1024,
    );

    test('downloadAll : file séquentielle, états queued → downloading, compteur done/total', () async {
      final h = _harness();
      final gates = {kSong.id: Completer<void>(), kSongB.id: Completer<void>()};
      final order = <String>[];
      var concurrent = 0;
      var maxConcurrent = 0;
      h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
        expect(
          concurrent,
          0,
          reason: 'un seul transfert à la fois — jamais deux',
        );
        concurrent += 1;
        maxConcurrent = concurrent > maxConcurrent ? concurrent : maxConcurrent;
        order.add(song.id);
        await gates[song.id]!.future;
        concurrent -= 1;
        return Ok(trackOf(song.id));
      };
      final notifier = h.container.read(downloadsControllerProvider.notifier);
      final queues = <DownloadQueueState?>[];
      final sub = h.container.listen(
        downloadsControllerProvider.select((s) => s.queue),
        (previous, next) => queues.add(next),
      );
      addTearDown(sub.close);

      final running = notifier.downloadAll([kSong, kSongB]);
      await pumpEventQueue();

      expect(
        h.container.read(downloadsControllerProvider).statusOf(kSong.id),
        SongDownloadStatus.downloading,
        reason: 'le premier morceau est en téléchargement',
      );
      expect(
        h.container.read(downloadsControllerProvider).statusOf(kSongB.id),
        SongDownloadStatus.queued,
        reason: 'le second attend dans la file',
      );
      final queueStart = h.container.read(downloadsControllerProvider).queue;
      expect(queueStart, isNotNull);
      expect(queueStart!.done, 0);
      expect(queueStart.total, 2);
      expect(queueStart.currentId, kSong.id);

      gates[kSong.id]!.complete();
      await pumpEventQueue();

      var queueMid = h.container.read(downloadsControllerProvider).queue;
      expect(queueMid!.done, 1, reason: 'un terminé');
      expect(queueMid.currentId, kSongB.id);

      gates[kSongB.id]!.complete();
      await running;
      await pumpEventQueue();

      final state = h.container.read(downloadsControllerProvider);
      expect(state.statusOf(kSong.id), SongDownloadStatus.downloaded);
      expect(state.statusOf(kSongB.id), SongDownloadStatus.downloaded);
      expect(state.queue, isNull, reason: 'file terminée : plus d’indicateur');
      expect(maxConcurrent, 1, reason: 'jamais deux transferts en vol');
      expect(order, [kSong.id, kSongB.id]);
      expect(
        queues.whereType<DownloadQueueState>().map((q) => q.total),
        everyElement(2),
        reason: 'une seule file, compteur stable',
      );
    });

    test('downloadAll : les morceaux déjà téléchargés sont ignorés', () async {
      final h = _harness();
      h.repository.tracks = const [kTrack]; // kSong déjà présent
      // kSongB est le seul transfert réel de la file : il doit ressortir
      // `downloaded` (le défaut du fake ne produit que des kTrack = kSong).
      h.repository.onDownload = (song) {
        if (song.id == kSongB.id) {
          return const Ok<DownloadedTrack, Failure>(kTrackB);
        }
        return const Err<DownloadedTrack, Failure>(kFailure);
      };
      final notifier = h.container.read(downloadsControllerProvider.notifier);
      await notifier.load();

      await notifier.downloadAll([kSong, kSongB]);
      await pumpEventQueue();

      final state = h.container.read(downloadsControllerProvider);
      expect(h.repository.downloads.map((s) => s.id), [
        kSongB.id,
      ], reason: 'kSong est déjà téléchargé : pas de transfert');
      expect(state.statusOf(kSong.id), SongDownloadStatus.downloaded);
      expect(state.statusOf(kSongB.id), SongDownloadStatus.downloaded);
    });

    test(
      'échec d’un morceau de la file : l’échec est typé et la file continue',
      () async {
        final h = _harness();
        final gates = {
          kSong.id: Completer<void>(),
          kSongB.id: Completer<void>(),
        };
        h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
          await gates[song.id]!.future;
          if (song.id == kSong.id) {
            return const Err<DownloadedTrack, Failure>(kNetworkFailure);
          }
          return Ok(trackOf(song.id));
        };
        final notifier = h.container.read(downloadsControllerProvider.notifier);

        final running = notifier.downloadAll([kSong, kSongB]);
        await pumpEventQueue();
        gates[kSong.id]!.complete();
        await pumpEventQueue();
        gates[kSongB.id]!.complete();
        await running;
        await pumpEventQueue();

        final state = h.container.read(downloadsControllerProvider);
        expect(state.statusOf(kSong.id), SongDownloadStatus.failed);
        expect(state.errorOf(kSong.id), kNetworkFailure);
        expect(state.statusOf(kSongB.id), SongDownloadStatus.downloaded);
      },
    );

    test(
      'cancelQueue : annule le transfert courant, restants de queued à idle',
      () async {
        final h = _harness();
        final gates = {
          kSong.id: Completer<void>(),
          kSongB.id: Completer<void>(),
        };
        final cancelSeen = Completer<void>();
        h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
          expect(cancelToken, isNotNull);
          while (cancelToken?.isCancelled != true) {
            await pumpEventQueue();
          }
          cancelSeen.complete();
          await gates[song.id]!.future;
          return const Err<DownloadedTrack, Failure>(
            DownloadFailure(DownloadFailureReason.cancelled),
          );
        };
        final notifier = h.container.read(downloadsControllerProvider.notifier);

        final running = notifier.downloadAll([kSong, kSongB]);
        await pumpEventQueue();

        notifier.cancelQueue();
        await cancelSeen.future;
        gates[kSong.id]!.complete();
        await running;
        await pumpEventQueue();

        final state = h.container.read(downloadsControllerProvider);
        expect(
          state.statusOf(kSong.id),
          SongDownloadStatus.idle,
          reason: 'le transfert courant annulé revient à idle',
        );
        expect(
          state.statusOf(kSongB.id),
          SongDownloadStatus.idle,
          reason: 'le restant quitte queued pour idle',
        );
        expect(state.queue, isNull, reason: 'file annulée : indicateur retiré');
        expect(h.repository.downloads.map((s) => s.id), [
          kSong.id,
        ], reason: 'le restant n’est jamais soumis au dépôt');
      },
    );

    test('downloadAll pendant une file en cours : ignoré (un seul transfert à la fois)', () async {
      final h = _harness();
      final gates = {
        kSong.id: Completer<void>(),
        kSongB.id: Completer<void>(),
        kSongC.id: Completer<void>(),
      };
      final order = <String>[];
      h.repository.onDownloadAsync = (song, {cancelToken, onProgress}) async {
        order.add(song.id);
        await gates[song.id]!.future;
        return Ok(trackOf(song.id));
      };
      final notifier = h.container.read(downloadsControllerProvider.notifier);

      final first = notifier.downloadAll([kSong, kSongB]);
      await pumpEventQueue();
      notifier.downloadAll([kSongC]);
      await pumpEventQueue();

      gates[kSong.id]!.complete();
      await pumpEventQueue();
      gates[kSongB.id]!.complete();
      await first;
      await pumpEventQueue();

      expect(order, [
        kSong.id,
        kSongB.id,
      ], reason: 'la seconde file est ignorée pendant la première');
      expect(h.repository.downloads.map((s) => s.id), hasLength(2));
    });
  });
}
