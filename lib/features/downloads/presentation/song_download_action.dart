/// Téléchargement d'un titre en une icône : une par rangée de la coquille
/// Lucid, et dans « À l'écoute ».
///
/// flèche (à télécharger) → horloge (en file) → anneau (en cours, clic pour
/// annuler) → coche dorée (hors ligne) ; un échec propose de réessayer. La
/// suppression passe par le menu ⋮ : trop facile à déclencher par erreur ici.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class SongDownloadAction extends ConsumerWidget {
  const SongDownloadAction({required this.song, super.key});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(
      downloadsControllerProvider.select((s) => s.statusOf(song.id)),
    );
    final notifier = ref.read(downloadsControllerProvider.notifier);
    void download() => notifier.downloadSong(song);
    AppIcon icon(IconData data, Color color) =>
        AppIcon(data, fontSize: 20, color: color);

    final (tooltip, onPressed, child) = switch (status) {
      SongDownloadStatus.idle => (
        'Télécharger ${song.title}',
        download,
        icon(MingCuteIcons.downloadLine, AppPalette.textSecondary),
      ),
      SongDownloadStatus.queued => (
        'En attente de téléchargement',
        null,
        icon(MingCuteIcons.timeLine, AppPalette.textMuted),
      ),
      SongDownloadStatus.downloading => (
        'Annuler le téléchargement de ${song.title}',
        () => notifier.cancelDownload(song.id),
        _Progress(id: song.id),
      ),
      SongDownloadStatus.downloaded => (
        'Disponible hors ligne',
        null,
        icon(MingCuteIcons.checkCircleFill, Theme.of(context).colorScheme.primary),
      ),
      SongDownloadStatus.failed => (
        'Échec : réessayer le téléchargement de ${song.title}',
        download,
        icon(MingCuteIcons.refresh1Line, AppPalette.error),
      ),
    };

    return IconButton(
      key: const Key('song-download'),
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onPressed,
      icon: AmIconSwap(switchKey: status, child: child),
    );
  }
}

class _Progress extends ConsumerWidget {
  const _Progress({required this.id});

  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fraction = ref.watch(
      downloadsControllerProvider.select((s) => s.progressOf(id)?.fraction),
    );
    return SizedBox.square(
      dimension: 20,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Taille inconnue : l'anneau tourne, sans pourcentage inventé.
          CircularProgressIndicator(
            value: fraction,
            strokeWidth: 2,
            strokeCap: StrokeCap.round,
            color: Theme.of(context).colorScheme.primary,
            backgroundColor: AppPalette.outline,
          ),
          const AppIcon(
            MingCuteIcons.closeLine,
            fontSize: 10,
            color: AppPalette.textPrimary,
          ),
        ],
      ),
    );
  }
}
