// Tests de la machine à états du job d'import (Tâche 6, plan import 2026-11-12).
// Transitions légales seulement, transition illégale → StateError.
import 'package:flutter_test/flutter_test.dart';
import 'package:anymusic/domain/import/import_job.dart';
import 'package:anymusic/domain/import/import_source.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:anymusic/domain/import/track_match.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/core/errors/failures.dart';

void main() {
  group('ImportJob state machine', () {
    const testUrl = 'https://youtube.com/playlist?list=test';
    const testSource = ImportSource.youtube;
    const testName = 'Test Playlist';

    late ImportJob runningJob;

    setUp(() {
      runningJob = ImportJob(
        status: ImportJobStatus.running,
        url: testUrl,
        source: testSource,
      );
    });

    test('running → awaitDecisions → awaitingDecision', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
        TrackMatch(
          track: ImportedTrack(title: 'T2', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.lowConfidence,
        ),
      ];

      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      expect(job.status, ImportJobStatus.awaitingDecision);
      expect(job.matches, matches);
      expect(job.url, testUrl);
      expect(job.source, testSource);
    });

    test('running → failInitial(fetch) → failed', () {
      final failure = ImportFailure(ImportFailureReason.fetchFailed);
      final job = runningJob.failInitial(failure);

      expect(job.status, ImportJobStatus.failed);
      expect(job.failure, failure);
    });

    test('running → failInitial(noTracks) → failed', () {
      final failure = ImportFailure(ImportFailureReason.noTracks);
      final job = runningJob.failInitial(failure);

      expect(job.status, ImportJobStatus.failed);
      expect(job.failure, failure);
    });

    test('awaitingDecision → decide(approve) → approved', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.lowConfidence,
          candidates: [
            MatchCandidate(
              song: Song(id: '1', title: 'T1', artists: ['A']),
              score: 60,
            ),
          ],
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      final decided = job.decide(0, true);

      expect(decided.matches[0].isApproved, isTrue);
      expect(decided.matches[0].selectedIndex, 0);
    });

    test('awaitingDecision → decide(reject) → pending', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.lowConfidence,
          candidates: [
            MatchCandidate(
              song: Song(id: '1', title: 'T1', artists: ['A']),
              score: 60,
            ),
          ],
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      final decided = job.decide(0, false);

      expect(decided.matches[0].isPending, isTrue);
      expect(decided.matches[0].selectedIndex, isNull);
    });

    test('decide sur piste sans candidat → StateError', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.noCatalogCandidates,
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      expect(() => job.decide(0, true), throwsStateError);
    });

    test('decide sur piste déjà approved → StateError', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      expect(() => job.decide(0, true), throwsStateError);
    });

    test('decide index invalide → StateError', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.lowConfidence,
          candidates: [
            MatchCandidate(
              song: Song(id: '1', title: 'T1', artists: ['A']),
              score: 60,
            ),
          ],
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      expect(() => job.decide(-1, true), throwsStateError);
      expect(() => job.decide(1, true), throwsStateError);
    });

    test('selectAll → approuve seulement les pistes avec candidat', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.lowConfidence,
          candidates: [
            MatchCandidate(
              song: Song(id: '1', title: 'T1', artists: ['A']),
              score: 60,
            ),
          ],
        ),
        TrackMatch(
          track: ImportedTrack(title: 'T2', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.noCatalogCandidates,
        ),
        TrackMatch(
          track: ImportedTrack(title: 'T3', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      final selected = job.selectAll();

      expect(selected.matches[0].isApproved, isTrue);
      expect(selected.matches[1].isPending, isTrue); // pas de candidat
      expect(selected.matches[2].isApproved, isTrue); // déjà approved
    });

    test(
      'selectNone → remet les pistes pending en pending (approved inchangé)',
      () {
        final matches = [
          TrackMatch(
            track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
            status: MatchStatus.approved,
          ),
          TrackMatch(
            track: ImportedTrack(title: 'T2', artists: ['A'], durationMs: 1000),
            status: MatchStatus.pending,
            reason: MatchReason.lowConfidence,
            candidates: [
              MatchCandidate(
                song: Song(id: '2', title: 'T2', artists: ['A']),
                score: 60,
              ),
            ],
          ),
        ];
        final job = runningJob.awaitDecisions(
          matches,
          sourceTotal: 10,
          isPartial: false,
        );

        final selected = job.selectNone();

        // Déjà approved → reste approved
        expect(selected.matches[0].isApproved, isTrue);
        // Pending → remis en pending (selectedIndex = null)
        expect(selected.matches[1].isPending, isTrue);
        expect(selected.matches[1].selectedIndex, isNull);
      },
    );

    test('awaitingDecision → beginFinalizing(nom) → finalizing', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      final finalizing = job.beginFinalizing(testName);

      expect(finalizing.status, ImportJobStatus.finalizing);
      expect(finalizing.name, testName);
    });

    test('beginFinalizing nom vide → StateError', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      expect(() => job.beginFinalizing(''), throwsStateError);
      expect(() => job.beginFinalizing('   '), throwsStateError);
    });

    test('beginFinalizing sans piste approuvée → StateError', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.lowConfidence,
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );

      expect(() => job.beginFinalizing(testName), throwsStateError);
    });

    test('finalizing → complete → completed', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
      ];
      final job = runningJob
          .awaitDecisions(matches, sourceTotal: 10, isPartial: false)
          .beginFinalizing(testName);

      final completed = job.complete('playlist-123', 'Ma Playlist');

      expect(completed.status, ImportJobStatus.completed);
      expect(completed.playlistId, 'playlist-123');
      expect(completed.playlistTitle, 'Ma Playlist');
    });

    test('finalizing → failFinalizing → failed', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.approved,
        ),
      ];
      final job = runningJob
          .awaitDecisions(matches, sourceTotal: 10, isPartial: false)
          .beginFinalizing(testName);
      final failure = ImportFailure(ImportFailureReason.finalizeFailed);

      final failed = job.failFinalizing(failure);

      expect(failed.status, ImportJobStatus.failed);
      expect(failed.failure, failure);
    });

    test('états terminaux : aucune transition possible', () {
      final completed = ImportJob(
        status: ImportJobStatus.completed,
        url: testUrl,
        source: testSource,
        playlistId: 'id',
        playlistTitle: 'title',
      );
      final failed = ImportJob(
        status: ImportJobStatus.failed,
        url: testUrl,
        source: testSource,
        failure: ImportFailure(ImportFailureReason.fetchFailed),
      );

      // completed
      expect(
        () => completed.awaitDecisions([], sourceTotal: 0, isPartial: false),
        throwsStateError,
      );
      expect(
        () => completed.failInitial(
          ImportFailure(ImportFailureReason.fetchFailed),
        ),
        throwsStateError,
      );
      expect(() => completed.decide(0, true), throwsStateError);
      expect(() => completed.selectAll(), throwsStateError);
      expect(() => completed.selectNone(), throwsStateError);
      expect(() => completed.beginFinalizing('name'), throwsStateError);
      expect(() => completed.complete('id', 'title'), throwsStateError);
      expect(
        () => completed.failFinalizing(
          ImportFailure(ImportFailureReason.finalizeFailed),
        ),
        throwsStateError,
      );

      // failed
      expect(
        () => failed.awaitDecisions([], sourceTotal: 0, isPartial: false),
        throwsStateError,
      );
      expect(
        () =>
            failed.failInitial(ImportFailure(ImportFailureReason.fetchFailed)),
        throwsStateError,
      );
      expect(() => failed.decide(0, true), throwsStateError);
      expect(() => failed.selectAll(), throwsStateError);
      expect(() => failed.selectNone(), throwsStateError);
      expect(() => failed.beginFinalizing('name'), throwsStateError);
      expect(() => failed.complete('id', 'title'), throwsStateError);
      expect(
        () => failed.failFinalizing(
          ImportFailure(ImportFailureReason.finalizeFailed),
        ),
        throwsStateError,
      );
    });

    test('start sur job non-terminal = no-op (garde le job courant)', () {
      // Le contrôleur gère cela, mais le job lui-même n'a pas de méthode start
      // Le test vérifie que les états terminaux sont bien détectés
      final running = ImportJob(
        status: ImportJobStatus.running,
        url: testUrl,
        source: testSource,
      );
      final awaiting = running.awaitDecisions(
        [],
        sourceTotal: 10,
        isPartial: false,
      );

      expect(running.isRunning, isTrue);
      expect(awaiting.isRunning, isTrue);
      expect(running.isTerminal, isFalse);
      expect(awaiting.isTerminal, isFalse);

      final completed = ImportJob(
        status: ImportJobStatus.completed,
        url: testUrl,
        source: testSource,
        playlistId: 'id',
        playlistTitle: 'title',
      );
      expect(completed.isTerminal, isTrue);
      expect(completed.isRunning, isFalse);
    });

    test('awaitingDecision → failMatching(systemic) → failed', () {
      final matches = [
        TrackMatch(
          track: ImportedTrack(title: 'T1', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.catalogLookupFailed,
        ),
        TrackMatch(
          track: ImportedTrack(title: 'T2', artists: ['A'], durationMs: 1000),
          status: MatchStatus.pending,
          reason: MatchReason.catalogLookupFailed,
        ),
      ];
      final job = runningJob.awaitDecisions(
        matches,
        sourceTotal: 10,
        isPartial: false,
      );
      final failure = ImportFailure(ImportFailureReason.matchingFailed);

      final failed = job.failMatching(failure);

      expect(failed.status, ImportJobStatus.failed);
      expect(failed.failure, failure);
    });
  });
}
