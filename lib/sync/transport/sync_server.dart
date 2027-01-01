/// Serveur HTTP de synchronisation LAN (Phase F).
///
/// Écoute sur le port [kDefaultSyncPort], routes `/sync/v1/*`.
/// Utilise `dart:io` `HttpServer` (natif, pas de dépendance).
/// Gère la validation de payload (≤ 256 KB), timeouts, routes.
///
/// Protocole v2 « le plus récent gagne » : un pair v1 est refusé aux points
/// de négociation — corps de `POST /full-sync`, en-tête `x-protocol-version`
/// de `GET /snapshot`, corps de `POST /pair` — en 400 `protocol_version`.
/// Les anciennes routes par domaine (`/library`, `/playlists`, `/favorites`)
/// ont disparu : l'état complet des playlists voyage par `full-sync`/`snapshot`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';


/// Fournisseur de la baseline « état convenu » à appliquer sur un push
/// (`POST /full-sync`). Le câblage réel (configuration persistée) vient de la
/// composition de l'app ; sans fournisseur, la baseline est vide.
typedef BaselineOf = SyncBaseline Function();

/// Ce que l'appareil associé peut demander en plus des playlists : la lecture
/// et les fichiers ajoutés à la main. Implémenté hors du transport.
abstract interface class PeerServices {
  /// Lecture en cours ici.
  Map<String, Object?> playback();

  /// Joue ici la lecture reçue ; `false` si le morceau ne s'ouvre pas.
  Future<bool> play(Map<String, Object?> checkpoint);

  Future<void> pause();

  /// État en direct : répond au prochain changement après [since]. File
  /// jointe si elle n'est plus [rev].
  Future<Map<String, Object?>> watch({required int since, required int rev});

  /// Commande reçue de la télécommande ; illisible ou périmée : ignorée.
  Future<void> command(Map<String, Object?> command);

  /// Fichiers ajoutés à la main, en JSON.
  Future<List<Map<String, Object?>>> localFiles();

  /// Le pair signale qu'il a peut-être des fichiers pour nous.
  void onPeerFiles();

  /// Fichier [id] (ou sa pochette), `null` s'il n'est pas ici.
  Future<File?> localFile(String id, {required bool cover});
}

/// Serveur de synchronisation LAN.
///
/// Démarre un `HttpServer` sur l'interface locale (0.0.0.0) au port donné.
/// Routes :
/// - `GET  /sync/v1/health` → santé du serveur
/// - `GET  /sync/v1/device-info` → infos appareil (handshake)
/// - `POST /sync/v1/pair` → appairage (TOFU, version 2 exigée)
/// - `GET  /sync/v1/snapshot` → instantané d'état v2 (en-tête de version)
/// - `POST /sync/v1/full-sync` → push d'état v2 (version dans le corps)
/// - `/sync/v1/playback`, `/sync/v1/local-files` → voir [PeerServices]
///
/// Le serveur ne gère PAS la logique métier : il délègue à un
/// `SyncEngine` fourni à la construction.
class SyncServer {
  /// Crée un serveur sur [port] avec le [engine] de synchronisation.
  ///
  /// [deviceInfo] : infos de cet appareil pour `/device-info`.
  /// [allowedDevices] : liste des deviceId autorisés (TOFU : premier appareil = confiance).
  ///                  Si vide, accepte tout appareil (mode développement).
  /// [baselineOf] : baseline « état convenu » du serveur pour l'arbitrage
  ///                LWW d'un push (vide par défaut : premier cycle).
  SyncServer({
    required this.engine,
    required this.deviceInfo,
    this.port = kDefaultSyncPort,
    this.address,
    this.allowedDevices = const {},
    this.onPairRequest,
    this.baselineOf = SyncBaseline.empty,
    this.peer,
    this.onPeerContact,
  });

  /// Lecture et fichiers ; `null` : routes absentes (404).
  final PeerServices? peer;

  /// Un appareil de confiance vient d'appeler depuis cette adresse.
  final Future<void> Function(DeviceId deviceId, String address)? onPeerContact;

