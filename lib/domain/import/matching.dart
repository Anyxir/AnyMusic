// Moteur de scoring pur pour le matching titre/artiste/durée.
// Constantes du rapport F-03/E-08, seuil 75 (spec décision 3).
// Fonctions pures, testables sans aucune dépendance externe.
library;

import 'imported_track.dart';
import '../models/song.dart';
import 'track_match.dart';

/// Seuil minimal d'approbation auto (score 0..100).
const int kMatchThreshold = 75;

/// Concurrence des recherches catalogue (lots de 4).
const int kMatchConcurrency = 4;

/// Candidats max examinés par piste (pagination catalogue bornée).
const int kMaxCandidates = 10;

/// Timeout par recherche catalogue (doit couvrir timeout client ListenFree 5s × 4 bases + backoff).
const Duration kCatalogSearchTimeout = Duration(seconds: 20);

/// Nettoyage titre/artiste : minuscules, espaces collés, retrait tags CB.
/// Tags retirés : feat., ft., remaster, live, [n] (ex: [1], [2023]).
/// Parenthèses et crochets aussi nettoyés.
String normalizeTitle(String s) {
  var t = s.toLowerCase().trim();
  t = t.replaceAll(RegExp(r'\s+'), ' ');
  // feat., ft.
  t = t.replaceAll(RegExp(r'feat\.', caseSensitive: false), '');
  t = t.replaceAll(RegExp(r'ft\.', caseSensitive: false), '');
  // remaster, live (dans parenthèses ou crochets)
  t = t.replaceAll(RegExp(r'[\(\[](remaster|live)[\)\]]'), '');
  t = t.replaceAll(RegExp(r'\bremaster\b'), '');
  t = t.replaceAll(RegExp(r'\blive\b'), '');
  // [n] tags (chiffres seulement)
  t = t.replaceAll(RegExp(r'\[\d+\]'), '');
  // Parenthèses/crochets vides résiduelles
  t = t.replaceAll(RegExp(r'[\(\[]\s*[\)\]]'), '');
  // Nettoyer espaces multiples
  t = t.replaceAll(RegExp(r'\s+'), ' ');
  return t.trim();
}

String normalizeArtist(String s) {
  var a = s.toLowerCase().trim();
  a = a.replaceAll(RegExp(r'\s+'), ' ');
  a = a.replaceAll(RegExp(r'feat\.', caseSensitive: false), '');
  a = a.replaceAll(RegExp(r'ft\.', caseSensitive: false), '');
  a = a.replaceAll(RegExp(r'\bremaster\b'), '');
  a = a.replaceAll(RegExp(r'\blive\b'), '');
  a = a.replaceAll(RegExp(r'\[\d+\]'), '');
  a = a.replaceAll(RegExp(r'\s+'), ' ');
  return a.trim();
}

/// Similarité Levenshtein normalisée 0..1 (identique → 1.0, vide → 0.0).
/// Implémentation maison (pas de dépendance), O(n*m) borné par longueur
/// titres/artistes < 200 chars → négligeable.
double similarity(String a, String b) {
  if (a == b) return 1.0;
  if (a.isEmpty || b.isEmpty) return 0.0;

  final lenA = a.length;
  final lenB = b.length;
  final matrix = List.generate(lenA + 1, (_) => List.filled(lenB + 1, 0));

  for (var i = 0; i <= lenA; i++) {
    matrix[i][0] = i;
  }
  for (var j = 0; j <= lenB; j++) {
    matrix[0][j] = j;
  }

  for (var i = 1; i <= lenA; i++) {
    for (var j = 1; j <= lenB; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      matrix[i][j] = [
        matrix[i - 1][j] + 1, // deletion
        matrix[i][j - 1] + 1, // insertion
        matrix[i - 1][j - 1] + cost, // substitution
      ].reduce((x, y) => x < y ? x : y);
    }
  }

  final distance = matrix[lenA][lenB];
  final maxLen = lenA > lenB ? lenA : lenB;
  return 1.0 - distance / maxLen;
}

