// Tests du moteur de scoring pur (Tâche 4, plan import 2026-11-12).
// TDD : tests écrits AVANT l'implémentation (déjà fournie, passage vert attendu).
import 'package:flutter_test/flutter_test.dart';
import 'package:anymusic/domain/import/matching.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/track_match.dart';
import 'package:anymusic/domain/models/song.dart';

void main() {
  group('normalizeTitle', () {
    test('minuscules et espaces collés', () {
      expect(normalizeTitle('  Hello   World  '), 'hello world');
    });

    test('retrait feat. et ft.', () {
      expect(normalizeTitle('Song feat. Artist'), 'song artist');
      expect(normalizeTitle('Song ft. Artist'), 'song artist');
    });

    test('retrait remaster et live', () {
      expect(normalizeTitle('Song (Remaster)'), 'song');
      expect(normalizeTitle('Song [Live]'), 'song');
    });

    test('retrait tags [n]', () {
      expect(normalizeTitle('Song [1]'), 'song');
      expect(normalizeTitle('Song [2023]'), 'song');
    });
  });

  group('normalizeArtist', () {
    test('minuscules et espaces collés', () {
      expect(normalizeArtist('  Artist   Name  '), 'artist name');
    });

    test('retrait feat. et ft.', () {
      expect(normalizeArtist('Artist feat. Other'), 'artist other');
    });
  });

  group('similarity (Levenshtein normalisé)', () {
    test('identique → 1.0', () {
      expect(similarity('hello', 'hello'), 1.0);
    });

    test('vide → 0.0', () {
      expect(similarity('', 'hello'), 0.0);
      expect(similarity('hello', ''), 0.0);
    });

    test('cas réels', () {
      // Distance 1 sur 5 → 0.8
      expect(similarity('hello', 'hella'), closeTo(0.8, 0.01));
      // Complètement différent
      expect(similarity('abc', 'xyz'), closeTo(0.0, 0.01));
    });
  });

  group('durationBonus', () {
    test('≤3000ms → +30', () {
      expect(durationBonus(10000, 12000), 30);
      expect(durationBonus(10000, 13000), 30);
    });

    test('≤5000ms → +22', () {
      expect(durationBonus(10000, 14000), 22);
      expect(durationBonus(10000, 15000), 22);
    });

    test('≤8000ms → +12', () {
      expect(durationBonus(10000, 17000), 12);
      expect(durationBonus(10000, 18000), 12);
    });

    test('≤12000ms → +2', () {
      expect(durationBonus(10000, 21000), 2);
      expect(durationBonus(10000, 22000), 2);
    });

    test('≤15000ms → -20', () {
      expect(durationBonus(10000, 24000), -20);
      expect(durationBonus(10000, 25000), -20);
    });

    test('>15000ms → -100 (disqualification)', () {
      expect(durationBonus(10000, 26000), -100);
      expect(durationBonus(10000, 50000), -100);
    });

    test('durée absente → 0 (jamais disqualification muette)', () {
      expect(durationBonus(null, 10000), 0);
      expect(durationBonus(10000, null), 0);
      expect(durationBonus(null, null), 0);
    });
  });

  group('scoreCandidate', () {
    const catalogSong = Song(
      id: 'catalog-1',
      title: 'Skyfall',
      artists: ['Adele'],
      durationSeconds: 213,
    );

    test(
      'titre identique + artiste identique + durée proche → score élevé',
      () {
        final imported = ImportedTrack(
          title: 'Skyfall',
          artists: ['Adele'],
          durationMs: 213000,
        );
        final score = scoreCandidate(imported, catalogSong);
        expect(score, greaterThanOrEqualTo(75)); // ≥ seuil approbation
      },
    );

    test('titre faux + artiste juste → sous seuil (lowConfidence)', () {
      final imported = ImportedTrack(
        title: 'Completely Different Title',
        artists: ['Adele'],
        durationMs: 213000,
      );
      final score = scoreCandidate(imported, catalogSong);
      expect(score, lessThan(75));
    });

    test('artiste faux + titre juste → peut être au-dessus du seuil si titre parfait', () {
      final imported = ImportedTrack(
        title: 'Skyfall',
        artists: ['Unknown Artist'],
        durationMs: 213000,
      );
      final score = scoreCandidate(imported, catalogSong);
      // Titre identique (45) + durée proche (30) = 75, même avec artiste différent
      // Le score peut atteindre le seuil si le titre est parfait
      expect(score, greaterThanOrEqualTo(75));
    });

    test('durée très différente → disqualification (-100)', () {
      final imported = ImportedTrack(
        title: 'Skyfall',
        artists: ['Adele'],
        durationMs: 500000, // 8 min vs 3:33
      );
      final score = scoreCandidate(imported, catalogSong);
      // titre 45 + artiste 30 - 100 = -25 → clampé à 0
      expect(score, 0);
    });

    test('durée absente → bonus 0', () {
      final imported = ImportedTrack(
        title: 'Skyfall',
        artists: ['Adele'],
        durationMs: null,
      );
      final score = scoreCandidate(imported, catalogSong);
      // titre 45 + artiste 30 + 0 = 75
      expect(score, 75);
    });
  });

  group('matchAgainstCandidates', () {
    const catalogSong = Song(
      id: 'catalog-1',
      title: 'Skyfall',
      artists: ['Adele'],
      durationSeconds: 213,
    );

    test('candidat unique au-dessus du seuil → approved', () {
      final imported = ImportedTrack(
        title: 'Skyfall',
        artists: ['Adele'],
        durationMs: 213000,
      );
      final match = matchAgainstCandidates(imported, [catalogSong]);
      expect(match.isApproved, isTrue);
      expect(match.candidates.length, 1);
      expect(match.selectedIndex, 0);
    });

    test('aucun candidat → pending(noCatalogCandidates)', () {
      final imported = ImportedTrack(
        title: 'Unknown Song',
        artists: ['Unknown Artist'],
        durationMs: 200000,
      );
      final match = matchAgainstCandidates(imported, []);
      expect(match.isPending, isTrue);
      expect(match.reason, MatchReason.noCatalogCandidates);
      expect(match.candidates, isEmpty);
    });

    test('candidats sous seuil mais score > 0 → pending(lowConfidence)', () {
      // Titre partiellement similaire, artiste différent, durée proche
      // Skyfall vs Skyfal (distance 1) → similarité ~0.83 → 37 pts
      // Different Artist vs Adele → similarité faible mais > 0
      // Durée proche → +30
      // Total > 0 mais < 75
      final imported = ImportedTrack(
        title: 'Skyfal',
        artists: ['Different Artist'],
        durationMs: 213000,
      );
      final match = matchAgainstCandidates(imported, [catalogSong]);
      expect(match.isPending, isTrue);
      expect(match.reason, MatchReason.lowConfidence);
      expect(match.candidates, isNotEmpty);
    });

    test('candidats tous score <= 0 → pending(noCatalogCandidates)', () {
      final imported = ImportedTrack(
        title: 'Completely Different',
        artists: ['Unknown'],
        durationMs: 200000,
      );
      final match = matchAgainstCandidates(imported, [catalogSong]);
      expect(match.isPending, isTrue);
      expect(match.reason, MatchReason.noCatalogCandidates);
      expect(match.candidates, isEmpty);
    });
  });
}
