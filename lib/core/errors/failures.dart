/// Taxonomie des échecs de l'application.
///
/// Chaque échec est `const`, immuable, et expose un [code] stable — littéral
/// inchangé — utilisé pour la télémétrie et les messages d'erreur.
library;

/// Racine `sealed` : ajouter un échec ici force à traiter partout.
sealed class Failure {
  const Failure();

  /// Identifiant stable de l'échec (jamais localisé).
  String get code;
}

/// Aucune connectivité réseau détectée.
final class NoConnectionFailure extends Failure {
  const NoConnectionFailure();

  @override
  String get code => 'no_connection';

  @override
  bool operator ==(Object other) =>
      other is NoConnectionFailure && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Délai réseau dépassé.
final class TimeoutFailure extends Failure {
  const TimeoutFailure();

  @override
  String get code => 'timeout';

  @override
  bool operator ==(Object other) =>
      other is TimeoutFailure && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Réponse HTTP en erreur, portant le [status] transporteur.
final class HttpFailure extends Failure {
  const HttpFailure(this.status);

  /// Code HTTP transporteur (ex. 404).
  final int status;

  @override
  String get code => 'http_$status';

  @override
  bool operator ==(Object other) =>
      other is HttpFailure &&
      runtimeType == other.runtimeType &&
      other.status == status;

  @override
  int get hashCode => Object.hash(runtimeType, status);
}

/// Réponse attendue en JSON mais illisible ou de forme inattendue.
final class InvalidJsonFailure extends Failure {
  const InvalidJsonFailure();

  @override
  String get code => 'invalid_json';

  @override
  bool operator ==(Object other) =>
      other is InvalidJsonFailure && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Données parsées mais incomplètes (champs obligatoires manquants).
final class IncompleteDataFailure extends Failure {
  const IncompleteDataFailure();

  @override
  String get code => 'incomplete_data';

  @override
  bool operator ==(Object other) =>
      other is IncompleteDataFailure && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Trop de requêtes ; réessayer après [retryAfter].
final class RateLimitedFailure extends Failure {
  const RateLimitedFailure(this.retryAfter);

  /// Délai avant nouvel essai : le backoff borné `1 s x (n+1)`, jamais le
  /// `Retry-After` du serveur (C2 : récupération bornée).
  final Duration retryAfter;

  @override
  String get code => 'rate_limited';

  @override
  bool operator ==(Object other) =>
      other is RateLimitedFailure &&
      runtimeType == other.runtimeType &&
      other.retryAfter == retryAfter;

  @override
  int get hashCode => Object.hash(runtimeType, retryAfter);
}

/// Recherche annulée (par l'utilisateur ou remplacée par une autre).
final class SearchCancelledFailure extends Failure {
  const SearchCancelledFailure();

  @override
  String get code => 'search_cancelled';

  @override
  bool operator ==(Object other) =>
      other is SearchCancelledFailure && runtimeType == other.runtimeType;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// Motif d'échec de résolution d'un flux audio.
enum StreamFailureReason {
  /// La URL de flux a expiré (signature ou durée de vie dépassée).
  expired,

  /// La ressource de flux est introuvable.
  missing,

  /// Codec non supporté par le lecteur.
  unsupportedCodec,

  /// Panne réseau pendant la résolution du flux.
  network,
}

/// Échec de résolution d'un flux audio, typé par [reason].
final class StreamFailure extends Failure {
  const StreamFailure(this.reason);

  /// Motif précis de l'échec.
  final StreamFailureReason reason;

  @override
  String get code => switch (reason) {
    StreamFailureReason.expired => 'stream_expired',
    StreamFailureReason.missing => 'stream_missing',
    StreamFailureReason.unsupportedCodec => 'codec_unsupported',
    StreamFailureReason.network => 'stream_network',
  };

  @override
  bool operator ==(Object other) =>
      other is StreamFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Motif d'échec de lecture audio.
enum PlaybackFailureReason {
  /// Flux lisible mais décodage en échec.
  decode,

  /// Lecture interrompue (focus perdu, autre média, etc.).
  interruption,

  /// Échec non classé.
  unknown,
}

/// Échec de lecture audio, typé par [reason].
final class PlaybackFailure extends Failure {
  const PlaybackFailure(this.reason);

