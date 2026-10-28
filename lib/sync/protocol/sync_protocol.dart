/// Protocole de synchronisation LAN AnyMusic (Phase F, v2 « le plus récent
/// gagne »).
///
/// Sérialisation JSON, validation taille ≤ 256 KB, routes `/sync/v1/*`.
/// Modèles purs (domain) : ni `dart:io`, ni `http`, ni Drift, ni Flutter.
///
/// Un cycle de synchronisation (protocole v2) :
/// 1. **push d'état** — le client envoie l'état **complet** de ses playlists
///    (`SyncStateMessage`, stamps `updatedAt`/`updatedBy` + tombstones) via
///    `POST /sync/v1/full-sync` ; le pair fusionne en LWW et répond
///    [SyncStateResponse] ;
/// 2. **pull** — le client lit l'état du pair (`GET /sync/v1/snapshot`) et
///    fusionne localement (même règle LWW, partagée par le moteur).
///
/// La fusion est **étatuelle** (jamais un diff destructeur) : un seul côté
/// changé gagne, les deux changés → union (aucune perte). Les suppressions
/// voyagent par tombstones, jamais déduites d'une baseline. Les domaines
/// `library` et `favorites` ne traversent plus le fil : chaque appareil garde
/// sa bibliothèque, et les favoris sont la playlist « Liked Songs ».
library;

import 'dart:convert';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/sync/sync_types.dart';

/// Taille maximale d'un payload de requête/réponse (256 KB).
const int kMaxPayloadBytes = 256 * 1024;

/// Préfixe de toutes les routes de synchronisation.
const String kSyncApiPrefix = '/sync/v1';

/// Version du protocole, échangée dans [DeviceInfo] et chaque message v2.
///
/// v2 = « le plus récent gagne » : push d'état par playlist avec
/// `updatedAt`/`updatedBy`, tombstones pour les suppressions, `library` et
/// `favorites` retirés du fil (spec §4). Un pair v1 est refusé aux trois
/// points de négociation (pairage, POST d'état, en-tête du snapshot).
const int kSyncProtocolVersion = 2;

/// Code d'erreur stable opposé à un pair (ou un corps) de mauvaise version.
const String kSyncProtocolVersionError = 'protocol_version';

/// Nom de la playlist spéciale « Liked Songs » : synchronisée comme une
/// playlist ordinaire sous la règle LWW (jamais déletable/renommable par le
/// pair), et non plus par le domaine `favorite` retiré du fil (spec §5.2).
const String kLikedSongsName = 'Liked Songs';

/// Routes de l'API de synchronisation.
class SyncRoutes {
  static const String health = '$kSyncApiPrefix/health';
  static const String deviceInfo = '$kSyncApiPrefix/device-info';
  static const String pair = '$kSyncApiPrefix/pair';
  static const String snapshot = '$kSyncApiPrefix/snapshot';
  static const String fullSync = '$kSyncApiPrefix/full-sync';

  const SyncRoutes._();
}

/// Sérialise un [Song] pour le transport (métadonnées seules).
Map<String, Object?> songToJson(Song song) => {
  'id': song.id,
  'title': song.title,
  'artists': song.artists,
  'albumName': song.albumName,
  'durationSeconds': song.durationSeconds,
  'coverUrl': song.coverUrl,
};

/// Reconstruit un [Song] depuis un payload, ou `null` si un champ obligatoire
/// manque (aucune donnée inventée).
Song? songFromJson(Map<String, Object?> json) {
  final id = json['id'];
  final title = json['title'];
  final artists = json['artists'];
  if (id is! String || id.isEmpty || title is! String || title.isEmpty) {
    return null;
  }
  if (artists is! List || artists.any((a) => a is! String)) return null;
  final duration = json['durationSeconds'];
  return Song(
    id: id,
    title: title,
    artists: artists.cast<String>(),
    albumName: json['albumName'] as String?,
    durationSeconds: duration is int ? duration : null,
    coverUrl: json['coverUrl'] as String?,
  );
}

/// Décode une liste JSON de morceaux, en ignorant les entrées invalides.
List<Song> songsFromJson(Object? raw) {
  if (raw is! List) return const [];
  final songs = <Song>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final song = songFromJson(item.cast<String, Object?>());
    if (song != null) songs.add(song);
  }
  return songs;
}

