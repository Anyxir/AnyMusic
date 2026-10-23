// TDD du pont média système (vague 2026-10-23, commanditaire : « oui,
// tout le périmètre » pour l'intégration système média).
//
// Le pont traduit l'état du lecteur ([PlayerState]) vers un port pur
// ([MediaSessionPort]) — l'implémentation production (`flutter_media_session`)
// traduit vers SMTC Windows / MediaSession Android — et redirige les actions
// système vers le contrôleur. Aucune dépendance platform ici : tout est
// vérifié avec un faux port, sans canal méthode.
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_media_session_port.dart';

void main() {
  group('pont média système — publication de l\'état', () {
    test('un morceau publié livre ses métadonnées (titre, artiste, album, '
        'pochette, durée) puis un état de lecture en train de jouer', () async {
      final port = FakeMediaSessionPort();
      final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

      await bridge.publish(
        PlayerState(song: _song(duration: 215), status: PlayerStatus.playing),
      );

      expect(port.tracks, hasLength(1));
      final track = port.tracks.single;
      expect(track.title, 'Titre de test');
      expect(track.artist, 'Artiste A, Artiste B');
      expect(track.album, 'Album');
      expect(track.artworkUrl, 'https://example.test/cover.jpg');
      expect(track.duration, const Duration(seconds: 215));
      expect(port.states, hasLength(1));
      expect(port.states.single.playing, isTrue);
      expect(port.clearTrackCalls, 0);
    });

    test(
      'un morceau sans métadonnées optionnelles publie sans les inventer',
      () async {
        final port = FakeMediaSessionPort();
        final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

        await bridge.publish(
          PlayerState(song: _song(album: null, cover: null, duration: null)),
        );

        final track = port.tracks.single;
        expect(track.album, isNull);
        expect(track.artworkUrl, isNull);
        expect(track.duration, isNull);
      },
    );

    test(
      'un changement de morceau republie les métadonnées, un repost identique '
      'non',
      () async {
        final port = FakeMediaSessionPort();
        final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

        await bridge.publish(PlayerState(song: _song()));
        await bridge.publish(
          PlayerState(song: _song(), status: PlayerStatus.playing),
        );
        await bridge.publish(
          PlayerState(
            song: _song(id: 'autre'),
            status: PlayerStatus.playing,
          ),
        );

        expect(port.tracks, hasLength(2));
        expect(port.tracks.last.title, 'Titre de test');
      },
    );

    test(
      'une avance de position inférieure à une seconde n\'est pas republiée, '
      'une seconde ou plus l\'est (throttle du flux de position)',
      () async {
        final port = FakeMediaSessionPort();
        final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

        await bridge.publish(
          PlayerState(
            song: _song(),
            status: PlayerStatus.playing,
            position: const Duration(seconds: 10),
          ),
        );
        await bridge.publish(
          PlayerState(
            song: _song(),
            status: PlayerStatus.playing,
            position: const Duration(milliseconds: 10500),
          ),
        );
        await bridge.publish(
          PlayerState(
            song: _song(),
            status: PlayerStatus.playing,
            position: const Duration(seconds: 12),
          ),
        );

        expect(port.states, hasLength(2));
        expect(port.states[1].position, const Duration(seconds: 12));
      },
    );

    test(
      'un saut en arrière (seek) est publié comme un saut en avant',
      () async {
        final port = FakeMediaSessionPort();
        final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

        await bridge.publish(
          PlayerState(
            song: _song(),
            status: PlayerStatus.playing,
            position: const Duration(seconds: 60),
          ),
        );
        await bridge.publish(
          PlayerState(
            song: _song(),
            status: PlayerStatus.playing,
            position: const Duration(seconds: 30),
          ),
        );

        expect(port.states.last.position, const Duration(seconds: 30));
      },
    );

    test('un changement de lecture/pause est publié même sans avance de '
        'position', () async {
      final port = FakeMediaSessionPort();
      final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

      await bridge.publish(
        PlayerState(song: _song(), status: PlayerStatus.playing),
      );
      await bridge.publish(
        PlayerState(song: _song(), status: PlayerStatus.paused),
      );

      expect(port.states, hasLength(2));
      expect(port.states[1].playing, isFalse);
    });

    test(
      'le retrait du morceau efface la piste du système, une seule fois',
      () async {
        final port = FakeMediaSessionPort();
        final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

        await bridge.publish(PlayerState(song: _song()));
        await bridge.publish(const PlayerState());
        await bridge.publish(const PlayerState());

        expect(port.clearTrackCalls, 1);
      },
    );

    test('rien n\'est publié tant qu\'aucun morceau n\'a été joué', () async {
      final port = FakeMediaSessionPort();
      final bridge = MediaSessionBridge(port: port, onCommand: (_) {});

      await bridge.publish(const PlayerState());

      expect(port.tracks, isEmpty);
      expect(port.states, isEmpty);
      expect(port.clearTrackCalls, 0);
    });
  });

  group('pont média système — actions du système', () {
    test('les actions système sont redirigées vers le lecteur, position '
        'de recherche comprise', () async {
      final port = FakeMediaSessionPort();
      final received = <MediaSessionCommand>[];
      final bridge = MediaSessionBridge(port: port, onCommand: received.add);
      bridge.start();

      port.emit(const MediaSessionCommand(MediaSessionCommandType.play));
      port.emit(const MediaSessionCommand(MediaSessionCommandType.pause));
      port.emit(const MediaSessionCommand(MediaSessionCommandType.next));
      port.emit(const MediaSessionCommand(MediaSessionCommandType.previous));
      port.emit(
        const MediaSessionCommand(
          MediaSessionCommandType.seekTo,
          position: Duration(seconds: 42),
        ),
      );
      await pumpEventQueue();

      expect(received, hasLength(5));
      expect(received.map((command) => command.type), [
        MediaSessionCommandType.play,
        MediaSessionCommandType.pause,
        MediaSessionCommandType.next,
        MediaSessionCommandType.previous,
        MediaSessionCommandType.seekTo,
      ]);
      expect(received.last.position, const Duration(seconds: 42));
    });

    test('dispose coupe la redirection des actions système', () async {
      final port = FakeMediaSessionPort();
      final received = <MediaSessionCommand>[];
      final bridge = MediaSessionBridge(port: port, onCommand: received.add);
      bridge.start();
      bridge.dispose();

      port.emit(const MediaSessionCommand(MediaSessionCommandType.play));
      await pumpEventQueue();

      expect(received, isEmpty);
    });
  });
}

/// Morceau de test ; chaque champ optionnel est surchargeable.
Song _song({
  String id = 'mor-1',
  String? album = 'Album',
  String? cover = 'https://example.test/cover.jpg',
  int? duration = 215,
}) {
  return Song(
    id: id,
    title: 'Titre de test',
    artists: const ['Artiste A', 'Artiste B'],
    albumName: album,
    durationSeconds: duration,
    coverUrl: cover,
  );
}
