/// Contrôleur des artistes aimés (design refonte 2026-11-16).
///
/// Notifier Riverpod 3.x + flux `watch()` du dépôt. Pattern `PlaylistsNotifier`.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Notifier gérant la liste des artistes aimés.
class LikedArtistsNotifier extends Notifier<List<LikedArtist>> {
  @override
  List<LikedArtist> build() {
    final repo = ref.read(likedArtistsRepositoryProvider);
    // Watch du flux réactif du dépôt
    final subscription = repo.watch().listen((list) {
      if (ref.mounted) state = list;
    });
    ref.onDispose(subscription.cancel);
    return const [];
  }

  /// Bascule l'état "aimé" pour un artiste.
  Future<Result<void, Failure>> toggle(LikedArtist artist) async {
    final isLiked = state.any((a) => a.id == artist.id);
    if (isLiked) {
      return ref.read(likedArtistsRepositoryProvider).remove(artist.id);
    } else {
      return ref.read(likedArtistsRepositoryProvider).add(artist);
    }
  }

  /// Vérifie si un artiste est aimé.
  bool isLiked(String artistId) => state.any((a) => a.id == artistId);
}

/// Provider du contrôleur (NotifierProvider autoDispose).
final likedArtistsControllerProvider =
    NotifierProvider<LikedArtistsNotifier, List<LikedArtist>>(
      LikedArtistsNotifier.new,
    );