/// Opération de synchronisation générique.
///
/// Représente une intention de modification (création, mise à jour, suppression)
/// sur une entité.
sealed class SyncOperation {
  const SyncOperation({
    required this.entityType,
    required this.entityId,
    required this.timestamp,
    required this.version,
  });

  /// Type d'entité : `library`, `playlist`, `favorite`.
  final String entityType;

  /// Identité de l'entité :
  /// - `favorite` / `library` : identifiant de morceau (stable entre appareils) ;
  /// - `playlist` : **nom normalisé** de la playlist (les identifiants locaux
  ///   sont des entiers auto-incrémentés, propres à chaque base).
  final String entityId;

  /// Horodatage local de l'opération (ms depuis epoch).
  final TimestampMs timestamp;

  /// Version de l'opération (auteur + ordre local).
  final RecordVersion version;

  Map<String, Object?> toJson() => {
    'entityType': entityType,
    'entityId': entityId,
    'timestamp': timestamp,
    'version': version.toJson(),
    'kind': _kindName,
  };

  String get _kindName => switch (this) {
    CreateOperation() => 'create',
    UpdateOperation() => 'update',
    DeleteOperation() => 'delete',
  };

  static SyncOperation fromJson(Map<String, Object?> json) {
    final kind = json['kind'] as String;
    return switch (kind) {
      'create' => CreateOperation.fromJson(json),
      'update' => UpdateOperation.fromJson(json),
      'delete' => DeleteOperation.fromJson(json),
      _ => throw SyncProtocolFailure('unknown_operation_kind: $kind'),
    };
  }
}

/// Création d'entité.
class CreateOperation extends SyncOperation {
  const CreateOperation({
    required super.entityType,
    required super.entityId,
    required super.timestamp,
    required super.version,
    required this.payload,
  });

  /// Données de l'entité à créer.
  final Map<String, Object?> payload;

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'payload': payload};

  static CreateOperation fromJson(Map<String, Object?> json) => CreateOperation(
    entityType: json['entityType'] as String,
    entityId: json['entityId'] as String,
    timestamp: json['timestamp'] as int,
    version: RecordVersion.fromJson(
      (json['version'] as Map).cast<String, Object>(),
    ),
    payload: (json['payload'] as Map).cast<String, Object?>(),
  );
}

/// Mise à jour d'entité.
class UpdateOperation extends SyncOperation {
  const UpdateOperation({
    required super.entityType,
    required super.entityId,
    required super.timestamp,
    required super.version,
    required this.patch,
  });

  /// Champs à mettre à jour (fusion partielle).
  final Map<String, Object?> patch;

  @override
  Map<String, Object?> toJson() => {...super.toJson(), 'patch': patch};

  static UpdateOperation fromJson(Map<String, Object?> json) => UpdateOperation(
    entityType: json['entityType'] as String,
    entityId: json['entityId'] as String,
    timestamp: json['timestamp'] as int,
    version: RecordVersion.fromJson(
      (json['version'] as Map).cast<String, Object>(),
    ),
    patch: (json['patch'] as Map).cast<String, Object?>(),
  );
}

/// Suppression d'entité.
class DeleteOperation extends SyncOperation {
  const DeleteOperation({
    required super.entityType,
    required super.entityId,
    required super.timestamp,
    required super.version,
  });

  static DeleteOperation fromJson(Map<String, Object?> json) => DeleteOperation(
    entityType: json['entityType'] as String,
    entityId: json['entityId'] as String,
    timestamp: json['timestamp'] as int,
    version: RecordVersion.fromJson(
      (json['version'] as Map).cast<String, Object>(),
    ),
  );
}

/// Charge utile de synchronisation pour un domaine.
class SyncDomainPayload {
  const SyncDomainPayload({
    required this.operations,
    required this.deviceId,
    required this.timestamp,
  });

  /// Liste des opérations à appliquer (ordre FIFO).
  final List<SyncOperation> operations;

  /// Auteur de la charge.
  final DeviceId deviceId;

  /// Horodatage de génération de la charge.
  final TimestampMs timestamp;

  bool get isEmpty => operations.isEmpty;

  Map<String, Object?> toJson() => {
    'operations': [for (final op in operations) op.toJson()],
    'deviceId': deviceId,
    'timestamp': timestamp,
  };

  static SyncDomainPayload fromJson(Map<String, Object?> json) =>
      SyncDomainPayload(
        operations: (json['operations'] as List)
            .map(
              (e) => SyncOperation.fromJson((e as Map).cast<String, Object?>()),
            )
            .toList(),
        deviceId: json['deviceId'] as String,
        timestamp: json['timestamp'] as int,
      );
}

