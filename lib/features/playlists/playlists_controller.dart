/// Contrôleur de la feature playlists (Phase D, tâche 5 — spec §7).
///
/// Un seul [Notifier] ([PlaylistsNotifier]) pilote une seule valeur immuable
/// [PlaylistsState] : la liste des playlists, l'état de premier chargement et
/// le dernier échec typé. Aucun `StateProvider` — la discipline Riverpod 3.x
/// du projet.
///
/// **Le dépôt fait foi** : la liste n'est jamais reconstruite à la main, elle
/// suit `PlaylistRepository.watchAll()` (abonnement dans [PlaylistsNotifier
/// .build], résilié à la destruction). Les opérations CRUD retournent leur
/// [Result] à l'appelant (l'UI décide) et publient l'échec en valeur — jamais
/// d'exception au-delà de la frontière, jamais de contenu inventé.
///
/// La lecture passe par le contrôleur **existant** (`setQueue` de
/// `features/player`) : cette feature ne pilote ni le moteur ni la
/// résolution, elle recharge la file. Une playlist vide laisse la file
/// intacte (`Ok(0)`), plutôt que de la purger ou de la garnir d'inventions.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Source du dépôt de playlists de la feature.
///
/// En production, `main.dart` la surcharge par le dépôt Drift réel
/// (`DriftPlaylistRepository`, couche `data/local/`). En test, par le dépôt
/// réel ouvert sur une base mémoire — jamais un DAO mocké (spec §10).
final playlistRepositoryProvider = Provider<PlaylistRepository>((ref) {
  throw UnimplementedError(
    'playlistRepositoryProvider non configuré : surchargez-le au montage '
    '(main.dart en production, override dans les tests).',
  );
});

/// Provider du contrôleur playlists — non autoDispose : les playlists
/// survivent aux changements d'onglet (la bibliothèque est une vue durable).
final playlistsControllerProvider =
    NotifierProvider<PlaylistsNotifier, PlaylistsState>(PlaylistsNotifier.new);

/// Valeur immuable de la feature : liste publiée par le dépôt, premier
/// chargement, dernier échec. Égalité de valeur complète.
class PlaylistsState {
  /// État consolidé du dépôt.
  const PlaylistsState({
    this.playlists = const [],
    this.isLoading = true,
    this.failure,
  });

  /// Playlists dans l'ordre du dépôt (plus récente en premier), chacune avec
  /// ses morceaux dans leur ordre. Dépôt vide → liste vide.
  final List<Playlist> playlists;

  /// Vrai tant que la première émission du watch n'est pas arrivée.
  final bool isLoading;

  /// Dernier échec typé publié (CRUD ou lecture) ; `null` sinon.
  final Failure? failure;

  /// Recherche par identifiant ; `null` si absente (jamais d'invention).
  Playlist? byId(String id) {
    for (final playlist in playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  /// Copie immuable ; les champs omis sont conservés.
  PlaylistsState copyWith({
    List<Playlist>? playlists,
    bool? isLoading,
    Failure? failure,
    bool clearFailure = false,
  }) => PlaylistsState(
    playlists: playlists ?? this.playlists,
    isLoading: isLoading ?? this.isLoading,
    failure: clearFailure ? null : (failure ?? this.failure),
  );

  @override
  bool operator ==(Object other) =>
      other is PlaylistsState &&
      runtimeType == other.runtimeType &&
      _listEquals(other.playlists, playlists) &&
      other.isLoading == isLoading &&
      other.failure == failure;

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(playlists), isLoading, failure);
}

/// Contrôleur playlists : la seule machine à états de la feature.
class PlaylistsNotifier extends Notifier<PlaylistsState> {
  @override
  PlaylistsState build() {
    final repository = ref.read(playlistRepositoryProvider);

    // Le watch est la source d'affichage unique : toute mutation du dépôt
    // (ici ou ailleurs dans l'app) re-publie la liste. L'abonnement est
    // résilié à la destruction du contrôleur.
    final subscription = repository.watchAll().listen(
      (playlists) {
        if (!ref.mounted) return;
        state = state.copyWith(playlists: playlists, isLoading: false);
      },
      onError: (Object _) {
        // Le flux est cassé : un échec typé publié, jamais un crash muet.
        if (!ref.mounted) return;
        state = state.copyWith(
          isLoading: false,
          failure: const PlaylistFailure(PlaylistFailureReason.unknown),
        );
      },
    );
    ref.onDispose(subscription.cancel);

    return const PlaylistsState();
  }

