/// Contrôleur de la feature téléchargements (plan Phase D, tâche 4).
///
/// Un seul [Notifier] ([DownloadsNotifier]) pilote une seule valeur
/// immuable [DownloadsState] : la liste des morceaux présents sur le disque,
/// l'espace utilisé, l'échec global de gestion et l'état **par morceau**
/// (idle / téléchargement / succès / échec). Aucun `StateProvider` — la
/// discipline Riverpod 3.x du projet.
///
/// Le contrôleur ne touche ni `dart:io`, ni `http` : toutes les opérations
/// passent par le contrat [DownloadRepository] (dépôt de la couche `data/`,
/// surchargé à la composition et en test). Les échecs sont des [Failure]
/// typés publiés en valeur — jamais une exception au-delà de la frontière,
/// jamais de contenu inventé (un dépôt vide est une liste vide).
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/covers/offline_videos.dart';
import 'package:anymusic/data/lyrics/lyrics_repository.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Source du dépôt de téléchargements de la feature.
///
/// En production, `main.dart` la surcharge par le dépôt local réel
/// (`LocalDownloadRepository`). En test, par un faux `implements
/// DownloadRepository` — aucun fichier, aucun réseau.
final downloadsRepositoryProvider = Provider<DownloadRepository>((ref) {
  throw UnimplementedError(
    'downloadsRepositoryProvider non configuré : surchargez-le au montage '
    '(main.dart en production, override dans les tests).',
  );
});

/// Provider du contrôleur téléchargements — non autoDispose : l'état des
/// téléchargements survit aux changements d'onglet (la bibliothèque
/// hors-ligne est une vue durable).
final downloadsControllerProvider =
    NotifierProvider<DownloadsNotifier, DownloadsState>(DownloadsNotifier.new);

/// État affichable d'un morceau vis-à-vis de son téléchargement.
///
/// Cinq positions explicites — l'UI n'invente jamais un état intermédiaire.
enum SongDownloadStatus {
  /// Non téléchargé (ou retrait effectué) — bouton « Télécharger » armé.
  idle,

  /// Transfert en cours — bouton neutralisé, progression affichée.
  downloading,

  /// Dans la file ([DownloadsNotifier.downloadAll]) — « En attente ».
  queued,

  /// Présent sur le disque — mention « Téléchargé » + suppression.
  downloaded,

  /// Dernier essai échoué — message lisible + nouvelle tentative.
  failed,
}

/// État d'un morceau : statut, échec typé associé (seulement en `failed`) et
/// progression du transfert (seulement en `downloading`).
class SongDownloadState {
  /// État de [id] au dernier événement.
  const SongDownloadState(this.status, [this.failure, this.progress])
    : assert(
        status == SongDownloadStatus.failed || failure == null,
        'SongDownloadState : un échec n’accompagne que le statut failed.',
      );

  /// Statut courant.
  final SongDownloadStatus status;

  /// Échec typé du dernier essai, en `failed` uniquement.
  final Failure? failure;

  /// Progression du transfert en cours, en `downloading` uniquement ;
  /// `totalBytes` peut rester `null` (source sans `Content-Length`).
  final DownloadProgress? progress;

  @override
  bool operator ==(Object other) =>
      other is SongDownloadState &&
      other.status == status &&
      other.failure == failure &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(status, failure, progress);
}

/// Avancement de la file ([DownloadsNotifier.downloadAll]) : compteurs et
/// morceau en cours — un seul transfert à la fois.
class DownloadQueueState {
  /// File : [done] morceaux traités sur [total] demandés.
  const DownloadQueueState({
    required this.done,
    required this.total,
    this.currentId,
  });

  /// Morceaux déjà traités (succès, échec ou annulation).
  final int done;

  /// Morceaux en file au départ (les déjà téléchargés n'y figurent pas).
  final int total;

  /// Identifiant du morceau en cours de transfert, `null` quand la file
  /// vient d'être levée ou achevée.
  final String? currentId;

  @override
  bool operator ==(Object other) =>
      other is DownloadQueueState &&
      other.done == done &&
      other.total == total &&
      other.currentId == currentId;

  @override
  int get hashCode => Object.hash(done, total, currentId);
}

/// Valeur immuable de la feature : liste, espace, échec global, états par
/// morceau et état de la file. Égalité de valeur complète — un rebuild ne se
/// produit que sur un réel changement.
class DownloadsState {
  /// État consolidé du dépôt.
  const DownloadsState({
    this.tracks = const [],
    this.bytesUsed,
    this.isLoading = false,
    this.failure,
    this.queue,
    Map<String, SongDownloadState> songStates = const {},
  }) : _perSong = songStates;