/// Réponse de synchronisation pour un domaine.
class SyncDomainResponse {
  const SyncDomainResponse({
    required this.accepted,
    required this.errors,
    required this.serverTimestamp,
  });

  /// Clés des opérations appliquées sans erreur (`type:id`).
  final List<String> accepted;

  /// Erreurs d'application (clé `type:id` → code stable).
  final Map<String, String> errors;

  /// Horodatage serveur de traitement.
  final TimestampMs serverTimestamp;

  Map<String, Object?> toJson() => {
    'accepted': accepted,
    'errors': errors,
    'serverTimestamp': serverTimestamp,
  };

  static SyncDomainResponse fromJson(Map<String, Object?> json) =>
      SyncDomainResponse(
        accepted: (json['accepted'] as List).cast<String>(),
        errors: (json['errors'] as Map).cast<String, String>(),
        serverTimestamp: json['serverTimestamp'] as int,
      );
}

/// Charge utile complète d'une synchronisation (les trois domaines).
class FullSyncPayload {
  const FullSyncPayload({
    required this.library,
    required this.playlists,
    required this.favorites,
    required this.deviceId,
    required this.timestamp,
  });

  final SyncDomainPayload library;
  final SyncDomainPayload playlists;
  final SyncDomainPayload favorites;
  final DeviceId deviceId;
  final TimestampMs timestamp;

  /// `true` si aucun domaine ne porte d'opération (aucun appel réseau utile).
  bool get isEmpty => library.isEmpty && playlists.isEmpty && favorites.isEmpty;

  Map<String, Object?> toJson() => {
    'library': library.toJson(),
    'playlists': playlists.toJson(),
    'favorites': favorites.toJson(),
    'deviceId': deviceId,
    'timestamp': timestamp,
  };

  static FullSyncPayload fromJson(Map<String, Object?> json) => FullSyncPayload(
    library: SyncDomainPayload.fromJson(
      (json['library'] as Map).cast<String, Object?>(),
    ),
    playlists: SyncDomainPayload.fromJson(
      (json['playlists'] as Map).cast<String, Object?>(),
    ),
    favorites: SyncDomainPayload.fromJson(
      (json['favorites'] as Map).cast<String, Object?>(),
    ),
    deviceId: json['deviceId'] as String,
    timestamp: json['timestamp'] as int,
  );
}

/// Réponse complète d'une synchronisation.
class FullSyncResponse {
  const FullSyncResponse({
    required this.library,
    required this.playlists,
    required this.favorites,
    required this.serverTimestamp,
  });

  final SyncDomainResponse library;
  final SyncDomainResponse playlists;
  final SyncDomainResponse favorites;
  final TimestampMs serverTimestamp;

  /// Total des opérations acceptées par le pair.
  int get acceptedCount =>
      library.accepted.length +
      playlists.accepted.length +
      favorites.accepted.length;

  /// Toutes les erreurs, préfixées de leur domaine.
  List<SyncError> get errors => [
    for (final entry in library.errors.entries)
      _error('library', entry.key, entry.value),
    for (final entry in playlists.errors.entries)
      _error('playlist', entry.key, entry.value),
    for (final entry in favorites.errors.entries)
      _error('favorite', entry.key, entry.value),
  ];

  static SyncError _error(String domain, String key, String code) {
    final separator = key.indexOf(':');
    final entityId = separator == -1 ? key : key.substring(separator + 1);
    return SyncError(
      entityType: domain,
      entityId: entityId,
      code: code,
      message: code,
    );
  }

  Map<String, Object?> toJson() => {
    'library': library.toJson(),
    'playlists': playlists.toJson(),
    'favorites': favorites.toJson(),
    'serverTimestamp': serverTimestamp,
  };

  static FullSyncResponse fromJson(Map<String, Object?> json) =>
      FullSyncResponse(
        library: SyncDomainResponse.fromJson(
          (json['library'] as Map).cast<String, Object?>(),
        ),
        playlists: SyncDomainResponse.fromJson(
          (json['playlists'] as Map).cast<String, Object?>(),
        ),
        favorites: SyncDomainResponse.fromJson(
          (json['favorites'] as Map).cast<String, Object?>(),
        ),
        serverTimestamp: json['serverTimestamp'] as int,
      );
}

/// Informations d'appareil pour le handshake.
class DeviceInfo {
  const DeviceInfo({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.appVersion,
    required this.protocolVersion,
  });

