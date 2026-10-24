/// Mini-lecteur persistant (plan Phase D, tâche 3 — spec §8.2 ; refonte
/// Liquid Glass 2026-10-20 : surface en verre).
///
/// Peint par [`AppShell.bottomSlot`] (`lib/app/shell/app_shell.dart`) : il
/// survit aux changements d'onglet et suit l'utilisateur d'une branche à
/// l'autre, tant que [playerControllerProvider] (non autoDispose) porte un
/// morceau.
///
/// Contenu, délibérément minimal (spec §8.2) : pochette (`SongCover`, repli
/// honnête sans URL), titre/artiste, lecture/pause, et une **barre de
/// progression fine non interactive** qui annonce position et durée au
/// lecteur d'écran (durée inconnue → rien n'est annoncé). Le seek glissé,
/// les précédente/suivante, la répétition et le mélange restent réservés au
/// lecteur complet — jamais de commande fantôme ici. Toute la barre (hors
/// bouton lecture/pause) ouvre `/player`.
///
/// Matière : un [GlassContainer] unique — et DEDANS des contrôles standards
/// (`IconButton`, `InkWell`) : jamais de verre dans verre (spec §4).
///
/// Sémantique et cibles : la cible d'ouverture est un rôle `button` nommant
/// le morceau, le bouton lecture/pause porte un libellé d'état explicite
/// (jamais la couleur seule) ; cibles ≥ 44 px mesurées par les tests widget
/// à 360, 800 et 1440 px. Aucune animation ajoutée : sous `disableAnimations`
/// (reduced motion) le mini-lecteur se comporte exactement pareil.
library;

import 'dart:math' as math;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/formats/clock_format.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_sficon/flutter_sficon.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Hauteur de la barre de progression fine (px) — plancher visuel, ni cible
/// tactile (elle n'est pas interactive) ni hauteur de ligne de texte.
const double _progressHeight = 4;

/// Côté de la pochette carrée (px).
const double _coverSide = 44;

/// Hauteur minimale de la commande lecture/pause (px) — `IconButton`
/// `minimumSize: Size(_controlSide, _controlSide)` ci-dessous, plancher de
/// cible ≥ 44 px (spec §10).
const double _controlSide = 48;

/// Mini-lecteur : absent sans morceau, peint dès qu'un morceau est choisi.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  /// Hauteur externe de la barre (avec un morceau chargé) — annoncée à la
  /// coquille (`AppShell`) pour qu'elle réserve exactement la place dans la
  /// barre basse compacte. La boîte externe du `GlassContainer` inclut sa
  /// marge basse ([tokens.spaceSm], gap au-dessus des commandes de nav) :
  /// la mesure au rendu doit égaler cette valeur
  /// (test de mesure `mini_player_test.dart`).
  static double barHeight(AnymusicTokens tokens) =>
      math.max(_coverSide, _controlSide) +
      tokens.spaceSm * 2 +
      _progressHeight +
      tokens.spaceSm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(playerControllerProvider);
    final song = state.song;
    if (song == null) {
      // Aucun morceau : rien n'est peint — aucun faux contrôle au-dessus de
      // la barre de navigation.
      return const SizedBox.shrink();
    }
    return _MiniPlayerBar(state: state, song: song);
  }
}

/// Barre du mini-lecteur : matière du thème, ligne de métadonnées,
/// barre de progression fine.
class _MiniPlayerBar extends ConsumerWidget {
  const _MiniPlayerBar({required this.state, required this.song});

  final PlayerState state;
  final Song song;

  bool get _isPlaying => state.status == PlayerStatus.playing;

  bool get _controlsEnabled =>
      state.status == PlayerStatus.playing ||
      state.status == PlayerStatus.paused ||
      state.status == PlayerStatus.completed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = AnymusicTokens.of(context);
    final notifier = ref.read(playerControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    return GlassContainer(
      key: const Key('mini-player'),
      margin: EdgeInsets.fromLTRB(
        tokens.spaceMd,
        0,
        tokens.spaceMd,
        tokens.spaceSm,
      ),
      child: Material(
        color: tokens.surfaceGlass,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // La ligne de métadonnées est la cible d'ouverture du lecteur
            // complet ; le bouton lecture/pause, dessous dans l'arbre, gagne
            // la détection de hit et ne déclenche jamais l'ouverture.
            Semantics(
              key: const Key('mini-player-open'),
              container: true,
              button: true,
              label: 'Ouvrir le lecteur complet',
              child: InkWell(
                onTap: () {
                  final router = GoRouter.maybeOf(context);
                  if (router != null) router.pushNamed('player');
                },
                child: Padding(
                  padding: EdgeInsets.all(tokens.spaceSm),
                  child: Row(
                    children: [
                      _Cover(song: song),
                      SizedBox(width: tokens.spaceSm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              song.title,
                              key: const Key('mini-player-title'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleMedium?.copyWith(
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
                      SizedBox(width: tokens.spaceSm),
                      _PlayPauseButton(
                        playing: _isPlaying,
                        enabled: _controlsEnabled,
                        onPressed: notifier.togglePlayPause,
                        tokens: tokens,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            _ProgressBar(
              position: state.position,
              duration: state.duration,
              tokens: tokens,
            ),
          ],
        ),
      ),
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
        child: SongCover(url: song.coverUrl, size: _coverSide),
      ),
    );
  }
}

/// Barre de progression fine : largeur remplie = position / durée réelles.
///
/// Jamais interactive (aucun `GestureDetector`, aucun `Slider`) : le seek
/// reste réservé au lecteur complet. Durée inconnue → barre vide (une durée
/// fabriquée mentirait sur l'avancement).
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({
    required this.position,
    required this.duration,
    required this.tokens,
  });

  final Duration position;
  final Duration? duration;
  final AnymusicTokens tokens;

  @override
  Widget build(BuildContext context) {
    final max = duration?.inMilliseconds ?? 0;
    final fraction = max > 0
        ? (position.inMilliseconds / max).clamp(0.0, 1.0)
        : 0.0;
    // Position/durée réelles annoncées au lecteur d'écran (relecture T3 :
    // un libellé statique ne disait pas où en était la lecture). Durée
    // inconnue → aucune valeur : une durée fabriquée mentirait.
    final announced = duration == null
        ? ''
        : '${formatClockDuration(position)} sur ${formatClockDuration(duration!)}';
    return Semantics(
      key: const Key('mini-player-progress'),
      container: true,
      label: 'Progression de la lecture',
      value: announced,
      child: SizedBox(
        width: double.infinity,
        height: _progressHeight,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: tokens.surfaceSmoked),
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: fraction,
                heightFactor: 1,
                child: ColoredBox(
                  key: const Key('mini-player-progress-fill'),
                  color: tokens.goldAccent,
                ),
              ),
            ),
          ],
        ),
      ),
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
  final AnymusicTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('mini-player-play-semantics'),
      container: true,
      button: true,
      label: playing ? 'Mettre en pause' : 'Lire',
      child: IconButton(
        key: const Key('mini-player-play-toggle'),
        onPressed: enabled ? onPressed : null,
        iconSize: 28,
        color: tokens.goldAccent,
        style: IconButton.styleFrom(
          minimumSize: const Size(_controlSide, _controlSide),
        ),
        icon: SFIcon(playing ? SFIcons.sf_pause_fill : SFIcons.sf_play_fill),
      ),
    );
  }
}
