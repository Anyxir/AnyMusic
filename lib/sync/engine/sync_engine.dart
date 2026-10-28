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
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';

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

/// Compte rendu de l'application d'états distants (synchro v2, spec §7).
///
/// Un cycle peut n'écrire **rien** : l'état reçu est déjà convergent
/// (`isEmpty`). [mergedContents] et [removedNames] guident la reconstruction
/// complète de la baseline en fin de cycle réussi (spec §9.4).
class SyncMergeSummary {
  const SyncMergeSummary({
    this.statesWritten = 0,
    this.playlistsCreated = 0,
    this.songsAdded = 0,
    this.tombstonesApplied = 0,
    this.mergedContents = const {},
    this.removedNames = const {},
  });

  /// États distants réellement écrits (les `Skip` exclus).
  final int statesWritten;

  /// Playlists créées depuis le pair.
  final int playlistsCreated;

  /// Morceaux de l'état distant absents de la cible avant écriture.
  final int songsAdded;

  /// Tombstones ayant réellement supprimé une playlist locale.
  final int tombstonesApplied;

  /// Nom final → identifiants après **chaque écriture** (fusions et
  /// survivances de tombstone) : la baseline suivante s'y reconstruit.
  final Map<String, Set<String>> mergedContents;

  /// Noms disparus de la locale (supprimés **ou renommés**) à retirer de la
  /// baseline — la clé adoptée après un renommage entre par [mergedContents].
  final Set<String> removedNames;

  /// `true` si le cycle n'a rien écrit ni supprimé.
  bool get isEmpty =>
      statesWritten == 0 &&
      playlistsCreated == 0 &&
      songsAdded == 0 &&
      tombstonesApplied == 0 &&
      mergedContents.isEmpty &&
      removedNames.isEmpty;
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
  // Synchro v2 « le plus récent gagne » (spec §5-§7)
  //
  // Deux entrées (push côté serveur, pull côté client) partagent la même
  // logique [_apply] : états d'abord, tombstones ensuite, GC en fin de cycle.
  // Chaque état est lu, décidé et écrit dans UNE transaction (§7.3) via le
  // planner pur [_planState]/[_merge] confié au dépôt.
  // -------------------------------------------------------------------------

  /// Rétention des tombstones : purgées au-delà (spec §7.4).
  static const int _tombstoneRetentionMs = 30 * 24 * 60 * 60 * 1000;

  /// Instantané de l'état synchronisable de cet appareil (pull, v2).
  ///
  /// Porte toutes les playlists (Liked Songs comprise, comme état ordinaire)
  /// avec leurs stamps de contenu, plus les tombstones du dépôt. Les stamps
  /// `''` (≡ appareil local) sont substitués par [deviceId] **à la
  /// frontière** (plan §3.1) : le pair doit y lire un auteur réel.
  Future<Result<SyncStateSnapshot, Failure>> stateSnapshot({
    required String deviceId,
  }) async {
    try {
      final playlists = await playlistRepo.watchAll().first;
      final states = <SyncPlaylistState>[
        for (final playlist in playlists)
          SyncPlaylistState(
            name: playlist.name,
            coverUrl: playlist.coverUrl,
            songs: playlist.songs,
            updatedAt: playlist.updatedAt,
            updatedBy: playlist.updatedBy.isEmpty
                ? deviceId
                : playlist.updatedBy,
          ),
      ];

      final storedTombstones = await playlistRepo.listTombstones();
      final List<PlaylistTombstone> rows;
      switch (storedTombstones) {
        case Ok(value: final value):
          rows = value;
        case Err(failure: final failure):
          return Err(failure);
      }

      return Ok(
        SyncStateSnapshot(
          protocolVersion: kSyncProtocolVersion,
          deviceId: deviceId,
          generatedAt: DateTime.now().millisecondsSinceEpoch,
          states: states,
          tombstones: [
            for (final row in rows)
              SyncTombstone(
                name: row.name,
                deletedAt: row.deletedAt,
                deletedBy: row.deletedBy.isEmpty ? deviceId : row.deletedBy,
              ),
          ],
        ),
      );
    } catch (_) {
      return Err(SyncFailure(SyncFailureReason.unknown));
    }
  }

