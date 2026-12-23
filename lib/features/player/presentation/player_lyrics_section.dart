/// Bouton « Paroles » du lecteur : ouvre l'écran plein écran des paroles
/// ([LyricsScreen]) — remplissage mot à mot, fond de pochette floutée.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/features/player/presentation/lyrics_screen.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';

class PlayerLyricsSection extends StatelessWidget {
  const PlayerLyricsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      key: const Key('player-lyrics-toggle'),
      onPressed: () => showLyricsScreen(context),
      icon: const AppIcon(
        MingCuteIcons.mic2Line,
        fontSize: 20,
        color: AppPalette.gold,
      ),
      label: const Text('Paroles'),
    );
  }
}
