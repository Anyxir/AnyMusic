/// Mini-lecteur persistant (spec mini-lecteur 2026-10-25 : transport complet
/// sur le modèle Spotify ; l'ancien contrat §8.2 « aucune commande
/// fantôme » est abandonné).
///
/// Peint partout sauf `/player` : par [`AppShell.bottomSlot`]
/// (`lib/app/shell/app_shell.dart`) sur les branches de navigation, et
/// monté en bas du corps par le détail de playlist et la fiche artiste —
/// il suit l'utilisateur d'un écran à l'autre tant que
/// [playerControllerProvider] (non autoDispose) porte un morceau. Sans
/// morceau : rien n'est peint, aucune barre fantôme.
///
/// Contenu : pochette (`SongCover`, repli honnête sans URL), titre/artiste
/// (cible d'ouverture de `/player`), transport complet — mélange, précédente,
/// lecture/pause, suivante, répétition, muet — et une barre de progression
/// **interactive** (appui ou glisser → `seekTo`, aperçu local pendant le
/// geste) avec les deux temps. Durée inconnue : zone de seek inerte, aucune
/// durée annoncée.
///
/// Mise en page par **contrainte de largeur, jamais plateforme** :
/// `LayoutBuilder` — à partir de 640 px, le transport partage la ligne de
/// métadonnées (2 lignes) ; en dessous, trois lignes (téléphone). La
/// hauteur annoncée à la coquille suit la même contrainte
/// ([MiniPlayer.barHeight]).
///
/// Matière : une barre de verre Lucid unique ([LucidPanel]) — et DEDANS des contrôles standards
/// (`IconButton`, `InkWell`) : jamais de verre dans verre (spec §4).
///
/// Sémantique et cibles : la cible d'ouverture est un rôle `button`, chaque
/// commande porte un libellé d'état explicite (jamais la couleur seule), la
/// progression est un nœud `slider` annonçant « position sur durée » ;
/// cibles ≥ 44 px mesurées par les tests widget à 360, 800 et 1440 px.
/// Aucune animation ajoutée : sous `disableAnimations` (reduced motion) le
/// mini-lecteur se comporte exactement pareil.
library;

import 'dart:math' as math;

import 'package:anymusic/shared/icons/play_glyph.dart';
import 'package:anymusic/shared/widgets/am_motion.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/smart_shuffle.dart';
import 'package:anymusic/shared/formats/clock_format.dart';

import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/widgets/icon_control_button.dart';
import 'package:anymusic/shared/widgets/am_press_scale.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
// `hide RepeatMode` : le seul `RepeatMode` utile ici est celui du domaine
// (celui de Flutter concerne `RepeatingAnimationBuilder`) — même convention
// que `player_screen.dart`.
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Hauteur de la zone de geste de la progression (px) — cible tactile
/// ≥ 44 px pour appui et glisser (spec §10).
const double _seekRowHeight = 44;

/// Hauteur de la barre fine (px) — visuel seul, centré dans la zone de
/// geste (ni cible ni hauteur de ligne de texte : la cible est la zone).
const double _progressHeight = 4;

/// Côté de la pochette carrée (px).
const double _coverSide = 44;

/// Hauteur minimale de la commande lecture/pause (px) — `IconButton`
/// `minimumSize: Size(_controlSide, _controlSide)` ci-dessous, plancher de
/// cible ≥ 44 px (spec §10).
const double _controlSide = 48;

/// Hauteur de la ligne de transport (px) — les boutons portent un
/// `minimumSize` de 48 px : la rangée vaut au minimum cette hauteur.
const double _transportRowHeight = 48;

/// Seuil de largeur du layout 2 lignes (px) — contrainte, jamais plateforme
/// (spec 2026-10-25) : à partir de cette largeur le transport tient sur la
/// ligne de métadonnées ; en dessous, trois lignes distinctes (téléphone).
const double _wideBreakpoint = 640;

