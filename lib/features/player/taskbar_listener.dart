/// Montage du pont barre des tâches (retour 2026-10-26, mini-lecteur au
/// survol de l'icône Windows 11).
///
/// Widget `ConsumerStatefulWidget` monté **à la racine** (`main.dart`, sous
/// `ProviderScope`), sur le même modèle que [MediaSessionListener] : il
/// n'affiche rien, il relie deux mondes —
///
/// - **vers le système** : chaque publication de `playerControllerProvider`
///   est traduite par [TaskbarBridge] vers le port
///   ([taskbarPortProvider], production : `ITaskbarList3` ThumbBar + titre
///   de fenêtre) — titre, artistes, lecture/pause ;
/// - **depuis le système** : les actions du mini-lecteur (play-pause,
///   suivant, précédent) sont redirigées vers les méthodes du contrôleur —
///   jamais une logique dupliquée.
///
/// Le port est un **contrat surchargeable** (même discipline que
/// `mediaSessionPortProvider`) : les tests surchargent `taskbarPortProvider`
/// par un faux (aucun canal méthode, aucune plateforme réelle).
///
/// Le pont est un **effet de bord best-effort** : un canal absent ne doit
/// jamais casser la lecture — l'implémentation de production avale ses
/// propres erreurs.
library;

import 'dart:async';

import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/library/library_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/taskbar_bridge.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Port barre des tâches — **doit** être surchargé à la composition
/// (`main.dart`) avec l'implémentation `ITaskbarList3`, et dans les tests
/// avec un faux. Le placeholder lève : aucun état factice.
final taskbarPortProvider = Provider<TaskbarPort>((ref) {
  throw StateError(
    'taskbarPortProvider non configuré : surchargez-le au montage '
    '(main.dart) ou dans les tests (faux port).',
  );
});

/// Écouteur racine : rend [child] et relie le lecteur à la barre des tâches.
class TaskbarListener extends ConsumerStatefulWidget {
  /// Enveloppe [child] et démarre le pont au montage.
  const TaskbarListener({super.key, required this.child});

  /// Sous-arbre rendu tel quel (l'écouteur n'affiche rien).
  final Widget child;

  @override
  ConsumerState<TaskbarListener> createState() => _TaskbarListenerState();
}

class _TaskbarListenerState extends ConsumerState<TaskbarListener> {
  late final TaskbarBridge _bridge;

  /// Le morceau en cours est-il aimé ? `null` sans morceau.
  static final _currentLikedProvider = Provider.autoDispose<bool?>((ref) {
    final id = ref.watch(playerControllerProvider.select((s) => s.song?.id));
    if (id == null) return null;
    return ref.watch(
      libraryControllerProvider.select((s) => s.liked.any((x) => x.id == id)),
    );
  });

  ProviderSubscription<bool?>? _likedSubscription;

  /// Abonnement au contrôleur (résilié au démontage).
  ProviderSubscription<PlayerState>? _subscription;

  @override
  void initState() {
    super.initState();
    _bridge = TaskbarBridge(
      port: ref.read(taskbarPortProvider),
      onCommand: _handleCommand,
    )..start();
    // `listenManual` (StatefulWidget racine) : chaque publication du
    // contrôleur est traduite vers la barre des tâches. Pas de
    // `fireImmediately` : au démarrage, rien n'a encore été joué — rien à
    // publier.
    _subscription = ref.listenManual(
      playerControllerProvider,
      (previous, next) => unawaited(_bridge.publish(next)),
    );
    _likedSubscription = ref.listenManual(
      _currentLikedProvider,
      (previous, liked) => unawaited(_bridge.publishLiked(liked)),
      // Le dernier morceau est déjà repris au montage : sans cet envoi, le
      // bouton restait grisé.
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _subscription?.close();
    _likedSubscription?.close();
    _bridge.dispose();
    super.dispose();
  }

  /// Redirige une action du mini-lecteur vers le contrôleur — le
  /// contrôleur est la seule source de vérité des commandes de lecture.
  ///
  /// Play au repos : `togglePlayPause()` est neutre sur `idle` (contrat du
  /// contrôleur, inchangé) — le mini-lecteur lance alors la lecture des
  /// **titres aimés** (retour 2026-10-26), même chemin que
  /// `library_screen._playSection` : file = les aimés, départ au premier.
  /// Aucun favori → rien ne se joue (jamais d'invention de contenu).
  void _handleCommand(TaskbarCommand command) {
    final notifier = ref.read(playerControllerProvider.notifier);
    switch (command.type) {
      case TaskbarCommandType.playPause:
        if (ref.read(playerControllerProvider).status == PlayerStatus.idle) {
          final liked = ref.read(libraryControllerProvider).liked;
          if (liked.isNotEmpty) {
            unawaited(notifier.setQueue(liked));
          }
          return;
        }
        unawaited(notifier.togglePlayPause());
      case TaskbarCommandType.next:
        unawaited(notifier.next());
      case TaskbarCommandType.previous:
        unawaited(notifier.previous());
      case TaskbarCommandType.toggleLike:
        final song = ref.read(playerControllerProvider).song;
        if (song == null) return;
        unawaited(
          ref.read(playlistsControllerProvider.notifier).toggleLike(song),
        );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