  /// Morceaux réellement présents sur le disque (dépôt vide → liste vide).
  final List<DownloadedTrack> tracks;

  /// Espace réellement occupé, en octets ; `null` tant que non calculé —
  /// jamais deviné.
  final int? bytesUsed;

  /// Vrai pendant une lecture du dépôt ([DownloadsNotifier.load]).
  final bool isLoading;

  /// Échec global de gestion (lecture, suppression) ; `null` sinon.
  final Failure? failure;

  /// File en cours ([DownloadsNotifier.downloadAll]) ; `null` quand aucune
  /// file n'est active — jamais un indicateur résiduel.
  final DownloadQueueState? queue;

  /// États par morceau, indexés par `Song.id`.
  final Map<String, SongDownloadState> _perSong;

  /// Statut de [id] ; hors essai en cours, file ou échec mémorisé, **le
  /// disque fait foi** : présent dans [tracks] → `downloaded`, sinon
  /// `idle` — jamais inventé, jamais obsolète après un rechargement, et
  /// jamais honoré sur la seule parole du contrôleur (un succès dont le
  /// rafraîchissement du dépôt a échoué reste `idle` tant que le morceau
  /// n'est pas listé).
  SongDownloadStatus statusOf(String id) {
    final explicit = _perSong[id];
    const inFlight = {
      SongDownloadStatus.downloading,
      SongDownloadStatus.queued,
      SongDownloadStatus.failed,
    };
    if (explicit != null && inFlight.contains(explicit.status)) {
      return explicit.status;
    }
    for (final track in tracks) {
      if (track.id == id) return SongDownloadStatus.downloaded;
    }
    // L'état explicite `downloaded` n'est honoré **que** s'il est confirmé
    // par `tracks` (la boucle ci-dessus) : sinon le disque prime et le
    // morceau reste à `idle`.
    return SongDownloadStatus.idle;
  }

  /// Échec typé du dernier essai de [id] ; `null` hors `failed`.
  Failure? errorOf(String id) => _perSong[id]?.failure;

  /// Progression du transfert en cours de [id] ; `null` hors `downloading`
  /// (et, en `downloading`, tant qu'aucun chunk n'a été reçu).
  DownloadProgress? progressOf(String id) => _perSong[id]?.progress;

  /// Vue lecture seule des états par morceau publiés explicitement —
  /// l'écouteur racine des notifications y détecte les transitions
  /// `downloading → downloaded | failed` (jamais le disque seul).
  Map<String, SongDownloadState> get songStates => Map.unmodifiable(_perSong);

  /// Copie immuable ; les champs omis sont conservés.
  DownloadsState copyWith({
    List<DownloadedTrack>? tracks,
    int? bytesUsed,
    bool clearBytesUsed = false,
    bool isLoading = false,
    Failure? failure,
    bool clearFailure = false,
    DownloadQueueState? queue,
    bool clearQueue = false,
    Map<String, SongDownloadState>? perSong,
  }) {
    return DownloadsState(
      tracks: tracks ?? this.tracks,
      bytesUsed: clearBytesUsed ? null : (bytesUsed ?? this.bytesUsed),
      isLoading: isLoading,
      failure: clearFailure ? null : (failure ?? this.failure),
      queue: clearQueue ? null : (queue ?? this.queue),
      songStates: perSong ?? _perSong,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DownloadsState &&
      _listEquals(other.tracks, tracks) &&
      other.bytesUsed == bytesUsed &&
      other.isLoading == isLoading &&
      other.failure == failure &&
      other.queue == queue &&
      _mapEquals(other._perSong, _perSong);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(tracks),
    bytesUsed,
    isLoading,
    failure,
    queue,
    Object.hashAll(_perSong.entries),
  );
}

/// Contrôleur téléchargements : la seule machine à états de la feature.
class DownloadsNotifier extends Notifier<DownloadsState> {
  /// Transferts en vol, indexés par `Song.id` — garde « un seul download
  /// par id », à la demande directe comme dans la file.
  final Set<String> _activeIds = <String>{};

  /// Jeton d'annulation du transfert courant de chaque id.
  final Map<String, DownloadCancelToken> _tokens =
      <String, DownloadCancelToken>{};

  /// Dernière progression **publiée** de chaque id (dédoublonnage fin de
  /// transfert, publication au seuil — jamais de rebuild en rafale).
  final Map<String, DownloadProgress> _lastPublished =
      <String, DownloadProgress>{};

