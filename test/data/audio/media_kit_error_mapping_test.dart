// Traduction des erreurs libmpv → échec typé : fonction pure de l'adaptateur
// media_kit, testable sans Player ni bibliothèque native (l'import du
// fichier ne déclenche aucune initialisation FFI — seule la construction d'un
// `Player` le ferait, et aucun test ne la déclenche).
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/data/audio/media_kit_playback_engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('marqueurs de décodage/conteneur connus → playback_decode', () {
    const samples = [
      'Failed to open the stream: codec not supported',
      'unrecognized input format',
      'demuxer failed to recognize the file format',
      'decode error on frame',
    ];
    for (final sample in samples) {
      expect(
        playbackFailureFromLibmpv(sample),
        const PlaybackFailure(PlaybackFailureReason.decode),
        reason: sample,
      );
    }
  });

  test('tout autre message reste non classé (jamais inventé)', () {
    const samples = [
      'Failed to open https://example.invalid/t.mp4',
      'Terminating',
      'something completely unexpected',
    ];
    for (final sample in samples) {
      expect(
        playbackFailureFromLibmpv(sample),
        const PlaybackFailure(PlaybackFailureReason.unknown),
        reason: sample,
      );
    }
  });

  test('les codes restent stables pour la télémétrie', () {
    expect(playbackFailureFromLibmpv('codec failure').code, 'playback_decode');
    expect(playbackFailureFromLibmpv('mystery').code, 'playback_unknown');
  });

  test('la casse n\'influence pas la classification', () {
    expect(
      playbackFailureFromLibmpv('CODEC NOT SUPPORTED'),
      const PlaybackFailure(PlaybackFailureReason.decode),
    );
  });

  test('coupures réseau transitoires : mpv rattrape, pas un échec', () {
    // media_kit ne transmet du préfixe `ffmpeg` que les texts commençant par
    // `tcp:` — coupure de connexion que mpv reprend seul (cache +
    // network-timeout). Les classer en échec causait le faux « La lecture a
    // échoué » sur mobile.
    const samples = [
      'tcp: Connection reset by peer',
      'tcp: Connection timed out',
      'tcp: Broken pipe',
      'Connection refused',
      'Network is unreachable',
      'Host is unreachable',
      'Temporary failure in name resolution',
    ];
    for (final sample in samples) {
      expect(isTransientLibmpvError(sample), isTrue, reason: sample);
    }
  });

  test('les échecs réels ne sont jamais classés transitoires', () {
    const samples = [
      'Failed to open the stream: codec not supported',
      'unrecognized input format',
      'Failed to open https://example.invalid/t.mp4',
      'mystery',
      '',
    ];
    for (final sample in samples) {
      expect(isTransientLibmpvError(sample), isFalse, reason: sample);
    }
  });

  test('la casse n\'influence pas la détection transitoire', () {
    expect(isTransientLibmpvError('TCP: Connection reset by peer'), isTrue);
  });
}
