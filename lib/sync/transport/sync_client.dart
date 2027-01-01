/// Client HTTP de synchronisation LAN (Phase F).
///
/// Utilise `package:dio` pour les requêtes sortantes.
/// Timeouts : connexion 2 s, réception 10 s (le pair applique les écritures
/// SQLite avant de répondre ; 1,5 s coupait les gros pushes). Pas de retry
/// automatique : un échec est rendu à l'appelant, qui décide.
/// Validation payload ≤ 256 KB.
///
/// Protocole v2 : l'en-tête `x-protocol-version` part sur **toutes** les
/// requêtes, et un 400 sans version dans son corps est mappé
/// `protocol_version` — c'est un pair v1 qui refuse (ou ignore) le nôtre.
library;

import 'dart:async';

import 'package:dio/dio.dart';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';

/// Client de synchronisation LAN.
///
/// Utilise Dio avec timeouts configurés :
/// - `connectTimeout` : 2 s
/// - `receiveTimeout` : 10 s
/// - Pas de retry automatique.
/// Valide la taille des payloads (≤ 256 KB).
class SyncClient {
  /// Crée un client pointant vers [baseUrl] (ex. `http://192.168.1.42:28899`).
  ///
  /// [deviceId] : identifiant de cet appareil (envoyé en header `x-device-id`).
  /// [connectTimeout] : timeout connexion (défaut 2 s).
  /// [receiveTimeout] : timeout réception (défaut 10 s — le pair écrit les
  /// opérations dans SQLite avant de répondre).
  SyncClient({
    required this.baseUrl,
    required this.deviceId,
    this.connectTimeout = const Duration(seconds: 2),
    this.receiveTimeout = const Duration(seconds: 10),
  }) {
    _dio = Dio(
      BaseOptions(
        baseUrl: baseUrl,
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        headers: {
          'Content-Type': 'application/json',
          'x-device-id': deviceId,
          'x-protocol-version': '$kSyncProtocolVersion',
        },
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  }

  /// URL de base du serveur distant (ex. `http://192.168.1.42:28899`).
  final String baseUrl;

  /// Identifiant de cet appareil.
  final DeviceId deviceId;

  /// Timeout de connexion (global).
  final Duration connectTimeout;

  /// Timeout de réception (ciblé).
  final Duration receiveTimeout;

  late final Dio _dio;

  /// Health check : `GET /sync/v1/health`.
  Future<Result<Map<String, Object?>, Failure>> health() async {
    try {
      final response = await _dio.get('/sync/v1/health');
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(SyncValidationFailure('health_not_an_object'));
        }
        return Ok(data.cast<String, Object?>());
      }
      return Err(SyncTransportFailure('health_failed: ${response.statusCode}'));
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Récupère les infos du serveur distant : `GET /sync/v1/device-info`.
  Future<Result<DeviceInfo, Failure>> getDeviceInfo() async {
    try {
      final response = await _dio.get('/sync/v1/device-info');
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(SyncValidationFailure('device_info_not_an_object'));
        }
        return Ok(DeviceInfo.fromJson(data.cast<String, Object>()));
      }
      if (response.statusCode == 403) {
        return const Err(SyncTransportFailure('device_not_trusted'));
      }
      return Err(
        SyncTransportFailure('device_info_failed: ${response.statusCode}'),
      );
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Demande au pair de nous approuver : `POST /sync/v1/pair`.
  ///
  /// Retourne `Ok(true)` si le pair nous a ajoutés à ses appareils de
  /// confiance, `Ok(false)` s'il ne gère pas l'appairage (pair ancien), et un
  /// `Err` typé en cas d'échec réseau. Un pair qui ne connaît pas la route
  /// répond 404 : c'est traité comme `Ok(false)`, pas comme une erreur — le
  /// mode découverte du pair accepte alors les échanges.
  Future<Result<bool, Failure>> requestPairing({
    required DeviceId deviceId,
    required String deviceName,
  }) async {
    try {
      final response = await _dio.post(
        SyncRoutes.pair,
        data: {
          'deviceId': deviceId,
          'deviceName': deviceName,
          'protocolVersion': kSyncProtocolVersion,
        },
        options: Options(headers: {'Content-Type': 'application/json'}),
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(SyncValidationFailure('pair_not_an_object'));
        }
        return Ok(data['paired'] == true);
      }
      if (response.statusCode == 404) return const Ok(false);
      if (response.statusCode == 403) {
        return const Err(SyncTransportFailure('device_not_trusted'));
      }
      return Err(SyncTransportFailure('pair_failed: ${response.statusCode}'));
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Lit l'état du pair : `GET /sync/v1/snapshot` (protocole v2).
  ///
  /// Le serveur exige l'en-tête `x-protocol-version: 2` (envoyé globalement) ;
  /// un 400 sans version dans son corps vient d'un pair v1 et est mappé
  /// `protocol_version` (incompatibilité explicite, pas un échec obscur).
  Future<Result<SyncStateSnapshot, Failure>> snapshot() async {
    try {
      final response = await _dio.get(SyncRoutes.snapshot);
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(SyncValidationFailure('snapshot_not_an_object'));
        }
        try {
          return Ok(SyncStateSnapshot.fromJson(data.cast<String, Object?>()));
        } catch (e) {
          return Err(SyncValidationFailure('snapshot_invalid: $e'));
        }
      }
      if (response.statusCode == 403) {
        return const Err(SyncTransportFailure('device_not_trusted'));
      }
      if (response.statusCode == 400) {
        return Err(_map400(response));
      }
      return Err(
        SyncTransportFailure('snapshot_failed: ${response.statusCode}'),
      );
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Pousse l'état complet de cet appareil : `POST /sync/v1/full-sync`
  /// (protocole v2 — le corps porte `protocolVersion`).
  ///
  /// Le pair fusionne en LWW et renvoie les échecs typés d'application dans
  /// [SyncStateResponse.failures] — jamais une exception.
  Future<Result<SyncStateResponse, Failure>> pushState(
    SyncStateMessage message,
  ) async {
    try {
      final response = await _dio.post(
        SyncRoutes.fullSync,
        data: message.toJson(),
        options: Options(headers: {'Content-Type': 'application/json'}),
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(SyncValidationFailure('push_state_not_an_object'));
        }
        try {
          return Ok(SyncStateResponse.fromJson(data.cast<String, Object?>()));
        } catch (e) {
          return Err(SyncValidationFailure('push_state_invalid: $e'));
        }
      }
      if (response.statusCode == 403) {
        return const Err(SyncTransportFailure('device_not_trusted'));
      }
      if (response.statusCode == 400) {
        return Err(_map400(response));
      }
      return Err(
        SyncTransportFailure('push_state_failed: ${response.statusCode}'),
      );
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Lecture en cours sur le pair : `GET /sync/v1/playback`.
  Future<Result<Map<String, Object?>, Failure>> playback() =>
      _object(() => _dio.get(SyncRoutes.playback));

  /// Fait jouer [checkpoint] au pair. Il ne répond qu'une fois le morceau
  /// ouvert, d'où l'attente plus longue.
  Future<Result<Map<String, Object?>, Failure>> sendPlayback(
    Map<String, Object?> checkpoint,
  ) => _object(
    () => _dio.post(
      SyncRoutes.playback,
      data: checkpoint,
      options: Options(receiveTimeout: const Duration(seconds: 20)),
    ),
  );

  /// État en direct du pair. Il répond dès que son état n'est plus [since],
  /// au plus tard après quelques secondes ; la file n'est jointe que si elle
  /// n'est plus [rev].
  Future<Result<Map<String, Object?>, Failure>> watchPlayback({
    required int since,
    required int rev,
  }) => _object(
    () => _dio.get(
      SyncRoutes.playbackState,
      queryParameters: {'since': since, 'rev': rev},
    ),
  );

  /// Commande la lecture du pair.
  Future<Result<Map<String, Object?>, Failure>> command(
    Map<String, Object?> command,
  ) => _object(() => _dio.post(SyncRoutes.playbackCommand, data: command));

  /// Met le pair en pause.
  Future<Result<Map<String, Object?>, Failure>> pausePlayback() =>
      _object(() => _dio.post(SyncRoutes.playbackPause));

  /// Fichiers ajoutés à la main sur le pair. [notify] : il vient ensuite
  /// chercher les nôtres.
  Future<Result<Map<String, Object?>, Failure>> localFiles({
    bool notify = false,
  }) => _object(
    () => _dio.get(
      SyncRoutes.localFiles,
      queryParameters: {if (notify) 'notify': '1'},
    ),
  );

  /// Copie le fichier [id] du pair dans [path] ; `false` s'il ne le rend pas.
  Future<bool> downloadLocalFile(String id, String path) async {
    try {
      final response = await _dio.download(
        '${SyncRoutes.localFiles}/$id',
        path,
      );
      return response.statusCode == 200;
    } on DioException {
      return false;
    }
  }

  /// Pochette du fichier [id] du pair, `null` s'il n'en a pas.
  Future<List<int>?> localCover(String id) async {
    try {
      final response = await _dio.get<List<int>>(
        '${SyncRoutes.localFiles}/$id/cover',
        options: Options(responseType: ResponseType.bytes),
      );
      return response.statusCode == 200 ? response.data : null;
    } on DioException {
      return null;
    }
  }

  /// Échange JSON commun : 404 = pair d'une version qui n'a pas la route.
  Future<Result<Map<String, Object?>, Failure>> _object(
    Future<Response<dynamic>> Function() send,
  ) async {
    try {
      final response = await send();
      final data = response.data;
      return switch (response.statusCode) {
        200 when data is Map => Ok(data.cast<String, Object?>()),
        403 => const Err(SyncTransportFailure('device_not_trusted')),
        404 => const Err(SyncTransportFailure('peer_outdated')),
        final status => Err(SyncTransportFailure('http_$status')),
      };
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Mappe un 400 : « sans version dans le corps » = pair v1 refusé le nôtre
  /// (incompatibilité de protocole) ; « 400 porteur de sa version » = refus
  /// légitime d'un pair v2 (payload malformé, etc.).
  Failure _map400(Response<dynamic> response) {
    final data = response.data;
    final body = data is Map
        ? data.cast<String, Object?>()
        : const <String, Object?>{};
    if (body['protocolVersion'] == null ||
        body['code'] == kSyncProtocolVersionError) {
      return const SyncTransportFailure('protocol_version');
    }
    return const SyncTransportFailure('http_400');
  }

  /// Ferme le client (libère les ressources Dio).
  void close() {
    _dio.close();
  }

  Failure _mapDioError(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const SyncTransportFailure('timeout');
      case DioExceptionType.connectionError:
        return const SyncTransportFailure('connection_error');
      case DioExceptionType.badResponse:
        return SyncTransportFailure(
          'http_${e.response?.statusCode ?? 'unknown'}',
        );
      case DioExceptionType.cancel:
        return const SyncTransportFailure('cancelled');
      default:
        return SyncTransportFailure('dio_error: ${e.message}');
    }
  }
}
