// Interface du chargeur de source + registre (map source -> loader).
// Chaque implémentation isole son échec derrière Err(ImportFailure(fetchFailed))
// avec message « playlist publique ? » (rapport L-1).
library;

import 'import_source.dart';
import 'imported_track.dart';
import '../../core/errors/failures.dart';
import '../../core/errors/result.dart';

/// Interface pour charger une playlist depuis une source externe.
abstract interface class PlaylistSourceLoader {
  /// Charge une playlist depuis l'URL.
  /// Retourne ImportedPlaylist ou une Failure typée.
  Future<Result<ImportedPlaylist, Failure>> load(String url);
}

/// Registre des loaders par source.
/// Construit par le wiring (buildImportOverrides) et injecté dans le contrôleur.
class ImportSourceRegistry {
  ImportSourceRegistry._(this._loaders);

  final Map<ImportSource, PlaylistSourceLoader> _loaders;

  /// Récupère le loader pour une source, ou null si non supportée.
  PlaylistSourceLoader? get(ImportSource source) => _loaders[source];

  /// Vérifie si une source est supportée.
  bool supports(ImportSource source) => _loaders.containsKey(source);

  /// Crée un registre avec les loaders fournis.
  static ImportSourceRegistry create(
    Map<ImportSource, PlaylistSourceLoader> loaders,
  ) {
    return ImportSourceRegistry._(Map.unmodifiable(loaders));
  }
}