  /// Applique un message d'état reçu (push, côté serveur), fusion LWW
  /// identique au pull. Les échecs typés reviennent dans [SyncStateResponse]
  /// .failures — jamais d'exception au-delà de la frontière.
  Future<SyncStateResponse> processState(
    SyncStateMessage message, {
    required SyncBaseline baseline,
    required String myDeviceId,
  }) async {
    final failures = <SyncError>[];
    final applied = await _apply(
      message.states,
      message.tombstones,
      baseline,
      myDeviceId,
    );
    switch (applied) {
      case Ok(value: final outcome):
        failures.addAll(outcome.errors);
      case Err(failure: final failure):
        failures.add(
          SyncError(
            entityType: 'sync',
            entityId: '',
            code: failure.code,
            message: failure.code,
          ),
        );
    }
    return SyncStateResponse(
      protocolVersion: kSyncProtocolVersion,
      deviceId: myDeviceId,
      timestamp: DateTime.now().millisecondsSinceEpoch,
      failures: failures,
    );
  }

  /// Applique un instantané d'état distant (pull, côté client).
  ///
  /// [myDeviceId] : identité locale substituée aux stamps `''` **pour
  /// comparer uniquement** (plan §3.1) — les plans transportent les stamps
  /// tels quels.
  Future<Result<SyncMergeSummary, Failure>> applyState(
    SyncStateSnapshot snapshot, {
    required SyncBaseline baseline,
    required String myDeviceId,
  }) async {
    final applied = await _apply(
      snapshot.states,
      snapshot.tombstones,
      baseline,
      myDeviceId,
    );
    return switch (applied) {
      Ok(value: final outcome) => Ok(outcome.summary),
      Err(failure: final failure) => Err(failure),
    };
  }

