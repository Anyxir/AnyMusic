/// Planificateur de synchronisation LAN (Phase F).
///
/// Une synchronisation est un **push** suivi d'un **pull** :
/// 1. comparer l'état local au dernier état synchronisé ([SyncBaseline]) pour
///    déduire les ajouts et les **suppressions** à pousser ;
/// 2. envoyer ces opérations au pair (`POST /sync/v1/full-sync`) ;
/// 3. lire l'instantané du pair (`GET /sync/v1/snapshot`) et fusionner
///    localement (union des ajouts) ;
/// 4. ré-enregistrer l'état fusionné comme nouvelle base de comparaison.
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

/// Compte rendu d'un passage de synchronisation.
class SyncSummary {
  const SyncSummary({
    this.pushedOperations = 0,
    this.acceptedOperations = 0,
    this.errors = const [],
    this.applied = const SyncApplySummary(),
    this.finishedAt,
    this.skipped = false,
  });

  /// Opérations envoyées au pair.
  final int pushedOperations;

  /// Opérations acceptées par le pair.
  final int acceptedOperations;

  /// Erreurs d'application renvoyées par le pair.
  final List<SyncError> errors;

  /// Changements appliqués localement depuis l'instantané du pair.
  final SyncApplySummary applied;

  /// Horodatage de fin (ms depuis epoch).
  final int? finishedAt;

  /// `true` si l'appel a été amorti (déclencheur automatique trop rapproché).
  final bool skipped;

  /// `true` si le pair a accepté toutes les opérations et n'a rien signalé.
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

    final localResult = await engine.snapshot(deviceId: config.deviceId);
    final baseline = config.baseline ?? const SyncBaseline.empty();
    late final SyncSnapshot local;
    switch (localResult) {
      case Ok(value: final value):
        local = value;
      case Err(failure: final failure):
        return Err(failure);
    }

    final downloadIdsResult = await engine.downloadIds();
    late final List<String> libraryIds;
    switch (downloadIdsResult) {
      case Ok(value: final ids):
        libraryIds = ids;
      case Err(failure: final failure):
        return Err(failure);
    }
    final libraryIdSet = libraryIds.toSet();

    final payload = _buildPayload(
      local: local,
      libraryIds: libraryIdSet,
      baseline: baseline,
      now: now,
    );

    var accepted = 0;
    var pushed = 0;
    var peerErrors = const <SyncError>[];
    if (!payload.isEmpty) {
      pushed =
          payload.library.operations.length +
          payload.playlists.operations.length +
          payload.favorites.operations.length;
      final pushResult = await client.fullSync(payload);
      switch (pushResult) {
        case Err(failure: final failure):
          return Err(failure);
        case Ok(value: final response):
          accepted = response.acceptedCount;
          peerErrors = response.errors;
      }
    }

    final remoteResult = await client.snapshot();
    late final SyncSnapshot remote;
    switch (remoteResult) {
      case Ok(value: final snapshot):
        remote = snapshot;
      case Err(failure: final failure):
        return Err(failure);
    }

    final applyResult = await engine.applySnapshot(remote);
    late final SyncApplySummary applied;
    switch (applyResult) {
      case Ok(value: final summary):
        applied = summary;
      case Err(failure: final failure):
        return Err(failure);
    }

    final mergedResult = await engine.snapshot(deviceId: config.deviceId);
    switch (mergedResult) {
      case Ok(value: final merged):
        // Une opération refusée par le pair ne doit pas entrer dans la base :
        // elle sera rejouée au prochain passage tant que la référence ne
        // contient pas son effet.
        if (peerErrors.isEmpty) {
          await config.saveBaseline(_baselineOf(merged, libraryIdSet));
        }
      case Err(failure: final failure):
        return Err(failure);
    }
    await config.setLastSyncAt(now.millisecondsSinceEpoch);

