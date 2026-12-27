/// Menu d'actions d'un morceau : bouton ⋮ et clic droit, le même partout.
///
/// Un seul panneau de verre, ouvert contre ce qui l'a appelé : sous le
/// bouton ⋮, ou au pointeur pour un clic droit. Il bascule au-dessus ou vers
/// la gauche quand la place manque.
///
/// Cinq actions, branchées sur les providers :
/// - « Lire ensuite » / « Ajouter à la file d'attente » → [PlayerNotifier] ;
/// - « J'aime » → `PlaylistsNotifier.toggleLike` ;
/// - « Ajouter à la playlist » → [showAddToPlaylistSheet] ;
/// - « Télécharger », annuler, réessayer ou supprimer selon l'état →
///   [DownloadsNotifier].
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/add_to_playlist_sheet.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _SongAction { playNext, addToQueue, toggleLike, addToPlaylist, download }

const double _itemHeight = AppSizes.minTarget;
const double _padding = AppSpacing.xs;
const double _dividerHeight = 9;

/// Taille du panneau. Fixe : la place disponible se juge avant l'ouverture.
@visibleForTesting
const Size songMenuSize = Size(
  264,
  _itemHeight * 5 + _dividerHeight + _padding * 2,
);

/// Rectangle à l'écran du widget de [context], pour ancrer le menu dessus.
Rect globalRectOf(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Ouvre le menu de [song] contre [anchor] (coordonnées globales) : le
/// rectangle du bouton, ou un rectangle vide au pointeur. Se termine à la
/// fermeture du menu.
Future<void> openSongRowMenu(
  BuildContext context, {
  required Song song,
  required Rect anchor,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final player = container.read(playerControllerProvider.notifier);
  final playlists = container.read(playlistsControllerProvider.notifier);
  final downloads = container.read(downloadsControllerProvider.notifier);
  SongDownloadStatus status() =>
      container.read(downloadsControllerProvider).statusOf(song.id);

  // Navigateur racine : celui de la coquille n'occupe que la vue centrale,
  // le menu y serait décalé et coupé par ses bords.
  final navigator = Navigator.of(context, rootNavigator: true);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;

  final action = await navigator.push(
    _SongMenuRoute(
      songTitle: song.title,
      liked: playlists.isLiked(song),
      download: status(),
      anchor: anchor.shift(-overlay.localToGlobal(Offset.zero)),
      duration: AppMotion.of(context, AppMotion.fast),
    ),
  );

  switch (action) {
    case _SongAction.playNext:
      player.playNext(song);
    case _SongAction.addToQueue:
      player.addToQueue(song);
    case _SongAction.toggleLike:
      unawaited(playlists.toggleLike(song));
    case _SongAction.addToPlaylist:
      if (context.mounted) {
        unawaited(showAddToPlaylistSheet(context, song: song));
      }
    case _SongAction.download:
      // Relu ici : l'état a pu changer pendant que le menu était ouvert.
      switch (status()) {
        case SongDownloadStatus.idle || SongDownloadStatus.failed:
          unawaited(downloads.downloadSong(song));
        case SongDownloadStatus.downloading:
          downloads.cancelDownload(song.id);
        case SongDownloadStatus.downloaded:
          unawaited(downloads.removeDownload(song.id));
        case SongDownloadStatus.queued:
      }
    case null:
  }
}

class _SongMenuRoute extends PopupRoute<_SongAction> {
  _SongMenuRoute({
    required this.songTitle,
    required this.liked,
    required this.download,
    required this.anchor,
    required this.duration,
  });

  final String songTitle;
  final bool liked;
  final SongDownloadStatus download;
  final Rect anchor;
  final Duration duration;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => 'Fermer le menu';

  @override
  Duration get transitionDuration => duration;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => LayoutBuilder(
    builder: (context, constraints) {
      final safe = MediaQuery.paddingOf(context);
      final bounds = Rect.fromLTRB(
        safe.left + AppSpacing.sm,
        safe.top + AppSpacing.sm,
        constraints.maxWidth - safe.right - AppSpacing.sm,
        constraints.maxHeight - safe.bottom - AppSpacing.sm,
      );
      // Un clic droit s'ouvre au pointeur, un bouton laisse un filet d'air.
      final gap = anchor.isEmpty ? 0.0 : AppSpacing.xs;
      final toLeft = anchor.left + songMenuSize.width > bounds.right;
      final above = anchor.bottom + gap + songMenuSize.height > bounds.bottom;
      final left = toLeft ? anchor.right - songMenuSize.width : anchor.left;
      final top = above
          ? anchor.top - gap - songMenuSize.height
          : anchor.bottom + gap;

      return Stack(
        children: [
          Positioned(
            left: left.clamp(
              bounds.left,
              math.max(bounds.left, bounds.right - songMenuSize.width),
            ),
            top: top.clamp(
              bounds.top,
              math.max(bounds.top, bounds.bottom - songMenuSize.height),
            ),
            width: songMenuSize.width,
            height: songMenuSize.height,
            child: FadeTransition(
              opacity: animation.drive(CurveTween(curve: AppMotion.enter)),
              // Le panneau se déplie depuis le coin qui touche l'ancre.
              child: ScaleTransition(
                scale: animation.drive(
                  Tween<double>(
                    begin: 0.94,
                    end: 1,
                  ).chain(CurveTween(curve: AppMotion.enter)),
                ),
                alignment: Alignment(toLeft ? 1 : -1, above ? 1 : -1),
                child: _SongMenuPanel(
                  songTitle: songTitle,
                  liked: liked,
                  download: download,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _SongMenuPanel extends StatelessWidget {
  const _SongMenuPanel({
    required this.songTitle,
    required this.liked,
    required this.download,
  });

  final String songTitle;
  final bool liked;
  final SongDownloadStatus download;

  @override
  Widget build(BuildContext context) => Semantics(
    scopesRoute: true,
    namesRoute: true,
    explicitChildNodes: true,
    label: 'Actions pour $songTitle',
    child: DecoratedBox(
      key: const Key('song-menu'),
      decoration: const BoxDecoration(
        borderRadius: AppRadius.brLg,
        boxShadow: AppElevation.strong,
      ),
      child: ClipRRect(
        borderRadius: AppRadius.brLg,
        // Flou propre au menu : il passe sur du texte, contrairement aux
        // panneaux de la coquille posés sur un fond déjà flouté.
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            padding: const EdgeInsets.all(_padding),
            color: const Color(0xD91A1A1D),
            foregroundDecoration: BoxDecoration(
              borderRadius: AppRadius.brLg,
              border: Border.all(color: AppGlass.rim),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  const _Item(
                    action: _SongAction.playNext,
                    icon: MingCuteIcons.playLine,
                    label: 'Lire ensuite',
                  ),
                  const _Item(
                    action: _SongAction.addToQueue,
                    icon: MingCuteIcons.addLine,
                    label: "Ajouter à la file d'attente",
                  ),
                  const Divider(
                    height: _dividerHeight,
                    thickness: 1,
                    indent: AppSpacing.md,
                    endIndent: AppSpacing.md,
                    color: AppPalette.divider,
                  ),
                  _Item(
                    action: _SongAction.toggleLike,
                    icon: liked
                        ? MingCuteIcons.heartFill
                        : MingCuteIcons.heartLine,
                    iconColor: liked ? AppPalette.gold : null,
                    label: liked ? 'Retirer des favoris' : "J'aime",
                  ),
                  const _Item(
                    action: _SongAction.addToPlaylist,
                    icon: MingCuteIcons.addCircleLine,
                    label: 'Ajouter à la playlist',
                  ),
                  switch (download) {
                    SongDownloadStatus.idle => const _Item(
                      action: _SongAction.download,
                      icon: MingCuteIcons.downloadLine,
                      label: 'Télécharger',
                    ),
                    SongDownloadStatus.queued => const _Item(
                      action: null,
                      icon: MingCuteIcons.timeLine,
                      label: 'En attente de téléchargement',
                    ),
                    SongDownloadStatus.downloading => const _Item(
                      action: _SongAction.download,
                      icon: MingCuteIcons.closeCircleLine,
                      label: 'Annuler le téléchargement',
                    ),
                    SongDownloadStatus.downloaded => const _Item(
                      action: _SongAction.download,
                      icon: MingCuteIcons.deleteLine,
                      label: 'Supprimer le téléchargement',
                    ),
                    SongDownloadStatus.failed => const _Item(
                      action: _SongAction.download,
                      icon: MingCuteIcons.refresh1Line,
                      label: 'Réessayer le téléchargement',
                    ),
                  },
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Item extends StatelessWidget {
  const _Item({
    required this.action,
    required this.icon,
    required this.label,
    this.iconColor,
  });

  /// `null` : simple information, sans effet.
  final _SongAction? action;
  final IconData icon;
  final String label;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) => Semantics(
    button: action != null,
    child: InkWell(
      onTap: action == null ? null : () => Navigator.pop(context, action),
      borderRadius: AppRadius.brMd,
      hoverColor: const Color(0x1FF5F2EC),
      focusColor: const Color(0x1FF5F2EC),
      highlightColor: AppPalette.goldSubtle,
      splashColor: AppPalette.goldFaint,
      child: SizedBox(
        height: _itemHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              ExcludeSemantics(
                child: AppIcon(
                  icon,
                  fontSize: 20,
                  color: iconColor ?? AppPalette.textSecondary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.bodyStrong,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