  /// File en cours : restants, dans l'ordre — [downloadAll] seul l'écrit.
  List<Song> _queueRemaining = const <Song>[];

  /// Une seule file à la fois.
  bool _queueRunning = false;

  /// Annulation demandée sur la file courante (transfert courant + restants).
  bool _queueCancelled = false;

  @override
  DownloadsState build() => const DownloadsState();

  /// Liste les téléchargements et recalcule l'espace utilisé (écran de
  /// gestion, rafraîchissement après opération). Un échec de lecture devient
  /// l'échec global typé, la liste restant telle quelle.
  Future<void> load() async {
    state = state.copyWith(isLoading: true);
    final repository = ref.read(downloadsRepositoryProvider);

    final listed = await _guard(() => repository.list());
    switch (listed) {
      case Ok(value: final tracks):
        final bytes = await _bytesUsed();
        state = state.copyWith(
          tracks: tracks,
          isLoading: false,
          clearFailure: true,
          bytesUsed: bytes is Ok<int, Failure> ? bytes.value : null,
          clearBytesUsed: bytes is! Ok<int, Failure>,
        );
        // Téléchargements d'avant l'enregistrement des pochettes, ou dont la
        // pochette avait échoué : complétés en tâche de fond.
        unawaited(
          ref.read(offlineCoversProvider)?.saveAll([
            for (final track in tracks) track.coverUrl,
          ]),
        );
        unawaited(_saveVideos([for (final track in tracks) track.toSong()]));
      case Err(:final failure):
        state = state.copyWith(isLoading: false, failure: failure);
    }
  }

  /// Télécharge [song] (qualité par défaut 320 kbps, repli borné géré par
  /// le dépôt). L'état du morceau suit `downloading → downloaded | failed` ;
  /// un succès rafraîchit la liste et l'espace affichés.
  Future<void> downloadSong(Song song) => _runSongDownload(song);

  /// Annule le transfert en cours de [id] : le dépôt abandonne le transfert
  /// (jeton) et le retour remet l'état à `idle` — sans exception, sans
  /// échec publié. Aucun effet sur un id sans transfert.
  void cancelDownload(String id) {
    _tokens[id]?.cancel();
  }

  /// Chemin unique d'un téléchargement (demande directe ou via file) :
  /// garde par id, jeton, progression au seuil, et remise d'état au retour
  /// (`downloaded` | `failed` typé | `idle` en cas d'annulation).
  Future<void> _runSongDownload(Song song) async {
    if (_activeIds.contains(song.id)) return;
    _activeIds.add(song.id);
    final token = DownloadCancelToken();
    _tokens[song.id] = token;
    _lastPublished.remove(song.id);
    _setSong(song.id, const SongDownloadState(SongDownloadStatus.downloading));
    final repository = ref.read(downloadsRepositoryProvider);

    final result = await _guard(
      () => repository.download(
        song,
        cancelToken: token,
        onProgress: (progress) => _onProgress(song.id, progress),
      ),
    );
    _activeIds.remove(song.id);
    _tokens.remove(song.id);
    _lastPublished.remove(song.id);
    switch (result) {
      case Ok():
        // La liste affichée et l'espace doivent refléter le disque : la
        // nouvelle entrée est relue depuis le dépôt, jamais concaténée à la
        // main. Le rafraîchissement précède la publication du succès pour
        // ne jamais publier un `downloaded` que `tracks` démentirait (le
        // disque fait foi) ni faire clignoter l'état `idle` entre les deux.
        await _refreshAfterMutation();
        _setSong(
          song.id,
          const SongDownloadState(SongDownloadStatus.downloaded),
        );
        // Pochette et paroles suivent le morceau (hors ligne) : en tâche de
        // fond, jamais bloquant ni en échec pour le téléchargement.
        unawaited(ref.read(offlineCoversProvider)?.save(song.coverUrl));
        unawaited(ref.read(lyricsRepositoryProvider).saveForDownload(song));
        unawaited(_saveVideos([song]));
      case Err(:final failure):
        // Annulation volontaire : retour à `idle`, jamais un échec publié.
        //
        // Fenêtre (~50 ms) : le dépôt teste le jeton ENTRE les chunks ; une
        // annulation posée pendant que le transfert courant part en panne
        // réseau peut remonter NoConnection/Timeout — le jeton annulé EST
        // la volonté de l'utilisateur, il prend quelle que soit la remontée
        // (jamais un faux « échec réseau » derrière « Annuler »).
        final cancelled =
            token.isCancelled ||
            (failure is DownloadFailure &&
                failure.reason == DownloadFailureReason.cancelled);
        _setSong(
          song.id,
          cancelled
              ? const SongDownloadState(SongDownloadStatus.idle)
              : SongDownloadState(SongDownloadStatus.failed, failure),
        );
    }
  }

