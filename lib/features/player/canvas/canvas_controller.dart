/// Petite vidéo en boucle du morceau en cours, cherchée seulement quand un
/// écran l'affiche.
library;

import 'package:anymusic/core/theme/lucid_appearance.dart';
import 'package:anymusic/data/covers/offline_videos.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Adresse ou fichier de la vidéo d'un morceau, `null` s'il n'en a pas
/// (ou en cas de panne : la pochette reste affichée).
typedef CanvasFinder = Future<String?> Function(Song song);

/// Recherche des vidéos, branchée par `main()`. Sans elle : aucune.
final canvasFinderProvider = Provider<CanvasFinder>(
  (ref) =>
      (_) async => null,
);

final _searchProvider = FutureProvider.autoDispose<String?>((ref) {
  final song = ref.watch(playerControllerProvider.select((s) => s.song));
  if (song == null) return Future.value();
  // Morceau téléchargé : sa vidéo est sur l'appareil, réseau ou non.
  final local = ref.watch(offlineVideosProvider)?.pathOf(song.id);
  return local != null
      ? Future.value(local)
      : ref.watch(canvasFinderProvider)(song);
});

/// Vidéo à afficher pour le morceau en cours, `null` : la pochette.
final currentCanvasProvider = Provider.autoDispose<String?>((ref) {
  if (!ref.watch(lucidAppearanceProvider.select((a) => a.canvas))) return null;
  final search = ref.watch(_searchProvider);
  // Pendant une recherche, `value` est encore la vidéo du titre d'avant.
  return search.isLoading ? null : search.value;
});