  /// Motif précis de l'échec.
  final PlaybackFailureReason reason;

  @override
  String get code => switch (reason) {
    PlaybackFailureReason.decode => 'playback_decode',
    PlaybackFailureReason.interruption => 'playback_interrupted',
    PlaybackFailureReason.unknown => 'playback_unknown',
  };

  @override
  bool operator ==(Object other) =>
      other is PlaybackFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Ressource introuvable, identifiée par [id].
final class NotFoundFailure extends Failure {
  const NotFoundFailure(this.id);

  /// Identifiant de la ressource recherchée.
  final String id;

  @override
  String get code => 'not_found';

  @override
  bool operator ==(Object other) =>
      other is NotFoundFailure &&
      runtimeType == other.runtimeType &&
      other.id == id;

  @override
  int get hashCode => Object.hash(runtimeType, id);
}

/// Motif d'échec d'écriture ou de publication d'un téléchargement local.
///
/// Les pannes **réseau** du téléchargement gardent leurs codes déjà existants
/// (`no_connection`, `timeout`, `http_*`) : cette taxonomie ne porte que ce
/// que seul le téléchargement peut produire.
enum DownloadFailureReason {
  /// Écriture locale refusée (dossier inaccessible, disque plein…).
  storage,

  /// Corps transféré vide : aucun fichier n'est publié.
  empty,

  /// Annulation volontaire entre deux chunks (jeton [DownloadCancelToken]).
  /// Aucun fichier partiel, le fichier final et l'index restent intacts.
  cancelled,

  /// Échec non classé (défense en profondeur, jamais un crash silencieux).
  unknown,
}

/// Échec de téléchargement local, typé par [reason].
final class DownloadFailure extends Failure {
  const DownloadFailure(this.reason);

  /// Motif précis de l'échec.
  final DownloadFailureReason reason;

  @override
  String get code => switch (reason) {
    DownloadFailureReason.storage => 'download_storage',
    DownloadFailureReason.empty => 'download_empty',
    DownloadFailureReason.cancelled => 'download_cancelled',
    DownloadFailureReason.unknown => 'download_unknown',
  };

  @override
  bool operator ==(Object other) =>
      other is DownloadFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Motif d'échec d'une opération de playlist (Phase D, tâche 5).
///
/// Les playlists **n'existent pas** à distance : cette taxonomie ne porte
/// que ce qu'une écriture locale de playlist peut produire. Une playlist
/// introuvable garde [NotFoundFailure] (code `not_found`, déjà existant).
enum PlaylistFailureReason {
  /// Nom vide ou réduit à des espaces après normalisation.
  invalidName,

  /// Index de réordonnancement hors des bornes de la playlist.
  invalidIndex,

  /// Écriture locale refusée (base indisponible, contrainte de schéma
  /// violée, disque plein…).
  storage,

  /// Création de la playlist "Liked Songs" échouée (contrainte unique violée,
  /// base indisponible).
  likedSongsCreationFailed,

  /// Échec non classé (défense en profondeur, jamais un crash silencieux).
  unknown,
}

/// Échec d'opération de playlist, typé par [reason].
final class PlaylistFailure extends Failure {
  const PlaylistFailure(this.reason);

  /// Motif précis de l'échec.
  final PlaylistFailureReason reason;

  @override
  String get code => switch (reason) {
    PlaylistFailureReason.invalidName => 'playlist_invalid_name',
    PlaylistFailureReason.invalidIndex => 'playlist_invalid_index',
    PlaylistFailureReason.storage => 'playlist_storage',
    PlaylistFailureReason.likedSongsCreationFailed =>
      'playlist_liked_songs_creation_failed',
    PlaylistFailureReason.unknown => 'playlist_unknown',
  };

  @override
  bool operator ==(Object other) =>
      other is PlaylistFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Motif d'échec de synchronisation LAN.
enum SyncFailureReason {
  /// Port déjà utilisé (28899).
  portBusy,

  /// Appareil distant non accessible.
  deviceUnreachable,

  /// Adresse IP invalide.
  invalidAddress,

  /// Timeout global ou ciblé.
  timeout,

