/// Écouteur racine des notifications de téléchargement (refonte 2026-10-20,
/// plan T8 étape F).
///
/// Widget `ConsumerStatefulWidget` monté **au-dessus** du `MaterialApp`
/// (`main.dart`, sous [AutoDownloadListener]) : il observe le contrôleur de
/// la feature téléchargements (`downloadsControllerProvider`) et affiche les
/// fins et échecs par `GlassToast.show` — un seul point de couplage UI, la
/// feature ne s'affiche jamais elle-même depuis ses machines à états.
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
/// Le listener n'a aucun contexte sous un `Overlay` : il vit **au-dessus**
/// du `MaterialApp`. La toast est donc servie par l'Overlay racine du
/// `Navigator` porté par [navigatorKey] — via une entrée amorce zéro-étendue
/// dont le `builder` (construit SOUS l'Overlay, seul endroit où
/// `Overlay.of` trouve le théâtre) déclenche `GlassToast.show` hors du
/// cycle de build, puis se retire. Mesuré empiriquement : le contexte du
/// `NavigatorState` lui-même ne trouve PAS l'Overlay (son marqueur de
/// théâtre n'existe que sous chaque entrée) — l'entrée amorce est le seul
/// chemin honnête sans coupler la feature aux écrans.
library;

import 'dart:async';

import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Écouteur racine : rend [child] et observe les téléchargements en tâche
/// de fond.
class DownloadToastListener extends ConsumerStatefulWidget {
  /// Enveloppe [child] et démarre l'observation au montage.
  const DownloadToastListener({
    super.key,
    this.navigatorKey,
    required this.child,
  });

  /// Clé du `Navigator` racine (celui servi par le routeur) : l'Overlay où
  /// les toasts sont insérées. Sans elle, aucune toast n'est affichée.
  final GlobalKey<NavigatorState>? navigatorKey;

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
          _showToast(_singleCompletedMessage, GlassToastType.success);
        case SongDownloadStatus.downloaded:
          completedThisSweep += 1;
        case SongDownloadStatus.failed:
          failedThisSweep += 1;
          _showToast(_failedMessage, GlassToastType.error);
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
          GlassToastType.success,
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

  /// Affiche [message] via `GlassToast.show` sur l'Overlay racine du
  /// `Navigator` servi par [DownloadToastListener.navigatorKey].
  ///
  /// Le listener n'a aucun contexte sous l'Overlay : une entrée amorce
  /// zéro-étendue est insérée dans l'Overlay ; son `builder` — construit
  /// SOUS le théâtre, seul endroit où `Overlay.of` trouve le marqueur de
  /// l'Overlay — déclenche l'affichage dans une microtâche (jamais pendant
  /// le build : `insert` fait un `setState`) puis l'entrée se retire.
  void _showToast(String message, GlassToastType type) {
    final overlay = widget.navigatorKey?.currentState?.overlay;
    if (overlay == null) return;
    late final OverlayEntry entry;
    entry = OverlayEntry(
      opaque: false,
      builder: (context) {
        scheduleMicrotask(() {
          GlassToast.show(context, message: message, type: type);
          // La toast vit sa propre vie (auto-retrait du package) ; l'amorce
          // se retire dès son travail accompli.
          if (entry.mounted) entry.remove();
        });
        return const SizedBox.shrink();
      },
    );
    overlay.insert(entry);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