  /// Cycle d'application partagé (spec §7) : états d'abord, tombstones
  /// ensuite, GC en fin de cycle.
  ///
  /// Chaque écriture est transactionnelle (§7.3) ; les compteurs du résumé ne
  /// sont engagés que si l'écriture a réussi. Les échecs d'un état (nom
  /// invalide) deviennent des [SyncError] typés sans interrompre le cycle.
  Future<Result<_ApplyOutcome, Failure>> _apply(
    List<SyncPlaylistState> states,
    List<SyncTombstone> tombstones,
    SyncBaseline baseline,
    String myDeviceId,
  ) async {
    // Garde §7.0 : tombstones connues, lues AVANT toute écriture du cycle.
    final knownResult = await playlistRepo.listTombstones();
    final List<PlaylistTombstone> known;
    switch (knownResult) {
      case Ok(value: final value):
        known = value;
      case Err(failure: final failure):
        return Err(failure);
    }

    // Noms reçus : une locale portant l'un d'eux n'est jamais candidate de
    // renommage (elle sera (re)appariée par son état homonyme, §5.3).
    final incomingNames = {for (final state in states) state.name.trim()};
    final usedIds = <String>{};
    final errors = <SyncError>[];

    var statesWritten = 0;
    var playlistsCreated = 0;
    var songsAdded = 0;
    var tombstonesApplied = 0;
    final mergedContents = <String, Set<String>>{};
    final removedNames = <String>{};

    // 1) États d'abord (§7).
    for (final remote in states) {
      final name = remote.name.trim();
      if (name.isEmpty) {
        errors.add(
          SyncError(
            entityType: 'playlist',
            entityId: remote.name,
            code: 'invalid_name',
            message: 'invalid_name',
          ),
        );
        continue;
      }

      // §7.0 : ne jamais (re)créer un état plus ancien qu'une suppression.
      var suppressed = false;
      for (final tomb in known) {
        if (tomb.name == name && tomb.deletedAt > remote.updatedAt) {
          suppressed = true;
          break;
        }
      }
      if (suppressed) continue;

      if (name == kLikedSongsName) {
        // Création paresseuse : jamais par le chemin création générique (une
        // seconde ligne homonyme briserait l'identité, spec §5.2).
        final liked = await playlistRepo.getOrCreateLikedSongs();
        switch (liked) {
          case Err(failure: final failure):
            return Err(failure);
          case Ok():
            break;
        }
      }

      RemoteStatePlan? plan;
      var addedHere = 0;
      String? renamedFromHere;
      RemoteStatePlan planner(List<Playlist> local) {
        final decided = _planState(
          local: local,
          remote: remote,
          name: name,
          baseline: baseline,
          myDeviceId: myDeviceId,
          incomingNames: incomingNames,
          usedIds: usedIds,
        );
        plan = decided.plan;
        addedHere = decided.added;
        renamedFromHere = decided.renamedFrom;
        return decided.plan;
      }

      final applied = await playlistRepo.applyRemoteState(planner);
      switch (applied) {
        case Err(failure: final failure):
          return Err(failure);
        case Ok():
          break;
      }

      final executed = plan;
      if (executed is WriteRemoteState) {
        statesWritten++;
        if (executed.existingId == null) playlistsCreated++;
        songsAdded += addedHere;
        mergedContents[executed.name] = {
          for (final song in executed.songs) song.id,
        };
        // Renommage adopté : l'ancien nom disparaît de la baseline suivante
        // (spec §9.4 re-cléfée, sans clé fantôme).
        final renamedFrom = renamedFromHere;
        if (renamedFrom != null) removedNames.add(renamedFrom);
      }
    }

    // 2) Tombstones ensuite (§7.4) : stockés dans tous les cas (re-poussés),
    //    puis arbitrés — zéro perte, la suppression concurrente perd.
    for (final tomb in tombstones) {
      final stored = await playlistRepo.putTombstone(
        tomb.name,
        tomb.deletedAt,
        tomb.deletedBy,
      );
      switch (stored) {
        case Err(failure: final failure):
          return Err(failure);
        case Ok():
          break;
      }

      // Liked Songs : jamais déletable par le pair (spec §5.2).
      if (tomb.name == kLikedSongsName) continue;

      final locals = await playlistRepo.watchAll().first;
      Playlist? target;
      for (final playlist in locals) {
        if (playlist.name == tomb.name) {
          target = playlist;
          break;
        }
      }
      if (target == null) continue;
      // Égalité stricte → locale survit : pas de départage deviceId sur les
      // tombstones (direction zéro-perte, §7.4-1).
      if (tomb.deletedAt <= target.updatedAt) continue;

      final base = baseline.playlistSongIds[target.name];
      if (base == null || _sameSet(_idsOf(target), base)) {
        // Locale inchangée depuis la dernière synchro → suppression propagée.
        final removed = await playlistRepo.remove(target.id);
        switch (removed) {
          case Err(failure: final failure):
            return Err(failure);
          case Ok():
            break;
        }
        tombstonesApplied++;
        removedNames.add(target.name);
        continue;
      }

      // Contenu concurrent modifié : il survit et adopte le stamp de
      // suppression (§7.4-2) — le re-push suivant l'emportera (§7.0 `>`).
      final targetId = target.id;
      RemoteStatePlan? tombPlan;
      RemoteStatePlan tombPlanner(List<Playlist> local) {
        for (final playlist in local) {
          if (playlist.id == targetId) {
            final write = WriteRemoteState(
              existingId: playlist.id,
              name: playlist.name,
              songs: playlist.songs,
              updatedAt: tomb.deletedAt,
              updatedBy: tomb.deletedBy,
            );
            tombPlan = write;
            return write;
          }
        }
        return const SkipRemoteState();
      }

      final applied = await playlistRepo.applyRemoteState(tombPlanner);
      switch (applied) {
        case Err(failure: final failure):
          return Err(failure);
        case Ok():
          break;
      }
      final executed = tombPlan;
      if (executed is WriteRemoteState) {
        mergedContents[executed.name] = {
          for (final song in executed.songs) song.id,
        };
      }
    }

    // 3) GC en fin de cycle : seules les tombstones récentes sont re-poussées.
    final cutoff =
        DateTime.now().millisecondsSinceEpoch - _tombstoneRetentionMs;
    final purged = await playlistRepo.purgeTombstonesBefore(cutoff);
    switch (purged) {
      case Err(failure: final failure):
        return Err(failure);
      case Ok():
        break;
    }

    return Ok(
      _ApplyOutcome(
        summary: SyncMergeSummary(
          statesWritten: statesWritten,
          playlistsCreated: playlistsCreated,
          songsAdded: songsAdded,
          tombstonesApplied: tombstonesApplied,
          mergedContents: mergedContents,
          removedNames: removedNames,
        ),
        errors: errors,
      ),
    );
  }

