/// Contrat domaine : artistes aimés (design refonte 2026-11-16).
///
/// Indépendant des titres aimés — l'utilisateur aime manuellement un artiste
/// depuis sa fiche. La persistance est locale (SharedPreferences JSON).
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Artiste aimé — valeur immuable.
class LikedArtist {
  const LikedArtist({
    required this.id,
    required this.name,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String? imageUrl;

  @override
  bool operator ==(Object other) =>
      other is LikedArtist &&
      other.id == id &&
      other.name == name &&
      other.imageUrl == imageUrl;

  @override
  int get hashCode => Object.hash(id, name, imageUrl);

  /// Crée une copie avec champs optionnels.
  LikedArtist copyWith({String? id, String? name, String? imageUrl}) =>
      LikedArtist(
        id: id ?? this.id,
        name: name ?? this.name,
        imageUrl: imageUrl ?? this.imageUrl,
      );
}

/// Dépôt des artistes aimés — lecture + écriture locale.
abstract class LikedArtistsRepository {
  /// Liste courante.
  Future<Result<List<LikedArtist>, Failure>> list();

  /// Flux réactif : émet la liste à l'écoute, puis chaque mutation.
  Stream<List<LikedArtist>> watch();

  /// Ajoute ou met à jour (idempotent sur l'id).
  Future<Result<LikedArtist, Failure>> add(LikedArtist artist);

  /// Retire par id (idempotent : absent = no-op).
  Future<Result<void, Failure>> remove(String id);
}

/// Provider du dépôt (surchargé en test).
final likedArtistsRepositoryProvider = Provider<LikedArtistsRepository>((ref) =>
    throw UnimplementedError('likedArtistsRepositoryProvider must be overridden'));