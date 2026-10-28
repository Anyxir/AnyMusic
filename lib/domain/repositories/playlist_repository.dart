/// Contrat de gestion des playlists locales (Phase D, tâche 5).
///
/// Deuxième périmètre d'**écriture locale** du projet, premier exploité du
/// socle Drift (spec §7 : tables `playlists` + `playlist_entries`). Le
/// domaine ne décrit que des valeurs pures — ni `package:drift`, ni
/// `dart:io`, ni Flutter (garde `test/architecture/domain_is_pure_test.dart`)
/// ; l'implémentation SQLite vit dans `lib/data/local/`, la feature ne
/// parle qu'à ce contrat.
///
/// Toutes les opérations retournent un [Result] typé : jamais d'exception
/// au-delà de la frontière, jamais de contenu inventé (une liste vide est une
/// liste vide, un échec porte son [Failure]).
///
/// Invariants de persistance (portés par le schéma et le dépôt, jamais par
/// la feature) :
/// - les entrées d'une playlist sont **denses** : `position` vaut
///   `0..n-1` sans trou ni doublon, après chaque mutation ;
/// - la **suppression d'une playlist supprime ses entrées** (clé étrangère
///   `ON DELETE CASCADE`) : aucune entrée orpheline ;
/// - une playlist n'a **jamais deux fois le même morceau** : `addSong` est
///   idempotent sur un morceau déjà présent (le dédoublonnage est porté par
///   un index unique, pas par l'appelant).
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';

// ---------------------------------------------------------------------------
// Plan d'application d'un état distant (synchro v2) — spec §7.3.
//
// Le moteur de synchro ne **décide** jamais d'écrire lui-même : il construit
// un [RemoteStatePlan] pur (aucun effet de bord) à partir de l'état local
// qu'il vient de lire, et le confie au dépôt. C'est le dépôt qui, dans
// **une transaction unique**, relit l'état local, appelle le planner puis
// exécute le plan — lecture + décision + écriture sont indivisibles (spec
// §7.3 : pas de fenêtre où l'état local pourrait bouger entre la décision et
// l'écriture).
// ---------------------------------------------------------------------------

/// Décision pure d'application d'un état distant pour **une** playlist.
sealed class RemoteStatePlan {
  const RemoteStatePlan();
}

/// Ne rien écrire (état distant plus ancien, non modifié, etc.).
final class SkipRemoteState extends RemoteStatePlan {
  const SkipRemoteState();
}

/// Écrire l'état distant : soit mettre à jour [existingId] (renommage,
/// remplacement de contenu), soit créer si [existingId] est `null`. Les
/// stamps [updatedAt]/[updatedBy] sont écrits **tels quels** (jamais
/// ré-écrits par l'horloge locale) : c'est l'état distant qui les porte.
final class WriteRemoteState extends RemoteStatePlan {
  const WriteRemoteState({
    this.existingId,
    required this.name,
    required this.songs,
    required this.updatedAt,
    required this.updatedBy,
  });

  /// Playlist locale cible ; `null` = création.
  final String? existingId;

  /// Nom final (normalisé par le dépôt).
  final String name;

  /// Morceaux dans l'ordre final.
  final List<Song> songs;

  /// Horodatage de contenu distant (écrit tel quel).
  final int updatedAt;

  /// Appareil auteur distant (écrit tel quel, `''` autorisé ≡ local).
  final String updatedBy;
}

/// Planner pur : reçoit l'état local complet (ordre `watchAll`) et rend le
/// plan pour l'état distant en cours d'application.
typedef RemoteStatePlanner = RemoteStatePlan Function(
  List<Playlist> localPlaylists,
);

/// Gestion des playlists locales : CRUD, entrées, ordre et lecture.
abstract interface class PlaylistRepository {
  /// Crée une playlist nommée [name] et retourne la playlist créée.
  ///
  /// [name] est **normalisé** (espaces de bord retirés) ; un nom vide après
  /// normalisation → [PlaylistFailure] `invalid_name` — jamais de playlist
  /// sans nom. Un échec d'écriture laisse la base inchangée.
  Future<Result<Playlist, Failure>> create(String name);

  /// Renomme la playlist [id] en [name] (même normalisation que [create]).
  ///
  /// Playlist absente → [NotFoundFailure] ; nom vide → [PlaylistFailure]
  /// `invalid_name`.
  Future<Result<Playlist, Failure>> rename(String id, String name);

  /// Supprime la playlist [id] **et toutes ses entrées** (cascade).
  ///
  /// Idempotent : `Ok(true)` si [id] existait, `Ok(false)` sinon — jamais
  /// une erreur pour une cible absente.
  Future<Result<bool, Failure>> remove(String id);