  /// Progression d'un transfert : publiée seulement au changement de
  /// pourcent ≥ 1 **ou** d'un delta ≥ 256 Ko. Avec un total connu, [100 %]
  /// est toujours publié (fraction finale) ; **sans** total connu, le seuil
  /// d'octets fait foi (jamais de « 100 %'' inventé sans vérité a côté).
  void _onProgress(String id, DownloadProgress progress) {
    final last = _lastPublished[id];
    if (!_shouldRepublish(last, progress)) return;
    _lastPublished[id] = progress;
    _setSong(
      id,
      SongDownloadState(SongDownloadStatus.downloading, null, progress),
    );
  }

  /// Décision de publication (throttle) : premier état, finale (total couvert),
  /// ou franchissement des seuils du contrat refonte (§6). Comparaisons en
  /// pourcent ENTIER (même calcul que l'affichage, `DownloadProgress.percent`)
  /// — jamais le float où `0.29 × 100` vaut `28.999…`.
  bool _shouldRepublish(DownloadProgress? last, DownloadProgress progress) {
    if (last == null) return true;
    if (progress.receivedBytes == last.receivedBytes) return false;
    final percent = progress.percent;
    if (percent != null && percent >= 100) return true;
    final lastPercent = last.percent;
    if (lastPercent != null && percent != null && lastPercent != percent) {
      return true;
    }
    return progress.receivedBytes - last.receivedBytes >=
        kProgressPublishBytesThreshold;
  }

  /// Publie l'avancement de la file.
  void _publishQueue({
    required int done,
    required int total,
    String? currentId,
  }) {
    if (!ref.mounted) return;
    state = state.copyWith(
      queue: DownloadQueueState(done: done, total: total, currentId: currentId),
    );
  }

  /// File séquentielle d'[songs] : un seul transfert à la fois, dans
  /// l'ordre, en sautant les morceaux déjà téléchargés. Chaque échec est
  /// publié typé pour son morceau et la file passe au suivant — un incident
  /// réseau n'abandonne jamais la file entière. Une seconde file demandée
  /// pendant que la première tourne est ignorée ; [cancelQueue] annule le
  /// transfert courant et vide la suite (les restants passent de `queued`
  /// à `idle`).
  Future<void> downloadAll(List<Song> songs) async {
    if (_queueRunning) return;
    final pending = List<Song>.unmodifiable([
      for (final song in songs)
        if (!_activeIds.contains(song.id) &&
            state.statusOf(song.id) != SongDownloadStatus.downloaded)
          song,
    ]);
    if (pending.isEmpty) return;

    _queueRunning = true;
    _queueCancelled = false;
    _queueRemaining = pending.sublist(1);
    _publishQueue(done: 0, total: pending.length, currentId: pending.first.id);
    for (final rest in pending.sublist(1)) {
      _setSong(rest.id, const SongDownloadState(SongDownloadStatus.queued));
    }
    try {
      for (var i = 0; i < pending.length; i++) {
        final song = pending[i];
        _queueRemaining = pending.sublist(i + 1);
        if (_queueCancelled) {
          // Les restants passent de `queued` à `idle` ; les statuts déjà
          // réels (`downloaded` du disque, échec publié) ne sont pas
          // réécrits.
          if (state.statusOf(song.id) == SongDownloadStatus.queued) {
            _setSong(song.id, const SongDownloadState(SongDownloadStatus.idle));
          }
          continue;
        }
        await _runSongDownload(song);
        final nextId = i + 1 < pending.length ? pending[i + 1].id : null;
        _publishQueue(done: i + 1, total: pending.length, currentId: nextId);
      }
    } finally {
      _queueRunning = false;
      _queueCancelled = false;
      _queueRemaining = const <Song>[];
      if (ref.mounted) {
        state = state.copyWith(clearQueue: true);
      }
    }
  }

  /// Annule la file : le transfert courant (jeton) et tous les restants
  /// (`queued` → `idle`). Aucun fichier n'est supprimé ; les
  /// téléchargements déjà achevés de la file restent en place.
  void cancelQueue() {
    if (!_queueRunning) return;
    _queueCancelled = true;
    final currentId = state.queue?.currentId;
    if (currentId != null) {
      _tokens[currentId]?.cancel();
    }
    for (final song in _queueRemaining) {
      if (state.statusOf(song.id) == SongDownloadStatus.queued) {
        _setSong(song.id, const SongDownloadState(SongDownloadStatus.idle));
      }
    }
    _queueRemaining = const <Song>[];
  }

