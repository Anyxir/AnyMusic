/// Source de la pochette pour le fond de page AnyMusic (design refonte 2026-11-16) :
/// dérivée de la localisation courante (`/playlists`, `/playlist/<id>`,
/// `/artist/<id>`, etc.). Retourne `null` pour les routes sans pochette
/// (settings, search, etc.) → le fond reste neutre.
library;

import 'package:anymusic/features/artist/artist_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider familial : pour une [location] (chemin + query), renvoie l'URL
/// de la pochette à utiliser pour le fond de page, ou `null`.
final amRouteCoverUrlProvider =
    Provider.autoDispose.family<String?, String>((ref, String location) {
  final uri = Uri.parse(location);
  final segments = uri.pathSegments;

  // `/playlists` : pochette de la playlist "Titres aimés"
  // `/` et `''` (segments vides) → null (fond neutre)
  if (segments.length == 1 && segments.first == 'playlists') {
    final playlistsState = ref.watch(playlistsControllerProvider);
    final liked = playlistsState.playlists
        .where((p) => p.isLikedSongs)
        .firstOrNull;
    if (liked != null) {
      if (liked.coverUrl != null && liked.coverUrl!.isNotEmpty) {
        return liked.coverUrl;
      }
      if (liked.songs.isNotEmpty && liked.songs.first.coverUrl != null) {
        return liked.songs.first.coverUrl;
      }
    }
    // Pas de liked : première playlist disponible
    final first = playlistsState.playlists.firstOrNull;
    if (first != null) {
      if (first.coverUrl != null && first.coverUrl!.isNotEmpty) {
        return first.coverUrl;
      }
      if (first.songs.isNotEmpty && first.songs.first.coverUrl != null) {
        return first.songs.first.coverUrl;
      }
    }
    return null;
  }

  // `/playlist/<id>` : pochette de cette playlist
  if (segments.length == 2 && segments[0] == 'playlist') {
    final id = segments[1];
    final playlistsState = ref.watch(playlistsControllerProvider);
    final playlist = playlistsState.byId(id);
    if (playlist != null) {
      if (playlist.coverUrl != null && playlist.coverUrl!.isNotEmpty) {
        return playlist.coverUrl;
      }
      if (playlist.songs.isNotEmpty && playlist.songs.first.coverUrl != null) {
        return playlist.songs.first.coverUrl;
      }
    }
    return null;
  }

  // `/artist/<id>` : image de la fiche artiste
  if (segments.length == 2 && segments[0] == 'artist') {
    final id = segments[1];
    final artistAsync = ref.watch(artistControllerProvider(id));
    return artistAsync.value?.imageUrl;
  }

  // `/search/playlist/<id>` : playlist publique du catalogue
  if (segments.length == 3 && segments[1] == 'playlist') {
    return ref.watch(catalogPlaylistProvider(segments[2])).value?.coverUrl;
  }

  // Autres routes (settings, search, player, library, downloads, etc.) : neutre
  return null;
});