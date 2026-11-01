/// Montage du pont média système (vague 2026-10-23, commanditaire :
/// intégration système média sur **tout le périmètre**).
///
/// Widget `ConsumerStatefulWidget` monté **à la racine** (`main.dart`, sous
/// `ProviderScope`, au-dessus de l'application), sur le même modèle que
/// [SyncInitializer] et [AutoDownloadListener] : il n'affiche rien, il
/// relie deux mondes —
///
/// - **vers le système** : chaque publication de `playerControllerProvider`
///   est traduite par [MediaSessionBridge] vers le port
///   ([mediaSessionPortProvider], production : `flutter_media_session` →
///   SMTC Windows + MediaSession Android) — métadonnées du morceau,
///   lecture/pause, position ;
/// - **depuis le système** : les actions des contrôles média de l'OS
///   (verrouillage, notification, touches média) sont redirigées vers les
///   méthodes du contrôleur — jamais une logique dupliquée.
///
/// Le port est un **contrat surchargeable** (même discipline que
/// `playbackEngineProvider`) : les tests surchargent `mediaSessionPortProvider`
/// par un faux (aucun canal méthode, aucune plateforme réelle).
///
/// Le pont est un **effet de bord best-effort** : une plateforme qui refuse
/// la session (canal absent, permission refusée) ne doit jamais casser la
/// lecture — l'implémentation de production avale ses propres erreurs.
library;

import 'dart:async';

import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Port système média — **doit** être surchargé à la composition
/// (`main.dart`) avec l'implémentation `flutter_media_session`, et dans les
/// tests avec un faux. Le placeholder lève : aucun état factice.
final mediaSessionPortProvider = Provider<MediaSessionPort>((ref) {
  throw StateError(
    'mediaSessionPortProvider non configuré : surchargez-le au montage '
    '(main.dart) ou dans les tests (faux port).',
  );
});

/// Écouteur racine : rend [child] et relie le lecteur au système média.
class MediaSessionListener extends ConsumerStatefulWidget {
  /// Enveloppe [child] et démarre le pont au montage.
  const MediaSessionListener({super.key, required this.child});

  /// Sous-arbre rendu tel quel (l'écouteur n'affiche rien).
  final Widget child;

  @override
  ConsumerState<MediaSessionListener> createState() =>
      _MediaSessionListenerState();
}

class _MediaSessionListenerState extends ConsumerState<MediaSessionListener> {
  late final MediaSessionBridge _bridge;

  /// Abonnement au contrôleur (résilié au démontage).
  ProviderSubscription<PlayerState>? _subscription;

  @override
  void initState() {
    super.initState();
    _bridge = MediaSessionBridge(
      port: ref.read(mediaSessionPortProvider),
      onCommand: _handleCommand,
    )..start();
    // `listenManual` (StatefulWidget racine) : chaque publication du
    // contrôleur est traduite vers le système. Pas de `fireImmediately` :
    // au démarrage, rien n'a encore été joué — rien à publier.
    _subscription = ref.listenManual(
      playerControllerProvider,
      (previous, next) => unawaited(_bridge.publish(next)),
    );
  }

  @override
  void dispose() {
    _subscription?.close();
    _bridge.dispose();
    super.dispose();
  }

  /// Redirige une action système vers le contrôleur — le contrôleur est la
  /// seule source de vérité des commandes de lecture.
  void _handleCommand(MediaSessionCommand command) {
    final notifier = ref.read(playerControllerProvider.notifier);
    switch (command.type) {
      case MediaSessionCommandType.play:
        // Reprendre si le lecteur est en pause, en chargement (reprise
        // différée appliquée dès que le moteur est ready) ou en fin de piste.
        // Déjà en lecture -> neutre (le système peut doubler son intention).
        final st = ref.read(playerControllerProvider).status;
        if (st == PlayerStatus.paused ||
            st == PlayerStatus.loading ||
            st == PlayerStatus.completed) {
          unawaited(notifier.togglePlayPause());
        }
      case MediaSessionCommandType.pause:
        if (ref.read(playerControllerProvider).status == PlayerStatus.playing) {
          unawaited(notifier.togglePlayPause());
        }
      case MediaSessionCommandType.next:
        unawaited(notifier.next());
      case MediaSessionCommandType.previous:
        unawaited(notifier.previous());
      case MediaSessionCommandType.seekTo:
        final position = command.position;
        if (position != null) unawaited(notifier.seekTo(position));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
