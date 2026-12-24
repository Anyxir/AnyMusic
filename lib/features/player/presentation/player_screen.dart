/// Écran de lecture complet (spec §9 — tâche 9 : lecteur enrichi).
///
/// Consomme le [playerControllerProvider] : pochette réelle
/// ([SongCover] du kit, décodée à la taille affichée), titre et
/// métadonnées ([SongMetadataLine] : artistes cliquables, album et année
/// — segments omis si la source ne les fournit), barre de progression
/// réelle (glisser → [PlayerNotifier.seekTo]), positions, lecture/pause,
/// précédent/suivant, répétition, aléatoire, like (cœur), téléchargement
/// du morceau courant ([DownloadButton], avec retrait), et les états
/// chargement / échec avec message lisible ([playerErrorMessage]).
///
/// **Chrome** : [GlassScaffold] sur le fond AnyMusic
/// ([AnymusicBackground], le même que la coquille) avec un en-tête de
/// verre réduit au seul retour (clé `player-back`) — plus de barre
/// `AppBar` « Lecture » : le lecteur est un écran de haut niveau, son
/// contenu est la vedette.
///
/// Sémantique et cibles : chaque commande est un rôle `button` explicite
/// avec libellé non réduit à une couleur (le statut est aussi un texte,
/// l'icône est aussi une forme) ; cibles ≥ 44 px garanties par
/// `minimumSize` / `SizedBox` — mesurées par les tests widget à 360, 800 et
/// 1440 px. Aucune animation ajoutée : sous `disableAnimations` (reduced
/// motion) l'écran se comporte exactement pareil, le chargement passant par
/// [StateView] qui réduit déjà sa motion à zéro.
library;

import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/presentation/download_button.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/player_lyrics_section.dart';
import 'package:anymusic/features/player/presentation/player_queue_panel.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/formats/clock_format.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/app/am_background_source.dart';
import 'package:anymusic/app/window/window_fullscreen.dart';

import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:anymusic/shared/widgets/icon_control_button.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_metadata_line.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Plancher de cible ≥ 44 px du retour : sous Windows la densité compacte
/// (−8 px) réduit une icône nue à 40 px mesurés (rouge du round T6) —
/// `minimumSize` + densité standard, pattern des écrans T7.
final ButtonStyle _iconButtonTargetStyle = IconButton.styleFrom(
  minimumSize: const Size(44, 44),
  visualDensity: VisualDensity.standard,
);

