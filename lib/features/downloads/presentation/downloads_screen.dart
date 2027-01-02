/// Page « Téléchargements » : les titres présents sur l'appareil, l'espace
/// qu'ils prennent, ce qui est en train d'arriver.
///
/// Tout vient de [downloadsControllerProvider], donc du disque : liste,
/// taille mesurée (« — » tant qu'elle n'est pas lue), avancement. Bannière et
/// tableau dans la coquille Lucid, en-tête compact et tuiles ailleurs.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlist_playback.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/failure_banner.dart';
import 'package:anymusic/shared/widgets/lucid_cards.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Route `/downloads`.
class DownloadsScreen extends ConsumerStatefulWidget {
  const DownloadsScreen({super.key});

  @override
  ConsumerState<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends ConsumerState<DownloadsScreen> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Le disque fait foi : relu à chaque ouverture.
    Future<void>.microtask(() {
      if (mounted) {
        unawaited(ref.read(downloadsControllerProvider.notifier).load());
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // La progression d'un transfert a son propre abonné ([_Transfers]) : la
    // page ne se reconstruit pas à chaque pourcent.
    final (tracks, bytes, loading, failure) = ref.watch(
      downloadsControllerProvider.select(
        (s) => (s.tracks, s.bytesUsed, s.isLoading, s.failure),
      ),
    );
    final notifier = ref.read(downloadsControllerProvider.notifier);
    final lucid = LucidShellScope.isActive(context);
    final songs = [for (final t in tracks) t.toSong()];
    final gutter = lucid ? AppSpacing.lg : AppSpacing.md;

    final size = bytes == null ? '—' : formatDownloadBytes(bytes);
    final meta = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          switch (tracks.length) {
            0 => size,
            1 => '1 titre · $size',
            final n => '$n titres · $size',
          },
          key: const Key('downloads-bytes'),
          style: AppText.bodyStrong.copyWith(color: AppPalette.textSecondary),
        ),
        Text(
          downloadPrivateStorageNote,
          key: const Key('downloads-private-note'),
          style: AppText.meta,
        ),
      ],
    );

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: lucid
            ? LucidPageBanner(
                imageUrl: songs
                    .map((s) => s.coverUrl)
                    .where((u) => u != null && u.isNotEmpty)
                    .firstOrNull,
                artwork: const _Emblem(size: LucidPageBanner.artworkSide),
                overline: 'Hors ligne',
                title: Text(
                  'Téléchargements',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: LucidPageBanner.titleStyle('Téléchargements'),
                ),
                meta: meta,
                scroll: _scroll,
              )
            : Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: Row(
                  children: [
                    const _Emblem(size: 72),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(child: meta),
                    if (songs.isNotEmpty) _PlayAll(songs: songs),
                  ],
                ),
              ),
      ),
      // Un retrait raté se dit au-dessus de la liste ; sans liste, c'est
      // l'erreur pleine page qui porte le message.
      if (failure != null && tracks.isNotEmpty)
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, AppSpacing.md),
          sliver: SliverToBoxAdapter(
            child: FailureBanner(
              key: const Key('downloads-failure'),
              message: downloadErrorMessage(failure),
              messageKey: const Key('downloads-failure-message'),
            ),
          ),
        ),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        sliver: const SliverToBoxAdapter(child: _Transfers()),
      ),
      if (loading && tracks.isEmpty)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: StateView.loading(label: 'Chargement des téléchargements…'),
        )
      else if (failure != null && tracks.isEmpty)
        SliverFillRemaining(
          hasScrollBody: false,
          child: StateView.error(
            key: const Key('downloads-error'),
            message: downloadErrorMessage(failure),
            onRetry: notifier.load,
          ),
        )
      else if (tracks.isEmpty)
        const SliverFillRemaining(
          hasScrollBody: false,
          child: StateView.empty(
            key: Key('downloads-empty'),
            title: 'Aucun téléchargement',
            message:
                'La flèche à côté d’un titre le garde sur cet appareil, '
                'pour l’écouter sans connexion.',
          ),
        )
      else if (lucid) ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.lg,
          ),
          sliver: SliverToBoxAdapter(
            child: Align(
              alignment: Alignment.centerLeft,
              child: _PlayAll(songs: songs),
            ),
          ),
        ),
        LucidSongTable(
          detailLabel: 'Fichier',
          sliver: SliverFixedExtentList.builder(
            itemExtent: LucidSongRow.height,
            itemCount: tracks.length,
            itemBuilder: (context, i) => LucidSongRow(
              key: ValueKey(tracks[i].id),
              song: songs[i],
              index: i,
              entranceId: 'download-${tracks[i].id}',
              detail: _fileLabel(tracks[i]),
              onPlay: () => _play(songs, i),
              action: LucidAction(
                key: const Key('downloads-remove'),
                icon: MingCuteIcons.deleteLine,
                size: 20,
                tooltip: 'Supprimer le téléchargement',
                onPressed: () =>
                    unawaited(notifier.removeDownload(tracks[i].id)),
              ),
            ),
          ),
        ),
      ] else
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          sliver: SliverList.builder(
            itemCount: tracks.length,
            itemBuilder: (context, i) => AmEntrance(
              index: i,
              id: 'download-${tracks[i].id}',
              child: _TrackTile(
                track: tracks[i],
                onPlay: () => _play(songs, i),
              ),
            ),
          ),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xl)),
    ];

    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: RefreshIndicator(
          onRefresh: notifier.load,
          child: CustomScrollView(controller: _scroll, slivers: slivers),
        ),
      ),
    );
  }

  void _play(List<Song> songs, int index) => unawaited(
    ref
        .read(playerControllerProvider.notifier)
        .setQueue(songs, startIndex: index),
  );
}

