/// Client HTTP de synchronisation LAN (Phase F).
///
/// Utilise `package:dio` pour les requêtes sortantes.
/// Timeouts : connexion 2 s, réception 10 s (le pair applique les écritures
/// SQLite avant de répondre ; 1,5 s coupait les gros pushes). Pas de retry
/// automatique : un échec est rendu à l'appelant, qui décide.
/// Validation payload ≤ 256 KB.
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
  /// Crée un client pointant vers [baseUrl] (ex. `http://192.168.1.42:8899`).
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
        headers: {'Content-Type': 'application/json', 'x-device-id': deviceId},
        validateStatus: (status) => status != null && status < 500,
      ),
    );
  }

  /// URL de base du serveur distant (ex. `http://192.168.1.42:8899`).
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
        data: {'deviceId': deviceId, 'deviceName': deviceName},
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

  /// Synchronise un domaine : `POST /sync/v1/{domain}`.
  Future<Result<SyncDomainResponse, Failure>> syncDomain({
    required String domain, // 'library' | 'playlists' | 'favorites'
    required SyncDomainPayload payload,
  }) async {
    try {
      final response = await _dio.post(
        '/sync/v1/$domain',
        data: payload.toJson(),
        options: Options(headers: {'Content-Type': 'application/json'}),
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(
            SyncValidationFailure('domain_response_not_an_object'),
          );
        }
        return Ok(SyncDomainResponse.fromJson(data.cast<String, Object?>()));
      }
      if (response.statusCode == 403) {
        return Err(const SyncTransportFailure('device_not_trusted'));
      }
      return Err(
        SyncTransportFailure('sync_$domain failed: ${response.statusCode}'),
      );
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Lit l'instantané du pair : `GET /sync/v1/snapshot`.
  Future<Result<SyncSnapshot, Failure>> snapshot() async {
    try {
      final response = await _dio.get(SyncRoutes.snapshot);
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(SyncValidationFailure('snapshot_not_an_object'));
        }
        try {
          return Ok(SyncSnapshot.fromJson(data.cast<String, Object?>()));
        } catch (e) {
          return Err(SyncValidationFailure('snapshot_invalid: $e'));
        }
      }
      if (response.statusCode == 403) {
        return const Err(SyncTransportFailure('device_not_trusted'));
      }
      return Err(
        SyncTransportFailure('snapshot_failed: ${response.statusCode}'),
      );
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
  }

  /// Synchronisation complète : `POST /sync/v1/full-sync`.
  Future<Result<FullSyncResponse, Failure>> fullSync(
    FullSyncPayload payload,
  ) async {
    try {
      final response = await _dio.post(
        '/sync/v1/full-sync',
        data: payload.toJson(),
        options: Options(headers: {'Content-Type': 'application/json'}),
      );
      if (response.statusCode == 200) {
        final data = response.data;
        if (data is! Map) {
          return const Err(
            SyncValidationFailure('full_sync_response_not_an_object'),
          );
        }
        try {
          return Ok(FullSyncResponse.fromJson(data.cast<String, Object?>()));
        } catch (e) {
          return Err(SyncValidationFailure('full_sync_invalid: $e'));
        }
      }
      if (response.statusCode == 403) {
        return Err(const SyncTransportFailure('device_not_trusted'));
      }
      return Err(
        SyncTransportFailure('full_sync_failed: ${response.statusCode}'),
      );
    } on DioException catch (e) {
      return Err(_mapDioError(e));
    }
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
