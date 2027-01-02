/// Tuile morceau commune (spec refonte §5, tâche 5) — LE composant de
/// ligne de toutes les listes l'application (recherche, playlists, fiche
/// d'artiste, bibliothèque, téléchargements), réutilisé par le lecteur.
///
/// Réglages imposés :
/// - ligne **opaque** : le verre est réservé au chrome et aux surfaces de
///   section (spec §4) — aucun verrier ici, jamais de backdrop blur ;
/// - pochette [SongCover] (56 px jeton), titre sur une ligne — ellipsis
///   autorisé UNIQUEMENT sur le titre —, [SongMetadataLine], durée à
///   droite (omise si la source ne la donne pas) ;
/// - [onPlay] présent → lecture : [InkWell] sous `Material(type:
///   transparency)`, cible ≥ 44 px (jeton), sémantique « Lire X de Y » ;
///   [onPlay] `null` → cible inerte, et la sémantique **ne ment pas** :
///   ni rôle `button`, ni libellé « Lire » — l'opération promise n'existe
///   pas (revue T5, correction T7), le texte reste lu tel quel ;
/// - [showDownload] → téléchargement et cœur dans la zone d'actions ;
///   [trailing] reprend la tuile telle quelle (cœur, menu, …).
///
/// Aucun Scaffold, aucune couleur ou taille en dur : uniquement les
/// jetons [AnymusicTokens] et le thème texte.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/presentation/song_download_action.dart';
import 'package:anymusic/features/player/presentation/song_like_button.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_metadata_line.dart';
import 'package:anymusic/shared/widgets/song_row_menu.dart' show globalRectOf;
import 'package:flutter/material.dart';

/// Ligne de lecture commune aux listes et au lecteur.
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    this.onPlay,
    this.onOpenMenu,
    this.trailing,
    this.showDownload = false,
  });

  /// Le morceau affiché et téléchargé (aspect du disque dans le bouton).
  final Song song;

  /// Lecture déclanchée à l'appui de la ligne ; `null` → cible inerte
  /// (depuis un dépôt vide par ex.) — et la sémantique reste véridique :
  /// pas de rôle `button`, pas de libellé « Lire » (voir le doc-comment).
  final VoidCallback? onPlay;

  /// Ouvre le menu de la rangée (E-24) contre `anchor` : le rectangle du
  /// bouton ⋮, ou un rectangle vide au pointeur pour un clic droit. `null`
  /// → ni clic droit ni bouton ⋮ (la rangée reste nue).
  final void Function(Rect anchor)? onOpenMenu;

  /// Zone d'actions optionnelle, rendue après le bouton de téléchargement.
  final Widget? trailing;

  /// Ajoute le téléchargement et le cœur à la zone d'actions.
  final bool showDownload;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    // « Lire X de Y » — Y existant seulement si l'artiste est connu : le
    // libellé profitable reflète la donnée, jamais une invention. Porté
    // UNIQUEMENT quand la ligne est jouable : une cible inerte n'annonce
    // jamais une action qu'elle ne peut pas déclencher.
    final playable = onPlay != null;
    final playLabel = song.artists.isEmpty
        ? 'Lire ${song.title}'
        : 'Lire ${song.title} de ${song.artists.join(', ')}';

    return Semantics(
      key: const Key('song-tile-semantics'),
      button: playable,
      label: playable ? playLabel : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tokens.size44),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const Key('song-tile'),
            onTap: onPlay,
            // Clic droit (E-24) : menu contextuel au pointeur.
            onSecondaryTapDown: onOpenMenu == null
                ? null
                : (details) => onOpenMenu!(details.globalPosition & Size.zero),
            // Survoll (E-16 : rangées `hover:bg-border-alpha-14`) : alpha-14
            // du jeton AnyMusic, transition portée par l'ink Material.
            // Ligne en verre au survol (AnyAnime) : liseré doré discret,
            // coins arrondis, jamais un aplat gris.
            borderRadius: AppRadius.brMd,
            hoverColor: AppPalette.goldFaint,
            highlightColor: AppPalette.goldSubtle,
            splashColor: AppPalette.goldFaint,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppSpacing.xs + 2,
                horizontal: AppSpacing.xs,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SongCover(url: song.coverUrl, size: tokens.size40),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            // Seule ellipsis autorisée du kit : le titre, à
                            // lui seul, au moins une ligne au complet.
                            style: AppText.bodyStrong,
                          ),
                          // Simple texte : au doigt, un nom cliquable se
                          // touche en voulant lancer le titre. La fiche
                          // artiste s'ouvre depuis le lecteur.
                          if (song.artists.isNotEmpty)
                            Text(
                              song.artists.join(', '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.secondary,
                            ),
                        ],
                      ),
                    ),
                    // Durée omise sous 360 px de contenu : pochette + actions
                    // (téléchargement, ⋮) y dépassent la largeur — borne de
                    // mise en page par contrainte, jamais par plateforme.
                    if (song.durationSeconds != null &&
                        constraints.maxWidth >= 360) ...[
                      SizedBox(width: tokens.spaceXs),
                      Text(
                        formatSongDuration(song.durationSeconds!),
                        style: AppText.meta.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                    if (showDownload) ...[
                      SizedBox(width: tokens.spaceXs),
                      SongDownloadAction(song: song),
                      SongLikeButton(song: song),
                    ],
                    // Bouton ⋮ (E-24) : menu ancré au bouton.
                    if (onOpenMenu != null) ...[
                      SizedBox(width: tokens.spaceXs),
                      Builder(
                        builder: (context) => IconButton(
                          key: const Key('song-tile-menu'),
                          // Densité standard : sous Windows la densité compacte
                          // (−8 px) réduit la cible à 40 px mesurés — plancher
                          // 44 px (pattern du fix-round T5).
                          visualDensity: VisualDensity.standard,
                          iconSize: tokens.iconAction,
                          padding: EdgeInsets.zero,
                          constraints: BoxConstraints(
                            minWidth: tokens.size44,
                            minHeight: tokens.size44,
                          ),
                          icon: const Icon(Icons.more_vert),
                          tooltip: 'Plus d\'actions',
                          onPressed: () => onOpenMenu!(globalRectOf(context)),
                        ),
                      ),
                    ],
                    if (trailing != null) ...[
                      SizedBox(width: tokens.spaceXs),
                      trailing!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