String _fileLabel(DownloadedTrack track) =>
    '${track.qualityLabel} · ${formatDownloadBytes(track.bytes)}';

/// Emblème de la page, frère du cœur des « Titres aimés ».
class _Emblem extends StatelessWidget {
  const _Emblem({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      borderRadius: AppRadius.brMd,
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppPalette.goldBright, AppPalette.goldDeep, Color(0xFF3A2A0C)],
      ),
    ),
    child: Center(
      child: ExcludeSemantics(
        child: AppIcon(
          MingCuteIcons.download2Fill,
          fontSize: size * 0.42,
          color: AppPalette.textPrimary,
        ),
      ),
    ),
  );
}

/// Lecture de tous les titres téléchargés, dans l'ordre de la liste.
class _PlayAll extends ConsumerWidget {
  const _PlayAll({required this.songs});

  final List<Song> songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (current, playing) = ref.watch(
      playerControllerProvider.select(
        (s) => (isQueueCurrent(s, songs), s.status == PlayerStatus.playing),
      ),
    );
    final player = ref.read(playerControllerProvider.notifier);
    return LucidPlayButton(
      key: const Key('downloads-play'),
      playing: current && playing,
      label: current && playing
          ? 'Mettre en pause'
          : 'Lire les téléchargements',
      onPressed: () => unawaited(
        current ? player.togglePlayPause() : player.setQueue(songs),
      ),
    );
  }
}

/// Transferts en cours : la file (traités sur demandés, annulable), ou les
/// titres demandés un par un. Rien quand rien n'arrive.
class _Transfers extends ConsumerWidget {
  const _Transfers();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (queue, running, fraction) = ref.watch(
      downloadsControllerProvider.select((s) {
        final active = [
          for (final e in s.songStates.entries)
            if (e.value.status == SongDownloadStatus.downloading)
              s.progressOf(e.key)?.fraction,
        ];
        final queue = s.queue;
        if (queue != null) {
          final id = queue.currentId;
          final part = id == null ? null : s.progressOf(id)?.fraction;
          return (
            queue,
            active.length,
            (queue.done + (part ?? 0)) / queue.total,
          );
        }
        // Une taille inconnue rend l'ensemble inconnu.
        final known = active.nonNulls;
        return (
          null,
          active.length,
          active.isEmpty || known.length < active.length
              ? null
              : known.reduce((a, b) => a + b) / active.length,
        );
      }),
    );
    if (queue == null && running == 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: GlassPanel(
        key: Key(queue == null ? 'downloads-running' : 'downloads-queue'),
        borderRadius: AppRadius.brMd,
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.xs,
          AppSpacing.xs,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTarget),
          child: Row(
            children: [
              const AppIcon(
                MingCuteIcons.download2Line,
                fontSize: 20,
                color: AppPalette.gold,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      queue != null
                          ? 'File de téléchargement : '
                                '${queue.done} sur ${queue.total}'
                          : running == 1
                          ? 'Un titre en cours de téléchargement'
                          : '$running titres en cours de téléchargement',
                      key: const Key('downloads-queue-status'),
                      style: AppText.bodyStrong,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    LinearProgressIndicator(
                      value: fraction,
                      minHeight: 4,
                      borderRadius: const BorderRadius.all(Radius.circular(2)),
                      color: AppPalette.gold,
                      backgroundColor: AppPalette.divider,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (queue != null)
                Semantics(
                  key: const Key('downloads-queue-cancel-semantics'),
                  button: true,
                  label: 'Annuler la file de téléchargement',
                  child: IconButton(
                    key: const Key('downloads-queue-cancel'),
                    tooltip: 'Annuler la file de téléchargement',
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(AppSizes.minTarget),
                      visualDensity: VisualDensity.standard,
                    ),
                    onPressed: () => ref
                        .read(downloadsControllerProvider.notifier)
                        .cancelQueue(),
                    icon: const AppIcon(
                      MingCuteIcons.closeLine,
                      fontSize: 20,
                      color: AppPalette.textSecondary,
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

/// Titre téléchargé hors de la coquille de bureau (téléphone).
class _TrackTile extends ConsumerWidget {
  const _TrackTile({required this.track, required this.onPlay});

  final DownloadedTrack track;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = track.toSong();
    return Column(
      key: const Key('downloads-item'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SongTile(
          song: song,
          onPlay: onPlay,
          onOpenMenu: (anchor) =>
              openSongRowMenu(context, song: song, anchor: anchor),
          trailing: Semantics(
            button: true,
            label: 'Supprimer le téléchargement de ${track.title}',
            child: AmPressScale(
              child: IconButton(
                key: const Key('downloads-remove'),
                tooltip: 'Supprimer le téléchargement',
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(AppSizes.minTarget),
                  visualDensity: VisualDensity.standard,
                ),
                onPressed: () => unawaited(
                  ref
                      .read(downloadsControllerProvider.notifier)
                      .removeDownload(track.id),
                ),
                icon: const AppIcon(
                  MingCuteIcons.deleteLine,
                  fontSize: 20,
                  color: AppPalette.textSecondary,
                ),
              ),
            ),
          ),
        ),
        // Aligné sur le titre, sous la pochette de 40 px.
        Padding(
          padding: const EdgeInsets.only(left: 52, bottom: AppSpacing.sm),
          child: Text(
            _fileLabel(track),
            key: const Key('downloads-qualities'),
            style: AppText.meta,
          ),
        ),
      ],
    );
  }
}
