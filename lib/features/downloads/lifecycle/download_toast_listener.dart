/// Écouteur racine des notifications de téléchargement (refonte 2026-10-20,
/// plan T8 étape F ; refonte Liner E-19..E-21).
///
/// Widget `ConsumerStatefulWidget` monté **au-dessus** du `MaterialApp`
/// (`main.dart`, sous [AutoDownloadListener]) : il observe le contrôleur de
/// la feature téléchargements (`downloadsControllerProvider`) et publie les
/// fins et échecs sur le [linerToastBusProvider] — un seul point de
/// couplage UI, la feature ne s'affiche jamais elle-même depuis ses
/// machines à états. Le [LinerToastPortal] monté dans le `builder` du
/// `MaterialApp` rend la carte (viewport `top-44`, sortie `y:-48 scale:.92`
/// du rapport E-20/E-21).
///
/// Contrat (décisions 2026-10-20) :
/// - une toast de **succès** à la fin d'un téléchargement **direct** —
///   détectée par le diff `downloading → downloaded` du contrôleur (dont le
///   rafraîchissement du dépôt précède la publication du succès) ;
/// - une toast d'**échec** à chaque échec, direct ou en file — `downloading
///   → failed`, jamais sur l'annulation (`→ idle`) ;
/// - la **file** ne fait l'objet que d'UNE seule toast, à son achèvement
///   complet (les échecs isolés conservent la leur ; une file tronquée par
///   une annulation ne récapitule rien — l'utilisateur vient d'agir) ;
/// - JAMAIS de toast sur la progression, la mise en file ou l'annulation.
///
/// Toutes les émissions partagent **un id stable** (`download`) : le
/// portail remplace l'entrée vivante à chaque nouvelle émission — la
/// politique « une seule toast à la fois » de la revue T10, sans gestionnaire
/// propriétaire de retrait côté listener (le portail maîtrise ses minuteurs).
library;

import 'package:anymusic/core/toast/liner_toast.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Écouteur racine : rend [child] et observe les téléchargements en tâche
/// de fond.
class DownloadToastListener extends ConsumerStatefulWidget {
  /// Enveloppe [child] et démarre l'observation au montage.
  const DownloadToastListener({super.key, required this.child});

  /// Sous-arbre rendu tel quel (l'écouteur n'affiche rien).
  final Widget child;

  @override
  ConsumerState<DownloadToastListener> createState() =>
      _DownloadToastListenerState();
}

class _DownloadToastListenerState extends ConsumerState<DownloadToastListener> {
  /// Derniers états par morceau observés — base du diff (première
  /// émission = référence : rien n'est toasté).
  Map<String, SongDownloadState> _observed = const {};

  /// File suivie : total demandé, succès constatés, échecs constatés.
  ({int total, int completed, int failed})? _queueTracker;

  /// Id stable de la toast de la feature : le portail remplace l'entrée à
  /// chaque émission — une seule toast vivante, jamais empilée.
  static const String _toastId = 'download';

  /// Messages des notifications (un seul coin de texte, jamais une
  /// reformulation ailleurs).
  static const String _singleCompletedMessage = 'Téléchargement terminé.';
  static const String _failedMessage = 'Échec du téléchargement.';

  ProviderSubscription<DownloadsState>? _subscription;

  @override
  void initState() {
    super.initState();
    // `listenManual` (StatefulWidget) : chaque publication du contrôleur est
    // comparée à la précédente. La première valeur sert d'instantané de
    // référence — rien n'est toasté (les téléchargements préexistants sur le
    // disque ne font jamais de bruit).
    _subscription = ref.listenManual(
      downloadsControllerProvider,
      (_, _) => _observe(),
      fireImmediately: true,
      onError: (_, _) {
        // Le flux est cassé : l'écouteur cesse de se plaindre, l'écran des
        // téléchargements publie déjà son échec typé à l'utilisateur.
      },
    );
  }

  @override
  void dispose() {
    _subscription?.close();
    super.dispose();
  }

  /// Diffuse les transitions par morceau puis récapitule la file.
  void _observe() {
    final next = ref.read(downloadsControllerProvider);
    final states = next.songStates;
    final ids = <String>{..._observed.keys, ...states.keys};
    var completedThisSweep = 0;
    var failedThisSweep = 0;

    for (final id in ids) {
      final previous = _observed[id]?.status;
      final current = states[id]?.status;
      if (previous != SongDownloadStatus.downloading) continue;
      switch (current) {
        case SongDownloadStatus.downloaded when next.queue == null:
          // Succès direct, hors file : honnêtement annoncé sans titre
          // inventé (le contrôleur ne porte pas le titre ; l'écran le fait).
          _showToast(_singleCompletedMessage, LinerToastVariant.success);
        case SongDownloadStatus.downloaded:
          completedThisSweep += 1;
        case SongDownloadStatus.failed:
          failedThisSweep += 1;
          _showToast(_failedMessage, LinerToastVariant.error);
        default:
        // → downloading (progression), → idle (annulation ou retrait),
        // → queued (mise en file) : JAMAIS de toast.
      }
    }

    // Suivi de file : ouverture, accumulations, achèvement complet (une
    // seule toast récapitulative ; une file annulée — total non atteint,
    // ou un échec isolé déjà annoncé — ne récapitule rien).
    if (next.queue == null && _queueTracker != null) {
      final tracker = _queueTracker!;
      _queueTracker = null;
      if (tracker.failed == 0 && tracker.completed == tracker.total) {
        _showToast(
          tracker.total == 1
              ? _singleCompletedMessage
              : 'Téléchargements terminés : ${tracker.total} morceaux.',
          LinerToastVariant.success,
        );
      }
    } else if (next.queue != null) {
      final tracker = _queueTracker;
      if (tracker == null) {
        _queueTracker = (
          total: next.queue!.total,
          completed: completedThisSweep,
          failed: failedThisSweep,
        );
      } else {
        _queueTracker = (
          total: tracker.total,
          completed: tracker.completed + completedThisSweep,
          failed: tracker.failed + failedThisSweep,
        );
      }
    }

    _observed = states;
  }

  /// Publie [message] sur le bus des toasts Liner (E-19 : transport
  /// découplé, le portail rend).
  ///
  /// ## UNE seule toast à la fois (politique conservée de la revue T10)
  ///
  /// Toutes les émissions partagent l'id stable [_toastId] : le
  /// [LinerToastPortal] retire l'entrée vivante à chaque émission
  /// (`_onToast` remplace au même id) — un échec ne s'empile jamais sur un
  /// succès. La durée de vie (3 s, E-20) et le retrait sont maîtrisés par
  /// le portail ; le listener n'a plus de minuteur ni de handle de rejet.
  void _showToast(String message, LinerToastVariant variant) {
    ref
        .read(linerToastBusProvider)
        .emit(
          LinerToastEvent(id: _toastId, message: message, variant: variant),
        );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