/// Écran de lecture — route `/player`.
class PlayerScreen extends ConsumerWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final state = ref.watch(playerControllerProvider);
    final song = state.song;

    // Écran de HAUT niveau : son propre chrome en verre sur le fond
    // AnyMusic (le même que la coquille). `Material(transparency)` :
    // ancêtre d'encrage des contrôles standards, sans jamais peindre de
    // fond (pattern des écrans T7).
    return Material(
      key: const Key('player-screen'),
      type: MaterialType.transparency,
      child: GlassScaffold(
        background: AmPageBackground(
          ambientUrl: ref.watch(
            playerControllerProvider.select((s) => s.song?.coverUrl),
          ),
          coverUrl: ref.watch(
            amRouteCoverUrlProvider(
              GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration.uri
                      .toString() ??
                  '',
            ),
          ),
        ),
        // En-tête de verre réduit au seul retour — le titre est dans le
        // corps, plus grand et centré (le titre de barre disparaît).
        appBar: GlassAppBar(
          leading: Material(
            type: MaterialType.transparency,
            child: IconButton(
              key: const Key('player-back'),
              tooltip: 'Retour',
              style: _iconButtonTargetStyle,
              onPressed: () => _back(context),
              icon: const AppIcon(MingCuteIcons.arrowLeftLine),
            ),
          ),
        ),
        // Le corps commence SOUS l'en-tête (`extendBody: false`, pattern des
        // écrans T7) : l'encart `padding.top` de MediaQuery est retiré pour
        // que la `SafeArea` du corps n'ajoute jamais le décalage une seconde
        // fois.
        extendBody: false,
        body: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: SafeArea(
            child: song == null
                // Aucun morceau : invite honnête, aucun contrôle fantôme.
                ? const StateView.empty(
                    key: Key('player-idle'),
                    title: 'Aucun morceau en lecture',
                    message: 'Choisissez un morceau depuis la Recherche.',
                  )
                : Stack(
                    children: [
                      Positioned.fill(
                        child: _PlayerBody(
                          state: state,
                          song: song,
                          tokens: tokens,
                        ),
                      ),
                      const Positioned(
                        right: AppSpacing.md,
                        bottom: AppSpacing.md,
                        child: WindowFullscreenButton(),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// Retour vers la branche d'origine : pop quand une page est au-dessus
  /// (recherche, fiche artiste…) ; deep link direct → retour honnête à la
  /// liste des playlists, jamais un cul-de-sac (pattern des écrans T7).
  void _back(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
        return;
      }
      router.goNamed('playlists');
      return;
    }
    // Montage sans routeur (harnais de composant) : l'écran a été poussé
    // localement ou rien à dépiler — `maybePop` ne ment jamais.
    Navigator.maybePop(context);
  }
}

/// Corps du lecteur, mise en page « clean » :
/// - large (≥ 900 px) : pochette à gauche, colonne de lecture à droite ;
/// - étroit : une colonne centrée de 460 px max.
/// Le titre est aligné à gauche avec le cœur à sa droite ; la barre est
/// fine, les contrôles groupés au centre ; paroles et téléchargement en
/// actions secondaires ; la file « À suivre » dans un panneau de verre.
class _PlayerBody extends ConsumerWidget {
  const _PlayerBody({
    required this.state,
    required this.song,
    required this.tokens,
  });

  final PlayerState state;
  final Song song;
  final AmTokens tokens;

  bool get _controlsEnabled =>
      state.status == PlayerStatus.playing ||
      state.status == PlayerStatus.paused ||
      state.status == PlayerStatus.completed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerNotifier = ref.read(playerControllerProvider.notifier);
    final playlistsNotifier = ref.read(playlistsControllerProvider.notifier);
    final isLiked = playlistsNotifier.isLiked(song);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final details = _details(
          context,
          playerNotifier,
          isLiked,
          () => playlistsNotifier.toggleLike(song),
        );
        final queue = _queue(playerNotifier);

        if (wide) {
          final coverSide = [
            420.0,
            constraints.maxWidth * 0.38,
            (constraints.maxHeight.isFinite ? constraints.maxHeight : 900) - 96,
          ].reduce((a, b) => a < b ? a : b).clamp(200.0, 420.0);
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xxxl,
              AppSpacing.sm,
              AppSpacing.xxxl,
              AppSpacing.xxl,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1040),
                child: Column(
                  children: [
                    Row(
                      children: [
                        _Cover(
                          song: song,
                          side: coverSide.toDouble(),
                          playing: state.status == PlayerStatus.playing,
                        ),
                        const SizedBox(width: AppSpacing.xxxl),
                        Expanded(child: details),
                      ],
                    ),
                    if (queue != null) ...[
                      const SizedBox(height: AppSpacing.xxl),
                      queue,
                    ],
                  ],
                ),
              ),
            ),
          );
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.sm,
            AppSpacing.xl,
            AppSpacing.xxl,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                children: [
                  LayoutBuilder(
                    builder: (context, c) => _Cover(
                      song: song,
                      side: c.maxWidth.clamp(160.0, 340.0),
                      playing: state.status == PlayerStatus.playing,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xl),
                  details,
                  if (queue != null) ...[
                    const SizedBox(height: AppSpacing.xl),
                    queue,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _details(
    BuildContext context,
    PlayerNotifier playerNotifier,
    bool isLiked,
    VoidCallback onLike,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Statut : texte + icône, jamais la couleur seule. Omis en
        // chargement (le bloc de chargement porte déjà le libellé).
        if (state.status != PlayerStatus.loading)
          Align(
            alignment: Alignment.centerLeft,
            child: _StatusLine(status: state.status, tokens: tokens),
          ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AmSwap(
                    switchKey: song.id,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      song.title,
                      key: const Key('player-title'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.h2.copyWith(color: AppPalette.textPrimary),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  // Artistes cliquables + album + année ; segment absent
                  // omis, jamais inventé. La durée reste sous la barre.
                  KeyedSubtree(
                    key: const Key('player-artist'),
                    child: SongMetadataLine(song: song, showDuration: false),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            _LikeButton(
              isLiked: isLiked,
              onPressed: onLike,
              enabled: _controlsEnabled,
              tokens: tokens,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        if (state.status == PlayerStatus.loading)
          const StateView.loading(label: 'Chargement du morceau…'),
        if (state.status == PlayerStatus.failed && state.failure != null)
          // Sans flux lisible, ni position ni durée : l'erreur remplace la
          // barre. Le retry reprend à la position connue, file conservée.
          StateView.error(
            key: const Key('player-error'),
            message: playerErrorMessage(state.failure!),
            onRetry: () => playerNotifier.retry(),
          ),
        if (state.status != PlayerStatus.failed) ...[
          _SeekBar(
            position: state.position,
            duration: state.duration,
            enabled: _controlsEnabled,
            onSeek: playerNotifier.seekTo,
            tokens: tokens,
          ),
          _TimesRow(
            position: state.position,
            duration: state.duration,
            tokens: tokens,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        _ControlRow(
          state: state,
          enabled: _controlsEnabled,
          onPrevious: playerNotifier.previous,
          onPlayPause: playerNotifier.togglePlayPause,
          onNext: playerNotifier.next,
          onRepeatToggle: playerNotifier.cycleRepeatMode,
          onShuffleToggle: () => playerNotifier.setShuffle(!state.shuffle),
          tokens: tokens,
        ),
        const SizedBox(height: AppSpacing.xl),
        // Actions secondaires : paroles plein écran et téléchargement
        // (progression, échec typé et retrait portés par le contrôleur).
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          children: [
            const PlayerLyricsSection(),
            DownloadButton(song: song, showRemove: true),
          ],
        ),
      ],
    );
  }

  /// File « À suivre » (réordonnancement, retrait, lecture) dans un panneau
  /// de verre ; `null` quand rien ne suit le morceau courant.
  Widget? _queue(PlayerNotifier playerNotifier) {
    final upcoming = state.queue.length - (state.currentIndex == null ? 0 : 1);
    if (state.queue.isEmpty || upcoming <= 0) return null;
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'À suivre',
            style: AppText.h3.copyWith(color: AppPalette.textPrimary),
          ),
          const SizedBox(height: AppSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: PlayerQueuePanel(
              key: const Key('player-queue-panel'),
              queue: state.queue,
              currentIndex: state.currentIndex ?? 0,
              onRemove: playerNotifier.removeFromQueue,
              onReorder: playerNotifier.reorderQueue,
              onPlayAt: playerNotifier.playAt,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pochette grand format : coins arrondis, ombre douce.
class _Cover extends StatelessWidget {
  const _Cover({required this.song, required this.side, this.playing = true});

  final Song song;
  final double side;

  /// En pause, la pochette recule légèrement (respiration lecture/pause).
  final bool playing;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: playing ? 1 : 0.94,
      duration: AppMotion.of(context, AppMotion.slow),
      curve: AppMotion.emphasized,
      child: Container(
        width: side,
        height: side,
        decoration: const BoxDecoration(
          borderRadius: AppRadius.brLg,
          boxShadow: AppElevation.strong,
        ),
        child: ClipRRect(
          borderRadius: AppRadius.brLg,
          // Nouvelle piste : fondu enchaîné des pochettes.
          child: AmSwap(
            switchKey: song.id,
            child: SongCover(
              key: const Key('player-cover'),
              url: song.coverUrl,
              title: song.title,
              size: side,
            ),
          ),
        ),
      ),
    );
  }
}

/// Ligne de statut : icône + texte, lisibles sans couleur.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status, required this.tokens});

  final PlayerStatus status;
  final AmTokens tokens;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (status) {
      PlayerStatus.idle => (MingCuteIcons.musicLine, 'Aucun morceau'),
      PlayerStatus.loading => (MingCuteIcons.sandglassLine, 'Chargement…'),
      PlayerStatus.playing => (MingCuteIcons.waveLine, 'En lecture'),
      PlayerStatus.paused => (MingCuteIcons.pauseCircleLine, 'En pause'),
      PlayerStatus.completed => (MingCuteIcons.checkCircleLine, 'Terminé'),
      PlayerStatus.failed => (MingCuteIcons.alertLine, 'Échec de lecture'),
    };
    final color = status == PlayerStatus.playing
        ? AppPalette.gold
        : AppPalette.textMuted;
    return Semantics(
      key: const Key('player-status'),
      liveRegion: true,
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(icon, fontSize: 14, color: color),
          const SizedBox(width: AppSpacing.xs),
          Text(label, style: AppText.overline.copyWith(color: color)),
        ],
      ),
    );
  }
}

/// Barre de progression fine (4 px, curseur discret) ; zone tactile 48 px.
class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
    required this.tokens,
  });

  final Duration position;
  final Duration? duration;
  final bool enabled;
  final ValueChanged<Duration> onSeek;
  final AmTokens tokens;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  Duration? _dragPosition;

  @override
  Widget build(BuildContext context) {
    final duration = widget.duration;
    final max = duration?.inMilliseconds.toDouble() ?? 0;
    final shown = _dragPosition ?? widget.position;
    final value = shown.inMilliseconds
        .toDouble()
        .clamp(0.0, max <= 0 ? 1 : max)
        .toDouble();
    final enabled =
        widget.enabled && duration != null && duration > Duration.zero;

    return Semantics(
      container: true,
      label: 'Progression de la lecture',
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          activeTrackColor: AppPalette.gold,
          inactiveTrackColor: AppPalette.divider,
          disabledActiveTrackColor: AppPalette.textMuted,
          disabledInactiveTrackColor: AppPalette.divider,
          thumbColor: AppPalette.textPrimary,
          disabledThumbColor: AppPalette.textMuted,
          overlayColor: AppPalette.goldFaint,
          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          trackShape: const RoundedRectSliderTrackShape(),
        ),
        child: SizedBox(
          height: 48,
          child: Slider(
            key: const Key('player-seek-bar'),
            value: value,
            min: 0,
            max: max <= 0 ? 1 : max,
            padding: EdgeInsets.zero,
            onChanged: enabled
                ? (milliseconds) => setState(
                    () => _dragPosition = Duration(
                      milliseconds: milliseconds.round(),
                    ),
                  )
                : null,
            onChangeEnd: enabled
                ? (milliseconds) {
                    setState(() => _dragPosition = null);
                    widget.onSeek(Duration(milliseconds: milliseconds.round()));
                  }
                : null,
          ),
        ),
      ),
    );
  }
}

