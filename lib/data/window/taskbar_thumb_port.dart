/// Port de production vers la barre des tâches Windows (retour 2026-10-26) :
/// mini-lecteur au survol de l'icône (`ITaskbarList3::ThumbBarAddButtons`)
/// + titre de la fenêtre = « Titre - Artiste ».
///
/// C'est le SEUL fichier de l'application qui parle au canal
/// `anymusic/window` pour la barre des tâches (même discipline que
/// `flutter_media_session` confiné dans `flutter_media_session_port.dart`) :
/// le contrat domaine ([TaskbarPort]) est pur, la traduction vers le canal
/// est confinée ici.
///
/// Contrat best-effort : la barre des tâches est un **effet de bord** —
/// un canal absent (hôte de test, plateforme non-Windows) ne doit jamais
/// casser la lecture. Chaque appel est donc protégé : l'échec est
/// journalisé et avalé, jamais propagé.
library;

import 'dart:async';

import 'package:anymusic/features/player/taskbar_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Port production vers le mini-lecteur de la barre des tâches.
class TaskbarThumbPort implements TaskbarPort {
  /// Un port sur le canal [channel] (injectable pour la lecture directe).
  ///
  /// L'abonnement aux commandes natives est monté **dès la construction** :
  /// les boutons ThumbBar sont posés au premier frame (mini-lecteur
  /// toujours présent), le premier clic peut donc arriver avant toute
  /// publication sortante — un handler monté seulement là serait un clic
  /// perdu (correction 2026-10-26).
  TaskbarThumbPort({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('anymusic/window') {
    _ensureListening();
  }

  final MethodChannel _channel;

  final StreamController<TaskbarCommand> _controller =
      StreamController<TaskbarCommand>.broadcast();

  bool _listening = false;

  /// Traduit une commande native en commande du pont. Les valeurs hors
  /// contrat sont **filtrées** : le pont ne redirige que ce que le
  /// contrôleur sait exécuter, et ne fabrique jamais une commande que la
  /// barre des tâches n'a pas émise.
  static TaskbarCommand? _translate(String? raw) => switch (raw) {
    'playPause' => const TaskbarCommand(TaskbarCommandType.playPause),
    'next' => const TaskbarCommand(TaskbarCommandType.next),
    'previous' => const TaskbarCommand(TaskbarCommandType.previous),
    'toggleLike' => const TaskbarCommand(TaskbarCommandType.toggleLike),
    _ => null,
  };

  /// S'abonne aux invocations natives (`onTaskbarCommand`) — idempotent.
  void _ensureListening() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'onTaskbarCommand') return;
      final command = _translate(call.arguments as String?);
      if (command != null) _controller.add(command);
    });
  }

  /// Tout échec de la plateforme est avalé ici : la barre des tâches est
  /// un effet de bord, jamais une condition de lecture. L'erreur reste
  /// journalisée pour le diagnostic.
  Future<void> _bestEffort(Future<void> Function() action) async {
    try {
      _ensureListening();
      await action();
    } catch (error) {
      debugPrint('Barre des tâches : action refusée — $error');
    }
  }

  @override
  Future<void> setNowPlaying({
    required String title,
    required String artist,
    required bool playing,
  }) {
    return _bestEffort(() async {
      await _channel.invokeMethod<void>(
        'setTaskbarNowPlaying',
        <String, Object?>{'title': title, 'artist': artist, 'playing': playing},
      );
    });
  }

  @override
  Future<void> setLiked(bool? liked) => _bestEffort(
    () => _channel.invokeMethod<void>('setTaskbarLiked', liked),
  );

  @override
  Future<void> clearNowPlaying() {
    return _bestEffort(
      () => _channel.invokeMethod<void>('clearTaskbarNowPlaying'),
    );
  }

  @override
  Stream<TaskbarCommand> get commands => _controller.stream;
}
