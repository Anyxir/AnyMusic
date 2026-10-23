/// Contrôleur de la Bibliothèque (refonte 2026-10-20, tâche 8, spec §7).
///
/// Un point clé : ce [Notifier] ne stocke **rien** en propre — il **dérive**
/// son état des sources déjà existantes de l'application :
/// - [playlistsControllerProvider] pour les titres **aimés** (la playlist
///   "Liked Songs" publiée par son watch) ;
/// - [downloadsControllerProvider] pour les titres **téléchargés** (le disque
///   fait foi) — lecture par `select` pour éviter tout rebuild sur les
///   événements de progression.
///
/// Jamais de stockage dupliqué, jamais de recomptage à la main : quand un
/// favori est ajouté, retiré, ou qu'un téléchargement change, l'état
/// [LibraryState] en dérive seul. [load()] relit le dépôt downloads **et
/// ré-évalue le watch playlists** (aucune lecture divergente à la main, voir
/// sa doc) — il ne crée **pas** la playlist "Liked Songs" (l'écran Playlists
/// la garantit à son montage ; créer ici risque une course avec les autres
/// vues et masquerait un échec réel).
///
/// La conversion `DownloadedTrack → Song` est **partagée** : l'extension
/// `DownloadedTrackToSong.toSong` du domaine (helper unique avec l'écran
/// de gestion des téléchargements), l'affichage n'attache aucun flux résolu
/// — la lecture passe par le résolveur local-d'abord, déjà câblé au montage.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Valeur immuable de la Bibliothèque : titres aimés, titres téléchargés,
/// chargement, échec typé. Égalité de valeur complète — un rebuild se
/// produit seulement sur un réel changement des sources.
class LibraryState {
  /// État dérivé des providers (aucun stockage propre).
  const LibraryState({
    this.liked = const [],
    this.downloaded = const [],
    this.isLoading = true,
    this.failure,
  });

  /// Titres aimés — `Song` publiés par la playlist "Liked Songs" (ordre du
  /// dépôt). Aucune playlist aimée (pas encore créée) → liste vide.
  final List<Song> liked;

  /// Titres téléchargés — conversion des [DownloadedTrack] du disque.
  final List<Song> downloaded;

  /// Vrai tant qu'une source n'a pas publié (première émission du watch
  /// playlists ou première lecture downloads).
  final bool isLoading;

  /// Échec typé de la source défaillante (lecture ou gestion downloads,
  /// watch playlists) ; `null` sinon. Jamais de contenu inventé : les listes
  /// restent telles que le disque / le dépôt les publient.
  final Failure? failure;

  /// Les deux sections sont vides : état vide honnête de l'écran.
  bool get isEmpty => liked.isEmpty && downloaded.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is LibraryState &&
      other.runtimeType == runtimeType &&
      _listEquals(other.liked, liked) &&
      _listEquals(other.downloaded, downloaded) &&
      other.isLoading == isLoading &&
      other.failure == failure;

  @override
  int get hashCode => Object.hash(
    Object.hashAll(liked),
    Object.hashAll(downloaded),
    isLoading,
    failure,
  );
}

/// Provider du contrôleur Bibliothèque — non autoDispose : la bibliothèque
/// survit aux changements d'onglet (vue durable, comme playlists/downloads).
final libraryControllerProvider =
    NotifierProvider<LibraryNotifier, LibraryState>(LibraryNotifier.new);

/// Contrôleur Bibliothèque : la dérivation seule, sans écriture.
class LibraryNotifier extends Notifier<LibraryState> {
  @override
  LibraryState build() {
    final playlistsState = ref.watch(playlistsControllerProvider);
    final tracks = ref.watch(
      downloadsControllerProvider.select((state) => state.tracks),
    );
    final downloadsLoading = ref.watch(
      downloadsControllerProvider.select((state) => state.isLoading),
    );
    final downloadsFailure = ref.watch(
      downloadsControllerProvider.select((state) => state.failure),
    );

    // Liked Songs : la première playlist aimée du dépôt (jamais plus d'une
    // en pratique — le dépôt la crée idempotente).
    Playlist? likedPlaylist;
    for (final playlist in playlistsState.playlists) {
      if (playlist.isLikedSongs) {
        likedPlaylist = playlist;
        break;
      }
    }

    // Échec typé dérivé : la source downloads d'abord (gestion du disque),
    // puis le watch playlists — l'écran rend l'un OU l'autre, jamais un
    // silence.
    final failure = downloadsFailure ?? playlistsState.failure;

    return LibraryState(
      liked: likedPlaylist?.songs ?? const <Song>[],
      downloaded: [for (final track in tracks) track.toSong()],
      isLoading: playlistsState.isLoading || downloadsLoading,
      failure: failure,
    );
  }

  /// Chargement initial et rafraîchissement : relit le dépôt downloads **et
  /// ré-évalue la source playlists** (correction revue T8/T10 : un échec
  /// d'origine playlists — rendu en erreur plein écran côté bibliothèque —
  /// ne devait pas rester insoluble derrière un bouton « Réessayer » qui ne
  /// retentait que le disque). L'invalidation rejoue le watch playlists tel
  /// quel (même chemin que l'écran Playlists `onRetry`) : jamais une
  /// relecture divergente à la main. Aucune création de Liked Songs ici
  /// (responsabilité de l'écran Playlists).
  Future<void> load() async {
    ref.invalidate(playlistsControllerProvider);
    await ref.read(downloadsControllerProvider.notifier).load();
  }
}

/// Conversion `DownloadedTrack → Song` : **partagée** (helper du domaine,
/// extension `DownloadedTrackToSong.toSong`), jamais dupliquée ici —
/// la bibliothèque et l'écran de gestion consomment le même [Song] d'affichage.

/// Égalité de contenu pour les listes immuables.
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
