/// Planificateur de synchronisation LAN (Phase F, v2 « le plus récent
/// gagne »).
///
/// Un cycle est un **push d'état** suivi d'un **pull** :
/// 1. l'état local complet (`engine.stateSnapshot`, stamps `''` résolus à
///    l'identité de cet appareil) part au pair via `POST /sync/v1/full-sync`,
///    **toujours** — le pair arbitre en LWW contre sa baseline (spec §9-2) ;
/// 2. l'instantané du pair (`GET /sync/v1/snapshot`) est fusionné localement
///    avec la même règle, partagée avec le moteur ;
/// 3. la baseline « état convenu » est **reconstruite** depuis le message
///    poussé (jamais reluue depuis la base : une édition locale en cours de
///    push resterait absente et serait re-poussée au cycle suivant, §9.4) ;
/// 4. un échec de push/pull ou des failures renvoyées par le pair laissent
///    la baseline inchangée — elle sera rejouée.
///
/// Les appels passent tous par une [SyncGate] FIFO : jamais deux
/// synchronisations en parallèle. Les déclencheurs automatiques (retour au
/// premier plan, passage en arrière-plan) sont amortis par un intervalle
/// minimal ; la synchronisation manuelle n'est jamais amortie.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:anymusic/sync/transport/sync_client.dart';
import 'package:anymusic/sync/transport/sync_gate.dart';

/// Intervalle minimal entre deux synchronisations automatiques.
const Duration kSyncAutoInterval = Duration(seconds: 20);

/// Compte rendu d'un passage de synchronisation (synchro v2).
class SyncSummary {
  const SyncSummary({
    this.statesPushed = 0,
    this.errors = const [],
    this.applied = const SyncMergeSummary(),
    this.finishedAt,
    this.skipped = false,
  });

  /// États de playlists envoyés au pair (Liked Songs comprise).
  final int statesPushed;

  /// Échecs d'application renvoyés par le pair.
  final List<SyncError> errors;

  /// Changements appliqués localement depuis l'état du pair.
  final SyncMergeSummary applied;

  /// Horodatage de fin (ms depuis epoch).
  final int? finishedAt;

  /// `true` si l'appel a été amorti (déclencheur automatique trop rapproché).
  final bool skipped;

  /// `true` si le pair a appliqué le push sans rien signaler.
  bool get isClean => errors.isEmpty;
}

/// Planificateur : cycle de vie + synchronisation manuelle.
class SyncScheduler with WidgetsBindingObserver {
  /// Crée le planificateur pour un appareil déjà appairé.
  SyncScheduler({
    required this.engine,
    required this.client,
    required this.config,
    SyncGate? gate,
    DateTime Function()? clock,
  }) : _gate = gate ?? SyncGate(),
       _clock = clock ?? DateTime.now;

  final SyncEngine engine;
  final SyncClient client;
  final SyncConfig config;
  final SyncGate _gate;
  final DateTime Function() _clock;

  bool _initialized = false;
  bool _disposed = false;
  DateTime? _lastRunAt;
  Future<Result<SyncSummary, Failure>>? _inFlight;

  /// Enregistre l'observateur de cycle de vie (idempotent).
  void initialize() {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Retire l'observateur et ferme la file.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    if (_initialized) WidgetsBinding.instance.removeObserver(this);
    await _gate.close();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!config.enabled || !config.hasPairedDevice) return;
    switch (state) {
      case AppLifecycleState.resumed:
        unawaited(syncNow(reason: 'resume'));
      case AppLifecycleState.paused:
        if (config.syncOnShutdown) {
          unawaited(syncNow(reason: 'background'));
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        break;
    }
  }

  /// Lance une synchronisation (ou rejoint celle en cours).
  ///
  /// [reason] sert au diagnostic (`manual`, `resume`, `background`) et décide
  /// de l'amortissement : seule la synchronisation manuelle n'est jamais
  /// amortie.
  Future<Result<SyncSummary, Failure>> syncNow({String reason = 'manual'}) {
    final inFlight = _inFlight;
    if (inFlight != null) return inFlight;

    final future = _gate.run<SyncSummary>(() => _run(reason));
    _inFlight = future;
    return future.whenComplete(() {
      _inFlight = null;
    });
  }