  /// Ajoute [song] en **fin** de la playlist [playlistId].
  ///
  /// Idempotent sur un morceau déjà présent : la playlist revient
  /// inchangée (aucune doublon, aucun re-positionnement). Playlist absente
  /// → [NotFoundFailure].
  Future<Result<Playlist, Failure>> addSong(String playlistId, Song song);

  /// Retire le morceau [songId] de la playlist [playlistId] et **re-dense**
  /// les positions restantes (`0..n-1`, sans trou ni doublon).
  ///
  /// Morceau absent ou playlist absente → [NotFoundFailure].
  Future<Result<Playlist, Failure>> removeSong(
    String playlistId,
    String songId,
  );

  /// Déplace l'entrée d'index [from] à l'index [to] (indices **de
  /// position**, 0-based, bornés à la taille de la playlist) et re-dense les
  /// positions.
  ///
  /// `from == to` → aucun changement, playlist retournée inchangée ; index
  /// hors bornes → [PlaylistFailure] `invalid_index` ; playlist absente →
  /// [NotFoundFailure].
  Future<Result<Playlist, Failure>> reorder(
    String playlistId,
    int from,
    int to,
  );

  /// Flux des playlists (dans l'ordre de création, la plus récente en
  /// premier), **chacune avec ses morceaux dans l'ordre de la playlist**.
  ///
  /// Émet à chaque création / renommage / suppression de playlist **et** à
  /// chaque mutation de ses entrées (ajout, retrait, réordonnancement) :
  /// c'est la source d'affichage unique, jamais une liste mise à la main.
  /// Dépôt vide → émission d'une liste vide (aucun contenu inventé).
  Stream<List<Playlist>> watchAll();

  /// Flux des morceaux de la playlist [playlistId], dans leur ordre, émettant
  /// à chaque mutation de ses entrées (watch **scopé** à la playlist).
  ///
  /// Playlist absente ou vide → émission d'une liste vide.
  Stream<List<Song>> songs(String playlistId);

  /// Récupère la playlist "Liked Songs" (cœur), la crée si elle n'existe pas.
  ///
  /// Cette playlist est **unique**, non supprimable, non renommable.
  /// Retourne `Err(playlist_liked_songs_creation_failed)` si la création échoue.
  Future<Result<Playlist, Failure>> getOrCreateLikedSongs();

  // -------------------------------------------------------------------------
  // Tombstones (synchro v2 « le plus récent gagne ») — spec §6.
  //
  // Une playlist supprimée localement laisse une **tombe** que le pair peut
  // recevoir pour la supprimer aussi : la suppression voyage par tombstone,
  // jamais déduite d'une baseline périmée (cause racine du bug 44→29). Le
  // dépôt ne fait que stocker et purger — l'arbitrage (« le contenu
  // concurrent survit ») est porté par le moteur de synchro.
  // -------------------------------------------------------------------------

  /// Liste les tombstones persistées (ordre arbitraire stable).
  Future<Result<List<PlaylistTombstone>, Failure>> listTombstones();

  /// Écrit (ou remplace) la tombstone `(name, deletedAt, deletedBy)`.
  ///
  /// Remplacement **conditionnel** : la nouvelle tombe n'emporte que si son
  /// `deletedAt` est **strictement** supérieur à celui déjà stocké pour ce
  /// nom. Retourne `1` si écrite/remplacée, `0` si écartée (locale plus
  /// récente).
  Future<Result<int, Failure>> putTombstone(
    String name,
    int deletedAt,
    String deletedBy,
  );

  /// Purge les tombstones **strictement antérieures** à [cutoffMs] (rétention
  /// 30 jours côté moteur). Retourne le nombre de lignes purgées.
  Future<Result<int, Failure>> purgeTombstonesBefore(int cutoffMs);

  /// Applique un état distant via un [planner] pur, dans **une transaction**.
  ///
  /// Séquence (indivisible, spec §7.3) : 1) lecture de toutes les playlists
  /// locales (valeurs domaine complètes, ordre `watchAll`) ; 2) appel de
  /// [planner] sur cet état ; 3) exécution du [RemoteStatePlan] rendu.
  /// Retourne la playlist écrite, ou `null` si le plan était
  /// [SkipRemoteState]. Les stamps du plan sont écrits **tels quels** (jamais
  /// écrasés par l'horloge locale).
  Future<Result<Playlist?, Failure>> applyRemoteState(
    RemoteStatePlanner planner,
  );
}