/// Mini-lecteur : absent sans morceau, peint dès qu'un morceau est choisi.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  /// Hauteur externe de la barre (avec un morceau chargé) — annoncée à la
  /// coquille (`AppShell`) pour qu'elle réserve exactement la place dans la
  /// barre basse compacte. La hauteur suit la **contrainte de largeur**
  /// (spec 2026-10-25) : à partir de [_wideBreakpoint] le transport vit sur
  /// la ligne de métadonnées (2 lignes, plus compact) ; en dessous il a sa
  /// propre ligne (3 lignes). La marge basse du conteneur
  /// ([tokens.spaceSm], gap au-dessus des commandes de nav) est comprise.
  /// La mesure au rendu doit égaler cette valeur (test de mesure
  /// `mini_player_test.dart`) — [width] est la largeur EXTERNE de la barre
  /// (largeur de fenêtre, comme la lit le `LayoutBuilder` du rendu).
  static double barHeight(AmTokens tokens, double width) {
    final wide = width >= _wideBreakpoint;
    return (wide ? math.max(_coverSide, _transportRowHeight) : _coverSide) +
        tokens.spaceSm * 2 +
        _seekRowHeight +
        (wide ? 0 : _transportRowHeight) +
        tokens.spaceSm;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final song = state.song;
    // Aucun morceau : rien n'est peint — aucun faux contrôle au-dessus de
    // la barre de navigation. Premier morceau : la barre monte en se
    // dépliant (et redescend quand la lecture est vidée).
    return AnimatedSwitcher(
      duration: AppMotion.of(context, AppMotion.slow),
      switchInCurve: AppMotion.emphasized,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        axisAlignment: 1,
        child: FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.35),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
      ),
      child: song == null
          ? const SizedBox.shrink(key: ValueKey('mini-player-empty'))
          : _MiniPlayerBar(
              key: const ValueKey('mini-player-bar'),
              state: state,
              song: song,
            ),
    );
  }
}

/// Barre du mini-lecteur : matière du thème, ligne de métadonnées (cible
/// d'ouverture), barre de progression interactive et transport — mise en
/// page choisie par la contrainte de largeur (2 ou 3 lignes).
class _MiniPlayerBar extends ConsumerWidget {
  const _MiniPlayerBar({required this.state, required this.song, super.key});

  final PlayerState state;
  final Song song;

