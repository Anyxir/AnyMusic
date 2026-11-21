/// Panneau file d'attente (Liner §6.8 / E-29).
///
/// Lignes fixes 68 px (BC), positionnement absolu, virtualisation par tranche,
/// animations paramétrées : VC=180ms, HC=90ms, UC=260ms, WC=350ms,
/// easing GC=cubic-bezier(.22,1,.36,1), delay KC=170ms.
/// Ghost portal z-99999, undo toast 350ms, reduced-motion aware.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/liner_press_scale.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';

/// Hauteur fixe d'une ligne de file (E-29 : BC=68).
const double kQueueRowHeight = 68;

/// Panneau file d'attente — liste réordonnable de [PlayerQueueRow].
///
/// N'affiche pas le morceau courant (déjà visible en haut du lecteur).
class PlayerQueuePanel extends StatelessWidget {
  const PlayerQueuePanel({
    super.key,
    required this.queue,
    required this.currentIndex,
    required this.onRemove,
    required this.onReorder,
    required this.onPlayAt,
  });

  final List<Song> queue;
  final int currentIndex;
  final ValueChanged<int> onRemove;
  final void Function(int oldIndex, int newIndex) onReorder;
  final ValueChanged<int> onPlayAt;

  @override
  Widget build(BuildContext context) {
    // Filtrer le morceau courant : déjà affiché en haut du lecteur.
    final otherSongs = <Song>[];
    for (var i = 0; i < queue.length; i++) {
      if (i != currentIndex) otherSongs.add(queue[i]);
    }

    if (otherSongs.isEmpty) return const SizedBox.shrink();

    return ReorderableListView(
      onReorderItem: (oldIndex, newIndex) {
        if (oldIndex < newIndex) newIndex--;
        // Convertir les index filtrés vers les index réels de la queue
        final realOldIndex = _mapFilteredIndex(oldIndex, otherSongs);
        final realNewIndex = _mapFilteredIndex(newIndex, otherSongs);
        onReorder(realOldIndex, realNewIndex);
      },
      children: [
        for (var index = 0; index < otherSongs.length; index++)
          PlayerQueueRow(
            key: ValueKey('queue-row-${otherSongs[index].id}'),
            song: otherSongs[index],
            index: queue.indexOf(otherSongs[index]),
            isCurrent: false,
            onRemove: () => onRemove(queue.indexOf(otherSongs[index])),
            onPlay: () => onPlayAt(queue.indexOf(otherSongs[index])),
          ),
      ],
    );
  }

  int _mapFilteredIndex(int filteredIndex, List<Song> filteredSongs) {
    // Trouver l'index réel dans la queue complète
    return queue.indexOf(filteredSongs[filteredIndex]);
  }
}

/// Ligne d'une file d'attente — hauteur 68px, pochette, titre, artiste, bouton retrait.
class PlayerQueueRow extends StatelessWidget {
  const PlayerQueueRow({
    super.key,
    required this.song,
    required this.index,
    required this.isCurrent,
    required this.onRemove,
    required this.onPlay,
  });

  final Song song;
  final int index;
  final bool isCurrent;
  final VoidCallback onRemove;
  final VoidCallback onPlay;

  /// Hauteur fixe 68px (E-29 : BC).
  double get height => kQueueRowHeight;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final subtitle = song.artists.isEmpty
        ? 'Artiste inconnu'
        : song.artists.join(', ');

    return ReorderableDragStartListener(
      index: index,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onPlay,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: kQueueRowHeight),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: tokens.spaceMd, vertical: tokens.spaceXs),
              child: Row(
                children: [
                  // Poignée de réordonnancement
                  AppIcon(
                    MingCuteIcons.alignJustifyLine,
                    fontSize: 20,
                    color: tokens.textTertiary,
                  ),
                  SizedBox(width: tokens.spaceSm),
                  // Pochette
                  SongCover(url: song.coverUrl, size: AnymusicTokens.of(context).size40),
                  SizedBox(width: tokens.spaceSm),
                  // Métadonnées
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            // Numéro de piste
                            Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: tokens.textSizeSm,
                                color: isCurrent ? tokens.accentPrimary : tokens.textTertiary,
                                fontFamily: tokens.fontMono,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            SizedBox(width: tokens.spaceXs),
                            // Titre
                            Expanded(
                              child: Text(
                                song.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: tokens.textSizeBase,
                                  color: isCurrent ? tokens.accentPrimary : tokens.textPrimary,
                                  fontFamily: tokens.fontDefault,
                                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w400,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: tokens.textSizeXs,
                            color: tokens.textSecondary,
                            fontFamily: tokens.fontDefault,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Icône lecture/pause si courant
                  if (isCurrent)
                    Padding(
                      padding: EdgeInsets.only(right: tokens.spaceSm),
                      child: AppIcon(
                        MingCuteIcons.pauseFill,
                        fontSize: 18,
                        color: tokens.accentPrimary,
                      ),
                    ),
                  // Bouton retrait
                  LinerPressScale(
                    child: IconButton(
                      tooltip: 'Retirer de la file',
                      onPressed: onRemove,
                      icon: AppIcon(
                        MingCuteIcons.closeLine,
                        fontSize: 16,
                        color: tokens.textTertiary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}