  /// Moteur de synchronisation (logique métier).
  final SyncEngine engine;

  /// Infos de cet appareil.
  final DeviceInfo deviceInfo;

  /// Port d'écoute.
  final int port;

  /// Adresse d'écoute ; `null` = `InternetAddress.anyIPv4` (toute interface).
  /// Les tests de boucle locale passent `InternetAddress.loopbackIPv4`.
  final InternetAddress? address;

  /// Appareils autorisés (TOFU : identifiants de confiance).
  ///
  /// La collection est **partagée** avec la configuration : un appareil
  /// appairé pendant la vie du serveur est accepté immédiatement, sans
  /// redémarrage. Vide = mode découverte (tout accepté) — l'appairage est
  /// alors la seule barrière.
  final Set<DeviceId> allowedDevices;

  /// Callback d'appairage : appelé quand un appareil demande à être associé
  /// (`POST /sync/v1/pair`). Retourne `true` si l'appareil est accepté.
  final Future<bool> Function(DeviceId deviceId)? onPairRequest;

  /// Baseline appliquée à chaque push reçu (arbitrage « un seul côté changé »).
  final BaselineOf baselineOf;

  HttpServer? _server;
  bool _started = false;
  int? _boundPort;

  /// Port réellement utilisé (`port: 0` demande un port libre au système).
  int get boundPort => _boundPort ?? port;