    return Ok(
      SyncSummary(
        pushedOperations: pushed,
        acceptedOperations: accepted,
        errors: peerErrors,
        applied: applied,
        finishedAt: now.millisecondsSinceEpoch,
      ),
    );
  }

  /// Construit les opérations qui expriment les changements locaux depuis la
  /// dernière synchronisation.
  FullSyncPayload _buildPayload({
    required SyncSnapshot local,
    required Set<String> libraryIds,
    required SyncBaseline baseline,
    required DateTime now,
  }) {
    final timestamp = now.millisecondsSinceEpoch;
    final version = RecordVersion(
      deviceId: config.deviceId,
      counter: 0,
      timestamp: timestamp,
    );
    SyncOperation op(SyncOperation Function() build) => build();

    // --- Favoris ---
    final favoriteOps = <SyncOperation>[];
    final likedById = {for (final song in local.likedSongs) song.id: song};
    for (final song in local.likedSongs) {
      if (baseline.likedSongIds.contains(song.id)) continue;
      favoriteOps.add(
        op(
          () => CreateOperation(
            entityType: 'favorite',
            entityId: song.id,
            timestamp: timestamp,
            version: version,
            payload: songToJson(song),
          ),
        ),
      );
    }
    for (final id in baseline.likedSongIds) {
      if (likedById.containsKey(id)) continue;
      favoriteOps.add(
        op(
          () => DeleteOperation(
            entityType: 'favorite',
            entityId: id,
            timestamp: timestamp,
            version: version,
          ),
        ),
      );
    }

    // --- Playlists ---
    final playlistOps = <SyncOperation>[];
    final localByName = {
      for (final playlist in local.playlists) playlist.name: playlist,
    };
    for (final playlist in local.playlists) {
      final previous = baseline.playlistSongIds[playlist.name];
      if (previous == null) {
        playlistOps.add(
          op(
            () => CreateOperation(
              entityType: 'playlist',
              entityId: playlist.name,
              timestamp: timestamp,
              version: version,
              payload: {
                'name': playlist.name,
                'coverUrl': playlist.coverUrl,
                'songs': [for (final song in playlist.songs) songToJson(song)],
              },
            ),
          ),
        );
        continue;
      }

      final currentIds = {for (final song in playlist.songs) song.id};
      final addedSongs = [
        for (final song in playlist.songs)
          if (!previous.contains(song.id)) song,
      ];
      final removedIds = [
        for (final id in previous)
          if (!currentIds.contains(id)) id,
      ];
      if (addedSongs.isEmpty && removedIds.isEmpty) continue;

      playlistOps.add(
        op(
          () => UpdateOperation(
            entityType: 'playlist',
            entityId: playlist.name,
            timestamp: timestamp,
            version: version,
            patch: {
              if (addedSongs.isNotEmpty)
                'addSongs': [for (final song in addedSongs) songToJson(song)],
              if (removedIds.isNotEmpty) 'removeSongs': removedIds,
            },
          ),
        ),
      );
    }
    for (final name in baseline.playlistSongIds.keys) {
      if (localByName.containsKey(name)) continue;
      playlistOps.add(
        op(
          () => DeleteOperation(
            entityType: 'playlist',
            entityId: name,
            timestamp: timestamp,
            version: version,
          ),
        ),
      );
    }

    // --- Bibliothèque : suppressions seulement ---
    final libraryOps = <SyncOperation>[];
    for (final id in baseline.librarySongIds) {
      if (libraryIds.contains(id)) continue;
      libraryOps.add(
        op(
          () => DeleteOperation(
            entityType: 'library',
            entityId: id,
            timestamp: timestamp,
            version: version,
          ),
        ),
      );
    }

    return FullSyncPayload(
      library: SyncDomainPayload(
        operations: libraryOps,
        deviceId: config.deviceId,
        timestamp: timestamp,
      ),
      playlists: SyncDomainPayload(
        operations: playlistOps,
        deviceId: config.deviceId,
        timestamp: timestamp,
      ),
      favorites: SyncDomainPayload(
        operations: favoriteOps,
        deviceId: config.deviceId,
        timestamp: timestamp,
      ),
      deviceId: config.deviceId,
      timestamp: timestamp,
    );
  }

  static SyncBaseline _baselineOf(
    SyncSnapshot snapshot,
    Set<String> libraryIds,
  ) {
    return SyncBaseline(
      likedSongIds: {for (final song in snapshot.likedSongs) song.id},
      playlistSongIds: {
        for (final playlist in snapshot.playlists)
          playlist.name: {for (final song in playlist.songs) song.id},
      },
      librarySongIds: libraryIds,
    );
  }
}