  Future<Result<SyncSummary, Failure>> _run(String reason) async {
    if (_disposed) {
      return const Err(SyncTransportFailure('scheduler_disposed'));
    }
    if (!config.enabled) {
      return const Err(SyncFailure(SyncFailureReason.disabled));
    }
    if (!config.hasPairedDevice) {
      return const Err(SyncFailure(SyncFailureReason.notPaired));
    }

    final now = _clock();
    final previous = _lastRunAt;
    if (reason != 'manual' &&
        previous != null &&
        now.difference(previous) < kSyncAutoInterval) {
      return const Ok(SyncSummary(skipped: true));
    }
    _lastRunAt = now;

    final baseline = config.baseline ?? const SyncBaseline.empty();

    // 1) État local complet : les stamps `''` sont résolus à l'identité de
    //    cet appareil — le pair doit y lire un auteur réel (plan §3.1).
    final localResult = await engine.stateSnapshot(deviceId: config.deviceId);
    late final SyncStateSnapshot local;
    switch (localResult) {
      case Ok(value: final value):
        local = value;
      case Err(failure: final failure):
        return Err(failure);
    }

    // 2) Push d'état : toujours, même sans changement apparent (§9-2) — le
    //    pair a besoin de notre état pour arbitrer « le plus récent gagne ».
    final message = SyncStateMessage(
      protocolVersion: kSyncProtocolVersion,
      deviceId: config.deviceId,
      timestamp: now.millisecondsSinceEpoch,
      states: [
        for (final state in local.states)
          SyncPlaylistState(
            name: state.name,
            coverUrl: state.coverUrl,
            songs: state.songs,
            updatedAt: state.updatedAt,
            updatedBy: state.updatedBy.isEmpty
                ? config.deviceId
                : state.updatedBy,
          ),
      ],
      tombstones: [
        for (final tomb in local.tombstones)
          SyncTombstone(
            name: tomb.name,
            deletedAt: tomb.deletedAt,
            deletedBy: tomb.deletedBy.isEmpty
                ? config.deviceId
                : tomb.deletedBy,
          ),
      ],
    );

    var peerErrors = const <SyncError>[];
    final pushResult = await client.pushState(message);
    switch (pushResult) {
      case Err(failure: final failure):
        return Err(failure);
      case Ok(value: final response):
        peerErrors = response.failures;
    }

    // 3) Pull de l'état du pair : même règle LWW, partagée avec le moteur.
    final remoteResult = await client.snapshot();
    late final SyncStateSnapshot remote;
    switch (remoteResult) {
      case Ok(value: final snapshot):
        remote = snapshot;
      case Err(failure: final failure):
        return Err(failure);
    }

    final applyResult = await engine.applyState(
      remote,
      baseline: baseline,
      myDeviceId: config.deviceId,
    );
    late final SyncMergeSummary applied;
    switch (applyResult) {
      case Ok(value: final summary):
        applied = summary;
      case Err(failure: final failure):
        return Err(failure);
    }

    // 4) Baseline reconstruite depuis le message poussé (§9.4) : jamais
    //    reluue depuis la base — une édition locale survenue pendant le push
    //    y serait absente et serait re-poussée au cycle suivant. Un échec
    //    signalé par le pair laisse la baseline inchangée : les états sont
    //    rejoués tels quels, l'application est idempotente.
    if (peerErrors.isEmpty) {
      final next = <String, Set<String>>{
        for (final state in message.states)
          state.name: {for (final song in state.songs) song.id},
      };
      next.removeWhere((name, _) => applied.removedNames.contains(name));
      next.addAll(applied.mergedContents);
      await config.saveBaseline(SyncBaseline(playlistSongIds: next));
    }
    await config.setLastSyncAt(now.millisecondsSinceEpoch);

    return Ok(
      SyncSummary(
        statesPushed: message.states.length,
        errors: peerErrors,
        applied: applied,
        finishedAt: now.millisecondsSinceEpoch,
      ),
    );
  }
}
