/// Pont barre des tâches (retour 2026-10-26, mini-lecteur au survol de
/// l'icône Windows 11).
///
/// Le pont est un traducteur en deux sens, sur le modèle de
/// `MediaSessionBridge` :
/// - **vers le système** : chaque [PlayerState] publié devient une
///   publication « en lecture » ([TaskbarPort.setNowPlaying]) — titre,
///   artistes, lecture/pause — **uniquement** au changement de (morceau,
///   lecture), jamais à chaque tick de position ;
/// - **depuis le système** : les actions du mini-lecteur (play-pause,
///   suivant, précédent) sont redirigées vers le contrôleur via
///   [TaskbarBridge.onCommand].
///
/// Ce fichier est **pur** (dart:async + modèles de domaine) : il ne voit
/// jamais `window_manager` ni de canal méthode. La traduction vers la
/// plateforme vit dans l'implémentation de production
/// (`lib/data/window/taskbar_thumb_port.dart`), injectée au montage.
library;

import 'dart:async';

import 'package:anymusic/domain/models/player_state.dart';

/// Action du mini-lecteur en provenance de la barre des tâches.
enum TaskbarCommandType {
  /// Basculer lecture ↔ pause.
  playPause,

  /// Morceau suivant.
  next,

  /// Morceau précédent.
  previous,

  /// Ajouter le morceau en cours aux titres likés, ou l'en retirer.
  toggleLike,
}

/// Commande du mini-lecteur, traduite depuis la barre des tâches.
class TaskbarCommand {
  /// Une action de lecture émise par le mini-lecteur.
  const TaskbarCommand(this.type);

  /// Nature de l'action.
  final TaskbarCommandType type;
}

/// Port pur vers la plateforme barre des tâches — l'implémentation
/// production traduit vers `ITaskbarList3` (ThumbBar + titre de fenêtre) ;
/// les tests utilisent un faux qui capture tout.
abstract interface class TaskbarPort {
  /// Publie l'état « en lecture » du mini-lecteur (titre, artistes,
  /// lecture/pause). Les champs sont transmis tels quels — jamais une
  /// valeur inventée.
  Future<void> setNowPlaying({
    required String title,
    required String artist,
    required bool playing,
  });

  /// Publie l'état du bouton J'aime ; `null` : aucun morceau, bouton grisé.
  Future<void> setLiked(bool? liked);

  /// Retire le morceau du mini-lecteur (fin de lecture, retrait).
  Future<void> clearNowPlaying();

  /// Flux des actions du mini-lecteur, émis par la plateforme.
  Stream<TaskbarCommand> get commands;
}

/// Pont entre le contrôleur du lecteur et la barre des tâches.
class TaskbarBridge {
  /// Un pont vers [port] qui exécute [onCommand] pour chaque action.
  TaskbarBridge({required this.port, required this.onCommand});

  /// Port vers la plateforme.
  final TaskbarPort port;

  /// Exécute une action du mini-lecteur reçue (redirigée vers le
  /// contrôleur).
  final void Function(TaskbarCommand command) onCommand;

  StreamSubscription<TaskbarCommand>? _subscription;
  String? _publishedTrackId;
  bool? _publishedPlaying;
  bool? _publishedLiked;

  /// S'abonne aux actions du mini-lecteur (idempotent).
  void start() {
    _subscription ??= port.commands.listen(onCommand);
  }

  /// Publie l'état courant du lecteur vers la barre des tâches.
  ///
  /// Règles de publication, testées dans
  /// `test/features/player/taskbar_bridge_test.dart` :
  /// - la publication n'a lieu qu'au **changement de (morceau, lecture)** —
  ///   la position n'est jamais publiée (le mini-lecteur n'a pas de
  ///   barre de progression) ;
  /// - sans morceau, rien n'est publié (jamais d'état fabriqué) ; le
  ///   retrait d'un morceau publié efface le mini-lecteur **une seule fois**.
  Future<void> publish(PlayerState state) async {
    final song = state.song;
    final playing = state.status == PlayerStatus.playing;
    if (song == null) {
      if (_publishedTrackId != null) {
        _publishedTrackId = null;
        _publishedPlaying = null;
        await port.clearNowPlaying();
      }
      return;
    }

    final trackChanged = song.id != _publishedTrackId;
    final playingChanged = playing != _publishedPlaying;
    if (!trackChanged && !playingChanged) return;

    _publishedTrackId = song.id;
    _publishedPlaying = playing;
    await port.setNowPlaying(
      title: song.title,
      artist: song.artists.join(', '),
      playing: playing,
    );
  }

  /// Publie l'état du bouton J'aime, seulement quand il change.
  Future<void> publishLiked(bool? liked) async {
    if (liked == _publishedLiked) return;
    _publishedLiked = liked;
    await port.setLiked(liked);
  }

  /// Coupe l'abonnement aux actions du mini-lecteur.
  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
