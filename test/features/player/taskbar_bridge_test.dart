// TDD du pont barre des tâches (retour 2026-10-26, mini-lecteur au
// survol de l'icône Windows 11).
//
// Le pont traduit l'état du lecteur ([PlayerState]) vers un port pur
// ([TaskbarPort]) — l'implémentation production (canal `anymusic/window`)
// pose les boutons ThumbBar + le titre de la fenêtre — et redirige les
// actions du mini-lecteur vers le contrôleur. Aucune dépendance platform
// ici : tout est vérifié avec un faux port, sans canal méthode.
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/taskbar_bridge.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_taskbar_port.dart';

void main() {
  group('pont barre des tâches — publication de l\'état', () {
    test(
      'un morceau publié livre titre, artistes et l\'état de lecture',
      () async {
        final port = FakeTaskbarPort();
        final bridge = TaskbarBridge(port: port, onCommand: (_) {});

        await bridge.publish(
          PlayerState(song: _song(), status: PlayerStatus.playing),
        );

        expect(port.nowPlaying, hasLength(1));
        final now = port.nowPlaying.single;
        expect(now.title, 'Titre de test');
        expect(now.artist, 'Artiste A, Artiste B');
        expect(now.playing, isTrue);
        expect(port.clearCalls, 0);
      },
    );

    test('une pause republie l\'état sans répéter le titre', () async {
      final port = FakeTaskbarPort();
      final bridge = TaskbarBridge(port: port, onCommand: (_) {});

      await bridge.publish(
        PlayerState(song: _song(), status: PlayerStatus.playing),
      );
      await bridge.publish(
        PlayerState(song: _song(), status: PlayerStatus.paused),
      );

      expect(port.nowPlaying, hasLength(2));
      expect(port.nowPlaying.last.playing, isFalse);
    });

    test(
      'un repost identique (même morceau, même lecture) n\'est pas republié',
      () async {
        final port = FakeTaskbarPort();
        final bridge = TaskbarBridge(port: port, onCommand: (_) {});

        await bridge.publish(
          PlayerState(song: _song(), status: PlayerStatus.playing),
        );
        await bridge.publish(
          PlayerState(song: _song(), status: PlayerStatus.playing),
        );

        expect(port.nowPlaying, hasLength(1));
      },
    );

    test('un changement de morceau republie (titre + artistes)', () async {
      final port = FakeTaskbarPort();
      final bridge = TaskbarBridge(port: port, onCommand: (_) {});

      await bridge.publish(
        PlayerState(song: _song(), status: PlayerStatus.playing),
      );
      await bridge.publish(
        PlayerState(
          song: _song(id: 'autre'),
          status: PlayerStatus.playing,
        ),
      );

      expect(port.nowPlaying, hasLength(2));
    });

    test(
      'le retrait du morceau efface le mini-lecteur, une seule fois',
      () async {
        final port = FakeTaskbarPort();
        final bridge = TaskbarBridge(port: port, onCommand: (_) {});

        await bridge.publish(PlayerState(song: _song()));
        await bridge.publish(const PlayerState());
        await bridge.publish(const PlayerState());

        expect(port.clearCalls, 1);
      },
    );

    test('rien n\'est publié tant qu\'aucun morceau n\'a été joué', () async {
      final port = FakeTaskbarPort();
      final bridge = TaskbarBridge(port: port, onCommand: (_) {});

      await bridge.publish(const PlayerState());

      expect(port.nowPlaying, isEmpty);
      expect(port.clearCalls, 0);
    });
  });

  group('pont barre des tâches — actions du mini-lecteur', () {
    test('les actions play-pause / suivant / précédent sont redirigées vers '
        'le lecteur', () async {
      final port = FakeTaskbarPort();
      final received = <TaskbarCommand>[];
      final bridge = TaskbarBridge(port: port, onCommand: received.add);
      bridge.start();

      port.emit(const TaskbarCommand(TaskbarCommandType.playPause));
      port.emit(const TaskbarCommand(TaskbarCommandType.next));
      port.emit(const TaskbarCommand(TaskbarCommandType.previous));
      await pumpEventQueue();

      expect(received, hasLength(3));
      expect(received.map((command) => command.type), [
        TaskbarCommandType.playPause,
        TaskbarCommandType.next,
        TaskbarCommandType.previous,
      ]);
    });

    test('dispose coupe la redirection des actions', () async {
      final port = FakeTaskbarPort();
      final received = <TaskbarCommand>[];
      final bridge = TaskbarBridge(port: port, onCommand: received.add);
      bridge.start();
      bridge.dispose();

      port.emit(const TaskbarCommand(TaskbarCommandType.playPause));
      await pumpEventQueue();

      expect(received, isEmpty);
    });
  });
}

/// Morceau de test ; chaque champ optionnel est surchargeable.
Song _song({String id = 'mor-1'}) {
  return Song(
    id: id,
    title: 'Titre de test',
    artists: const ['Artiste A', 'Artiste B'],
  );
}