  final DeviceId deviceId;
  final String deviceName;
  final String platform; // 'windows', 'android', 'ios', 'linux', 'macos'
  final String appVersion;
  final int protocolVersion;

  Map<String, Object> toJson() => {
    'deviceId': deviceId,
    'deviceName': deviceName,
    'platform': platform,
    'appVersion': appVersion,
    'protocolVersion': protocolVersion,
  };

  static DeviceInfo fromJson(Map<String, Object> json) => DeviceInfo(
    deviceId: json['deviceId'] as String,
    deviceName: json['deviceName'] as String,
    platform: json['platform'] as String,
    appVersion: json['appVersion'] as String,
    // Absent = v1 : un pair qui n'annonce aucune version est une build
    // antérieure au protocole v2 (spec §4).
    protocolVersion: (json['protocolVersion'] as int?) ?? 1,
  );
}

/// État d'une playlist dans un instantané / un message d'état (protocole v2).
///
/// Porte les **stamps de contenu** `updatedAt`/`updatedBy` qui arbitrent la
/// fusion « le plus récent gagne » (spec §2). Absents d'un corps v1 →
/// déchiffrés en « immémorial » (`0`/`''`), jamais une exception (la
/// tolérance est au niveau du message).
class SyncPlaylistState {
  const SyncPlaylistState({
    required this.name,
    required this.songs,
    this.coverUrl,
    this.updatedAt = 0,
    this.updatedBy = '',
  });

  final String name;
  final List<Song> songs;
  final String? coverUrl;

  /// Horodatage Unix ms de la dernière **modification de contenu**.
  final int updatedAt;

  /// Appareil auteur du dernier bump de contenu (`''` ≡ local).
  final String updatedBy;

  Map<String, Object?> toJson() => {
    'name': name,
    'coverUrl': coverUrl,
    'songs': [for (final song in songs) songToJson(song)],
    'updatedAt': updatedAt,
    'updatedBy': updatedBy,
  };

  static SyncPlaylistState fromJson(Map<String, Object?> json) =>
      SyncPlaylistState(
        name: json['name'] as String,
        coverUrl: json['coverUrl'] as String?,
        songs: songsFromJson(json['songs']),
        updatedAt: (json['updatedAt'] as int?) ?? 0,
        updatedBy: (json['updatedBy'] as String?) ?? '',
      );

  @override
  bool operator ==(Object other) =>
      other is SyncPlaylistState &&
      other.name == name &&
      other.coverUrl == coverUrl &&
      _songsEqual(other.songs, songs) &&
      other.updatedAt == updatedAt &&
      other.updatedBy == updatedBy;

  @override
  int get hashCode =>
      Object.hash(name, coverUrl, Object.hashAll(songs), updatedAt, updatedBy);
}

