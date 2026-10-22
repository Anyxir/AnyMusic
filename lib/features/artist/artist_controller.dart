/// Contrôleur de la fiche artiste (refonte Liquid Glass 2026-10-20, tâche 9).
///
/// Un [FutureProvider.family] par identifiant : la fiche est demandée au
/// dépôt du catalogue **déjà exposé** à l'application
/// ([searchRepositoryProvider] — surchargé à la composition `main.dart`,
/// comme pour la Recherche la feature ne dépend que du contrat du domaine).
/// Aucun cache maison : la famille porte son état et `ref.invalidate` est la
/// seule relecture (bouton « Réessayer »).
///
/// Discipline des échecs : le dépôt retourne un [Result] — un échec typé est
/// publié tel quel comme erreur de la famille (`throw failure`) ; l'écran
/// lit l'[AsyncValue] et rend le même objet. Aucune exception n'appelle ni
/// message ni libellé fabriqué : la table de messages vit dans l'écran
/// (`artistErrorMessage`), hors de ce fichier.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Provider de la fiche de l'artiste [id], avec ses morceaux vedettes.
///
/// Toute `Failure` est définitive (404 du catalogue, réseau indisponible…) :
/// le retry automatique de Riverpod est désactivé (`retry: (_, _) => null`),
/// conformément à la doctrine du dépôt (« une séquence unique, aucune boucle
/// de retry »). Le seul nouveau départ est l'utilisateur via « Réessayer »,
/// qui `ref.invalidate` la famille.
final artistControllerProvider = FutureProvider.family<ArtistDetail, String>((
  ref,
  id,
) async {
  final result = await ref.watch(searchRepositoryProvider).artist(id);
  switch (result) {
    case Ok<ArtistDetail, Failure>(:final value):
      return value;
    case Err<ArtistDetail, Failure>(:final failure):
      // Échec typé : la Failure traverse la frontière telle quelle —
      // l'écran affiche sa table, le code n'est jamais inventé ni caché.
      throw failure;
  }
}, retry: (_, _) => null);