/// Bouton Like (cœur) : toggle, état visuel immédiat, cible ≥ 44 px.
class _LikeButton extends StatelessWidget {
  const _LikeButton({
    required this.isLiked,
    required this.onPressed,
    required this.enabled,
    required this.tokens,
  });

  final bool isLiked;
  final VoidCallback onPressed;
  final bool enabled;
  final AmTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('player-like-button'),
      button: true,
      label: isLiked ? 'Retirer des favoris' : 'Ajouter aux favoris',
      child: AmPressScale(
        tokens: tokens,
        enabled: enabled,
        child: IconButton(
          key: const Key('player-like-toggle'),
          onPressed: enabled ? onPressed : null,
          iconSize: 24,
          color: isLiked ? tokens.accentPrimary : tokens.textSecondary,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: AppIcon(
            isLiked ? MingCuteIcons.heartFill : MingCuteIcons.heartLine,
          ),
        ),
      ),
    );
  }
}

/// Positions `1:23 / 4:46` sous la barre ; durée inconnue affichée `--:--`
/// (jamais une durée fabriquée).
class _TimesRow extends StatelessWidget {
  const _TimesRow({
    required this.position,
    required this.duration,
    required this.tokens,
  });

  final Duration position;
  final Duration? duration;
  final AmTokens tokens;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.bodySmall?.copyWith(color: tokens.textSecondary);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          formatPlayerDuration(position),
          key: const Key('player-position'),
          style: style,
        ),
        Text(
          duration == null ? '--:--' : formatPlayerDuration(duration!),
          key: const Key('player-duration'),
          style: style,
        ),
      ],
    );
  }
}

