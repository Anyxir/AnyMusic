/// Écouteur racine des notifications de téléchargement (refonte 2026-10-20,
/// plan T8 étape F ; refonte AnyMusic E-19..E-21).
///
/// Widget `ConsumerStatefulWidget` monté **au-dessus** du `MaterialApp`
/// (`main.dart`, sous [AutoDownloadListener]) : il observe le contrôleur de
/// la feature téléchargements (`downloadsControllerProvider`) et publie les
/// fins et échecs sur le [amToastBusProvider] — un seul point de
/// couplage UI, la feature ne s'affiche jamais elle-même depuis ses
/// machines à états. Le [AmToastPortal] monté dans le `builder` du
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

import 'package:anymusic/core/toast/am_toast.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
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
    // Dès le lancement, chaque liste sait quels titres sont déjà hors ligne.
    Future<void>.microtask(() {
      if (mounted) ref.read(downloadsControllerProvider.notifier).load();
    });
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
          // Succès direct, hors file : titre et pochette relus du dépôt.
          _showToast(
            _singleCompletedMessage,
            AmToastVariant.success,
            track: next.tracks.where((t) => t.id == id).firstOrNull,
          );
        case SongDownloadStatus.downloaded:
          completedThisSweep += 1;
        case SongDownloadStatus.failed:
          failedThisSweep += 1;
          _showToast(
            _failedMessage,
            AmToastVariant.error,
            description: switch (next.errorOf(id)) {
              final failure? => downloadErrorMessage(failure),
              null => null,
            },
          );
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
          AmToastVariant.success,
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

  /// Publie [message] sur le bus des toasts AnyMusic (E-19 : transport
  /// découplé, le portail rend).
  ///
  /// ## UNE seule toast à la fois (politique conservée de la revue T10)
  ///
  /// Toutes les émissions partagent l'id stable [_toastId] : le
  /// [AmToastPortal] retire l'entrée vivante à chaque émission
  /// (`_onToast` remplace au même id) — un échec ne s'empile jamais sur un
  /// succès. La durée de vie (3 s, E-20) et le retrait sont maîtrisés par
  /// le portail ; le listener n'a plus de minuteur ni de handle de rejet.
  void _showToast(
    String message,
    AmToastVariant variant, {
    DownloadedTrack? track,
    String? description,
  }) {
    ref
        .read(amToastBusProvider)
        .emit(
          AmToastEvent(
            id: _toastId,
            message: message,
            variant: variant,
            description: track == null
                ? description
                : [
                    track.title,
                    if (track.artists.isNotEmpty) track.artists.join(', '),
                  ].join(' · '),
            leading: track == null
                ? null
                : SongCover(url: track.coverUrl, size: kAmToastArtwork),
          ),
        );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
