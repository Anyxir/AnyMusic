/// Écran de gestion des téléchargements (Phase D, tâche 4 + refonte
/// 2026-10-20, tâche 8 — « liste, suppression, espace utilisé » puis « file
/// (done/total + annuler), pochette/métadonnées, mention fichiers privés »).
///
/// Consomme [downloadsControllerProvider] : la liste provient du dépôt (le
/// disque fait foi), l'espace affiché est celui mesuré ([DownloadsState
/// .bytesUsed], `null` → « — », jamais deviné), la suppression passe par
/// le contrôleur ; de même, la **file** affichée est celle du contrôleur
/// ([DownloadsState.queue], traités / demandés + annulation). Un dépôt
/// vide est un **état vide explicite** ([StateView.empty]) — aucun contenu
/// inventé — et tout échec global de gestion est rendu en bandeau
/// ([FailureBanner], homogène avec les playlists), jamais silencieux.
///
/// Sémantique et cibles : chaque suppression est un rôle `button` avec
/// libellé « action + morceau », cible ≥ 44 px ; largeurs 360 / 800 / 1440
/// px sans débordement (liste en slivers, cartes fluides) ; aucune
/// animation ajoutée — `disableAnimations` laisse l'écran identique.
library;

import 'dart:async';

import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/shared/widgets/failure_banner.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:anymusic/shared/icons/app_icon.dart';

