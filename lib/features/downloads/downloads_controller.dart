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
/// Quatre positions explicites — l'UI n'invente jamais un état intermédiaire.
enum SongDownloadStatus {
  /// Non téléchargé (ou retrait effectué) — bouton « Télécharger » armé.
  idle,

  /// Transfert en cours — bouton neutralisé, progression affichée.
  downloading,

  /// Présent sur le disque — mention « Téléchargé » + suppression.
  downloaded,

  /// Dernier essai échoué — message lisible + nouvelle tentative.
  failed,
}

/// État d'un morceau : statut et échec typé associé (seulement en `failed`).
class SongDownloadState {
  /// État de [id] au dernier événement.
  const SongDownloadState(this.status, [this.failure])
      : assert(
          status == SongDownloadStatus.failed || failure == null,
          'SongDownloadState : un échec n’accompagne que le statut failed.',
        );

  /// Statut courant.
  final SongDownloadStatus status;

  /// Échec typé du dernier essai, en `failed` uniquement.
  final Failure? failure;

  @override
  bool operator ==(Object other) =>
      other is SongDownloadState &&
      runtimeType == other.runtimeType &&
      other.status == status &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(status, failure);
}

/// Valeur immuable de la feature : liste, espace, échec global, états par
/// morceau. Égalité de valeur complète — un rebuild ne se produit que sur un
/// réel changement.
class DownloadsState {
  /// État consolidé du dépôt.
  const DownloadsState({
    this.tracks = const [],
    this.bytesUsed,
    this.isLoading = false,
    this.failure,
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

  /// États par morceau, indexés par `Song.id`.
  final Map<String, SongDownloadState> _perSong;

  /// Statut de [id] ; hors essai en cours ou échec mémorisé, **le disque
  /// fait foi** : présent dans [tracks] → `downloaded`, sinon `idle` —
  /// jamais inventé, jamais obsolète après un rechargement, et jamais
  /// honoré sur la seule parole du contrôleur (un succès dont le rafraîchissement
  /// du dépôt a échoué reste `idle` tant que le morceau n'est pas listé).
  SongDownloadStatus statusOf(String id) {
    final explicit = _perSong[id];
    if (explicit != null &&
        (explicit.status == SongDownloadStatus.downloading ||
            explicit.status == SongDownloadStatus.failed)) {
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

  /// Copie immuable ; les champs omis sont conservés.
  DownloadsState copyWith({
    List<DownloadedTrack>? tracks,
    int? bytesUsed,
    bool clearBytesUsed = false,
    bool isLoading = false,
    Failure? failure,
    bool clearFailure = false,
    Map<String, SongDownloadState>? perSong,
  }) {
    return DownloadsState(
      tracks: tracks ?? this.tracks,
      bytesUsed: clearBytesUsed ? null : (bytesUsed ?? this.bytesUsed),
      isLoading: isLoading,
      failure: clearFailure ? null : (failure ?? this.failure),
      songStates: perSong ?? _perSong,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DownloadsState &&
      runtimeType == other.runtimeType &&
      _listEquals(other.tracks, tracks) &&
      other.bytesUsed == bytesUsed &&
      other.isLoading == isLoading &&
      other.failure == failure &&
      _mapEquals(other._perSong, _perSong);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(tracks),
    bytesUsed,
    isLoading,
    failure,
    Object.hashAll(_perSong.entries),
  );
}

/// Contrôleur téléchargements : la seule machine à états de la feature.
class DownloadsNotifier extends Notifier<DownloadsState> {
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
        final bytes = await _guard(repository.bytesUsed);
        state = state.copyWith(
          tracks: tracks,
          isLoading: false,
          clearFailure: true,
          bytesUsed: bytes is Ok<int, Failure> ? bytes.value : null,
          clearBytesUsed: bytes is! Ok<int, Failure>,
        );
      case Err(:final failure):
        state = state.copyWith(isLoading: false, failure: failure);
    }
  }

  /// Télécharge [song] (qualité par défaut 320 kbps, repli borné géré par
  /// le dépôt). L'état du morceau suit `downloading → downloaded | failed` ;
  /// un succès rafraîchit la liste et l'espace affichés.
  Future<void> downloadSong(Song song) async {
    _setSong(song.id, const SongDownloadState(SongDownloadStatus.downloading));
    final repository = ref.read(downloadsRepositoryProvider);

    final result = await _guard(() => repository.download(song));
    switch (result) {
      case Ok():
        // La liste affichée et l'espace doivent reflérer le disque : la
        // nouvelle entrée est relue depuis le dépôt, jamais concaténée à la
        // main. Le rafraîchissement précède la publication du succès pour
        // ne jamais publier un `downloaded` que `tracks` démentirait (le
        // disque fait foi) ni faire clignoter l'état `idle` entre les deux.
        await _refreshAfterMutation();
        _setSong(
          song.id,
          const SongDownloadState(SongDownloadStatus.downloaded),
        );
      case Err(:final failure):
        _setSong(
          song.id,
          SongDownloadState(SongDownloadStatus.failed, failure),
        );
    }
  }

  /// Supprime le téléchargement de [id] (fichier + entrée). Un retrait
  /// réussi remet le morceau à `idle` et recalcule l'espace affiché ; un
  /// échec devient l'échec global typé, la liste restant intacte.
  Future<void> removeDownload(String id) async {
    final repository = ref.read(downloadsRepositoryProvider);

    final result = await _guard(() => repository.remove(id));
    switch (result) {
      case Ok():
        _setSong(id, const SongDownloadState(SongDownloadStatus.idle));
        await _refreshAfterMutation();
      case Err(:final failure):
        state = state.copyWith(failure: failure);
    }
  }

  /// Relit le dépôt après une mutation réussie : la liste et l'espace
  /// affichés ne sont jamais dérivés à la main du résultat de l'opération —
  /// ils reflètent le disque tel que le dépôt le voit.
  Future<void> _refreshAfterMutation() async {
    final repository = ref.read(downloadsRepositoryProvider);
    final listed = await _guard(repository.list);
    if (listed case Ok(value: final tracks)) {
      final bytes = await _guard(repository.bytesUsed);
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
    state = state.copyWith(
      perSong: {...state._perSong, id: songState},
    );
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