/// Bonus durée selon écart absolu (ms) — bornes exactes du rapport.
/// ≤3000→+30, ≤5000→+22, ≤8000→+12, ≤12000→+2, ≤15000→−20, >15000→−100.
/// Durée absente → bonus 0 (jamais de disqualification muette).
int durationBonus(int? importedMs, int? catalogMs) {
  if (importedMs == null || catalogMs == null) return 0;
  final delta = (importedMs - catalogMs).abs();
  if (delta <= 3000) return 30;
  if (delta <= 5000) return 22;
  if (delta <= 8000) return 12;
  if (delta <= 12000) return 2;
  if (delta <= 15000) return -20;
  return -100;
}

/// Score candidat 0..100 : titre (0..45) + artiste (0..30) + bonus durée.
/// Titre : similarité × 45. Artiste : inclusion multi-artistes (max sur paires).
/// Seuil approbation : score ≥ 75.
int scoreCandidate(ImportedTrack imported, Song catalog) {
  final normTitleImported = normalizeTitle(imported.title);
  final normTitleCatalog = normalizeTitle(catalog.title);
  final titleSim = similarity(normTitleImported, normTitleCatalog);
  final titleScore = (titleSim * 45).round();

  // Artistes : inclusion — max similarité sur toutes les paires.
  int artistScore = 0;
  for (final impArtist in imported.artists) {
    final normImp = normalizeArtist(impArtist);
    for (final catArtist in catalog.artists) {
      final normCat = normalizeArtist(catArtist);
      final sim = similarity(normImp, normCat);
      final score = (sim * 30).round();
      if (score > artistScore) artistScore = score;
    }
  }

  final durBonus = durationBonus(
    imported.durationMs,
    catalog.durationSeconds != null ? catalog.durationSeconds! * 1000 : null,
  );
  final total = titleScore + artistScore + durBonus;
  return total.clamp(0, 100);
}

/// Matche une piste importée contre une liste de candidats du catalogue.
/// Retourne TrackMatch avec candidats triés par score décroissant.
TrackMatch matchAgainstCandidates(ImportedTrack track, List<Song> candidates) {
  final matches =
      candidates
          .map((s) => MatchCandidate(song: s, score: scoreCandidate(track, s)))
          .where((c) => c.score > 0)
          .toList()
        ..sort((a, b) => b.score.compareTo(a.score));

  final limited = matches.take(kMaxCandidates).toList();

  if (limited.isEmpty) {
    return TrackMatch(
      track: track,
      status: MatchStatus.pending,
      reason: MatchReason.noCatalogCandidates,
      candidates: [],
    );
  }

  final best = limited.first;
  if (best.score >= kMatchThreshold) {
    // Vérifier ambiguïté : un autre candidat très proche (score ≥ seuil - 5) ?
    bool ambiguous = false;
    for (var i = 1; i < limited.length; i++) {
      if (limited[i].score >= kMatchThreshold - 5) {
        ambiguous = true;
        break;
      }
    }
    if (ambiguous) {
      return TrackMatch(
        track: track,
        status: MatchStatus.pending,
        reason: MatchReason.ambiguous,
        candidates: limited,
      );
    }
    return TrackMatch(
      track: track,
      status: MatchStatus.approved,
      candidates: limited,
      selectedIndex: 0,
    );
  }

  // Sous seuil : raison selon la cause principale
  MatchReason reason;
  if (best.score < kMatchThreshold) {
    // Heuristique : si artiste match bien mais titre faux → lowConfidence
    // Si durée cause disqualification → durationMismatch
    final durBonus = durationBonus(
      track.durationMs,
      best.song.durationSeconds != null
          ? best.song.durationSeconds! * 1000
          : null,
    );
    if (durBonus <= -100) {
      reason = MatchReason.durationMismatch;
    } else {
      reason = MatchReason.lowConfidence;
    }
  } else {
    reason = MatchReason.lowConfidence;
  }

  return TrackMatch(
    track: track,
    status: MatchStatus.pending,
    reason: reason,
    candidates: limited,
  );
}
