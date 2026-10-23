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

  /// Handle de rejet de la toast en cours (propriété du listener —
  /// `GlassToast.show` retourne la fermeture : appelée exactement une fois,
  /// par le remplacement de [_showToast] ou par le minuteur de vie).
  void Function()? _toastDismissal;

  /// Minuteur de fin de vie de la toast en cours (la durée vaut zéro côté
  /// package : le listener est l'unique maître de son retrait).
  Timer? _toastTimer;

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
    // Propriété exclusive : la toast en cours est retirée avec le listener
    // (jamais d'entry orpheline dans l'Overlay après démontage).
    _toastTimer?.cancel();
    _toastTimer = null;
    final dismissal = _toastDismissal;
    _toastDismissal = null;
    if (dismissal != null) dismissal();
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
  ///
  /// ## UNE seule toast à la fois (correction revue T10)
  ///
  /// Le package 1.14.0 n'a **pas** de file malgré la promesse de sa doc
  /// (« Toasts are automatically queued », vérifié à la source : chaque
  /// `show` insère sa propre entry — deux toasts simultanées se superposent
  /// à la même position). Politique du listener (décision documentée,
  /// balayage T10) : **remplacer** — une toast déjà en cours est fermée par
  /// son propriétaire unique (le listener, qui garde le handle de rejet),
  /// puis la nouvelle la remplace : un échec ne s'empile jamais sur un
  /// succès. Le rejet étant une propriété exclusive (durée zéro côté
  /// package, aucun minuteur du package en concurrence), aucune double
  /// suppression n'est possible.
  ///
  /// La fin de vie est managée ici : `_toastTimer` retire la toast ~3,5 s
  /// après l'affichage (délai du package 3 s + sa durée de retrait 500 ms,
  /// marge tournée). Compromis assumé : pas d'animation de retrait du
  /// package — la fermeture est instantanée, jamais un empilement.
  void _showToast(String message, GlassToastType type) {
    final overlay = widget.navigatorKey?.currentState?.overlay;
    if (overlay == null) return;
    final prior = _toastDismissal;
    final timer = _toastTimer;
    _toastDismissal = null;
    _toastTimer = null;
    if (timer != null) timer.cancel();
    // Propriétaire unique : la toast en cours est fermée AVANT l'insertion
    // de la suivante (jamais deux entries du package à la fois).
    if (prior != null) prior();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      opaque: false,
      builder: (context) {
        scheduleMicrotask(() {
          _toastDismissal = GlassToast.show(
            context,
            message: message,
            type: type,
            duration: Duration.zero,
          );
          _toastTimer = Timer(const Duration(milliseconds: 3500), () {
            final dismissal = _toastDismissal;
            _toastDismissal = null;
            _toastTimer = null;
            dismissal?.call();
          });
          // La toast vit sous [DownloadToastListenerState] (minuteur + handle
          // de rejet propriétaires) ; l'amorce se retire dès son travail
          // accompli.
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