/// Rangée de contrôles groupée au centre :
/// [Aléatoire] [Préc.] [Lecture/Pause] [Suiv.] [Répétition]
class _ControlRow extends StatelessWidget {
  const _ControlRow({
    required this.state,
    required this.enabled,
    required this.onPrevious,
    required this.onPlayPause,
    required this.onNext,
    required this.onRepeatToggle,
    required this.onShuffleToggle,
    required this.tokens,
  });

  final PlayerState state;
  final bool enabled;
  final VoidCallback onPrevious;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onRepeatToggle;
  final VoidCallback onShuffleToggle;
  final AmTokens tokens;

  @override
  Widget build(BuildContext context) {
    final isRepeating = state.repeatMode != RepeatMode.off;
    final isShuffling = state.shuffle;

    // Groupée au centre (360 px max) ; l'espace se resserre en étroit.
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Aléatoire (gauche)
            IconControlButton(
              key: const Key('player-shuffle'),
              icon: ControlIcons.shuffle,
              active: isShuffling,
              toggle: true,
              activeColor: tokens.accentPrimary,
              inactiveColor: tokens.textSecondary,
              onPressed: enabled ? onShuffleToggle : null,
              semanticsLabel: isShuffling
                  ? 'Désactiver le mode aléatoire'
                  : 'Activer le mode aléatoire',
              tokens: tokens,
            ),
            // Groupe central : Prev / Play-Pause / Next
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Previous
                IconControlButton(
                  key: const Key('player-previous'),
                  icon: ControlIcons.previous,
                  active: true,
                  activeColor: tokens.textPrimary,
                  inactiveColor: tokens.textSecondary,
                  onPressed: enabled ? onPrevious : null,
                  semanticsLabel: 'Piste précédente',
                  tokens: tokens,
                  iconSize: 28,
                ),
                SizedBox(width: tokens.spaceMd),
                // Play / Pause
                _PlayPauseButton(
                  playing: state.status == PlayerStatus.playing,
                  enabled: enabled,
                  onPressed: onPlayPause,
                  tokens: tokens,
                ),
                SizedBox(width: tokens.spaceMd),
                // Next
                IconControlButton(
                  key: const Key('player-next'),
                  icon: ControlIcons.next,
                  active: true,
                  activeColor: tokens.textPrimary,
                  inactiveColor: tokens.textSecondary,
                  onPressed: enabled ? onNext : null,
                  semanticsLabel: 'Piste suivante',
                  tokens: tokens,
                  iconSize: 28,
                ),
              ],
            ),
            // Répétition (droite)
            IconControlButton(
              key: const Key('player-repeat'),
              icon: ControlIcons.repeatAll,
              active: isRepeating,
              toggle: true,
              activeColor: tokens.accentPrimary,
              inactiveColor: tokens.textSecondary,
              onPressed: enabled ? onRepeatToggle : null,
              semanticsLabel: isRepeating
                  ? 'Désactiver la répétition'
                  : 'Activer la répétition',
              tokens: tokens,
            ),
          ],
        ),
      ),
    );
  }
}

