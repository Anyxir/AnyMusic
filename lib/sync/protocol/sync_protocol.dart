/// Protocole de synchronisation LAN AnyMusic (Phase F).
///
/// Sérialisation JSON, validation taille ≤ 256 KB, routes `/sync/v1/*`.
/// Modèles purs (domain) : ni `dart:io`, ni `http`, ni Drift, ni Flutter.
///
/// Deux échanges composent une synchronisation :
/// 1. **push** — le client envoie ses opérations (`POST /sync/v1/full-sync`) ;
/// 2. **pull** — le client lit l'état du pair (`GET /sync/v1/snapshot`) et
///    fusionne localement (union des ajouts).
///
/// Aucun transfert de fichier audio : les payloads sont limités à 256 KB, donc
/// la bibliothèque ne propage que des **suppressions** (le fichier distant ne
/// peut pas être copié par ce protocole).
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

/// Version du protocole, échangée dans [DeviceInfo].
const int kSyncProtocolVersion = 1;

/// Nom de la playlist spéciale « Liked Songs » (non synchronisée comme
/// playlist : ses morceaux passent par le domaine `favorite`).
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
    protocolVersion: json['protocolVersion'] as int,
  );
}

/// État d'une playlist dans un instantané de synchronisation.
class SyncPlaylistState {
  const SyncPlaylistState({
    required this.name,
    required this.songs,
    this.coverUrl,
  });

  final String name;
  final List<Song> songs;
  final String? coverUrl;

  Map<String, Object?> toJson() => {
    'name': name,
    'coverUrl': coverUrl,
    'songs': [for (final song in songs) songToJson(song)],
  };

  static SyncPlaylistState fromJson(Map<String, Object?> json) =>
      SyncPlaylistState(
        name: json['name'] as String,
        coverUrl: json['coverUrl'] as String?,
        songs: songsFromJson(json['songs']),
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