/// Égalité de valeur d'une liste de [Song] (identité par `id` + métadonnées).
bool _songsEqual(List<Song> a, List<Song> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Tombe de suppression d'une playlist, sur le fil (protocole v2).
///
/// Identité = **nom** ; la suppression voyage explicitement, jamais déduite
/// d'une baseline périmée (spec §6). `deletedBy` = `deviceId` supprimeur.
class SyncTombstone {
  const SyncTombstone({
    required this.name,
    required this.deletedAt,
    required this.deletedBy,
  });

  final String name;
  final int deletedAt;
  final String deletedBy;

  Map<String, Object?> toJson() => {
    'name': name,
    'deletedAt': deletedAt,
    'deletedBy': deletedBy,
  };

  static SyncTombstone fromJson(Map<String, Object?> json) => SyncTombstone(
    name: json['name'] as String,
    deletedAt: json['deletedAt'] as int,
    deletedBy: json['deletedBy'] as String,
  );

  @override
  bool operator ==(Object other) =>
      other is SyncTombstone &&
      other.name == name &&
      other.deletedAt == deletedAt &&
      other.deletedBy == deletedBy;

  @override
  int get hashCode => Object.hash(name, deletedAt, deletedBy);
}

/// Message d'état complet poussé par le client (`POST /sync/v1/full-sync`).
///
/// Contient l'état **complet** de ses playlists (stamps inclus) et ses
/// tombstones — jamais un diff. Le protocole v2 impose `protocolVersion == 2`
/// dans le corps : un corps sans cette notion est un pair v1, refusé en 400
/// `protocol_version` (spec §4).
class SyncStateMessage {
  const SyncStateMessage({
    required this.protocolVersion,
    required this.deviceId,
    required this.timestamp,
    required this.states,
    required this.tombstones,
  });

  final int protocolVersion;
  final DeviceId deviceId;
  final TimestampMs timestamp;
  final List<SyncPlaylistState> states;
  final List<SyncTombstone> tombstones;

  Map<String, Object?> toJson() => {
    'protocolVersion': protocolVersion,
    'deviceId': deviceId,
    'timestamp': timestamp,
    'states': [for (final s in states) s.toJson()],
    'tombstones': [for (final t in tombstones) t.toJson()],
  };

  static SyncStateMessage fromJson(Map<String, Object?> json) {
    final version = json['protocolVersion'];
    if (version is! int) {
      throw const SyncProtocolFailure('missing_protocol_version');
    }
    final states = json['states'];
    final tombstones = json['tombstones'];
    if (states is! List || tombstones is! List) {
      throw const SyncProtocolFailure('malformed_state_message');
    }
    return SyncStateMessage(
      protocolVersion: version,
      deviceId: json['deviceId'] as String,
      timestamp: json['timestamp'] as int,
      states: [
        for (final raw in states)
          SyncPlaylistState.fromJson((raw as Map).cast<String, Object?>()),
      ],
      tombstones: [
        for (final raw in tombstones)
          SyncTombstone.fromJson((raw as Map).cast<String, Object?>()),
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SyncStateMessage &&
      other.protocolVersion == protocolVersion &&
      other.deviceId == deviceId &&
      other.timestamp == timestamp &&
      _statesEqual(other.states, states) &&
      _tombstonesEqual(other.tombstones, tombstones);

  @override
  int get hashCode => Object.hash(
    protocolVersion,
    deviceId,
    timestamp,
    Object.hashAll(states),
    Object.hashAll(tombstones),
  );
}

bool _statesEqual(List<SyncPlaylistState> a, List<SyncPlaylistState> b) =>
    a.length == b.length && a.every((s) => b.contains(s));

bool _tombstonesEqual(List<SyncTombstone> a, List<SyncTombstone> b) =>
    a.length == b.length && a.every((t) => b.contains(t));

/// Réponse du pair à un push d'état (protocole v2).
///
/// Porte les échecs d'application (une playlist au nom invalide, etc.) —
/// jamais d'exception. `protocolVersion` distingue « erreur v2 »
/// d'« absence v2 = pair v1 ».
class SyncStateResponse {
  const SyncStateResponse({
    required this.protocolVersion,
    required this.deviceId,
    required this.timestamp,
    required this.failures,
  });

  final int protocolVersion;
  final DeviceId deviceId;
  final TimestampMs timestamp;
  final List<SyncError> failures;

  Map<String, Object?> toJson() => {
    'protocolVersion': protocolVersion,
    'deviceId': deviceId,
    'timestamp': timestamp,
    'failures': [for (final f in failures) f.toJson()],
  };

  static SyncStateResponse fromJson(Map<String, Object?> json) {
    final failures = json['failures'];
    return SyncStateResponse(
      protocolVersion: (json['protocolVersion'] as int?) ?? 1,
      deviceId: json['deviceId'] as String,
      timestamp: json['timestamp'] as int,
      failures: [
        if (failures is List)
          for (final raw in failures)
            SyncError.fromJson((raw as Map).cast<String, Object>()),
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SyncStateResponse &&
      other.protocolVersion == protocolVersion &&
      other.deviceId == deviceId &&
      other.timestamp == timestamp &&
      _failuresEqual(other.failures, failures);

  @override
  int get hashCode => Object.hash(
    protocolVersion,
    deviceId,
    timestamp,
    Object.hashAll(failures),
  );
}

bool _failuresEqual(List<SyncError> a, List<SyncError> b) =>
    a.length == b.length && a.every((e) => b.contains(e));

/// Instantané de l'état synchronisable d'un appareil (pull, protocole v2).
///
/// Contient l'état **complet** de ses playlists (Liked Songs comprise, en
/// tant qu'état ordinaire) et ses tombstones. `protocolVersion` doit valoir
/// [kSyncProtocolVersion] : un instantané sans cette notion est un pair v1,
/// refusé en 400 `protocol_version` (spec §4).
class SyncStateSnapshot {
  const SyncStateSnapshot({
    required this.protocolVersion,
    required this.deviceId,
    required this.generatedAt,
    required this.states,
    required this.tombstones,
  });

  final int protocolVersion;
  final DeviceId deviceId;
  final TimestampMs generatedAt;
  final List<SyncPlaylistState> states;
  final List<SyncTombstone> tombstones;

  Map<String, Object?> toJson() => {
    'protocolVersion': protocolVersion,
    'deviceId': deviceId,
    'generatedAt': generatedAt,
    'states': [for (final s in states) s.toJson()],
    'tombstones': [for (final t in tombstones) t.toJson()],
  };

  static SyncStateSnapshot fromJson(Map<String, Object?> json) {
    final states = json['states'];
    final tombstones = json['tombstones'];
    if (states is! List || tombstones is! List) {
      throw const SyncProtocolFailure('malformed_state_snapshot');
    }
    return SyncStateSnapshot(
      protocolVersion: (json['protocolVersion'] as int?) ?? 1,
      deviceId: json['deviceId'] as String,
      generatedAt: json['generatedAt'] as int,
      states: [
        for (final raw in states)
          SyncPlaylistState.fromJson((raw as Map).cast<String, Object?>()),
      ],
      tombstones: [
        for (final raw in tombstones)
          SyncTombstone.fromJson((raw as Map).cast<String, Object?>()),
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SyncStateSnapshot &&
      other.protocolVersion == protocolVersion &&
      other.deviceId == deviceId &&
      other.generatedAt == generatedAt &&
      _statesEqual(other.states, states) &&
      _tombstonesEqual(other.tombstones, tombstones);

  @override
  int get hashCode => Object.hash(
    protocolVersion,
    deviceId,
    generatedAt,
    Object.hashAll(states),
    Object.hashAll(tombstones),
  );
}

/// Instantané de l'état synchronisable d'un appareil (pull).
///
/// Ne contient **que** des métadonnées : favoris (morceaux complets) et
/// playlists. La bibliothèque de fichiers n'y figure pas — les fichiers ne
/// traversent pas un payload JSON borné à 256 KB.
class SyncSnapshot {
  const SyncSnapshot({
    required this.deviceId,
    required this.generatedAt,
    required this.likedSongs,
    required this.playlists,
  });

  final DeviceId deviceId;
  final TimestampMs generatedAt;

  /// Morceaux « Liked Songs », dans l'ordre de la playlist locale.
  final List<Song> likedSongs;

  /// Playlists utilisateur (jamais `Liked Songs`), dans l'ordre local.
  final List<SyncPlaylistState> playlists;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'generatedAt': generatedAt,
    'likedSongs': [for (final song in likedSongs) songToJson(song)],
    'playlists': [for (final playlist in playlists) playlist.toJson()],
  };

  static SyncSnapshot fromJson(Map<String, Object?> json) => SyncSnapshot(
    deviceId: json['deviceId'] as String,
    generatedAt: json['generatedAt'] as int,
    likedSongs: songsFromJson(json['likedSongs']),
    playlists: [
      for (final raw in json['playlists'] as List)
        SyncPlaylistState.fromJson((raw as Map).cast<String, Object?>()),
    ],
  );
}

/// Sérialise un objet vers JSON compact, valide la taille ≤ 256 KB.
Result<String, Failure> serializeToJson(Object object) {
  try {
    final json = jsonEncode(object);
    final bytes = utf8.encode(json);
    if (bytes.length > kMaxPayloadBytes) {
      return Err(
        SyncValidationFailure(
          'payload_too_large: ${bytes.length} > $kMaxPayloadBytes',
        ),
      );
    }
    return Ok(json);
  } catch (e) {
    return Err(SyncValidationFailure('serialization_failed: $e'));
  }
}

/// Désérialise JSON vers type T avec validation de taille.
Result<T, Failure> deserializeFromJson<T>(
  String json,
  T Function(Map<String, Object?>) fromJson,
) {
  try {
    final bytes = utf8.encode(json);
    if (bytes.length > kMaxPayloadBytes) {
      return Err(
        SyncValidationFailure(
          'payload_too_large: ${bytes.length} > $kMaxPayloadBytes',
        ),
      );
    }
    final decoded = jsonDecode(json);
    if (decoded is! Map) {
      return Err(const SyncValidationFailure('payload_not_an_object'));
    }
    return Ok(fromJson(decoded.cast<String, Object?>()));
  } catch (e) {
    return Err(SyncValidationFailure('deserialization_failed: $e'));
  }
}