  /// Démarre le serveur.
  ///
  /// Retourne `Ok(port)` si succès, `Err` si port occupé ou erreur.
  Future<Result<int, Failure>> start() async {
    if (_started) return Ok(boundPort);

    SocketException? lastError;
    // Le port peut être encore tenu par l'ancien serveur lors d'un
    // redémarrage (changement de réglage) : quelques tentatives bornées.
    for (var attempt = 0; attempt < 6; attempt++) {
      try {
        _server = await HttpServer.bind(
          address ?? InternetAddress.anyIPv4,
          port,
        );
        lastError = null;
        break;
      } on SocketException catch (e) {
        lastError = e;
        if (attempt == 5) break;
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    }

    if (_server == null) {
      final e = lastError;
      if (e != null &&
          (e.osError?.errorCode == 98 ||
              e.osError?.errorCode == 48 ||
              e.osError?.errorCode == 10048)) {
        return Err(const SyncTransportFailure('port_busy'));
      }
      return Err(
        SyncTransportFailure('bind_failed: ${e?.message ?? 'unknown'}'),
      );
    }

    try {
      _boundPort = _server!.port;
      _server!.idleTimeout = const Duration(seconds: 30);
      _setupRoutes();
      _started = true;
      return Ok(boundPort);
    } catch (e) {
      return Err(SyncTransportFailure('start_failed: $e'));
    }
  }

  void _setupRoutes() {
    _server!.listen((request) {
      unawaited(_handleRequest(request));
    });
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;
    final method = request.method;

    try {
      // Validation taille payload pour toutes les requêtes.
      final contentLength = request.headers.contentLength;
      if (contentLength > _maxBytes(path)) {
        _sendError(
          request,
          HttpStatus.requestEntityTooLarge,
          'payload_too_large',
          code: 'payload_too_large',
        );
        return;
      }

      final caller = request.headers.value('x-device-id');
      if (caller != null && allowedDevices.contains(caller)) {
        await _reportContact(request, caller);
      }

      if (path.startsWith(SyncRoutes.playback) ||
          path.startsWith(SyncRoutes.localFiles)) {
        // Plus strict que les playlists : un appareil inconnu ou anonyme ne
        // commande pas la lecture et ne lit aucun fichier.
        if (caller == null || !allowedDevices.contains(caller)) {
          _sendError(
            request,
            HttpStatus.forbidden,
            'device_not_trusted',
            code: 'device_not_trusted',
          );
          return;
        }
        await _handlePeer(request);
        return;
      }

      switch ('$method $path') {
        case 'GET $kSyncApiPrefix/health':
          await _handleHealth(request);
        case 'GET $kSyncApiPrefix/device-info':
          await _handleDeviceInfo(request);
        case 'POST $kSyncApiPrefix/pair':
          await _handlePair(request);
        case 'GET $kSyncApiPrefix/snapshot':
          await _handleSnapshot(request);
        case 'POST $kSyncApiPrefix/full-sync':
          await _handleFullSync(request);
        default:
          _sendError(
            request,
            HttpStatus.notFound,
            'route_not_found',
            code: 'route_not_found',
          );
      }
    } catch (e) {
      _sendError(request, HttpStatus.internalServerError, 'internal_error: $e');
    } finally {
      try {
        await request.response.close();
      } catch (_) {
        // Connexion coupée par le pair.
      }
    }
  }

  static int _maxBytes(String path) => path.startsWith(SyncRoutes.playback)
      ? kMaxPlaybackBytes
      : kMaxPayloadBytes;

  Future<void> _reportContact(HttpRequest request, DeviceId deviceId) async {
    final address = request.connectionInfo?.remoteAddress.address;
    if (address != null) await onPeerContact?.call(deviceId, address);
  }

  /// Lecture et fichiers ajoutés à la main (appareil déjà vérifié).
  Future<void> _handlePeer(HttpRequest request) async {
    final services = peer;
    final path = request.uri.path;
    switch ('${request.method} $path') {
      case _ when services == null:
        break;
      case 'GET ${SyncRoutes.playback}':
        _sendJson(request, HttpStatus.ok, {
          'deviceName': deviceInfo.deviceName,
          'platform': deviceInfo.platform,
          ...services.playback(),
        });
        return;
      case 'POST ${SyncRoutes.playback}':
        final body = await _readJsonBody(request);
        final playing = body != null && await services.play(body);
        _sendJson(request, HttpStatus.ok, {'playing': playing});
        return;
      case 'GET ${SyncRoutes.playbackState}':
        final query = request.uri.queryParameters;
        final state = await services.watch(
          since: int.tryParse(query['since'] ?? '') ?? 0,
          rev: int.tryParse(query['rev'] ?? '') ?? 0,
        );
        _sendJson(request, HttpStatus.ok, {
          'deviceName': deviceInfo.deviceName,
          'platform': deviceInfo.platform,
          ...state,
        });
        return;
      case 'POST ${SyncRoutes.playbackCommand}':
        final body = await _readJsonBody(request);
        if (body != null) await services.command(body);
        _sendJson(request, HttpStatus.ok, {'done': body != null});
        return;
      case 'POST ${SyncRoutes.playbackPause}':
        await services.pause();
        _sendJson(request, HttpStatus.ok, {'paused': true});
        return;
      case 'GET ${SyncRoutes.localFiles}':
        _sendJson(request, HttpStatus.ok, {
          'files': await services.localFiles(),
        });
        if (request.uri.queryParameters['notify'] == '1') {
          services.onPeerFiles();
        }
        return;
      case final call when call.startsWith('GET ${SyncRoutes.localFiles}/'):
        final parts = path.substring(SyncRoutes.localFiles.length + 1).split('/');
        final cover = parts.length == 2 && parts[1] == 'cover';
        if (parts.length != 1 && !cover) break;
        final file = await services.localFile(parts[0], cover: cover);
        if (file == null) break;
        await _sendFile(request, file);
        return;
    }
    _sendError(
      request,
      HttpStatus.notFound,
      'route_not_found',
      code: 'route_not_found',
    );
  }

  /// Envoie [file] au fil de la lecture du disque. Un pair parti en route
  /// n'est pas une erreur : il redemandera le fichier.
  Future<void> _sendFile(HttpRequest request, File file) async {
    final response = request.response
      ..contentLength = await file.length()
      ..headers.contentType = ContentType.binary;
    try {
      await response.addStream(file.openRead());
    } catch (_) {
      // En-têtes déjà partis : rien d'autre à répondre.
    }
  }

  Future<void> _handleHealth(HttpRequest request) async {
    _sendJson(request, HttpStatus.ok, {
      'status': 'ok',
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> _handleDeviceInfo(HttpRequest request) async {
    _sendJson(request, HttpStatus.ok, deviceInfo.toJson());
  }

  /// Appairage : l'appareil appelant annonce son identifiant, l'hôte décide.
  ///
  /// Route volontairement accessible sans être déjà approuvé — c'est le geste
  /// explicite de l'utilisateur sur l'autre appareil qui fait foi (TOFU). En
  /// production, [onPairRequest] enregistre l'identifiant dans la
  /// configuration ; sans callback, la route répond `paired: false` plutôt
  /// que de mentir.
  ///
  /// Le corps doit porter `protocolVersion == 2` (point de négociation) :
  /// un pair v1 est refusé avant toute lecture d'identité, et chaque réponse
  /// annonce la version de cet appareil.
  Future<void> _handlePair(HttpRequest request) async {
    final body = await _readJsonBody(request);
    if (body == null) {
      _sendError(
        request,
        HttpStatus.badRequest,
        'invalid_json',
        code: 'invalid_json',
      );
      return;
    }
    if (body['protocolVersion'] != kSyncProtocolVersion) {
      _sendError(
        request,
        HttpStatus.badRequest,
        kSyncProtocolVersionError,
        code: kSyncProtocolVersionError,
      );
      return;
    }

    final deviceId = body['deviceId'];
    if (deviceId is! String || !_deviceIdPattern.hasMatch(deviceId)) {
      _sendError(
        request,
        HttpStatus.badRequest,
        'invalid_device_id',
        code: 'invalid_device_id',
      );
      return;
    }
    if (deviceId == deviceInfo.deviceId) {
      _sendJson(request, HttpStatus.badRequest, {
        'paired': false,
        'reason': 'same_device',
        'protocolVersion': deviceInfo.protocolVersion,
      });
      return;
    }

    final onPair = onPairRequest;
    if (onPair == null) {
      _sendJson(request, HttpStatus.ok, {
        'paired': false,
        'reason': 'pairing_not_supported',
        'protocolVersion': deviceInfo.protocolVersion,
      });
      return;
    }

    final accepted = await onPair(deviceId);
    if (accepted) await _reportContact(request, deviceId);
    _sendJson(request, HttpStatus.ok, {
      'paired': accepted,
      'deviceId': deviceInfo.deviceId,
      'deviceName': deviceInfo.deviceName,
      'protocolVersion': deviceInfo.protocolVersion,
    });
  }

  /// Instantané d'état v2 : `GET /sync/v1/snapshot`.
  ///
  /// L'en-tête `x-protocol-version` doit valoir 2 (point de négociation) :
  /// un client v1, qui n'envoie aucun en-tête de version, est refusé en 400
  /// `protocol_version` plutôt que servi d'un corps qu'il ne sait pas lire.
  Future<void> _handleSnapshot(HttpRequest request) async {
    final clientDeviceId = request.headers.value('x-device-id');
    if (clientDeviceId != null && !_isDeviceAllowed(clientDeviceId)) {
      _sendError(
        request,
        HttpStatus.forbidden,
        'device_not_trusted',
        code: 'device_not_trusted',
      );
      return;
    }
    if (request.headers.value('x-protocol-version') !=
        '$kSyncProtocolVersion') {
      _sendError(
        request,
        HttpStatus.badRequest,
        kSyncProtocolVersionError,
        code: kSyncProtocolVersionError,
      );
      return;
    }

    final result = await engine.stateSnapshot(deviceId: deviceInfo.deviceId);
    switch (result) {
      case Ok(value: final snapshot):
        _sendJson(request, HttpStatus.ok, snapshot.toJson());
      case Err(failure: final failure):
        _sendError(
          request,
          HttpStatus.internalServerError,
          failure.code,
          code: failure.code,
        );
    }
  }

  /// Push d'état v2 : `POST /sync/v1/full-sync`.
  ///
  /// Le corps doit porter `protocolVersion == 2` (point de négociation) —
  /// un corps v1 (ancienne forme « trois domaines ») est refusé. La fusion
  /// est déléguée au moteur ([SyncEngine.processState]) avec la baseline
  /// « état convenu » de cet appareil ; les échecs typés reviennent dans la
  /// réponse, jamais sous forme d'exception.
  Future<void> _handleFullSync(HttpRequest request) async {
    final clientDeviceId = request.headers.value('x-device-id');
    if (clientDeviceId != null && !_isDeviceAllowed(clientDeviceId)) {
      _sendError(
        request,
        HttpStatus.forbidden,
        'device_not_trusted',
        code: 'device_not_trusted',
      );
      return;
    }

    final body = await _readJsonBody(request);
    if (body == null) {
      _sendError(
        request,
        HttpStatus.badRequest,
        'invalid_json',
        code: 'invalid_json',
      );
      return;
    }
    if (body['protocolVersion'] != kSyncProtocolVersion) {
      _sendError(
        request,
        HttpStatus.badRequest,
        kSyncProtocolVersionError,
        code: kSyncProtocolVersionError,
      );
      return;
    }

    late final SyncStateMessage message;
    try {
      message = SyncStateMessage.fromJson(body);
    } catch (e) {
      _sendError(
        request,
        HttpStatus.badRequest,
        'invalid_payload: $e',
        code: 'invalid_payload',
      );
      return;
    }
    final response = await engine.processState(
      message,
      baseline: baselineOf(),
      myDeviceId: deviceInfo.deviceId,
    );
    _sendJson(request, HttpStatus.ok, response.toJson());
  }

  static final RegExp _deviceIdPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  bool _isDeviceAllowed(String deviceId) {
    // Liste vide = premier appairage : on accepte pour permettre le handshake.
    if (allowedDevices.isEmpty) return true;
    return allowedDevices.contains(deviceId);
  }

  /// Valide le format d'un identifiant d'appareil et indique s'il est approuvé.
  Result<bool, Failure> validateDeviceId(String deviceId) {
    if (deviceId.isEmpty) {
      return Err(const SyncTransportFailure('empty_device_id'));
    }
    if (!_deviceIdPattern.hasMatch(deviceId)) {
      return Err(const SyncTransportFailure('invalid_device_id_format'));
    }
    return Ok(_isDeviceAllowed(deviceId));
  }

  Future<Map<String, Object?>?> _readJsonBody(HttpRequest request) async {
    try {
      final bytes = <int>[];
      await for (final chunk in request) {
        bytes.addAll(chunk);
        if (bytes.length > _maxBytes(request.uri.path)) return null;
      }
      if (bytes.isEmpty) return null;
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return null;
      return decoded.cast<String, Object?>();
    } catch (_) {
      return null;
    }
  }

  void _sendJson(HttpRequest request, int status, Map<String, Object?> json) {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(json));
  }

  /// Erreur v2 : le corps porte toujours `protocolVersion` — c'est ce qui
  /// distingue « erreur d'un pair v2 » d'« absence de v2 = pair v1 » (aucun
  /// champ de version dans ses corps).
  void _sendError(
    HttpRequest request,
    int status,
    String message, {
    String? code,
  }) {
    final body = <String, Object?>{
      'error': message,
      'protocolVersion': kSyncProtocolVersion,
    };
    if (code != null) body['code'] = code;
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
  }

  /// Arrête le serveur.
  Future<void> stop() async {
    if (!_started) return;
    await _server?.close(force: true);
    _server = null;
    _started = false;
  }

  @override
  String toString() => 'SyncServer(port: $port, started: $_started)';
}

/// Adresses IPv4 non-loopback de cet appareil, pour indiquer au pair quelle
/// adresse saisir. Lecture seule, aucune écoute : appelée par l'écran Réglages.
Future<List<String>> localIpv4Addresses() async {
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final addresses = <String>[];
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.isLoopback) continue;
        addresses.add(address.address);
      }
    }
    addresses.sort();
    return addresses;
  } catch (_) {
    return const [];
  }
}