/// Bouton lecture/pause unique : rôle `button` + libellé explicite (« Lire »
/// / « Mettre en pause »), icône redondante (forme), cible 48 px.
///
/// La couleur d'icône est posée EXPLICITEMENT en `onPrimary` (charbon) —
/// jamais héritée. Le corps de la route /player est un `CupertinoPageScaffold`
/// (package verre, glass_scaffold.dart:709) sous un `CupertinoTheme` qui
/// implique `IconTheme(color: primaryColor)` (SDK cupertino/theme.dart:126),
/// ce `primaryColor` valant `colorScheme.primary` or (theme_data.dart:3000).
/// Cet IconTheme ambiant **écrase** le défaut M3 `onPrimary` du
/// `IconButton.filled` (icon_button.dart:1031-1043) et peignait l'icône or
/// sur la pastille or (invisible, contraste 1.0). La propriété du widget est
/// la plus haute priorité de la cascade Material — elle bat l'héritage.
/// Mesuré par le test de contraste (couleur peinte, pas déclarée).
class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({
    required this.playing,
    required this.enabled,
    required this.onPressed,
    required this.tokens,
  });

  final bool playing;
  final bool enabled;
  final VoidCallback onPressed;
  final AmTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('player-play-semantics'),
      button: true,
      label: playing ? 'Mettre en pause' : 'Lire',
      child: AmPressScale(
        tokens: tokens,
        enabled: enabled,
        child: IconButton.filled(
          key: const Key('player-play-toggle'),
          onPressed: enabled ? onPressed : null,
          iconSize: 30,
          // onPrimary (charbon) sur pastille primary (accentPrimary) : contraste ~9:1.
          color: tokens.btnPrimaryText,
          style: IconButton.styleFrom(minimumSize: const Size(64, 64)).copyWith(
            // Désactivé = secondaire lisible (spec retours P4), idem partagé —
            // résolution complète pour ne jamais écraser le charbon déclaré.
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? tokens.textSecondary
                  : tokens.btnPrimaryText,
            ),
          ),
          icon: AmIconSwap(
            switchKey: playing,
            child: AppIcon(playing ? ControlIcons.pause : ControlIcons.play),
          ),
        ),
      ),
    );
  }
}

