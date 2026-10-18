/// Résolveur « local d'abord » (Phase D, tâche 4 — exigence 5).
///
/// Décorateur du contrat domaine [StreamResolver] : si le morceau demandé
/// est **déjà téléchargé** (présent dans le dossier local de l'application,
/// cf. [DownloadRepository.find]), son flux résolu est le fichier local
/// lui-même — ouvert **par chemin**, sans aucune requête réseau. Sinon, la
/// résolution est déléguée au résolveur [network] d'origine.
///
/// C'est cette pièce qui rend la lecture hors-ligne possible : monté sur le
/// `streamResolverProvider` du lecteur (composition, `main.dart`), il rend
/// transparente la différence entre « morceau téléchargé » et « morceau en
/// ligne » — le moteur reçoit un [MediaStream] dans les deux cas.
///
/// Discipline : le domaine n'importe ni `dart:io` ni `http` — ce décorateur
/// vit dans `lib/data/downloads/`, à la bonne couche, et ne fait que
/// croiser les deux contrats purs.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';

/// Résolution d'abord locale, réseau en repli.
final class LocalFirstStreamResolver implements StreamResolver {
  /// Un résolveur local-d'abord : [downloads] consulte le disque,
  /// [network] est le résolveur délégué (en production, le résolveur
  /// réseau réel ; en test, un faux qui échoue).
  const LocalFirstStreamResolver({
    required this.downloads,
    required this.network,
  });

  /// Source de vérité des fichiers présents sur le disque.
  final DownloadRepository downloads;

  /// Résolveur délégué pour les morceaux non téléchargés.
  final StreamResolver network;

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) async {
    // Un téléchargement est identique par son `id` source : c'est la clé de
    // rapprochement entre catalogue et disque (jamais le titre, jamais
    // l'index). Regard **ciblé** par identifiant (fix round) : le hot path de
    // lecture ne relit jamais la liste complète des téléchargements.
    final found = await downloads.find(song.id);
    switch (found) {
      case Ok<DownloadedTrack?, Failure>(:final value) when value != null:
        // Fichier local déjà prêt : le chemin tient lieu d'URL — aucun
        // réseau n'est consulté (lecture hors-ligne).
        return Ok<MediaStream, Failure>(
          MediaStream(
            url: value.localPath,
            qualityLabel: value.qualityLabel,
            bitrateKbps: value.bitrateKbps,
            container: 'mp4',
          ),
        );
      case Ok<DownloadedTrack?, Failure>():
      // Morceau absent du disque : délégué au réseau, comme prévu.
      case Err<DownloadedTrack?, Failure>():
      // Lecture du disque indisponible (index illisible…) : on ne peut
      // pas prouver un téléchargement — repli réseau, jamais d'invention
      // locale.
    }
    return network.resolve(song);
  }
}
