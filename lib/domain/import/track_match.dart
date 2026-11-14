// Résultat du matching d'une piste importée contre le catalogue.
// report §5.12 + spec décision 3 : approved (score ≥ 75) ou pending + raison.
library;

import 'imported_track.dart';
import '../models/song.dart';

/// Statut du matching pour une piste.
enum MatchStatus { approved, pending }

/// Raison du pending (toujours explicite, jamais muet).
enum MatchReason {
  /// Score sous le seuil 75 (titre faux + artiste juste, etc.)
  lowConfidence,

  /// Plusieurs candidats au-dessus du seuil (ambiguïté)
  ambiguous,

  /// Écart durée trop grand (bonus durée négatif)
  durationMismatch,

  /// Catalogue : page de résultats vide
  noCatalogCandidates,

  /// Catalogue : erreur réseau/timeout (Err côté repo)
  catalogLookupFailed,
}

/// Candidat du catalogue avec son score.
class MatchCandidate {
  const MatchCandidate({required this.song, required this.score});

  final Song song;
  final int score;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MatchCandidate &&
          runtimeType == other.runtimeType &&
          song == other.song &&
          score == other.score;

  @override
  int get hashCode => song.hashCode ^ score.hashCode;

  @override
  String toString() => 'MatchCandidate(song: ${song.title}, score: $score)';
}

/// Résultat complet du matching pour une piste importée.
class TrackMatch {
  const TrackMatch({
    required this.track,
    required this.status,
    this.reason,
    this.candidates = const [],
    this.selectedIndex,
  });

  final ImportedTrack track;
  final MatchStatus status;
  final MatchReason? reason;
  final List<MatchCandidate> candidates;
  final int?
  selectedIndex; // index dans `candidates` si utilisateur sélectionne

  /// `true` si la piste a au moins un candidat (affichable en revue).
  bool get hasCandidate => candidates.isNotEmpty;

  /// `true` si approuvée automatiquement (score ≥ 75).
  bool get isApproved => status == MatchStatus.approved;

  /// `true` si en attente de décision utilisateur.
  bool get isPending => status == MatchStatus.pending;

  TrackMatch copyWith({
    MatchStatus? status,
    MatchReason? reason,
    List<MatchCandidate>? candidates,
    int? selectedIndex,
  }) {
    return TrackMatch(
      track: track,
      status: status ?? this.status,
      reason: reason ?? this.reason,
      candidates: candidates ?? this.candidates,
      selectedIndex: selectedIndex ?? this.selectedIndex,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrackMatch &&
          runtimeType == other.runtimeType &&
          track == other.track &&
          status == other.status &&
          reason == other.reason &&
          candidates.length == other.candidates.length &&
          candidates.asMap().entries.every(
            (e) => e.value == other.candidates[e.key],
          ) &&
          selectedIndex == other.selectedIndex;

  @override
  int get hashCode =>
      track.hashCode ^
      status.hashCode ^
      reason.hashCode ^
      candidates.fold(0, (p, e) => p ^ e.hashCode) ^
      selectedIndex.hashCode;

  @override
  String toString() =>
      'TrackMatch(track: ${track.title}, status: $status, reason: $reason, '
      'candidates: ${candidates.length})';
}
