// Faux de poche du port barre des tâches : journal des appels + émission
// d'actions pilotée par le test (aucun canal méthode, aucune plateforme).
import 'dart:async';

import 'package:anymusic/features/player/taskbar_bridge.dart';

/// Publication reçue par le port, pour les assertions du test.
class TaskbarNowPlaying {
  const TaskbarNowPlaying({
    required this.title,
    required this.artist,
    required this.playing,
  });

  final String title;
  final String artist;
  final bool playing;
}

class FakeTaskbarPort implements TaskbarPort {
  /// Publications « en lecture » reçues.
  final List<TaskbarNowPlaying> nowPlaying = [];

  /// Nombre d'effacements reçus.
  int clearCalls = 0;

  final StreamController<TaskbarCommand> _controller =
      StreamController<TaskbarCommand>.broadcast();

  /// Émet une action système vers le pont (le test pilote le flux).
  void emit(TaskbarCommand command) => _controller.add(command);

  @override
  Future<void> setNowPlaying({
    required String title,
    required String artist,
    required bool playing,
  }) async {
    nowPlaying.add(
      TaskbarNowPlaying(title: title, artist: artist, playing: playing),
    );
  }

  /// États du bouton J'aime reçus.
  final List<bool?> liked = [];

  @override
  Future<void> setLiked(bool? liked) async => this.liked.add(liked);

  @override
  Future<void> clearNowPlaying() async {
    clearCalls++;
  }

  @override
  Stream<TaskbarCommand> get commands => _controller.stream;
}