  /// Supprime le téléchargement de [id] (fichier + entrée). Un retrait
  /// réussi remet le morceau à `idle` et recalcule l'espace affiché ; un
  /// échec devient l'échec global typé, la liste restant intacte.
  Future<void> removeDownload(String id) async {
    final repository = ref.read(downloadsRepositoryProvider);
    final found = await _guard(() => repository.find(id));
    final cover = found is Ok<DownloadedTrack?, Failure>
        ? found.value?.coverUrl
        : null;

    final result = await _guard(() => repository.remove(id));
    switch (result) {
      case Ok():
        _setSong(id, const SongDownloadState(SongDownloadStatus.idle));
        await ref.read(lyricsRepositoryProvider).removeForDownload(id);
        await _refreshAfterMutation();
        final videos = ref.read(offlineVideosProvider);
        if (videos != null) {
          await videos.delete(id);
          await _refreshBytes();
        }
        // Pochette partagée par un album : gardée tant qu'un autre morceau
        // téléchargé l'utilise.
        if (cover != null && !state.tracks.any((t) => t.coverUrl == cover)) {
          await ref.read(offlineCoversProvider)?.delete(cover);
        }
      case Err(:final failure):
        state = state.copyWith(failure: failure);
    }
  }

  /// Enregistre les vidéos manquantes de [songs], sauf si l'utilisateur a
  /// masqué les vidéos. En tâche de fond, sans effet sur les morceaux.
  Future<void> _saveVideos(List<Song> songs) async {
    final videos = ref.read(offlineVideosProvider);
    if (videos == null || !ref.read(lucidAppearanceProvider).canvas) return;
    bool wanted(String id) => state.tracks.any((t) => t.id == id);
    // Un seul morceau : tout de suite, même si un rattrapage est en cours.
    final added = songs.length == 1
        ? await videos.save(songs.single) == VideoSaveResult.saved
        : await videos.saveAll(songs, stillWanted: wanted);
    if (added && ref.mounted) await _refreshBytes();
  }

  /// Place des morceaux et de leurs vidéos.
  Future<Result<int, Failure>> _bytesUsed() async {
    final songs = await _guard(ref.read(downloadsRepositoryProvider).bytesUsed);
    final videos = ref.read(offlineVideosProvider)?.bytesUsed ?? 0;
    return switch (songs) {
      Ok(:final value) => Ok(value + videos),
      Err() => songs,
    };
  }

  Future<void> _refreshBytes() async {
    final bytes = await _bytesUsed();
    if (bytes case Ok(:final value) when ref.mounted) {
      state = state.copyWith(bytesUsed: value);
    }
  }

  /// Relit le dépôt après une mutation réussie : la liste et l'espace
  /// affichés ne sont jamais dérivés à la main du résultat de l'opération —
  /// ils reflètent le disque tel que le dépôt le voit.
  Future<void> _refreshAfterMutation() async {
    final repository = ref.read(downloadsRepositoryProvider);
    final listed = await _guard(repository.list);
    if (listed case Ok(value: final tracks)) {
      final bytes = await _bytesUsed();
      state = state.copyWith(
        tracks: tracks,
        bytesUsed: bytes is Ok<int, Failure> ? bytes.value : null,
        clearBytesUsed: bytes is! Ok<int, Failure>,
        clearFailure: true,
      );
    }
  }

  /// Publie l'état de [id] ; le contrôleur ne vit que par le montage.
  void _setSong(String id, SongDownloadState songState) {
    if (!ref.mounted) return;
    state = state.copyWith(perSong: {...state._perSong, id: songState});
  }

  /// Frontière : une exception du dépôt devient un échec typé, jamais une
  /// exception au-delà (un échec déjà typé est conservé tel quel, le reste
  /// devient une panne de téléchargement non classée).
  Future<Result<T, Failure>> _guard<T>(
    Future<Result<T, Failure>> Function() run,
  ) async {
    try {
      return await run();
    } on Failure catch (failure) {
      return Err<T, Failure>(failure);
    } catch (_) {
      return Err<T, Failure>(DownloadFailure(DownloadFailureReason.unknown));
    }
  }
}

/// Égalité de contenu pour les listes immuables.
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Égalité de contenu pour les cartes immuables.
bool _mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) return false;
  }
  return true;
}
