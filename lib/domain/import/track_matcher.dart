// Orchestration du matching : reçoit MusicCatalogRepository, lance les
// recherches (concurrence 4, timeout 2500ms), examine ≤ kMaxCandidates.
// Erreurs catalogue → pending(catalogLookupFailed). Page vide →
// pending(noCatalogCandidates). Score ≥ 75 → approved.
// isSystemicFailure : vrai seulement si 0 approbation + cause dominante
// catalogLookupFailed (spec 1d).
library;

import 'dart:async';
import 'dart:collection';

import 'imported_track.dart';
import 'matching.dart';
import 'track_match.dart';
import '../../core/errors/result.dart';
import '../repositories/music_catalog_repository.dart';

/// Matche une liste de pistes importées contre le catalogue.
/// Concurrence kMatchConcurrency (4), timeout kCatalogSearchTimeout par recherche.
Future<List<TrackMatch>> matchTracks(
  List<ImportedTrack> tracks,
  MusicCatalogRepository catalog, {
  int concurrency = kMatchConcurrency,
}) async {
  final results = <TrackMatch>[];
  final semaphore = _Semaphore(concurrency);

  // Lancer toutes les recherches en parallèle avec limitation de concurrence
  // Utiliser une liste pour démarrer tous les futures immédiatement
  final futures = tracks.map((track) async {
    await semaphore.acquire();
    try {
      return await _matchSingleTrack(track, catalog);
    } finally {
      semaphore.release();
    }
  }).toList();

  // Attendre toutes les réponses en parallèle
  final completed = await Future.wait(futures);
  results.addAll(completed);

  return results;
}

/// Matche une seule piste.
Future<TrackMatch> _matchSingleTrack(
  ImportedTrack track,
  MusicCatalogRepository catalog,
) async {
  final query = '${track.title} ${track.artists.join(' ')}';

  // Recherche catalogue avec timeout
  // Un délai dépassé ou une erreur sur UN titre ne fait jamais échouer
  // tout l'import : ce titre seul passe en « erreur catalogue ».
  final Result<dynamic, dynamic> result;
  try {
    result = await catalog
        .search(query, page: 0)
        .timeout(kCatalogSearchTimeout);
  } on Object {
    return TrackMatch(
      track: track,
      status: MatchStatus.pending,
      reason: MatchReason.catalogLookupFailed,
      candidates: [],
    );
  }

  // Gérer le résultat
  return result.when(
    ok: (page) {
      if (page.songs.isEmpty) {
        return TrackMatch(
          track: track,
          status: MatchStatus.pending,
          reason: MatchReason.noCatalogCandidates,
          candidates: [],
        );
      }
      return matchAgainstCandidates(track, page.songs);
    },
    err: (failure) {
      // Toute erreur catalogue (réseau, timeout, HTTP) → catalogLookupFailed
      return TrackMatch(
        track: track,
        status: MatchStatus.pending,
        reason: MatchReason.catalogLookupFailed,
        candidates: [],
      );
    },
  );
}

/// Vérifie si l'échec est systémique (spec 1d) :
/// vrai seulement si 0 approbation ET cause dominante = catalogLookupFailed.
/// 0 approbation + lowConfidence → faux (la revue a du sens).
bool isSystemicFailure(List<TrackMatch> matches) {
  if (matches.isEmpty) return false;

  final approvedCount = matches.where((m) => m.isApproved).length;
  if (approvedCount > 0) return false;

  // Compter les raisons des pending
  final reasonCounts = <MatchReason, int>{};
  for (final m in matches) {
    if (m.isPending && m.reason != null) {
      reasonCounts[m.reason!] = (reasonCounts[m.reason!] ?? 0) + 1;
    }
  }

  if (reasonCounts.isEmpty) return false;

  // Cause dominante
  final dominant = reasonCounts.entries.reduce(
    (a, b) => a.value > b.value ? a : b,
  );

  return dominant.key == MatchReason.catalogLookupFailed;
}

/// Sémaphore simple pour limiter la concurrence.
class _Semaphore {
  _Semaphore(int permits) : _available = permits;

  int _available;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  Future<void> acquire() async {
    if (_available > 0) {
      _available--;
      return;
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    return completer.future;
  }

  void release() {
    if (_waiters.isNotEmpty) {
      final completer = _waiters.removeFirst();
      completer.complete();
    } else {
      _available++;
    }
  }
}