/// Durée `286 s` → `'4:46'` (affichage seul) — alias de test de
/// [formatClockDuration], la source unique du format `m:ss` partagé par la
/// Recherche, le lecteur complet et le mini-lecteur.
@visibleForTesting
String formatPlayerDuration(Duration duration) => formatClockDuration(duration);

/// Message d'erreur lisible pour un échec de lecture ou de résolution — la
/// table dédiée du lecteur (comme `searchErrorMessage` pour la Recherche) :
/// chaque code de [Failure] a son message, le repli ne cache jamais le code.
@visibleForTesting
String playerErrorMessage(Object error) => switch (error) {
  PlaybackFailure(:final reason) => switch (reason) {
    PlaybackFailureReason.decode => 'La piste ne peut pas être décodée par le lecteur. Réessayez ou choisissez un autre morceau.',
    PlaybackFailureReason.interruption =>
      'La lecture a été interrompue. Réessayez.',
    PlaybackFailureReason.unknown => 'La lecture a échoué. Réessayez.',
  },
  StreamFailure(:final reason) => switch (reason) {
    StreamFailureReason.expired =>
      'Le lien de lecture a expiré. Réessayez pour en obtenir un nouveau.',
    StreamFailureReason.missing => 'Aucun flux lisible pour ce morceau.',
    StreamFailureReason.unsupportedCodec =>
      'Format audio non pris en charge par le lecteur.',
    StreamFailureReason.network =>
      'Panne réseau pendant la résolution du flux. Réessayez.',
  },
  NoConnectionFailure() =>
    'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
  TimeoutFailure() => 'Le serveur ne répond pas. Réessayez dans un instant.',
  RateLimitedFailure() =>
    'Trop de requêtes. Patientez un instant avant de réessayer.',
  HttpFailure(:final status) =>
    'Erreur du serveur (HTTP $status). Réessayez plus tard.',
  InvalidJsonFailure() => 'Réponse illisible du serveur. Réessayez plus tard.',
  IncompleteDataFailure() =>
    'Réponse incomplète du serveur. Réessayez plus tard.',
  NotFoundFailure() => 'Ce morceau est introuvable.',
  SearchCancelledFailure() => 'Opération annulée.',
  _ => 'Une erreur est survenue. Réessayez.',
};
