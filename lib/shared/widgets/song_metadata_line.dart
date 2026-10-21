/// Ligne de métadonnées d'un morceau (spec refonte §5, tâche 5) :
/// « Artistes · Album · Année · Durée ».
///
/// Un seul widget [Wrap] réutilisé par toutes les listes et le lecteur :
/// - chaque segment est **omis** si la source ne le fournit — jamais
///   d'information inventée (un album inconnu n'est pas affiché) ;
/// - le séparateur `·` n'existe qu'entre deux segments présents ;
/// - aucune donnée du tout → le composant se replie silencieusement
///   ([SizedBox.shrink]) : une ligne sans métadonnées n'occupe pas la
///   place d'une ligne disposée vide ;
/// - ellipsis interdit sur ce bloc : le texte secondaire passe à la ligne
///   ([Wrap], `Text.softWrap`), jamais `TextOverflow.ellipsis` — le
///   débordement est testé par radiographie à 360 px.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:flutter/material.dart';

/// Ligne de métadonnées dérivée d'un [Song].
class SongMetadataLine extends StatelessWidget {
  const SongMetadataLine({
    super.key,
    required this.song,
    this.maxLines,
    this.showDuration = true,
  });

  /// Le morceau rendu.
  final Song song;

  /// Nombre de lignes des segments **textuels** (album, année, durée) ;
  /// `null` → les textes passent librement à la ligne et le Wrap retourne
  /// les segments. Les artistes ([ArtistLinks]) d'étiquette respective
  /// émarginés au Wrap sans jamais être ellipsisés — jamais de
  /// `TextOverflow.ellipsis` sur ce bloc.
  final int? maxLines;

  /// Désactive le segment durée (la tuile l'affiche à droite, le lecteur
  /// la garde dans la ligne).
  final bool showDuration;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.bodyMedium?.copyWith(color: tokens.textSecondary);

    final children = <Widget>[];
    var first = true;
    void add(Widget segment) {
      if (!first) {
        children.add(Text('·', style: style, semanticsLabel: null));
      }
      first = false;
      children.add(segment);
    }

    if (song.artists.isNotEmpty) {
      add(ArtistLinks(song: song, style: ArtistLinkStyle.secondary));
    }
    if (song.albumName case final album? when album.isNotEmpty) {
      add(Text(album, style: style, maxLines: maxLines));
    }
    if (song.year case final year? when year.isNotEmpty) {
      add(Text(year, style: style, maxLines: maxLines));
    }
    if (showDuration && song.durationSeconds != null) {
      add(
        Text(
          formatSongDuration(song.durationSeconds!),
          style: style,
          maxLines: maxLines,
        ),
      );
    }

    if (children.isEmpty) return const SizedBox.shrink();

    return Wrap(
      spacing: tokens.spaceXs,
      runSpacing: tokens.spaceXs,
      runAlignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}

/// Durée en secondes → libellé lisible : `m:ss` local, `h:mm:ss` au-delà
/// d'une heure (padded à deux chiffres — `1:02:03`, jamais `1:2:3`).
String formatSongDuration(int durationSeconds) {
  final hours = durationSeconds ~/ 3600;
  final minutes = (durationSeconds % 3600) ~/ 60;
  final seconds = durationSeconds % 60;
  if (hours > 0) {
    return '$hours:${_two(minutes)}:${_two(seconds)}';
  }
  return '$minutes:${_two(seconds)}';
}

String _two(int value) => value.toString().padLeft(2, '0');