  /// Crée une playlist au [name] normalisé.
  Future<Result<Playlist, Failure>> create(String name) =>
      _act(() => _repository.create(name));

  /// Renomme la playlist [id]. Bloqué si c'est la playlist "Liked Songs".
  Future<Result<Playlist, Failure>> rename(String id, String name) async {
    final playlist = state.byId(id);
    if (playlist?.isLikedSongs == true) {
      return _publish<Playlist>(
        const PlaylistFailure(PlaylistFailureReason.unknown),
      );
    }
    return _act(() => _repository.rename(id, name));
  }

  /// Supprime la playlist [id] et ses entrées (cascade) — idempotente.
  /// Bloqué si c'est la playlist "Liked Songs".
  Future<Result<bool, Failure>> remove(String id) async {
    final playlist = state.byId(id);
    if (playlist?.isLikedSongs == true) {
      return _publish<bool>(
        const PlaylistFailure(PlaylistFailureReason.unknown),
      );
    }
    return _act(() => _repository.remove(id));
  }

  /// Ajoute [song] en fin de playlist [playlistId] (idempotent).
  Future<Result<Playlist, Failure>> addSong(String playlistId, Song song) =>
      _act(() => _repository.addSong(playlistId, song));

  /// Retire le morceau [songId] et re-dense les positions.
  Future<Result<Playlist, Failure>> removeSong(
    String playlistId,
    String songId,
  ) => _act(() => _repository.removeSong(playlistId, songId));

  /// Déplace l'entrée [from] vers [to] (indices 0-based de position).
  Future<Result<Playlist, Failure>> reorder(
    String playlistId,
    int from,
    int to,
  ) => _act(() => _repository.reorder(playlistId, from, to));

  /// Recharge la playlist [playlistId] dans la file du contrôleur **existant**
  /// et lance [startIndex] (0 par défaut).
  ///
  /// La lecture se fait dans l'**état** que [watchAll] publie déjà (il inclut
  /// les morceaux) : aucune souscription supplémentaire, aucun `.first` sur un
  /// flux de requête. Le chemin ne dépend donc pas de la boucle d'événements
  /// — un appelant peut charger la file dans la foulée d'une publication, ce
  /// qui est exactement le cas d'un appui sur « Lecture » — et la file est
  /// construite sur le même instantané que celui affiché à l'écran (jamais sur
  /// une relecture divergente).
  ///
  /// Retourne le nombre de morceaux réellement chargés :
  /// - `Ok(0)` : playlist existante mais **vide** — la file est laissée
  ///   intacte, aucun morceau inventé, aucun appel moteur ;
  /// - `Err(not_found)` : playlist absente de l'état publié ;
  /// - `Err(playlist_invalid_index)` : [startIndex] hors bornes — la file est
  ///   laissée intacte (jamais de reprise silencieuse bornée).
  ///
  /// Dès que la file est chargée, la réponse est **`Ok(n)`** : un échec de
  /// **lecture** (résolution du flux, moteur) est ensuite porté par l'état du
  /// lecteur (`playerControllerProvider`, rendu par l'écran lecteur) — jamais
  /// par ce `Result`. `setQueue` n'élève rien : il publie ses échecs en valeur
  /// dans l'état joueur. Seule une exception **inattendue** au moment du
  /// chargement (frontière) devient `Err(playlist_unknown)`, elle aussi
  /// publiée en valeur.
  Future<Result<int, Failure>> playPlaylist(
    String playlistId, {
    int startIndex = 0,
  }) async {
    final playlist = state.byId(playlistId);
    if (playlist == null) {
      return _publish<int>(NotFoundFailure(playlistId));
    }

    final songs = playlist.songs;
    if (songs.isEmpty) return const Ok<int, Failure>(0);
    if (startIndex < 0 || startIndex >= songs.length) {
      return _publish<int>(
        const PlaylistFailure(PlaylistFailureReason.invalidIndex),
      );
    }

    try {
      await ref
          .read(playerControllerProvider.notifier)
          .setQueue(songs, startIndex: startIndex);
    } catch (_) {
      // Frontière : toute exception inattendue du chargement devient un
      // échec playlist typé. Aucune branche `on Failure` ici — `setQueue`
      // ne lève jamais : un échec de lecture est publié DANS l'état du
      // lecteur, et documenté comme tel au-dessus.
      return _publish<int>(
        const PlaylistFailure(PlaylistFailureReason.unknown),
      );
    }
    return Ok<int, Failure>(songs.length);
  }

