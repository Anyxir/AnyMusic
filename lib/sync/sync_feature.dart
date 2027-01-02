/// Point d'entrée de la feature Sync (Phase F).
///
/// Providers Riverpod :
/// - [syncConfigProvider] : configuration persistée (chargée au démarrage) ;
/// - [syncEngineProvider] : moteur, **surchargé** au montage avec les dépôts
///   réels (composition root) ;
/// - [syncClientProvider] : client HTTP vers le pair, `null` tant qu'aucun
///   appareil n'est appairé ;
/// - [syncServerProvider] : serveur LAN, actif seulement si la sync est
///   activée ;
/// - [syncSchedulerProvider] : planificateur cycle de vie + manuel.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:anymusic/core/app_version.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';
import 'package:anymusic/sync/lifecycle/sync_scheduler.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:anymusic/sync/transport/sync_server.dart';

/// Configuration de synchronisation (chargée depuis `shared_preferences`).
///
/// Un échec de la plateforme (pilote de préférences, R8, valeur corrompue) est
/// journalisé avec sa stack ici — c'est la seule trace exploitable, l'écran
/// Réglages n'affichant qu'un message générique — puis relâché : c'est la
/// branche `error` de l'écran qui pilote le rendu.
final syncConfigProvider = FutureProvider<SyncConfig>((ref) async {
  try {
    return await SyncConfig.load();
  } catch (error, stackTrace) {
    debugPrint('SyncConfig : chargement impossible — $error\n$stackTrace');
    rethrow;
  }
});

/// Moteur de synchronisation — **doit** être surchargé au montage
/// (`buildSyncOverrides`). Le placeholder lève : aucun état factice.
final syncEngineProvider = Provider<SyncEngine>((ref) {
  throw StateError(
    'syncEngineProvider non configuré : surchargez-le au montage '
    '(buildSyncOverrides dans main.dart, override dans les tests).',
  );
});

/// Lecture et fichiers offerts à l'appareil associé (posé au montage) ; `null`
/// : playlists seulement.
final peerServicesProvider = Provider<PeerServices?>((ref) => null);

/// Client vers le pair appairé, ou `null` s'il n'y en a pas.
final syncClientProvider = Provider<SyncClient?>((ref) {
  final config = ref.watch(syncConfigProvider).value;
  if (config == null || !config.hasPairedDevice) return null;
  final client = SyncClient(
    baseUrl: config.remoteBaseUrl!,
    deviceId: config.deviceId,
  );
  ref.onDispose(client.close);
  return client;
});

/// Serveur LAN local : démarré seulement si la synchronisation est activée.
final syncServerProvider = FutureProvider<SyncServer?>((ref) async {
  final config = await ref.watch(syncConfigProvider.future);
  if (!config.enabled) return null;
  final engine = ref.watch(syncEngineProvider);
  final server = SyncServer(
    engine: engine,
    deviceInfo: _deviceInfoOf(config),
    // La collection est partagée : un appareil appairé en cours de session
    // est accepté sans redémarrage du serveur.
    allowedDevices: config.trustedDevices,
    onPairRequest: (deviceId) async {
      await config.trustDevice(deviceId);
      return true;
    },
    // Baseline « état convenu » de cet appareil : c'est elle qui permet au
    // moteur d'arbitrer « un seul côté a changé » sur un push reçu (§9-3).
    baselineOf: () => config.baseline ?? const SyncBaseline.empty(),
    peer: ref.watch(peerServicesProvider),
    onPeerContact: (deviceId, address) async {
      // Le client seul est reconstruit : relancer la configuration couperait
      // ce serveur au milieu de sa réponse.
      if (await config.learnPeerAddress(deviceId, address) && ref.mounted) {
        ref.invalidate(syncClientProvider);
      }
    },
  );
  final result = await server.start();
  switch (result) {
    case Ok():
      break;
    case Err(failure: final failure):
      throw StateError(
        'Échec du démarrage du serveur de sync : ${failure.code}',
      );
  }
  ref.onDispose(() => unawaited(server.stop()));
  return server;
});

/// Planificateur (cycle de vie + synchronisation manuelle).
final syncSchedulerProvider = Provider<SyncScheduler?>((ref) {
  final config = ref.watch(syncConfigProvider).value;
  final client = ref.watch(syncClientProvider);
  if (config == null || client == null) return null;
  final engine = ref.watch(syncEngineProvider);
  final scheduler = SyncScheduler(
    engine: engine,
    client: client,
    config: config,
  );
  scheduler.initialize();
  ref.onDispose(() => unawaited(scheduler.dispose()));
  return scheduler;
});

/// État affiché par l'écran Réglages.
class SyncStatusState {
  const SyncStatusState({this.busy = false, this.last, this.errorCode});

  /// Une opération est en cours.
  final bool busy;

  /// Compte rendu du dernier passage réussi.
  final SyncSummary? last;

  /// Code stable de la dernière erreur, `null` si la dernière opération a
  /// réussi.
  final String? errorCode;
}

/// Contrôleur des actions de synchronisation exposées à l'UI.
class SyncStatusController extends Notifier<SyncStatusState> {
  @override
  SyncStatusState build() => const SyncStatusState();

  /// Synchronise maintenant (jamais amorti). Met à jour [state].
  Future<void> syncNow() async {
    if (state.busy) return;
    final scheduler = ref.read(syncSchedulerProvider);
    if (scheduler == null) {
      final config = ref.read(syncConfigProvider).value;
      state = SyncStatusState(
        errorCode: config != null && !config.enabled
            ? 'sync_disabled'
            : 'sync_not_paired',
      );
      return;
    }
    state = SyncStatusState(busy: true, last: state.last);
    final result = await scheduler.syncNow();
    state = switch (result) {
      Ok(value: final summary) => SyncStatusState(last: summary),
      Err(failure: final failure) => SyncStatusState(
        last: state.last,
        errorCode: failure.code,
      ),
    };
  }

