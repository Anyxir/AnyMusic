// Machine à états du job d'import (spec décision 0 : pas d'annulation v1).
// Valeur immuable, transitions par méthodes pures.
// Une seule transition légale par état — transition illégale → StateError.
library;

import 'import_source.dart';
import 'track_match.dart';
import '../../core/errors/failures.dart';

/// État du job d'import.
enum ImportJobStatus {
  running,
  awaitingDecision,
  finalizing,
  completed,
  failed,
}

/// Job d'import complet — valeur immuable.
class ImportJob {
  const ImportJob({
    required this.status,
    required this.url,
    required this.source,
    this.name,
    this.matches = const [],
    this.failure,
    this.playlistId,
    this.playlistTitle,
    this.sourceTotal = 0,
    this.isPartial = false,
  });

  final ImportJobStatus status;
  final String url;
  final ImportSource source;
  final String? name; // nom saisi par l'utilisateur (étape confirmation)
  final List<TrackMatch> matches;
  final ImportFailure? failure;
  final String? playlistId; // ID de la playlist créée (completed)
  final String? playlistTitle; // titre final de la playlist (completed)
  final int
  sourceTotal; // total annoncé par la source (pour troncature visible)
  final bool isPartial; // troncature visible (sourceTotal > matches.length)

  /// `true` si le job est dans un état terminal.
  bool get isTerminal =>
      status == ImportJobStatus.completed || status == ImportJobStatus.failed;

  /// `true` si le job est en cours (running, awaitingDecision, finalizing).
  bool get isRunning => !isTerminal;

  /// Nombre de pistes approuvées (auto + sélectionnées).
  int get approvedCount => matches.where((m) => m.isApproved).length;

  /// Nombre de pistes en attente de décision.
  int get pendingCount => matches.where((m) => m.isPending).length;

  /// Nombre total de pistes récupérées.
  int get totalCount => matches.length;

  // --- Transitions ---

  /// Démarre le matching (running → awaitingDecision).
  /// `matches` = résultats du matching (approved + pending).
  ImportJob awaitDecisions(
    List<TrackMatch> matches, {
    required int sourceTotal,
    required bool isPartial,
  }) {
    _assertStatus(ImportJobStatus.running);
    return copyWith(
      status: ImportJobStatus.awaitingDecision,
      matches: matches,
      sourceTotal: sourceTotal,
      isPartial: isPartial,
    );
  }

  /// Échec du matching systémique (running/awaitingDecision → failed).
  ImportJob failMatching(ImportFailure failure) {
    _assertStatusAny([
      ImportJobStatus.running,
      ImportJobStatus.awaitingDecision,
    ]);
    return copyWith(status: ImportJobStatus.failed, failure: failure);
  }

  /// Décision utilisateur sur une piste pending (approve/reject).
  ImportJob decide(int index, bool approved) {
    _assertStatus(ImportJobStatus.awaitingDecision);
    if (index < 0 || index >= matches.length) {
      throw StateError('Index de piste invalide: $index');
    }
    final match = matches[index];
    if (!match.isPending) {
      throw StateError('Seules les pistes pending peuvent être décidées');
    }
    if (!match.hasCandidate && approved) {
      throw StateError('Impossible d\'approuver une piste sans candidat');
    }

    final newMatches = List<TrackMatch>.from(matches);
    newMatches[index] = match.copyWith(
      status: approved ? MatchStatus.approved : MatchStatus.pending,
      selectedIndex: approved ? 0 : null,
    );
    return copyWith(matches: newMatches);
  }

  /// Sélectionne toutes les pistes qui ont un candidat.
  ImportJob selectAll() {
    _assertStatus(ImportJobStatus.awaitingDecision);
    final newMatches = matches.map((m) {
      if (m.isPending && m.hasCandidate) {
        return m.copyWith(status: MatchStatus.approved, selectedIndex: 0);
      }
      return m;
    }).toList();
    return copyWith(matches: newMatches);
  }

  /// Ignore toutes les pistes pending.
  ImportJob selectNone() {
    _assertStatus(ImportJobStatus.awaitingDecision);
    final newMatches = matches.map((m) {
      if (m.isPending) {
        return m.copyWith(status: MatchStatus.pending, selectedIndex: null);
      }
      return m;
    }).toList();
    return copyWith(matches: newMatches);
  }

  /// Débute la finalisation (awaitingDecision → finalizing).
  ImportJob beginFinalizing(String name) {
    _assertStatus(ImportJobStatus.awaitingDecision);
    if (name.trim().isEmpty) {
      throw StateError('Nom de playlist requis');
    }
    if (approvedCount == 0) {
      throw StateError('Aucune piste approuvée à importer');
    }
    return copyWith(status: ImportJobStatus.finalizing, name: name.trim());
  }

  /// Finalisation réussie (finalizing → completed).
  ImportJob complete(String playlistId, String playlistTitle) {
    _assertStatus(ImportJobStatus.finalizing);
    return copyWith(
      status: ImportJobStatus.completed,
      playlistId: playlistId,
      playlistTitle: playlistTitle,
    );
  }

  /// Échec de finalisation (finalizing → failed).
  ImportJob failFinalizing(ImportFailure failure) {
    _assertStatus(ImportJobStatus.finalizing);
    return copyWith(status: ImportJobStatus.failed, failure: failure);
  }

  /// Échec initial (fetch/no_tracks) (running → failed).
  ImportJob failInitial(ImportFailure failure) {
    _assertStatus(ImportJobStatus.running);
    return copyWith(status: ImportJobStatus.failed, failure: failure);
  }

  ImportJob copyWith({
    ImportJobStatus? status,
    String? url,
    ImportSource? source,
    String? name,
    List<TrackMatch>? matches,
    ImportFailure? failure,
    String? playlistId,
    String? playlistTitle,
    int? sourceTotal,
    bool? isPartial,
  }) {
    return ImportJob(
      status: status ?? this.status,
      url: url ?? this.url,
      source: source ?? this.source,
      name: name ?? this.name,
      matches: matches ?? this.matches,
      failure: failure ?? this.failure,
      playlistId: playlistId ?? this.playlistId,
      playlistTitle: playlistTitle ?? this.playlistTitle,
      sourceTotal: sourceTotal ?? this.sourceTotal,
      isPartial: isPartial ?? this.isPartial,
    );
  }

  void _assertStatus(ImportJobStatus expected) {
    if (status != expected) {
      throw StateError('Transition illégale: $status -> $expected');
    }
  }

  void _assertStatusAny(List<ImportJobStatus> expected) {
    if (!expected.contains(status)) {
      throw StateError('Transition illégale: $status -> $expected');
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ImportJob &&
          runtimeType == other.runtimeType &&
          status == other.status &&
          url == other.url &&
          source == other.source &&
          name == other.name &&
          matches.length == other.matches.length &&
          matches.asMap().entries.every(
            (e) => e.value == other.matches[e.key],
          ) &&
          failure == other.failure &&
          playlistId == other.playlistId &&
          playlistTitle == other.playlistTitle &&
          sourceTotal == other.sourceTotal &&
          isPartial == other.isPartial;

  @override
  int get hashCode =>
      status.hashCode ^
      url.hashCode ^
      source.hashCode ^
      name.hashCode ^
      matches.fold(0, (p, e) => p ^ e.hashCode) ^
      failure.hashCode ^
      playlistId.hashCode ^
      playlistTitle.hashCode ^
      sourceTotal.hashCode ^
      isPartial.hashCode;

  @override
  String toString() =>
      'ImportJob(status: $status, source: $source, matches: ${matches.length}, '
      'approved: $approvedCount, playlistId: $playlistId)';
}