  /// Décision pure pour un état distant [remote] (spec §5.3, §7.1-7.2).
  ///
  /// Rend le plan d'écriture, le nombre de morceaux absents de la cible avant
  /// écriture, et l'ancien nom si le plan adopte un renommage (à retirer de
  /// la baseline, §9.4). [usedIds] suit les locales déjà appariées dans le
  /// cycle (jamais deux fois la même cible), [incomingNames] les noms reçus
  /// (une locale portant l'un d'eux n'est pas un candidat de renommage ; Liked
  /// Songs n'en est jamais un, §5.2).
  ({RemoteStatePlan plan, int added, String? renamedFrom}) _planState({
    required List<Playlist> local,
    required SyncPlaylistState remote,
    required String name,
    required SyncBaseline baseline,
    required String myDeviceId,
    required Set<String> incomingNames,
    required Set<String> usedIds,
  }) {
    // Liked Songs : cible unique, trouvée par son marqueur (§5.2).
    if (name == kLikedSongsName) {
      Playlist? liked;
      for (final playlist in local) {
        if (playlist.isLikedSongs || playlist.name == kLikedSongsName) {
          liked = playlist;
          break;
        }
      }
      if (liked == null || !usedIds.add(liked.id)) {
        return (plan: const SkipRemoteState(), added: 0, renamedFrom: null);
      }
      return _decide(
        candidate: liked,
        remote: remote,
        baseline: baseline,
        name: name,
        myDeviceId: myDeviceId,
      );
    }

    // Appariement par nom (§7.1).
    for (final playlist in local) {
      if (playlist.name != name || usedIds.contains(playlist.id)) continue;
      usedIds.add(playlist.id);
      return _decide(
        candidate: playlist,
        remote: remote,
        baseline: baseline,
        name: name,
        myDeviceId: myDeviceId,
      );
    }

    final remoteIds = [for (final song in remote.songs) song.id];
    if (remoteIds.isNotEmpty) {
      // Détection de renommage (§5.3) : une seule règle, dans l'ordre.
      final byBaseline = <Playlist>[];
      final byEquality = <Playlist>[];
      for (final playlist in local) {
        if (usedIds.contains(playlist.id)) continue;
        if (playlist.isLikedSongs || playlist.name == kLikedSongsName) {
          continue; // Jamais candidate de renommage (§5.2).
        }
        if (incomingNames.contains(playlist.name)) continue;
        final ids = _idsOf(playlist);
        final base = baseline.playlistSongIds[playlist.name];
        if (base != null && _sameSet(base, remoteIds)) {
          byBaseline.add(playlist);
        }
        if (_sameSet(ids, remoteIds)) byEquality.add(playlist);
      }
      if (byBaseline.length == 1) {
        final candidate = byBaseline.single;
        usedIds.add(candidate.id);
        return _decide(
          candidate: candidate,
          remote: remote,
          baseline: baseline,
          name: name,
          myDeviceId: myDeviceId,
        );
      }
      if (byEquality.length == 1) {
        final candidate = byEquality.single;
        usedIds.add(candidate.id);
        return _decide(
          candidate: candidate,
          remote: remote,
          baseline: baseline,
          name: name,
          myDeviceId: myDeviceId,
        );
      }
      // Étape 3 : contenu identique à une baseline → état inchangé depuis la
      // dernière synchro → ignorer (jamais de création fantôme, §5.3).
      for (final agreed in baseline.playlistSongIds.values) {
        if (_sameSet(agreed, remoteIds)) {
          return (plan: const SkipRemoteState(), added: 0, renamedFrom: null);
        }
      }
    }

    // Étape 4 : création (jamais de suppression déduite).
    return (
      plan: WriteRemoteState(
        existingId: null,
        name: name,
        songs: remote.songs,
        updatedAt: remote.updatedAt,
        updatedBy: remote.updatedBy,
      ),
      added: remoteIds.length,
      renamedFrom: null,
    );
  }