  /// Appaire un pair à l'adresse [ip] (handshake `/device-info`), puis
  /// reconstruit les providers dépendants.
  ///
  /// [port] vaut le port obligatoire de production ([kDefaultSyncPort]) :
  /// seul un test de boucle locale le déroute sur un port éphémère
  /// (`0` réservé côté serveur, port réel lu après `start()`) — aucun skip
  /// possible, jamais un test sauté parce que 28899 est occupé (correction
  /// revue T6/T10).
  ///
  /// Retourne `null` en cas de succès, sinon le code d'échec stable.
  Future<String?> pair(String ip, {int port = kDefaultSyncPort}) async {
    final trimmed = ip.trim();
    if (!_isValidHost(trimmed)) return 'sync_invalid_address';
    if (state.busy) return null;

    state = SyncStatusState(busy: true, last: state.last);
    final config = await ref.read(syncConfigProvider.future);
    final client = SyncClient(
      baseUrl: 'http://$trimmed:$port',
      deviceId: config.deviceId,
    );
    try {
      final result = await client.getDeviceInfo();
      switch (result) {
        case Ok(value: final info):
          // Point de négociation (spec §4) : un pair v1 n'annonce aucune
          // version dans son handshake (≈ 1). Lui parler v2 perdrait ses
          // données — refus explicite, avant tout enregistrement.
          if (info.protocolVersion != kSyncProtocolVersion) {
            state = const SyncStatusState(errorCode: 'sync_protocol_version');
            return 'sync_protocol_version';
          }
          if (info.deviceId == config.deviceId) {
            state = const SyncStatusState(errorCode: 'sync_same_device');
            return 'sync_same_device';
          }
          await config.pairWithDevice(trimmed, info.deviceId);
          // Annonce au pair pour qu'il nous ajoute à sa liste de confiance.
          // Best-effort : un pair ancien (404) est traité comme `Ok(false)`,
          // et un échec ici ne remet pas en cause le handshake réussi.
          await client.requestPairing(
            deviceId: config.deviceId,
            deviceName: config.deviceName,
          );
          ref.invalidate(syncConfigProvider);
          ref.invalidate(syncClientProvider);
          state = const SyncStatusState();
          return null;
        case Err(failure: final failure):
          state = SyncStatusState(errorCode: failure.code, last: state.last);
          return failure.code;
      }
    } finally {
      client.close();
    }
  }

  /// Supprime l'appairage.
  Future<void> unpair() async {
    final config = await ref.read(syncConfigProvider.future);
    await config.unpair();
    ref.invalidate(syncConfigProvider);
    ref.invalidate(syncClientProvider);
    state = const SyncStatusState();
  }

  /// Active/désactive la synchronisation (démarre/arrête le serveur).
  Future<void> setEnabled(bool value) async {
    final config = await ref.read(syncConfigProvider.future);
    await config.setEnabled(value);
    ref.invalidate(syncConfigProvider);
    if (value) {
      // Démarre le serveur sans bloquer l'UI. L'échec reste visible via
      // `syncServerProvider` (l'écran l'affiche) ; cette lecture
      // fire-and-forget ne doit pas produire d'erreur asynchrone non gérée.
      unawaited(
        ref
            .read(syncServerProvider.future)
            .then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }

  /// Active/désactive la tentative de sync au passage en arrière-plan.
  Future<void> setSyncOnShutdown(bool value) async {
    final config = await ref.read(syncConfigProvider.future);
    await config.setSyncOnShutdown(value);
    ref.invalidate(syncConfigProvider);
  }

  /// Change le nom d'affichage de l'appareil.
  Future<void> setDeviceName(String name) async {
    final config = await ref.read(syncConfigProvider.future);
    await config.setDeviceName(name);
    ref.invalidate(syncConfigProvider);
  }

  static bool _isValidHost(String value) {
    if (value.isEmpty || value.length > 253) return false;
    if (value.contains('://') || value.contains(' ') || value.contains('/')) {
      return false;
    }
    return RegExp(r'^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$').hasMatch(value);
  }
}

/// Provider du statut/actions de synchronisation.
final syncStatusProvider =
    NotifierProvider<SyncStatusController, SyncStatusState>(
      SyncStatusController.new,
    );

/// Widget qui déclenche l'initialisation du serveur de sync au montage.
class SyncInitializer extends ConsumerStatefulWidget {
  const SyncInitializer({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SyncInitializer> createState() => _SyncInitializerState();
}

class _SyncInitializerState extends ConsumerState<SyncInitializer> {
  @override
  void initState() {
    super.initState();
    // Après le premier frame : le serveur lit les préférences et ouvre un
    // socket — jamais sur le chemin du premier rendu.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // Écouté, pas seulement lu : sans écouteur, le serveur garderait les
      // anciens réglages (association, désactivation) jusqu'au redémarrage.
      ref.listenManual(syncServerProvider, (_, _) {});
      ref.read(syncSchedulerProvider);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

DeviceInfo _deviceInfoOf(SyncConfig config) => DeviceInfo(
  deviceId: config.deviceId,
  deviceName: config.deviceName,
  platform: defaultTargetPlatform.name,
  appVersion: kAppVersion,
  protocolVersion: kSyncProtocolVersion,
);
