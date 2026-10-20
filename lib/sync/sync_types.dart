/// Types partagés de synchronisation LAN (Phase F).
///
/// Ce fichier ne dépend d'aucun autre module de l'application : il porte les
/// valeurs du protocole (identifiants, horodatages, versions, erreurs) et peut
/// donc être importé partout sans créer de cycle.
library;

/// Identifiant unique d'appareil (UUID v4).
///
/// Généré une fois au premier lancement, persisté dans `shared_preferences`.
typedef DeviceId = String;

/// Horodatage Unix millisecondes (depuis epoch).
///
/// Utilisé pour l'ordre des modifications, **pas** pour la résolution de
/// conflits (les horloges des deux appareils ne sont pas synchronisées).
typedef TimestampMs = int;

/// Version d'un enregistrement, portée par chaque opération.
///
/// Le couple [deviceId] + [counter] identifie l'auteur d'une modification ;
/// [timestamp] donne un ordre indicatif. La fusion v0 est déterministe et
/// idempotente : union des ajouts, suppression propagée explicitement.
class RecordVersion {
  const RecordVersion({
    required this.deviceId,
    required this.counter,
    required this.timestamp,
  });

  /// Auteur de la dernière modification.
  final DeviceId deviceId;

  /// Compteur monotone local (0 pour une opération dérivée d'un diff).
  final int counter;

  /// Horodatage local de la version (ms depuis epoch).
  final TimestampMs timestamp;

  Map<String, Object> toJson() => {
    'deviceId': deviceId,
    'counter': counter,
    'timestamp': timestamp,
  };

  static RecordVersion fromJson(Map<String, Object> json) => RecordVersion(
    deviceId: json['deviceId'] as String,
    counter: json['counter'] as int,
    timestamp: json['timestamp'] as int,
  );

  @override
  bool operator ==(Object other) =>
      other is RecordVersion &&
      other.deviceId == deviceId &&
      other.counter == counter &&
      other.timestamp == timestamp;

  @override
  int get hashCode => Object.hash(deviceId, counter, timestamp);
}

/// Erreur d'application d'une opération de synchronisation.
class SyncError {
  const SyncError({
    required this.entityType,
    required this.entityId,
    required this.code,
    required this.message,
  });

  final String entityType;
  final String entityId;
  final String code;
  final String message;

  Map<String, Object> toJson() => {
    'entityType': entityType,
    'entityId': entityId,
    'code': code,
    'message': message,
  };

  static SyncError fromJson(Map<String, Object> json) => SyncError(
    entityType: json['entityType'] as String,
    entityId: json['entityId'] as String,
    code: json['code'] as String,
    message: json['message'] as String,
  );

  @override
  bool operator ==(Object other) =>
      other is SyncError &&
      other.entityType == entityType &&
      other.entityId == entityId &&
      other.code == code &&
      other.message == message;

  @override
  int get hashCode => Object.hash(entityType, entityId, code, message);
}
