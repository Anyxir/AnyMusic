/// Boutons du lecteur aux couleurs du morceau : remplace l'or du thème par la
/// première couleur de la timeline, avec un fondu d'un morceau à l'autre.
library;

import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/features/lyrics/lyrics_glow.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Thème de [child] : `colorScheme.primary` et les jetons d'accent suivent la
/// pochette du morceau en cours ; l'or reste sans pochette lisible.
class MusicAccent extends ConsumerStatefulWidget {
  const MusicAccent({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MusicAccent> createState() => _MusicAccentState();
}

class _MusicAccentState extends ConsumerState<MusicAccent> {
  Color _accent = AppPalette.gold;

  @override
  Widget build(BuildContext context) {
    final cover = ref.watch(
      playerControllerProvider.select((s) => s.song?.coverUrl),
    );
    if (cover == null || cover.isEmpty) {
      _accent = AppPalette.gold;
    } else {
      final colors = ref.watch(timelineColorsProvider(cover));
      // Pochette encore en chargement : la couleur d'avant reste.
      if (!colors.isLoading) {
        _accent = colors.value?.firstOrNull ?? AppPalette.gold;
      }
    }
    final theme = Theme.of(context);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: _accent),
      duration: AppMotion.of(context, const Duration(milliseconds: 900)),
      curve: Curves.easeInOut,
      builder: (context, color, child) => Theme(
        data: _themed(theme, color ?? _accent),
        child: child!,
      ),
      child: widget.child,
    );
  }
}

ThemeData _themed(ThemeData theme, Color accent) => theme.copyWith(
  colorScheme: theme.colorScheme.copyWith(primary: accent),
  progressIndicatorTheme: theme.progressIndicatorTheme.copyWith(color: accent),
  extensions: [
    for (final tokens in theme.extensions.values)
      switch (tokens) {
        AmTokens() => tokens.copyWith(accentPrimary: accent),
        AnymusicTokens() => tokens.copyWith(goldAccent: accent),
        _ => tokens,
      },
  ],
);
