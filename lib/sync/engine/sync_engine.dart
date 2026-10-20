/// Moteur de synchronisation : application des opérations et instantanés
/// (Phase F).
///
/// Règles de fusion (déterministes, idempotentes) :
/// - **union des ajouts** : un favori, une playlist ou un morceau ajouté d'un
///   côté finit des deux côtés ;
/// - **suppression propagée** : seules les suppressions voyagent dans le
///   payload (le client les déduit de son dernier état synchronisé) ;
/// - **ordre déterministe** : les morceaux déjà présents gardent leur ordre
///   local, les morceaux venus du pair sont ajoutés à la fin.
///
/// Identités : un morceau par son `id` source (stable entre appareils), une
/// playlist par son **nom normalisé** (les identifiants locaux sont des
/// entiers auto-incrémentés propres à chaque base).
///
/// Limite assumée : les **fichiers audio** ne traversent pas le protocole
/// (payload ≤ 256 KB). La bibliothèque ne propage donc que des suppressions ;
/// une création distante est refusée avec un code explicite, jamais acceptée
/// à tort.
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';

/// Compte rendu de l'application d'un instantané distant.
class SyncApplySummary {
  const SyncApplySummary({
    this.likedSongsAdded = 0,
    this.playlistsCreated = 0,
    this.songsAdded = 0,
  });

  /// Favoris ajoutés depuis le pair.
  final int likedSongsAdded;

  /// Playlists créées depuis le pair.
  final int playlistsCreated;

  /// Morceaux ajoutés dans des playlists existantes.
  final int songsAdded;

  /// `true` si l'instantané n'a rien changé localement.
  bool get isEmpty =>
      likedSongsAdded == 0 && playlistsCreated == 0 && songsAdded == 0;
}

/// Moteur de synchronisation : point d'entrée unique du serveur.
///
/// Il ne fait aucune E/S réseau : le serveur lui passe les payloads reçus, et
/// il délègue les écritures aux repositories existants (playlists,
/// téléchargements). Toute erreur est convertie en [Failure] typé.
class SyncEngine {
  /// Crée le moteur avec les repositories requis.
  ///
  /// [playlistRepo] : playlists et favoris (Liked Songs).
  /// [downloadRepo] : bibliothèque locale (suppressions uniquement).
  SyncEngine({required this.playlistRepo, required this.downloadRepo});

  final PlaylistRepository playlistRepo;
  final DownloadRepository downloadRepo;

  // -------------------------------------------------------------------------
  // Push : application des opérations reçues
  // -------------------------------------------------------------------------