  /// Fusionne la cible [candidate] avec l'état distant et signale si le plan
  /// adopte un renommage (ancien nom ≠ nom final).
  ({RemoteStatePlan plan, int added, String? renamedFrom}) _decide({
    required Playlist candidate,
    required SyncPlaylistState remote,
    required SyncBaseline baseline,
    required String name,
    required String myDeviceId,
  }) {
    final decided = _merge(
      local: candidate,
      remote: remote,
      baselineContent: baseline.playlistSongIds[candidate.name],
      finalName: name,
      myDeviceId: myDeviceId,
    );
    return (
      plan: decided.plan,
      added: decided.added,
      renamedFrom: candidate.name == name ? null : candidate.name,
    );
  }

  /// Fusion LWW d'une locale [local] avec l'état distant [remote] (table
  /// §7.2). [baselineContent] = contenu convenu sous la clé **pré-renommage**
  /// (`local.name`) — relire `B[finalName]` après adoption perdrait la
  /// détection (spec §5.3).
  ///
  /// Ordre : un seul côté changé → ce côté ; les deux → union ordonnée par le
  /// stamp maximal (départage `resolve(updatedBy)`), ids partagés → entité
  /// `Song` **locale** (métadonnées non arbitrées, §6). Écrit seulement si le
  /// nom, l'ordre d'ids ou les stamps diffèrent — sinon `Skip` strict (aucune
  /// boucle : les stamps ne croissent que par de vrais événements).
  ({RemoteStatePlan plan, int added}) _merge({
    required Playlist local,
    required SyncPlaylistState remote,
    required Set<String>? baselineContent,
    required String finalName,
    required String myDeviceId,
  }) {
    final localIds = _idsOf(local);
    final localSet = localIds.toSet();
    final remoteIds = [for (final song in remote.songs) song.id];
    final remoteSet = remoteIds.toSet();

    // Pas d'entrée de baseline → les deux côtés considérés changés → union
    // (direction zéro-perte du premier cycle post-upgrade, §3.2).
    final localChanged =
        baselineContent == null || !_sameSet(localSet, baselineContent);
    final remoteChanged =
        baselineContent == null || !_sameSet(remoteSet, baselineContent);

    // Côté gagnant : il porte l'ordre des titres ET les stamps (§7.2).
    final bool remoteWins;
    final List<String> order;
    if (localChanged && remoteChanged) {
      remoteWins = _newer(
        remote.updatedAt,
        _resolve(remote.updatedBy, myDeviceId),
        local.updatedAt,
        _resolve(local.updatedBy, myDeviceId),
      );
      order = remoteWins
          ? [
              ...remoteIds,
              for (final id in localIds)
                if (!remoteSet.contains(id)) id,
            ]
          : [
              ...localIds,
              for (final id in remoteIds)
                if (!localSet.contains(id)) id,
            ];
    } else {
      remoteWins = !localChanged && remoteChanged;
      order = remoteWins ? remoteIds : localIds;
    }

    // Id partagé → entité locale conservée ; absent → payload distant.
    final localById = {for (final song in local.songs) song.id: song};
    final remoteById = {for (final song in remote.songs) song.id: song};
    final songs = [for (final id in order) localById[id] ?? remoteById[id]!];

    final renamed = local.name != finalName;
    final int updatedAt;
    final String updatedBy;
    final newer = _newer(
      remote.updatedAt,
      _resolve(remote.updatedBy, myDeviceId),
      local.updatedAt,
      _resolve(local.updatedBy, myDeviceId),
    );
    if (renamed) {
      // Renommage adopté → max des deux stamps (§7.2).
      updatedAt = newer ? remote.updatedAt : local.updatedAt;
      updatedBy = newer ? remote.updatedBy : local.updatedBy;
    } else if (remoteWins) {
      updatedAt = remote.updatedAt;
      updatedBy = remote.updatedBy;
    } else if (remote.updatedAt > local.updatedAt) {
      // Contenu local conservé → adoption du stamp distant plus récent (les
      // stamps restent véridiques pour l'arbitrage des tombstones, §7.4).
      updatedAt = remote.updatedAt;
      updatedBy = remote.updatedBy;
    } else {
      updatedAt = local.updatedAt;
      updatedBy = local.updatedBy;
    }

    final differs =
        renamed ||
        !_sameOrder(order, localIds) ||
        remote.updatedAt > local.updatedAt;
    if (!differs) return (plan: const SkipRemoteState(), added: 0);

    final added = [
      for (final id in order)
        if (!localSet.contains(id)) id,
    ].length;
    return (
      plan: WriteRemoteState(
        existingId: local.id,
        name: finalName,
        songs: songs,
        updatedAt: updatedAt,
        updatedBy: updatedBy,
      ),
      added: added,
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

  /// Identifiants d'une playlist, dans l'ordre.
  static List<String> _idsOf(Playlist playlist) => [
    for (final song in playlist.songs) song.id,
  ];

  /// Égalité d'ensembles d'identifiants (le contenu = ensemble, §6) ; accepte
  /// aussi les listes pour éviter des conversions à chaque appel.
  static bool _sameSet(Iterable<String> a, Iterable<String> b) {
    final setA = a is Set<String> ? a : a.toSet();
    final setB = b is Set<String> ? b : b.toSet();
    return setA.length == setB.length && setA.containsAll(setB);
  }

  /// Égalité d'ordres d'identifiants (l'ordre suit le gagnant, §7.2).
  static bool _sameOrder(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// `''` ≡ appareil local : substitué **pour comparer uniquement** — les
  /// plans transportent les stamps tels quels (plan §3.1).
  static String _resolve(String deviceId, String myDeviceId) =>
      deviceId.isEmpty ? myDeviceId : deviceId;

  /// Stamp maximal : horodatage, puis auteur à égalité stricte (départage du
  /// côté `resolve(updatedBy)` plus grand). Égalité parfaite → `false`
  /// (l'état local actuel gagne les ex-aequo, direction stable : son contenu
  /// est déjà celui écrit au cycle précédent).
  static bool _newer(int atA, String byA, int atB, String byB) =>
      atA > atB || (atA == atB && byA.compareTo(byB) > 0);
}

/// Issue d'un cycle d'application (privée) : résumé + échecs typés.
class _ApplyOutcome {
  const _ApplyOutcome({required this.summary, required this.errors});

  /// Compte rendu des écritures du cycle (spec §7, §9.4).
  final SyncMergeSummary summary;

  /// Échecs typés d'états (nom invalide, etc.) — jamais une exception.
  final List<SyncError> errors;
}
