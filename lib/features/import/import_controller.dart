// Contrôleur d'import (Notifier non autoDispose — job survit à la feuille).
// Pipeline : start(url) → detect → load → match → awaitingDecision
// → decide/selectAll/selectNone → confirm(name) → finalizing → create/addSong → completed/failed.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:anymusic/domain/import/import_job.dart';
import 'package:anymusic/domain/import/import_source.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:anymusic/domain/import/track_matcher.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

/// Provider placeholder pour le loader de source (surchargé par le wiring).
final importSourceLoaderProvider = Provider<ImportSourceRegistry>((ref) {
  throw UnimplementedError('importSourceLoaderProvider must be overridden');
});

/// Provider placeholder pour le catalogue (existant, surchargé dans main.dart).
final searchRepositoryProvider = Provider<MusicCatalogRepository>((ref) {
  throw UnimplementedError('searchRepositoryProvider must be overridden');
});

/// Provider placeholder pour le dépôt playlists (existant, surchargé dans main.dart).
final playlistRepositoryProvider = Provider<PlaylistRepository>((ref) {
  throw UnimplementedError('playlistRepositoryProvider must be overridden');
});

/// Notifier du job d'import — non autoDispose (spec décision 0 : job survit fermeture).
final importControllerProvider = NotifierProvider<ImportNotifier, ImportJob?>(
  ImportNotifier.new,
);

/// Contrôleur d'import : un seul job en mémoire.
class ImportNotifier extends Notifier<ImportJob?> {
  @override
  ImportJob? build() => null;

  /// Démarre un import depuis une URL.
  /// Détecte la source, charge la playlist, matche contre le catalogue.
  Future<void> start(String url) async {
    // Un seul job : si job non-terminal en cours, no-op
    if (state != null && state!.isRunning) return;

    // Détection source
    final source = detectImportSource(url);
    if (source == null) {
      state = ImportJob(
        status: ImportJobStatus.running,
        url: url,
        source: ImportSource.youtube, // sera écrasé par failInitial
      ).failInitial(ImportFailure(ImportFailureReason.unsupportedHost));
      return;
    }

    // État running
    state = ImportJob(
      status: ImportJobStatus.running,
      url: url,
      source: source,
    );

    // Chargement via le loader approprié
    final registry = ref.read(importSourceLoaderProvider);
    final loader = registry.get(source);
    if (loader == null) {
      state = state!.failInitial(
        ImportFailure(ImportFailureReason.unsupportedHost),
      );
      return;
    }

    final loadResult = await loader.load(url);
    final importedPlaylist = loadResult.when(
      ok: (p) => p,
      err: (failure) {
        state = state!.failInitial(
          failure is ImportFailure
              ? failure
              : ImportFailure(ImportFailureReason.fetchFailed),
        );
        return null;
      },
    );
    if (importedPlaylist == null) return;

    // Matching contre le catalogue
    final catalog = ref.read(searchRepositoryProvider);
    final matches = await matchTracks(importedPlaylist.tracks, catalog);

    // Vérifier échec systémique (spec 1d)
    if (isSystemicFailure(matches)) {
      state = ImportJob(
        status: ImportJobStatus.awaitingDecision,
        url: url,
        source: source,
        matches: matches,
        sourceTotal: importedPlaylist.sourceTotal,
        isPartial: importedPlaylist.isPartial,
      ).failMatching(ImportFailure(ImportFailureReason.matchingFailed));
      return;
    }

    // awaitingDecision avec nom pré-rempli depuis le titre source
    state = ImportJob(
      status: ImportJobStatus.awaitingDecision,
      url: url,
      source: source,
      name: importedPlaylist.title,
      matches: matches,
      sourceTotal: importedPlaylist.sourceTotal,
      isPartial: importedPlaylist.isPartial,
    );
  }

  /// Décision utilisateur sur une piste pending (approve/reject).
  void decide(int index, bool approved) {
    if (state == null || state!.status != ImportJobStatus.awaitingDecision) {
      return;
    }
    state = state!.decide(index, approved);
  }

  /// Sélectionne toutes les pistes qui ont un candidat.
  void selectAll() {
    if (state == null || state!.status != ImportJobStatus.awaitingDecision) {
      return;
    }
    state = state!.selectAll();
  }

  /// Ignore toutes les pistes pending.
  void selectNone() {
    if (state == null || state!.status != ImportJobStatus.awaitingDecision) {
      return;
    }
    state = state!.selectNone();
  }

  /// Confirme l'import avec le nom donné.
  /// Crée la playlist locale + ajoute les pistes approuvées.
  Future<void> confirm(String name) async {
    if (state == null || state!.status != ImportJobStatus.awaitingDecision) {
      return;
    }
    if (name.trim().isEmpty) {
      return;
    }

    final job = state!.beginFinalizing(name.trim());
    state = job;

    final repository = ref.read(playlistRepositoryProvider);

    // Créer la playlist
    final createResult = await repository.create(job.name!);
    final playlistId = createResult.when(
      ok: (p) => p.id,
      err: (failure) {
        state = job.failFinalizing(
          ImportFailure(ImportFailureReason.finalizeFailed),
        );
        return null;
      },
    );
    if (playlistId == null) return;

    // Ajouter les pistes approuvées + sélectionnées
    final toAdd = job.matches.where((m) => m.isApproved).toList();
    for (final match in toAdd) {
      final song = match.candidates.isNotEmpty
          ? match.candidates[match.selectedIndex ?? 0].song
          : null;
      if (song == null) continue;

      final addResult = await repository.addSong(playlistId, song);
      if (addResult is Err<Playlist, Failure>) {
        // Échec partiel : on laisse la playlist telle quelle + message
        state = job.failFinalizing(
          ImportFailure(ImportFailureReason.finalizeFailed),
        );
        return;
      }
    }

    // Succès
    state = job.complete(playlistId, job.name!);
  }
}