  /// Traite un domaine de synchronisation (`library`, `playlists`, `favorites`).
  Future<SyncDomainResponse> processDomain(
    String domain,
    SyncDomainPayload payload,
  ) async {
    final accepted = <String>[];
    final errors = <String, String>{};

    for (final op in payload.operations) {
      final key = '${op.entityType}:${op.entityId}';
      final failure = await _applyOperation(domain, op);
      if (failure == null) {
        accepted.add(key);
      } else {
        errors[key] = failure.code;
      }
    }

    return SyncDomainResponse(
      accepted: accepted,
      errors: errors,
      serverTimestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Traite une synchronisation complète (les trois domaines).
  Future<FullSyncResponse> processFullSync(FullSyncPayload payload) async {
    final library = await processDomain('library', payload.library);
    final playlists = await processDomain('playlists', payload.playlists);
    final favorites = await processDomain('favorites', payload.favorites);

    return FullSyncResponse(
      library: library,
      playlists: playlists,
      favorites: favorites,
      serverTimestamp: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Applique une opération ; `null` = acceptée, sinon l'échec typé.
  Future<Failure?> _applyOperation(String domain, SyncOperation op) async {
    return switch (domain) {
      'library' => _applyLibraryOperation(op),
      'playlists' => _applyPlaylistOperation(op),
      'favorites' => _applyFavoriteOperation(op),
      _ => SyncProtocolFailure('unknown_domain: $domain'),
    };
  }

  // -------------------------------------------------------------------------
  // Bibliothèque (suppressions seulement)
  // -------------------------------------------------------------------------

  Future<Failure?> _applyLibraryOperation(SyncOperation op) async {
    switch (op) {
      case DeleteOperation(:final entityId):
        final result = await downloadRepo.remove(entityId);
        return result.when(ok: (_) => null, err: (failure) => failure);
      case CreateOperation():
        return const SyncProtocolFailure('library_transfer_out_of_scope');
      case UpdateOperation():
        return const SyncProtocolFailure('library_update_not_supported');
    }
  }

  // -------------------------------------------------------------------------
  // Playlists (identité = nom normalisé)
  // -------------------------------------------------------------------------

  Future<Failure?> _applyPlaylistOperation(SyncOperation op) async {
    switch (op) {
      case CreateOperation(:final payload):
        final name = _normalizedName(payload['name']);
        if (name == null) {
          return const PlaylistFailure(PlaylistFailureReason.invalidName);
        }
        if (name == kLikedSongsName) {
          return const SyncProtocolFailure('liked_songs_is_not_a_playlist');
        }
        final songs = _songsFrom(payload['songs']);
        final failure = await _upsertPlaylist(name, songs);
        return failure;
      case UpdateOperation(:final entityId, :final patch):
        final name = _normalizedName(entityId);
        if (name == null) {
          return const PlaylistFailure(PlaylistFailureReason.invalidName);
        }
        return _updatePlaylist(name, patch);
      case DeleteOperation(:final entityId):
        final name = _normalizedName(entityId);
        if (name == null) {
          return const PlaylistFailure(PlaylistFailureReason.invalidName);
        }
        if (name == kLikedSongsName) {
          return const SyncProtocolFailure('liked_songs_not_deletable');
        }
        final existing = await _findPlaylistByName(name);
        if (existing == null) {
          return null; // Idempotent : déjà absente.
        }
        final result = await playlistRepo.remove(existing.id);
        return result.when(ok: (_) => null, err: (failure) => failure);
    }
  }

  Future<Failure?> _updatePlaylist(
    String name,
    Map<String, Object?> patch,
  ) async {
    var current = await _findPlaylistByName(name);
    if (current == null) {
      // Une mise à jour peut arriver sans la création (création perdue lors
      // d'un passage interrompu) : on la rejoue comme une création, sans
      // inventer de morceaux — seuls ceux du patch sont ajoutés.
      final created = await playlistRepo.create(name);
      switch (created) {
        case Ok(value: final value):
          current = value;
        case Err(failure: final failure):
          return failure;
      }
    }
    final existingPlaylist = current;
    var working = existingPlaylist;

    final removed = patch['removeSongs'];
    if (removed is List) {
      for (final raw in removed) {
        if (raw is! String) continue;
        if (!working.songs.any((song) => song.id == raw)) continue;
        final result = await playlistRepo.removeSong(working.id, raw);
        switch (result) {
          case Ok(value: final updated):
            working = updated;
          case Err(failure: final failure):
            return failure;
        }
      }
    }

    final added = _songsFrom(patch['addSongs']);
    for (final song in added) {
      if (working.songs.any((existing) => existing.id == song.id)) continue;
      final result = await playlistRepo.addSong(working.id, song);
      switch (result) {
        case Ok(value: final updated):
          working = updated;
        case Err(failure: final failure):
          return failure;
      }
    }

    return null;
  }

  Future<Failure?> _upsertPlaylist(String name, List<Song> songs) async {
    var playlist = await _findPlaylistByName(name);
    if (playlist == null) {
      final created = await playlistRepo.create(name);
      switch (created) {
        case Ok(value: final value):
          playlist = value;
        case Err(failure: final failure):
          return failure;
      }
    }

    var current = playlist;
    for (final song in songs) {
      if (current.songs.any((existing) => existing.id == song.id)) continue;
      final result = await playlistRepo.addSong(current.id, song);
      switch (result) {
        case Ok(value: final updated):
          current = updated;
        case Err(failure: final failure):
          return failure;
      }
    }
    return null;
  }

  Future<Playlist?> _findPlaylistByName(String name) async {
    final playlists = await playlistRepo.watchAll().first;
    for (final playlist in playlists) {
      if (!playlist.isLikedSongs && playlist.name == name) return playlist;
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Favoris (Liked Songs)
  // -------------------------------------------------------------------------

  Future<Failure?> _applyFavoriteOperation(SyncOperation op) async {
    switch (op) {
      case CreateOperation(:final payload):
        final song = songFromJson(payload);
        if (song == null) {
          return const SyncProtocolFailure('favorite_missing_fields');
        }
        final liked = await playlistRepo.getOrCreateLikedSongs();
        switch (liked) {
          case Ok(value: final playlist):
            if (playlist.songs.any((existing) => existing.id == song.id)) {
              return null; // Idempotent.
            }
            final result = await playlistRepo.addSong(playlist.id, song);
            return result.when(ok: (_) => null, err: (failure) => failure);
          case Err(failure: final failure):
            return failure;
        }
      case DeleteOperation(:final entityId):
        final liked = await playlistRepo.getOrCreateLikedSongs();
        switch (liked) {
          case Ok(value: final playlist):
            if (!playlist.songs.any((song) => song.id == entityId)) {
              return null; // Idempotent.
            }
            final result = await playlistRepo.removeSong(playlist.id, entityId);
            return result.when(ok: (_) => null, err: (failure) => failure);
          case Err(failure: final failure):
            return failure;
        }
      case UpdateOperation():
        return const SyncProtocolFailure('favorite_update_not_supported');
    }
  }

  // -------------------------------------------------------------------------
  // Pull : instantané local et application d'un instantané distant
  // -------------------------------------------------------------------------

  /// Identifiants des morceaux réellement téléchargés (bibliothèque locale).
  Future<Result<List<String>, Failure>> downloadIds() async {
    final result = await downloadRepo.list();
    return result.when(
      ok: (tracks) => Ok([for (final track in tracks) track.id]),
      err: (failure) => Err(failure),
    );
  }

  /// Instantané de l'état synchronisable de cet appareil.
  Future<Result<SyncSnapshot, Failure>> snapshot({
    required String deviceId,
  }) async {
    try {
      final playlists = await playlistRepo.watchAll().first;
      var likedSongs = <Song>[];
      final remotePlaylists = <SyncPlaylistState>[];

      for (final playlist in playlists) {
        if (playlist.isLikedSongs || playlist.name == kLikedSongsName) {
          likedSongs = playlist.songs;
        } else {
          remotePlaylists.add(
            SyncPlaylistState(
              name: playlist.name,
              coverUrl: playlist.coverUrl,
              songs: playlist.songs,
            ),
          );
        }
      }

      return Ok(
        SyncSnapshot(
          deviceId: deviceId,
          generatedAt: DateTime.now().millisecondsSinceEpoch,
          likedSongs: likedSongs,
          playlists: remotePlaylists,
        ),
      );
    } catch (e) {
      return Err(SyncFailure(SyncFailureReason.unknown));
    }
  }

  /// Applique un instantané distant : **union des ajouts**, rien n'est
  /// supprimé ici (les suppressions arrivent par le push).
  Future<Result<SyncApplySummary, Failure>> applySnapshot(
    SyncSnapshot snapshot,
  ) async {
    var likedAdded = 0;
    var created = 0;
    var added = 0;

    final liked = await playlistRepo.getOrCreateLikedSongs();
    switch (liked) {
      case Ok(value: final playlist):
        var current = playlist;
        for (final song in snapshot.likedSongs) {
          if (current.songs.any((existing) => existing.id == song.id)) continue;
          final result = await playlistRepo.addSong(current.id, song);
          switch (result) {
            case Ok(value: final updated):
              current = updated;
              likedAdded++;
            case Err(failure: final failure):
              return Err(failure);
          }
        }
      case Err(failure: final failure):
        return Err(failure);
    }

    for (final remote in snapshot.playlists) {
      final name = remote.name.trim();
      if (name.isEmpty || name == kLikedSongsName) continue;

      final existing = await _findPlaylistByName(name);
      Playlist current;
      if (existing == null) {
        final result = await playlistRepo.create(name);
        switch (result) {
          case Ok(value: final playlist):
            current = playlist;
            created++;
          case Err(failure: final failure):
            return Err(failure);
        }
      } else {
        current = existing;
      }

      for (final song in remote.songs) {
        if (current.songs.any((local) => local.id == song.id)) continue;
        final result = await playlistRepo.addSong(current.id, song);
        switch (result) {
          case Ok(value: final updated):
            current = updated;
            added++;
          case Err(failure: final failure):
            return Err(failure);
        }
      }
    }

    return Ok(
      SyncApplySummary(
        likedSongsAdded: likedAdded,
        playlistsCreated: created,
        songsAdded: added,
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Aides
  // -------------------------------------------------------------------------

  static String? _normalizedName(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static List<Song> _songsFrom(Object? raw) {
    if (raw is! List) return const [];
    final songs = <Song>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final song = songFromJson(item.cast<String, Object?>());
      if (song != null) songs.add(song);
    }
    return songs;
  }
}