  bool get _controlsEnabled =>
      state.status == PlayerStatus.playing ||
      state.status == PlayerStatus.paused ||
      state.status == PlayerStatus.completed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final notifier = ref.read(playerControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    // Contrainte de largeur, jamais plateforme (spec 2026-10-25) : au-delà
    // de [_wideBreakpoint] le transport partage la ligne de métadonnées
    // (2 lignes) ; en dessous il a sa propre ligne sous la progression
    // (3 lignes, téléphone). Le `LayoutBuilder` vit HORS du conteneur : la
    // largeur lue égale celle que la coquille passe à [MiniPlayer.barHeight]
    // (largeur externe — les marges du verre ne sont pas déduites).
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= _wideBreakpoint;
        final controls = PlayerTransportControls(
          state: state,
          enabled: _controlsEnabled,
          onPlayPause: notifier.togglePlayPause,
          onPrevious: notifier.previous,
          onNext: notifier.next,
          onRepeatToggle: notifier.cycleRepeatMode,
          onShuffleToggle: notifier.cycleShuffle,
          tokens: tokens,
        );
        final mute = PlayerMuteButton(
          muted: state.muted,
          enabled: _controlsEnabled,
          onPressed: notifier.toggleMute,
          tokens: tokens,
        );

        // Barre flottante « Lucid » : verre sombre flouté, liseré 1 px,
        // écart de panneau tout autour — le contenu défile derrière.
        return Padding(
          key: const Key('mini-player'),
          padding: EdgeInsets.fromLTRB(
            AppGlass.panelGap,
            0,
            AppGlass.panelGap,
            tokens.spaceSm,
          ),
          child: LucidPanel(
            opacityScale: 1.4,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.all(tokens.spaceSm),
                    child: Row(
                      children: [
                        // La zone métadonnées (pochette + titre) est la cible
                        // d'ouverture du lecteur complet ; les boutons de
                        // transport, FRÈRES de cette cible, gagnent leur
                        // propre détection de hit et n'ouvrent jamais le
                        // lecteur (jamais de commande dans la cible).
                        Expanded(
                          child: Semantics(
                            key: const Key('mini-player-open'),
                            container: true,
                            button: true,
                            label: 'Ouvrir le lecteur complet',
                            child: InkWell(
                              onTap: () {
                                final router = GoRouter.maybeOf(context);
                                if (router != null) router.pushNamed('player');
                              },
                              // Survoll E-16 : `hover:bg-border-alpha-14`.
                              hoverColor: tokens.borderWhiteAlpha14,
                              child: Row(
                                children: [
                                  _Cover(song: song),
                                  SizedBox(width: tokens.spaceSm),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          song.title,
                                          key: const Key('mini-player-title'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.titleMedium
                                              ?.copyWith(
                                                color: tokens.textPrimary,
                                              ),
                                        ),
                                        Text(
                                          song.artists.join(', '),
                                          key: const Key('mini-player-artist'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.bodySmall?.copyWith(
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Layout 2 lignes : transport au centre geometrique de
                        // la barre (retour 2026-10-25) — les deux colonnes flex
                        // encadrent le groupe [transport] de part égale ; le
                        // muet s'aligne en bout de colonne droite.
                        if (wide) ...[
                          controls,
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: mute,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  PlayerProgressSlider(
                    position: state.position,
                    duration: state.duration,
                    enabled: _controlsEnabled,
                    onSeek: notifier.seekTo,
                    tokens: tokens,
                  ),
                  // Layout 3 lignes (téléphone) : le transport a sa propre
                  // ligne sous la progression — le muet rejoint le cluster
                  // centré (retour 2026-10-25 : le muet hors du `Center`
                  // décalait visuellement le groupe).
                  if (!wide)
                    SizedBox(
                      height: _transportRowHeight,
                      child: Row(
                        children: [
                          Expanded(
                            child: Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  controls,
                                  SizedBox(width: tokens.spaceSm),
                                  mute,
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Pochette : [SongCover] avec le vrai URL du morceau (repli honnête sans
/// URL), exclue de la sémantique (décorative — la cible d'ouverture nomme le
/// morceau, la pochette n'ajoute rien).
class _Cover extends StatelessWidget {
  const _Cover({required this.song});

  final Song song;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: KeyedSubtree(
        key: const Key('mini-player-cover'),
        // Nouvelle piste : fondu enchaîné des pochettes.
        child: AmSwap(
          switchKey: song.id,
          child: SongCover(url: song.coverUrl, size: _coverSide),
        ),
      ),
    );
  }
}

/// Barre de progression **interactive** (spec mini-lecteur 2026-10-25) :
/// temps écoulé / total de chaque côté, barre fine centrée dans une zone de
/// geste ≥ 44 px — appui = seek à la fraction touchée, glisser = aperçu local
/// puis `onSeek` au relâchement (pattern `_SeekSliderWithLike` du lecteur
/// complet, jamais de seek pendant le geste).
///
/// Sémantique : nœud `slider` annonçant « position sur durée ». Durée
/// inconnue → texte total vide, aucune durée fabriquée, zone inerte (aucun
/// seek sans borne à viser).
/// Écart entre la barre et les temps qui l'encadrent.
const double _timeGap = AppSpacing.md;

class PlayerProgressSlider extends StatefulWidget {
  const PlayerProgressSlider({
    super.key,
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
    required this.tokens,
    this.zoneHeight = _seekRowHeight,
    this.gutter,
  });

  final Duration position;
  final Duration? duration;

  /// Contrôles actifs (statut jouable) — sinon zone inerte.
  final bool enabled;

  /// Seek demandé au contrôleur (appui ou fin de glisser).
  final ValueChanged<Duration> onSeek;

  final AmTokens tokens;

  /// Hauteur de la zone de geste : 44 px au doigt, moins à la souris.
  final double zoneHeight;

  /// Marge latérale ; `null` → gouttière du mini-lecteur.
  final double? gutter;

  @override
  State<PlayerProgressSlider> createState() => _PlayerProgressSliderState();
}

class _PlayerProgressSliderState extends State<PlayerProgressSlider> {
  /// Survol de la zone : la barre s'épaissit et montre sa poignée.
  bool _hover = false;

  /// Aperçu local pendant un geste : la position affichée suit le doigt,
  /// `null` = l'état réel du moteur.
  Duration? _dragPosition;

  /// Dernière position du doigt (fin de glisser sans update final).
  Offset? _finger;

  /// Position de l'appui en attente (un appui = un seek à la fraction).
  Offset? _tapDown;

  /// Cherche à [local] dans une zone de [width] px → durée visée.
  Duration _at(Offset local, double width) {
    final total = widget.duration!.inMilliseconds;
    final fraction = width <= 0 ? 0.0 : (local.dx / width).clamp(0.0, 1.0);
    return Duration(milliseconds: (total * fraction).round());
  }

  /// Fin de geste : l'aperçu est rendu au moteur, puis relâché.
  void _commit(Duration target) {
    setState(() {
      _dragPosition = null;
      _finger = null;
      _tapDown = null;
    });
    widget.onSeek(target);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final textTheme = Theme.of(context).textTheme;
    final duration = widget.duration;
    final seekable =
        widget.enabled && duration != null && duration > Duration.zero;
    final shown = _dragPosition ?? widget.position;
    final fraction = duration != null && duration > Duration.zero
        ? (shown.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    // Position/durée réelles annoncées (relecture T3) — l'aperçu pendant le
    // geste est annoncé aussi : le lecteur d'écran suit le doigt. Durée
    // inconnue → aucune valeur.
    final announced = duration == null
        ? ''
        : '${formatClockDuration(shown)} sur ${formatClockDuration(duration)}';
    final active = seekable && (_hover || _dragPosition != null);
    final trackHeight = active ? _progressHeight + 2 : _progressHeight;
    final motion = AppMotion.of(context, AppMotion.fast);

    return Semantics(
      key: const Key('mini-player-progress'),
      container: true,
      slider: true,
      label: 'Progression de la lecture',
      value: announced,
      child: Padding(
        // Gouttière interne `spaceLg` (retour 2026-10-25, P3) : les temps
        // ne frôlent plus le cadre du verre, la barre est naturellement
        // centrée — la zone de geste garde ses 44 px de hauteur.
        padding: EdgeInsets.symmetric(
          horizontal: widget.gutter ?? tokens.spaceLg,
        ),
        child: Row(
          children: [
            // Les temps sont décoratifs : le nœud slider annonce déjà
            // position et durée (jamais doublés au lecteur d'écran).
            ExcludeSemantics(
              child: Text(
                formatClockDuration(shown),
                key: const Key('mini-player-position'),
                style: textTheme.labelSmall?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ),
            const SizedBox(width: _timeGap),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: seekable
                        ? (details) => _tapDown = details.localPosition
                        : null,
                    onTap: seekable
                        ? () {
                            final down = _tapDown;
                            if (down != null) _commit(_at(down, width));
                          }
                        : null,
                    onHorizontalDragStart: seekable
                        ? (details) => setState(() {
                            _finger = details.localPosition;
                            _dragPosition = _at(details.localPosition, width);
                          })
                        : null,
                    onHorizontalDragUpdate: seekable
                        ? (details) => setState(() {
                            _finger = details.localPosition;
                            _dragPosition = _at(details.localPosition, width);
                          })
                        : null,
                    onHorizontalDragEnd: seekable
                        ? (_) {
                            final finger = _finger;
                            if (finger != null) _commit(_at(finger, width));
                          }
                        : null,
                    child: MouseRegion(
                      cursor: seekable
                          ? SystemMouseCursors.click
                          : MouseCursor.defer,
                      onEnter: (_) => setState(() => _hover = true),
                      onExit: (_) => setState(() => _hover = false),
                      child: SizedBox(
                        key: const Key('mini-player-seek-zone'),
                        height: widget.zoneHeight,
                        child: Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.centerLeft,
                          children: [
                            AnimatedContainer(
                              duration: motion,
                              height: trackHeight,
                              clipBehavior: Clip.antiAlias,
                              decoration: const BoxDecoration(
                                color: Color(0x2EF5F2EC),
                                borderRadius: AppRadius.brPill,
                              ),
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: fraction,
                                heightFactor: 1,
                                child: ColoredBox(
                                  key: const Key('mini-player-progress-fill'),
                                  color: active
                                      ? AppPalette.goldBright
                                      : tokens.accentPrimary,
                                ),
                              ),
                            ),
                            Positioned(
                              left: width * fraction - 6,
                              child: IgnorePointer(
                                child: AnimatedScale(
                                  scale: active ? 1 : 0,
                                  duration: motion,
                                  child: const DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: AppPalette.textPrimary,
                                      shape: BoxShape.circle,
                                      boxShadow: AppElevation.subtle,
                                    ),
                                    child: SizedBox.square(dimension: 12),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: _timeGap),
            ExcludeSemantics(
              child: Text(
                duration == null ? '' : formatClockDuration(duration),
                key: const Key('mini-player-duration'),
                style: textTheme.labelSmall?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Groupe de transport du mini-lecteur (spec 2026-10-25, maquette) :
/// [Mélange] [Précédente] [Lecture/Pause] [Suivante] [Répétition]. Partagé
/// par les deux branches de mise en page : centré sur sa propre ligne avec le
/// muet en 3 lignes, au centre géométrique de la barre en 2 lignes (retour
/// 2026-10-25 : deux colonnes flex équivalentes encadrent le groupe).
///
/// Même matière que le lecteur complet : [IconControlButton] (rôle `button`,
/// libellé d'état explicite, cible 48 px, pastille d'accent or sur l'état
/// actif — jamais la couleur seule). Contrôles standards dans la barre :
/// aucun verre ici (spec §4).
class PlayerTransportControls extends StatelessWidget {
  const PlayerTransportControls({
    super.key,
    required this.state,
    required this.enabled,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onRepeatToggle,
    required this.onShuffleToggle,
    required this.tokens,
  });

  final PlayerState state;

  /// Commandes actives (statut jouable) — sinon tout est désactivé.
  final bool enabled;
  final VoidCallback onPlayPause;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onRepeatToggle;
  final VoidCallback onShuffleToggle;
  final AmTokens tokens;

  @override
  Widget build(BuildContext context) {
    final repeatMode = state.repeatMode;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconControlButton(
          key: const Key('mini-player-shuffle'),
          icon: ControlIcons.shuffle,
          active: state.shuffle,
          toggle: true,
          activeColor: tokens.textPrimary,
          inactiveColor: tokens.textSecondary,
          onPressed: enabled ? onShuffleToggle : null,
          badge: state.smartShuffle ? ControlIcons.sparkle : null,
          semanticsLabel: shuffleActionLabel(state),
          tokens: tokens,
        ),
        SizedBox(width: tokens.spaceSm),
        IconControlButton(
          key: const Key('mini-player-previous'),
          icon: ControlIcons.previous,
          active: true,
          activeColor: tokens.textPrimary,
          inactiveColor: tokens.textSecondary,
          onPressed: enabled ? onPrevious : null,
          semanticsLabel: 'Piste précédente',
          tokens: tokens,
          iconSize: 28,
        ),
        SizedBox(width: tokens.spaceSm),
        _PlayPauseButton(
          playing: state.status == PlayerStatus.playing,
          enabled: enabled,
          onPressed: onPlayPause,
          tokens: tokens,
        ),
        SizedBox(width: tokens.spaceSm),
        IconControlButton(
          key: const Key('mini-player-next'),
          icon: ControlIcons.next,
          active: true,
          activeColor: tokens.textPrimary,
          inactiveColor: tokens.textSecondary,
          onPressed: enabled ? onNext : null,
          semanticsLabel: 'Piste suivante',
          tokens: tokens,
          iconSize: 28,
        ),
        SizedBox(width: tokens.spaceSm),
        IconControlButton(
          key: const Key('mini-player-repeat'),
          icon: repeatMode == RepeatMode.one
              ? ControlIcons.repeatOne
              : ControlIcons.repeatAll,
          active: repeatMode != RepeatMode.off,
          toggle: true,
          activeColor: tokens.textPrimary,
          inactiveColor: tokens.textSecondary,
          onPressed: enabled ? onRepeatToggle : null,
          semanticsLabel: switch (repeatMode) {
            RepeatMode.off => 'Activer la répétition',
            RepeatMode.all => 'Répéter toute la liste',
            RepeatMode.one => 'Répéter le morceau en cours',
          },
          tokens: tokens,
        ),
      ],
    );
  }
}

/// Bouton muet, tiersce zone à droite des deux branches de mise en page :
/// icône redondante (forme), libellé d'état explicite, cible 48 px.
class PlayerMuteButton extends StatelessWidget {
  const PlayerMuteButton({
    super.key,
    required this.muted,
    required this.enabled,
    required this.onPressed,
    required this.tokens,
  });

  final bool muted;

  /// Commande active (statut jouable) — sinon désactivé.
  final bool enabled;
  final VoidCallback onPressed;
  final AmTokens tokens;

  @override
  Widget build(BuildContext context) {
    return IconControlButton(
      key: const Key('mini-player-mute'),
      icon: muted ? ControlIcons.volumeOff : ControlIcons.volumeOn,
      active: muted,
      toggle: true,
      activeColor: tokens.textPrimary,
      inactiveColor: tokens.textSecondary,
      onPressed: enabled ? onPressed : null,
      semanticsLabel: muted ? 'Rétablir le son' : 'Couper le son',
      tokens: tokens,
    );
  }
}

/// Bouton lecture/pause : rôle `button` + libellé explicite d'état (« Lire »
/// / « Mettre en pause »), icône redondante (forme), cible ≥ 44 px.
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
      key: const Key('mini-player-play-semantics'),
      container: true,
      button: true,
      label: playing ? 'Mettre en pause' : 'Lire',
      child: AmPressScale(
        tokens: tokens,
        enabled: enabled,
        child: IconButton(
          key: const Key('mini-player-play-toggle'),
          onPressed: enabled ? onPressed : null,
          iconSize: 28,
          // Pastille `primary` AnyMusic : fond clair, icône sombre — la
          // commande de lecture n'est jamais peinte en accent (E-17).
          color: tokens.btnPrimaryText,
          style:
              IconButton.styleFrom(
                minimumSize: const Size(_controlSide, _controlSide),
                backgroundColor: tokens.btnPrimaryBg,
              ).copyWith(
                // Désactivé = secondaire lisible (spec retours P4), idem partagé —
                // résolution complète pour ne jamais écraser la pastille.
                foregroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.disabled)
                      ? tokens.textSecondary
                      : tokens.btnPrimaryText,
                ),
              ),
          icon: AmIconSwap(
            switchKey: playing,
            child: PlayGlyph(playing: playing),
          ),
        ),
      ),
    );
  }
}
