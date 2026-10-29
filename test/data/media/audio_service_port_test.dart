// TDD du port Android audio_service (spec D3, plan T7) : le port implémente
// le contrat pur `MediaSessionPort` et traduit dans les DEUX sens —
// VERS le handler (`setTrack`/`setPlaybackState`/`clearTrack` → les canaux de
// publication du handler) et DEPUIS le handler (`commands` = les callbacks
// système republiés, déjà consommés par le pont du widget tree).
//
// Un faux `AudioHandlerTarget` (interface étroite du port) suffit : aucun
// plugin, aucune plateforme, aucune session audio réelle.
import 'dart:async';

import 'package:anymusic/data/media/audio_service_port.dart';
import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late _FakeHandler handler;
  late AudioServicePort port;

  setUp(() {
    handler = _FakeHandler();
    port = AudioServicePort(handler);
  });

  tearDown(() => handler.close());

  test('setTrack traduit la piste vers le handler (telles quelles)', () async {
    await port.setTrack(
      title: 'Skyfall',
      artist: 'Adele',
      album: '25',
      artworkUrl: 'https://img.example/skyfall.jpg',
      duration: const Duration(seconds: 286),
    );

    expect(handler.trackCalls, 1, reason: 'une seule traduction par setTrack');
    expect(handler.lastTrack?.title, 'Skyfall');
    expect(handler.lastTrack?.artist, 'Adele');
    expect(handler.lastTrack?.album, '25');
    expect(handler.lastTrack?.artworkUrl, 'https://img.example/skyfall.jpg');
    expect(handler.lastTrack?.duration, const Duration(seconds: 286));
  });

  test('setPlaybackState traduit lecture/position vers le handler', () async {
    await port.setPlaybackState(
      playing: true,
      position: const Duration(seconds: 42),
    );

    expect(handler.playbackCalls, 1);
    expect(handler.lastPlayback?.playing, isTrue);
    expect(handler.lastPlayback?.position, const Duration(seconds: 42));
  });

  test('clearTrack retire la piste côté handler', () async {
    await port.clearTrack();

    expect(handler.clearCalls, 1);
  });

  test('les commandes du handler sont republiées telles quelles (retour '
      'système vers le pont)', () async {
    final received = <MediaSessionCommand>[];
    final subscription = port.commands.listen(received.add);
    addTearDown(subscription.cancel);

    handler.emitCommand(
      const MediaSessionCommand(MediaSessionCommandType.play),
    );
    handler.emitCommand(
      const MediaSessionCommand(MediaSessionCommandType.seekTo),
    );
    await pumpEventQueue();

    expect(received, hasLength(2), reason: 'chaque callback revient au pont');
    expect(received[0].type, MediaSessionCommandType.play);
    expect(received[1].type, MediaSessionCommandType.seekTo);
  });

  test(
    'échec du canal du plugin → avalé (best-effort, jamais propagé)',
    () async {
      handler.failOnPublish = true;

      await expectLater(
        port.setTrack(title: 'Skyfall', artist: 'Adele'),
        completes,
        reason: 'un canal mort ne doit jamais casser le pont',
      );
      await expectLater(
        port.setPlaybackState(playing: true, position: Duration.zero),
        completes,
      );
      await expectLater(port.clearTrack(), completes);
    },
  );
}

/// Trajet d'une métadonnée reçue par le faux handler.
class _FakeTrack {
  const _FakeTrack({
    required this.title,
    required this.artist,
    required this.album,
    required this.artworkUrl,
    required this.duration,
  });

  final String title;
  final String artist;
  final String? album;
  final String? artworkUrl;
  final Duration? duration;
}

/// Trajet d'un état de lecture reçu par le faux handler.
class _FakePlayback {
  const _FakePlayback({required this.playing, required this.position});

  final bool playing;
  final Duration position;
}

/// Faux handler : enregistre les publications, expose `commands`.
class _FakeHandler implements AudioHandlerTarget {
  final _commands = StreamController<MediaSessionCommand>.broadcast();

  _FakeTrack? lastTrack;
  _FakePlayback? lastPlayback;
  int trackCalls = 0;
  int playbackCalls = 0;
  int clearCalls = 0;
  bool failOnPublish = false;

  @override
  Stream<MediaSessionCommand> get commands => _commands.stream;

  /// Laisse le test pousser un callback système comme le ferait le handler.
  void emitCommand(MediaSessionCommand command) => _commands.add(command);

  void _guard() {
    if (failOnPublish) {
      throw StateError('canal de la plateforme fermé');
    }
  }

  @override
  void publishTrack({
    required String title,
    required String artist,
    String? album,
    String? artworkUrl,
    Duration? duration,
  }) {
    _guard();
    trackCalls += 1;
    lastTrack = _FakeTrack(
      title: title,
      artist: artist,
      album: album,
      artworkUrl: artworkUrl,
      duration: duration,
    );
  }

  @override
  void publishPlaybackState({
    required bool playing,
    required Duration position,
  }) {
    _guard();
    playbackCalls += 1;
    lastPlayback = _FakePlayback(playing: playing, position: position);
  }

  @override
  void clearTrack() {
    _guard();
    clearCalls += 1;
  }

  void close() => _commands.close();
}