  /// Récupère la playlist "Liked Songs" (cœur), la crée si elle n'existe pas.
  Future<Result<Playlist, Failure>> getLikedSongs() =>
      _act(() => _repository.getOrCreateLikedSongs());

  /// Vérifie si [song] est dans la playlist "Liked Songs".
  bool isLiked(Song song) {
    final likedPlaylists = state.playlists
        .where((p) => p.isLikedSongs)
        .toList();
    if (likedPlaylists.isEmpty) return false;
    final liked = likedPlaylists.first;
    return liked.songs.any((s) => s.id == song.id);
  }

  /// Bascule le "Like" de [song] : ajoute à "Liked Songs" si absent,
  /// retire si présent.
  Future<Result<Playlist, Failure>> toggleLike(Song song) async {
    // D'abord, s'assurer que la playlist Liked Songs existe (création via dépôt)
    final likedResult = await _repository.getOrCreateLikedSongs();
    switch (likedResult) {
      case Err(:final failure):
        return _publish<Playlist>(failure);
      case Ok(value: final likedPlaylist):
        final isCurrentlyLiked = likedPlaylist.songs.any(
          (s) => s.id == song.id,
        );
        if (isCurrentlyLiked) {
          return _act(() => _repository.removeSong(likedPlaylist.id, song.id));
        } else {
          return _act(() => _repository.addSong(likedPlaylist.id, song));
        }
    }
  }

  /// Dépôt courant (jamais caché dans un champ : re-lecture à chaque appel).
  PlaylistRepository get _repository => ref.read(playlistRepositoryProvider);

  /// Exécute une opération du dépôt, publie son échec en valeur et le
  /// renvoie — un succès efface l'échec précédent, un échec ne détruit rien.
  Future<Result<T, Failure>> _act<T>(
    Future<Result<T, Failure>> Function() operation,
  ) async {
    final result = await _protect(operation);
    switch (result) {
      case Ok():
        _publishState(failure: null, clearFailure: true);
      case Err(:final failure):
        _publishState(failure: failure);
    }
    return result;
  }

  /// Frontière : une exception de ramenée à un échec typé (un [Failure]
  /// déjà levé est conservé tel quel, le reste devient un échec playlist non
  /// classé) — jamais d'exception au-delà de cette frontière.
  Future<Result<T, Failure>> _protect<T>(
    Future<Result<T, Failure>> Function() operation,
  ) async {
    try {
      return await operation();
    } on Failure catch (failure) {
      return Err<T, Failure>(failure);
    } catch (_) {
      return Err<T, Failure>(
        const PlaylistFailure(PlaylistFailureReason.unknown),
      );
    }
  }

  /// Publie un échec déjà typé (chemin court de [playPlaylist]).
  Result<T, Failure> _publish<T>(Failure failure) {
    _publishState(failure: failure);
    return Err<T, Failure>(failure);
  }

  /// Pose l'échec dans l'état si le contrôleur est encore monté.
  void _publishState({Failure? failure, bool clearFailure = false}) {
    if (!ref.mounted) return;
    state = state.copyWith(failure: failure, clearFailure: clearFailure);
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
