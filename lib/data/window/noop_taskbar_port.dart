/// Port barre des tâches **neutre** (hors Windows).
///
/// Le pont mini-lecteur (`TaskbarListener`) est monté à la racine sur toutes
/// les plateformes, mais la ThumbBar `ITaskbarList3` n'existe que sous
/// Windows. Hors Windows, la composition injecte ce port neutre : le pont se
/// monte, suit le lecteur, et devient un **no-op** — jamais d'exception,
/// jamais d'appel plateforme, jamais d'état factice.
///
/// C'est le pendant de `TaskbarThumbPort` (production Windows) derrière le
/// même contrat pur `TaskbarPort` : le choix de l'implémentation se fait au
/// montage (`main.dart`), jamais par un `if (Platform)` dans la logique.
///
/// Correction 2026-10-28 : sans ce port, hors Windows `TaskbarListener
/// .initState` lisait le placeholder qui lève (`taskbarPortProvider` non
/// surchargé) et cassait le premier rendu — un « fond gris » au démarrage
/// Android. Ce port referme la porte.
library;

import 'dart:async';

import 'package:anymusic/features/player/taskbar_bridge.dart';

/// Port barre des tâches inerte : toutes les actions sont ignorées.
final class NoopTaskbarPort implements TaskbarPort {
  /// Flux des actions du mini-lecteur : jamais émis ici (aucune barre des
  /// tâches hors Windows, donc aucun geste système possible). Un `broadcast`
  /// ouvert, jamais fermé ni complété, reste souscriptible sans erreur et ne
  /// livre rien — le pont reste monté, inerte.
  final StreamController<TaskbarCommand> _commands =
      StreamController<TaskbarCommand>.broadcast();

  @override
  Future<void> setNowPlaying({
    required String title,
    required String artist,
    required bool playing,
  }) async {}

  @override
  Future<void> setLiked(bool? liked) async {}

  @override
  Future<void> clearNowPlaying() async {}

  @override
  Stream<TaskbarCommand> get commands => _commands.stream;
}
