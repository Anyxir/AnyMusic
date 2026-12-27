/// Tableau de morceaux de la coquille Lucid : en-tête de colonnes et rangées
/// denses, sans carte autour de chaque titre.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/presentation/song_download_action.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/song_like_button.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/play_glyph.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_metadata_line.dart'
    show formatSongDuration;
import 'package:anymusic/shared/widgets/song_row_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const double _indexWidth = 44;
const double _actionWidth = 40;
const double _durationWidth = 56;

/// Largeur de rangée à partir de laquelle l'album a sa colonne.
const double _albumMinWidth = 560;

/// Icône d'action discrète, qui s'éclaire et grossit au survol.
class LucidAction extends StatefulWidget {
  const LucidAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
    this.color,
    this.size = 24,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double size;

  @override
  State<LucidAction> createState() => _LucidActionState();
}

class _LucidActionState extends State<LucidAction> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: widget.tooltip,
    onPressed: widget.onPressed,
    onHover: (v) => setState(() => _hover = v),
    visualDensity: VisualDensity.compact,
    icon: AnimatedScale(
      scale: _hover ? 1.12 : 1,
      duration: AppMotion.of(context, AppMotion.normal),
      curve: Curves.easeOutBack,
      child: AppIcon(
        widget.icon,
        fontSize: widget.size,
        color: widget.onPressed == null
            ? AppPalette.textMuted
            : widget.color ??
                  (_hover ? AppPalette.textPrimary : AppPalette.textSecondary),
      ),
    ),
  );
}

/// Cadre du tableau : contour, en-tête, puis [sliver] (les rangées).
class LucidSongTable extends StatelessWidget {
  const LucidSongTable({
    required this.sliver,
    super.key,
    this.detailLabel = 'Album',
  });

  final Widget sliver;

  /// Titre de la colonne [LucidSongRow.detail].
  final String detailLabel;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
    sliver: DecoratedSliver(
      decoration: BoxDecoration(
        color: const Color(0x33101012),
        borderRadius: AppRadius.brMd,
        border: Border.all(color: AppGlass.rim),
      ),
      sliver: SliverPadding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(child: _Header(detailLabel)),
            sliver,
          ],
        ),
      ),
    ),
  );
}

class _Header extends StatelessWidget {
  const _Header(this.detailLabel);

  final String detailLabel;

