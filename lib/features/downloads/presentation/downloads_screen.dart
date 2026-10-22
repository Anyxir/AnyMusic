/// Écran de gestion des téléchargements (Phase D, tâche 4 — décision
/// commanditaire : « écran de gestion : liste, suppression, espace utilisé »).
///
/// Consomme [downloadsControllerProvider] : la liste provient du dépôt (le
/// disque fait foi), l'espace affiché est celui mesuré ([DownloadsState
/// .bytesUsed], `null` → « — », jamais deviné), et la suppression passe par
/// le contrôleur. Un dépôt vide est un **état vide explicite** ([StateView
/// .empty]) — aucun contenu inventé — et tout échec global de gestion
/// est rendu en bandeau ([FailureBanner], homogène avec les playlists),
/// jamais silencieux.
///
/// Sémantique et cibles : chaque suppression est un rôle `button` avec
/// libellé « action + morceau », cible ≥ 44 px ; largeurs 360 / 800 / 1440
/// px sans débordement (liste en slivers, cartes fluides) ; aucune
/// animation ajoutée — `disableAnimations` laisse l'écran identique.
library;

import 'dart:async';

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/shared/widgets/failure_banner.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
                    itemBuilder: (context, index) =>
                        _DownloadedTrackTile(track: state.tracks[index]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Carte d'un morceau téléchargé : titre, artistes, qualité, taille réelle,
/// suppression avec libellé explicite (jamais une icône nue).
class _DownloadedTrackTile extends ConsumerWidget {
  const _DownloadedTrackTile({required this.track});

  final DownloadedTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    return Card(
      key: const Key('downloads-item'),
      color: tokens.surfaceGlass,
      child: ListTile(
        leading: Icon(Icons.music_note, color: tokens.goldAccent),
        title: Text(
          track.title,
          style: textTheme.bodyLarge?.copyWith(color: tokens.textPrimary),
        ),
        subtitle: Text(
          '${track.artists.join(', ')} · ${track.qualityLabel} · '
          '${formatDownloadBytes(track.bytes)}',
          style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
        ),
        trailing: Semantics(
          button: true,
          label: 'Supprimer le téléchargement de ${track.title}',
          child: IconButton(
            key: const Key('downloads-remove'),
            tooltip: 'Supprimer le téléchargement',
            style: IconButton.styleFrom(
              // Plancher de cible ≥ 44 px sous Windows (densité compacte).
              minimumSize: const Size(44, 44),
              visualDensity: VisualDensity.standard,
            ),
            onPressed: () => ref
                .read(downloadsControllerProvider.notifier)
                .removeDownload(track.id),
            icon: const Icon(Icons.delete_outline),
          ),
        ),
      ),
    );
  }
}
