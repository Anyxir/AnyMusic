/// Contrat de résolution d'un flux média lisible à partir d'une [Song].
///
/// L'entrée est une [Song] telle que renvoyée par le catalogue (sans flux) ;
/// la sortie est un [MediaStream] unique, le meilleur disponible. Les
/// implémentations réseau sont portées par Plan 2.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';

/// Résout l'URL de lecture d'un morceau.
abstract interface class StreamResolver {
  /// Résout le meilleur flux lisible pour [song].
  ///
  /// Renvoie un [StreamFailure] typé (URL expirée, codec non supporté…)
  /// en cas d'échec, jamais une exception.
  Future<Result<MediaStream, Failure>> resolve(Song song);
}