  /// Appareil non autorisé (TOFU).
  deviceNotTrusted,

  /// Aucun appareil pair configuré.
  notPaired,

  /// Synchronisation désactivée dans les réglages.
  disabled,

  /// Payload trop volumineux (> 256 KB).
  payloadTooLarge,

  /// Payload malformé / JSON invalide.
  invalidPayload,

  /// Conflit de données non résolu.
  conflict,

  /// Échec d'une transaction locale.
  transactionFailed,

  /// Appareil disparu du réseau pendant la sync.
  deviceLost,

  /// Échec non classé.
  unknown,
}

/// Échec de synchronisation LAN, typé par [reason].
final class SyncFailure extends Failure {
  const SyncFailure(this.reason);

  final SyncFailureReason reason;

  @override
  String get code => switch (reason) {
    SyncFailureReason.portBusy => 'sync_port_busy',
    SyncFailureReason.deviceUnreachable => 'sync_device_unreachable',
    SyncFailureReason.invalidAddress => 'sync_invalid_address',
    SyncFailureReason.timeout => 'sync_timeout',
    SyncFailureReason.deviceNotTrusted => 'sync_device_not_trusted',
    SyncFailureReason.notPaired => 'sync_not_paired',
    SyncFailureReason.disabled => 'sync_disabled',
    SyncFailureReason.payloadTooLarge => 'sync_payload_too_large',
    SyncFailureReason.invalidPayload => 'sync_invalid_payload',
    SyncFailureReason.conflict => 'sync_conflict',
    SyncFailureReason.transactionFailed => 'sync_transaction_failed',
    SyncFailureReason.deviceLost => 'sync_device_lost',
    SyncFailureReason.unknown => 'sync_unknown',
  };

  @override
  bool operator ==(Object other) =>
      other is SyncFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Échecs de protocole de synchronisation.
final class SyncProtocolFailure extends Failure {
  const SyncProtocolFailure(this.reason);

  final String reason;

  @override
  String get code => 'sync_protocol_$reason';

  @override
  bool operator ==(Object other) =>
      other is SyncProtocolFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Échec de transport (réseau, timeout, etc.).
final class SyncTransportFailure extends Failure {
  const SyncTransportFailure(this.reason);

  final String reason;

  @override
  String get code => 'sync_transport_$reason';

  @override
  bool operator ==(Object other) =>
      other is SyncTransportFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Échec de validation de payload.
final class SyncValidationFailure extends Failure {
  const SyncValidationFailure(this.reason);

  final String reason;

  @override
  String get code => 'sync_validation_$reason';

  @override
  bool operator ==(Object other) =>
      other is SyncValidationFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}

/// Motif d'échec d'import de playlist (port AnyMusic, spec 1c).
enum ImportFailureReason {
  /// Hôte non supporté (détection renvoie null).
  unsupportedHost,

  /// Échec réseau/API du fetcher (timeout, HTTP ≥ 400, JSON invalide).
  fetchFailed,

  /// Fetcher retourne 0 piste (playlist vide ou introuvable).
  noTracks,

  /// Matching systémique : 0 approbation + cause dominante catalogLookupFailed.
  matchingFailed,

  /// Création/ajout playlist locale échoué (base indisponible, contrainte).
  finalizeFailed,

  /// Catalogue : erreur de lookup (timeout/réseau) pendant le matching.
  catalogLookupFailed,
}

/// Échec d'import de playlist, typé par [reason].
final class ImportFailure extends Failure {
  const ImportFailure(this.reason);

  final ImportFailureReason reason;

  @override
  String get code => switch (reason) {
    ImportFailureReason.unsupportedHost => 'import_unsupported_host',
    ImportFailureReason.fetchFailed => 'import_fetch_failed',
    ImportFailureReason.noTracks => 'import_no_tracks',
    ImportFailureReason.matchingFailed => 'import_matching_failed',
    ImportFailureReason.finalizeFailed => 'import_finalize_failed',
    ImportFailureReason.catalogLookupFailed => 'import_catalog_lookup_failed',
  };

  @override
  bool operator ==(Object other) =>
      other is ImportFailure &&
      runtimeType == other.runtimeType &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(runtimeType, reason);
}
