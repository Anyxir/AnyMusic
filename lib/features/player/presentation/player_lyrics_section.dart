/// Section Paroles du lecteur (Lot J / E-36).
///
/// Bouton « Paroles » → panneau synchronise alimente par LRCLIB via
/// [currentSongLyricsProvider]. Trois etats honnetes : chargement, paroles
/// (synchronisees ou brutes), « Paroles indisponibles pour ce morceau » —
/// jamais de contenu invente.
library;

import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/player_lyrics_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bascule + contenu des paroles, inseree dans le corps du lecteur.
class PlayerLyricsSection extends ConsumerStatefulWidget {
  const PlayerLyricsSection({super.key});

  @override
  ConsumerState<PlayerLyricsSection> createState() =>
      _PlayerLyricsSectionState();
}

class _PlayerLyricsSectionState extends ConsumerState<PlayerLyricsSection> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          button: true,
          label: 'Paroles',
          child: IconButton(
            key: const Key('player-lyrics-toggle'),
            tooltip: 'Paroles',
            // Densite standard : plancher 44 px sous Windows (pattern T5).
            style: IconButton.styleFrom(
              minimumSize: const Size(44, 44),
              visualDensity: VisualDensity.standard,
              foregroundColor: tokens.textSecondary,
            ),
            onPressed: () => setState(() => _open = !_open),
            icon: Icon(_open ? Icons.lyrics : Icons.lyrics_outlined),
          ),
        ),
        if (_open)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 240),
            child: _LyricsContent(tokens: tokens),
          ),
      ],
    );
  }
}

class _LyricsContent extends ConsumerWidget {
  const _LyricsContent({required this.tokens});

  final LinerTokens tokens;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncLyrics = ref.watch(currentSongLyricsProvider);
    return switch (asyncLyrics) {
      AsyncLoading() => Center(
        child: Text(
          'Chargement des paroles…',
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
        ),
      ),
      AsyncData(value: final lyrics) =>
        lyrics == null
            ? _unavailable(context)
            : lyrics.synced
            ? _SyncedView(lyrics: lyrics)
            : PlayerLyricsPanel(lyrics: lyrics.text, currentLine: -1),
      AsyncError() => _unavailable(context),
      _ => _unavailable(context),
    };
  }

  Widget _unavailable(BuildContext context) => Center(
    child: Text(
      'Paroles indisponibles pour ce morceau',
      style: Theme.of(
        context,
      ).textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
    ),
  );
}

/// Vue synchronisee : la ligne courante suit la position reelle du lecteur.
class _SyncedView extends ConsumerWidget {
  const _SyncedView({required this.lyrics});

  final SongLyrics lyrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(
      playerControllerProvider.select((state) => state.position),
    );
    return PlayerLyricsPanel(
      lyrics: lyrics.text,
      currentLine: currentLyricLine(lyrics.lines, position),
      showTimeIndicator: true,
    );
  }
}