/// Écran de gestion — route `/downloads`.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  @override
  void initState() {
    super.initState();
    // Première ouverture : le disque fait foi, il est lu dès le montage —
    // l'écran n'affiche jamais une liste héritée d'une autre vue.
    Future<void>.microtask(() {
      if (mounted) {
        unawaited(ref.read(downloadsControllerProvider.notifier).load());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final state = ref.watch(downloadsControllerProvider);
    final notifier = ref.read(downloadsControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    // Chrome T6 : le Scaffold/AppBar ont disparu (ils vivent sur la
    // coquille) — l'écran est un contenu nu (pull-to-refresh + slivers).
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: RefreshIndicator(
          onRefresh: notifier.load,
          child: CustomScrollView(
            slivers: [
              // Échec global de gestion rendu dès qu'une liste est affichée
              // (retrait raté…) : homogénéité avec le bandeau des playlists —
              // jamais d'échec silencieux. En dépôt vide, c'est
              // l'erreur pleine page ci-dessous qui porte le message (aucun
              // doublon).
              if (state.failure != null && state.tracks.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      tokens.spaceMd,
                      tokens.spaceMd,
                      tokens.spaceMd,
                      0,
                    ),
                    child: FailureBanner(
                      key: const Key('downloads-failure'),
                      message: downloadErrorMessage(state.failure!),
                      messageKey: const Key('downloads-failure-message'),
                    ),
                  ),
                ),
              // File en cours (tâche 4 : done/total + annulation) : publiée
              // par le contrôleur, visible même quand le dépôt n'a encore
              // rien listé — jamais un indicateur résiduel (le contrôleur
              // purgera l'état à la levée de la file).
              if (state.queue != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      tokens.spaceMd,
                      tokens.spaceMd,
                      tokens.spaceMd,
                      0,
                    ),
                    child: _QueueIndicator(queue: state.queue!),
                  ),
                ),
              // Espace utilisé : la valeur mesurée, jamais estimée ; `null`
              // (pas encore lu) affiche « — » plutôt que zéro inventé.
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(tokens.spaceMd),
                  child: Text(
                    state.bytesUsed == null
                        ? 'Espace utilisé : —'
                        : 'Espace utilisé : ${formatDownloadBytes(state.bytesUsed!)}',
                    key: const Key('downloads-bytes'),
                    style: textTheme.bodyMedium?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ),
              // Note de stockage privé : l'écran le dit, en toutes lettres,
              // quel que soit l'état du dépôt.
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    tokens.spaceMd,
                    tokens.spaceSm,
                    tokens.spaceMd,
                    0,
                  ),
                  child: Text(
                    downloadPrivateStorageNote,
                    key: const Key('downloads-private-note'),
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
              ),
              if (state.isLoading && state.tracks.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: StateView.loading(
                    label: 'Chargement des téléchargements…',
                  ),
                )
              else if (state.failure != null && state.tracks.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: StateView.error(
                    key: const Key('downloads-error'),
                    message: downloadErrorMessage(state.failure!),
                    onRetry: notifier.load,
                  ),
                )
              else if (state.tracks.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: StateView.empty(
                    key: Key('downloads-empty'),
                    title: 'Aucun téléchargement',
                    message: 'Téléchargez un morceau depuis la Recherche pour l’écouter hors-ligne.',
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: tokens.spaceMd),
                  sliver: SliverList.separated(
                    itemCount: state.tracks.length,
                    separatorBuilder: (_, _) =>
                        SizedBox(height: tokens.spaceSm),
                    itemBuilder: (context, index) => AmEntrance(
                      index: index,
                      id: 'download-${state.tracks[index].id}',
                      child: _DownloadedTrackTile(track: state.tracks[index]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Carte d'un morceau téléchargé (refonte T8, étape D) : la tuile commune
/// [SongTile] (pochette, titre, artistes, album, année, durée) portée par
/// la conversion partagée du domaine [`DownloadedTrackToSong.toSong`, sans
/// résolution] — l'écran de gestion ajoute qualité · taille réelle et la
/// suppression (libellé explicite, cible ≥ 44 px). La lecture reste le
/// chemin du lecteur : aucune cible fantôme ici (la ligne ne promet pas ce
/// qu'elle ne fait pas).
///
/// Les lignes d'une même liste partagent la clé constante `downloads-item`,
/// la section progresse par index — l'enveloppe [Padding] non clé-unique
/// garde chaque carte sans jumeau sous son parent direct.
class _DownloadedTrackTile extends ConsumerWidget {
  const _DownloadedTrackTile({required this.track});

  final DownloadedTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: EdgeInsets.zero,
      child: Card(
        key: const Key('downloads-item'),
        color: tokens.surfaceGlass,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: EdgeInsets.all(tokens.spaceXs),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SongTile(
                song: track.toSong(),
                // E-24 : clic droit + bouton ⋮, 4 actions reelles.
                onOpenMenu: (position, preferBelow) => openSongRowMenu(
                  context,
                  song: track.toSong(),
                  position: position,
                  preferBelow: preferBelow,
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${track.qualityLabel} · ${formatDownloadBytes(track.bytes)}',
                      key: const Key('downloads-qualities'),
                      style: textTheme.bodyMedium?.copyWith(
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: 'Supprimer le téléchargement de ${track.title}',
                    child: AmPressScale(
                      child: IconButton(
                        key: const Key('downloads-remove'),
                        tooltip: 'Supprimer le téléchargement',
                        style: IconButton.styleFrom(
                          // Plancher de cible ≥ 44 px sous Windows (densité
                          // compacte).
                          minimumSize: const Size(44, 44),
                          visualDensity: VisualDensity.standard,
                        ),
                        onPressed: () => ref
                            .read(downloadsControllerProvider.notifier)
                            .removeDownload(track.id),
                        icon: const AppIcon(MingCuteIcons.deleteLine),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Indicateur de file sur l'écran de gestion (refonte T8) : compteurs
/// **réels** publiés par le contrôleur (traités / demandés, jamais de
/// pourcentage inventé), annulation ≥ 44 px, sémantique « action + zone » —
/// même pattern que l'indicateur du détail playlist, clé propre à cette
/// surface.
class _QueueIndicator extends ConsumerWidget {
  const _QueueIndicator({required this.queue});

  /// État de la file publié par le contrôleur downloads.
  final DownloadQueueState queue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    return Row(
      key: const Key('downloads-queue'),
      children: [
        AppIcon(
          MingCuteIcons.downloadFill,
          color: tokens.goldAccent,
          semanticsLabel:
              'Téléchargement en file : ${queue.done} sur ${queue.total}',
        ),
        SizedBox(width: tokens.spaceSm),
        Expanded(
          child: Text(
            'File de téléchargement : ${queue.done} sur ${queue.total}',
            key: const Key('downloads-queue-status'),
            style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          ),
        ),
        Semantics(
          key: const Key('downloads-queue-cancel-semantics'),
          button: true,
          label: 'Annuler la file de téléchargement',
          child: AmPressScale(
            child: IconButton(
              key: const Key('downloads-queue-cancel'),
              tooltip: 'Annuler la file de téléchargement',
              style: IconButton.styleFrom(
                // Plancher de cible ≥ 44 px sous Windows (densité compacte).
                minimumSize: const Size(44, 44),
                visualDensity: VisualDensity.standard,
              ),
              onPressed: () =>
                  ref.read(downloadsControllerProvider.notifier).cancelQueue(),
              icon: AppIcon(
                MingCuteIcons.closeCircleLine,
                color: tokens.errorColor,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
