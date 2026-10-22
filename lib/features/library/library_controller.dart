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
/// [LibraryState] en dérive seul. [load()] ne fait que déclencher la lecture
/// du dépôt downloads — il ne crée **pas** la playlist "Liked Songs"
/// (l'écran Playlists la garantit à son montage ; créer ici risque une course
/// avec les autres vues et masquerait un échec réel).
///
/// La conversion `DownloadedTrack → Song` est **locale** à cette feature :
/// elle alimente l'affichage (pochette, artistes, album, année, durée, ids)
/// mais ne rattache aucun flux résolu — la lecture passe par le résolveur
/// local-d'abord, déjà câblé au montage.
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

  bool contains(String songId) =>
      liked.any((song) => song.id == songId) ||
      downloaded.any((song) => song.id == songId);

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
      downloaded: [for (final track in tracks) downloadedTrackToSong(track)],
      isLoading: playlistsState.isLoading || downloadsLoading,
      failure: failure,
    );
  }

  /// Chargement initial et rafraîchissement : relit le dépôt downloads. Aucun
  /// effet sur les playlists (la création de Liked Songs reste la
  /// responsabilité de l'écran Playlists — jamais dupliquée ici).
  Future<void> load() async {
    await ref.read(downloadsControllerProvider.notifier).load();
  }
}

/// Conversion `DownloadedTrack → Song`, **locale à la Bibliothèque**.
///
/// Porte uniquement l'affichage : pochette, artistes + ids, album, année,
/// durée et l'identifiant source commun.`resolvedStream` reste `null` — la
/// lecture d'un titre téléchargé repasse par le résolveur **local-d'abord**
/// (propre au montage, jamais ici) : ce mappage n'est pas le chemin de
/// lecture, uniquement celui de l'affichage.
Song downloadedTrackToSong(DownloadedTrack track) => Song(
  id: track.id,
  title: track.title,
  artists: track.artists,
  artistIds: track.artistIds,
  albumName: track.albumName,
  durationSeconds: track.durationSeconds,
  coverUrl: track.coverUrl,
  year: track.year,
);

/// Égalité de contenu pour les listes immuables.
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