  @override
  Widget build(BuildContext context) {
    final style = AppText.meta.copyWith(color: AppPalette.textSecondary);
    return ExcludeSemantics(
      child: Container(
        height: 36,
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppPalette.divider)),
        ),
        child: _Columns(
          index: Text('#', style: style),
          title: Text('Titre', style: style),
          album: Text(detailLabel, style: style),
          action: const SizedBox.shrink(),
          duration: const AppIcon(
            MingCuteIcons.timeLine,
            fontSize: 16,
            color: AppPalette.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Colonnes communes à l'en-tête et aux rangées.
class _Columns extends StatelessWidget {
  const _Columns({
    required this.index,
    required this.title,
    required this.album,
    required this.action,
    required this.duration,
  });

  final Widget index;
  final Widget title;
  final Widget album;
  final Widget action;
  final Widget duration;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Row(
      children: [
        SizedBox(
          width: _indexWidth,
          child: Center(child: index),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(flex: 5, child: title),
        if (c.maxWidth >= _albumMinWidth) ...[
          const SizedBox(width: AppSpacing.lg),
          Expanded(flex: 3, child: album),
        ],
        const SizedBox(width: AppSpacing.sm),
        SizedBox(
          width: _actionWidth,
          child: Center(child: action),
        ),
        const SizedBox(width: AppSpacing.sm),
        SizedBox(
          width: _durationWidth,
          child: Center(child: duration),
        ),
      ],
    ),
  );
}

/// Rangée d'un morceau. Clic : lecture (ou pause s'il est en cours) ; clic
/// droit : menu. Le numéro devient l'égaliseur sur le titre en cours et le
/// bouton de lecture au survol.
class LucidSongRow extends ConsumerStatefulWidget {
  const LucidSongRow({
    required this.song,
    required this.index,
    required this.entranceId,
    required this.onPlay,
    super.key,
    this.hoverActions = const [],
    this.detail,
    this.action,
  });

  static const double height = 56;

  final Song song;
  final int index;

  /// Identifiant de l'apparition en cascade, unique dans la page.
  final String entranceId;
  final VoidCallback onPlay;

  /// Actions propres à la page, montrées au survol après le menu.
  final List<Widget> hoverActions;

  /// Texte de la colonne centrale ; l'album par défaut.
  final String? detail;

  /// Action toujours visible, avant la durée ; le téléchargement par défaut.
  final Widget? action;

  @override
  ConsumerState<LucidSongRow> createState() => _LucidSongRowState();
}

class _LucidSongRowState extends ConsumerState<LucidSongRow> {
  bool _hover = false;
  bool _focus = false;

  /// Menu ouvert : la rangée reste éclairée, on voit à quel titre il se
  /// rapporte.
  bool _menuOpen = false;

  Future<void> _menu(Rect anchor) async {
    setState(() => _menuOpen = true);
    await openSongRowMenu(context, song: widget.song, anchor: anchor);
    if (mounted) setState(() => _menuOpen = false);
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final (current, playing) = ref.watch(
      playerControllerProvider.select(
        (s) => (s.song?.id == song.id, s.status == PlayerStatus.playing),
      ),
    );
    final active = _hover || _focus || _menuOpen;
    void play() => current
        ? ref.read(playerControllerProvider.notifier).togglePlayPause()
        : widget.onPlay();

    return AmEntrance(
      index: widget.index,
      id: widget.entranceId,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Focus(
          canRequestFocus: false,
          onFocusChange: (v) => setState(() => _focus = v),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: play,
            onSecondaryTapUp: (d) => _menu(d.globalPosition & Size.zero),
            child: AnimatedContainer(
              duration: AppMotion.of(context, AppMotion.fast),
              height: LucidSongRow.height,
              decoration: BoxDecoration(
                color: active
                    ? const Color(0x1FF5F2EC)
                    : (current
                          ? AppPalette.goldFaint
                          : const Color(0x00F5F2EC)),
                borderRadius: AppRadius.brSm,
              ),
              child: _Columns(
                index: IconButton(
                  tooltip: current && playing
                      ? 'Mettre en pause'
                      : 'Lire ${song.title}',
                  visualDensity: VisualDensity.compact,
                  onPressed: play,
                  icon: active
                      ? PlayGlyph(
                          playing: current && playing,
                          size: 16,
                          color: AppPalette.textPrimary,
                        )
                      : (current
                            ? AmEqualizer(playing: playing)
                            : Text(
                                '${widget.index + 1}',
                                maxLines: 1,
                                softWrap: false,
                                style: AppText.secondary,
                              )),
                ),
                title: Row(
                  children: [
                    SongCover(url: song.coverUrl, size: 40),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.cardTitle.copyWith(
                              color: current
                                  ? AppPalette.gold
                                  : AppPalette.textPrimary,
                            ),
                          ),
                          ArtistLine(song: song),
                        ],
                      ),
                    ),
                    // Montées seulement au survol : une longue liste n'a pas
                    // à porter quatre boutons cachés par rangée.
                    if (active) ...[
                      SongLikeButton(song: song),
                      Builder(
                        builder: (context) => LucidAction(
                          icon: MingCuteIcons.more1Line,
                          size: 20,
                          tooltip: "Plus d'actions",
                          onPressed: () => _menu(globalRectOf(context)),
                        ),
                      ),
                      ...widget.hoverActions,
                    ],
                  ],
                ),
                album: Text(
                  widget.detail ?? song.albumName ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.secondary,
                ),
                action: widget.action ?? SongDownloadAction(song: song),
                duration: Text(switch (song.durationSeconds) {
                  final s? => formatSongDuration(s),
                  null => '',
                }, style: AppText.secondary),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
