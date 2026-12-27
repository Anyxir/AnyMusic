/// Types partagés de synchronisation LAN (Phase F).
///
/// Ce fichier ne dépend d'aucun autre module de l'application : il porte les
/// valeurs du protocole (identifiants, horodatages, versions, erreurs) et peut
/// donc être importé partout sans créer de cycle.
library;

/// Port de la synchronisation locale, le même sur tous les appareils.
/// AnyAnime utilise 8899 : les deux apps doivent pouvoir tourner ensemble.
const int kDefaultSyncPort = 28899;

/// Identifiant unique d'appareil (UUID v4).
///
/// Généré une fois au premier lancement, persisté dans `shared_preferences`.
typedef DeviceId = String;

/// Horodatage Unix millisecondes (depuis epoch).
///
/// Sert d'**arbitre** de la fusion « le plus récent gagne » (protocole v2,
/// spec §2) : à horodatage de contenu égal, le `deviceId` le plus grand l'emporte
/// (départage déterministe). Les horloges des appareils ne sont pas
/// synchronisées au millimètre, mais la combinaison horodatage + départage
/// reste déterministe et idempotente.
typedef TimestampMs = int;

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
