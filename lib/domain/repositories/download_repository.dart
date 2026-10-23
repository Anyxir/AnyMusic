/// Contrat de téléchargement hors-ligne par morceau (Phase D, tâche 4).
///
/// Premier périmètre d'**écriture locale** du projet : le domaine ne décrit
/// que des valeurs pures — ni `dart:io`, ni `http`, ni Drift (garde
/// `test/architecture/domain_is_pure_test.dart`). Le dossier de stockage, le
/// transfert GET unique et l'écriture atomique (`.part` puis renommage)
/// vivent dans `lib/data/downloads/` ; la feature ne parle qu'à ce contrat.
///
/// Politique de qualité (décision commanditaire 2026-10-18) : **320 kbps par
/// défaut** — le meilleur flux de `MediaStream` — avec repli **borné** sur la
/// qualité offerte la plus basse quand le 320 est indisponible ou échoue.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';

/// Débit cible par défaut d'un téléchargement : 320 kbps.
///
/// La cible vaut « le meilleur flux offert », soit 320 kbps quand la source
/// le propose. Exposée ici pour que l'implémentation, la feature et les tests
/// partagent le **même** littéral — jamais recopié.
const int kDownloadTargetBitrateKbps = 320;

/// Pas de publication obsolète : un delta de progression sous ce seuil
/// (quand le pourcent n'a pas changé) ne mérite pas un rebuild.
const int kProgressPublishBytesThreshold = 256 * 1024;

/// Progression d'un transfert de téléchargement.
///
/// Valeur **pure** : [totalBytes] vaut `null` quand la source ne publie pas
/// de `Content-Length` — `[fraction]` vaut alors `null` aussi (jamais de
/// total ni de pourcent inventés).
class DownloadProgress {
  /// Progression à un instant du transfert.
  const DownloadProgress({required this.receivedBytes, this.totalBytes});

  /// Octets déjà reçus depuis le début du transfert.
  final int receivedBytes;

  /// Octets attendus au total, `null` si la source ne le dit pas.
  final int? totalBytes;

  /// Fraction reçue, entre 0 et 1 — `null` sans [totalBytes] exploitable
  /// (total absent, nul ou inférieur à la somme déjà reçue).
  double? get fraction {
    final total = totalBytes;
    if (total == null || total <= 0 || receivedBytes < 0) return null;
    final value = receivedBytes / total;
    if (value < 0) return null;
    return value > 1 ? 1.0 : value;
  }

  /// Pourcentage **entier** (0..100) — `null` sans [totalBytes] exploitable.
  ///
  /// Calcul par entiers (`receivedBytes × 100 ~/ total`) : jamais l'artefact
  /// du float où `0.29 × 100` vaut `28.999…` et affiche 28 % pour 29 %
  /// (harmonise le throttle du contrôleur et l'affichage du bouton, correction
  /// revue T5/T10). Plafonnée à 100 si le total est dépassé.
  int? get percent {
    final total = totalBytes;
    if (total == null || total <= 0 || receivedBytes < 0) return null;
    if (receivedBytes >= total) return 100;
    return receivedBytes * 100 ~/ total;
  }

  @override
  bool operator ==(Object other) =>
      other is DownloadProgress &&
      other.receivedBytes == receivedBytes &&
      other.totalBytes == totalBytes;

  @override
  int get hashCode => Object.hash(receivedBytes, totalBytes);

  @override
  String toString() => 'DownloadProgress($receivedBytes/$totalBytes)';
}

/// Jeton d'annulation d'un transfert de téléchargement.
///
/// Valeur **mutable et non const** : [cancel] pose le drapeau, le dépôt
/// teste `[isCancelled]` entre chaque chunk — l'annulation n'est pas une
/// exception, c'est une lecture du drapeau.
class DownloadCancelToken {
  /// Un jeton encore actif.
  DownloadCancelToken();

  bool _cancelled = false;

  /// `true` dès que [cancel] a été appelé (jusqu'à la fin du transfert).
  bool get isCancelled => _cancelled;

  /// Demande l'arrêt du transfert porté par ce jeton (idempotent).
  void cancel() => _cancelled = true;
}

/// Qualité demandée à [DownloadRepository.download].
///
/// Le choix manuel de la qualité par l'utilisateur est hors périmètre v0
/// (brief tâche 4, non-objectifs) : ce sont les deux positions de la
/// politique automatique, pas un sélecteur exposé.
enum DownloadQuality {
  /// Meilleur flux offert — **320 kbps** quand il existe (défaut).
  ///
  /// Si le 320 n'est pas offert, ou si son transfert échoue, repli borné sur
  /// la qualité offerte la plus basse (au plus deux tentatives, jamais de
  /// boucle).
  best,

  /// Qualité offerte la plus basse, demandée explicitement (repli).
  lowest,
}

/// Morceau réellement présent dans le dossier local de l'application.
///
/// [localPath] est le chemin absolu du fichier (donnée opaque : le domaine
/// n'importe pas `dart:io`) ; c'est lui qui rend la lecture hors-ligne
/// possible, le fichier étant ouvert **par chemin** et non par URL.
/// [bytes] reflète la taille réelle du fichier sur le disque.
class DownloadedTrack {
  /// Un morceau téléchargé, identifié par son [id] source.
  const DownloadedTrack({
    required this.id,
    required this.title,
    required this.artists,
    required this.localPath,
    required this.qualityLabel,
    required this.bytes,
    this.albumName,
    this.durationSeconds,
    this.coverUrl,
    this.bitrateKbps,
    this.year,
    this.artistIds = const [],
  });

  /// Identifiant stable côté source (le même que [Song.id]).
  final String id;

  /// Titre affiché.
  final String title;

  /// Artistes crédités, dans l'ordre d'affichage.
  final List<String> artists;

  /// Album d'appartenance, si connu.
  final String? albumName;

  /// Durée en secondes, si connue (durée du catalogue, jamais fabriquée).
  final int? durationSeconds;

  /// URL de la pochette, si connu.
  final String? coverUrl;

  /// Chemin absolu du fichier local téléchargé.
  final String localPath;

  /// Libellé de qualité réellement téléchargé (ex. `'320kbps'`).
  final String qualityLabel;

  /// Débit réellement téléchargé en kbps, `null` si la source se tait.
  final int? bitrateKbps;

  /// Taille réelle du fichier sur le disque, en octets.
  final int bytes;

  /// Année de sortie portée depuis la [Song] téléchargée, `null` quand un
  /// index ancien (ou la source) ne la fournit pas.
  final String? year;

  /// Identifiants source des artistes, alignés par index sur [artists],
  /// portés depuis la [Song] téléchargée ; vide quand la source ne les
  /// fournit pas (index ancien lu tel quel).
  final List<String> artistIds;

  @override
  bool operator ==(Object other) =>
      other is DownloadedTrack &&
      runtimeType == other.runtimeType &&
      other.id == id &&
      other.title == title &&
      _listEquals(other.artists, artists) &&
      other.albumName == albumName &&
      other.durationSeconds == durationSeconds &&
      other.coverUrl == coverUrl &&
      other.localPath == localPath &&
      other.qualityLabel == qualityLabel &&
      other.bitrateKbps == bitrateKbps &&
      other.bytes == bytes &&
      other.year == year &&
      _listEquals(other.artistIds, artistIds);

  @override
  int get hashCode => Object.hash(
    id,
    title,
    Object.hashAll(artists),
    albumName,
    durationSeconds,
    coverUrl,
    localPath,
    qualityLabel,
    bitrateKbps,
    bytes,
    year,
    Object.hashAll(artistIds),
  );

  DownloadedTrack copyWith({
    String? id,
    String? title,
    List<String>? artists,
    String? localPath,
    String? qualityLabel,
    int? bytes,
    String? albumName,
    int? durationSeconds,
    String? coverUrl,
    int? bitrateKbps,
    String? year,
    List<String>? artistIds,
  }) {
    return DownloadedTrack(
      id: id ?? this.id,
      title: title ?? this.title,
      artists: artists ?? this.artists,
      localPath: localPath ?? this.localPath,
      qualityLabel: qualityLabel ?? this.qualityLabel,
      bytes: bytes ?? this.bytes,
      albumName: albumName ?? this.albumName,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      coverUrl: coverUrl ?? this.coverUrl,
      bitrateKbps: bitrateKbps ?? this.bitrateKbps,
      year: year ?? this.year,
      artistIds: artistIds ?? this.artistIds,
    );
  }
}

/// Gestion des téléchargements locaux, par morceau.
///
/// Toutes les opérations retournent un [Result] typé : jamais d'exception
/// au-delà de la frontière, jamais de contenu inventé (une liste vide est une
/// liste vide, un échec porte son [Failure]).
abstract interface class DownloadRepository {
  /// Télécharge [song] dans le dossier local de l'application.
  ///
  /// Politique : [DownloadQuality.best] (défaut) vise **320 kbps** et replie
  /// de façon bornée sur la qualité offerte la plus basse ; [quality] vise
  /// directement cette plus basse. Écriture atomique : un téléchargement
  /// interrompu ne laisse aucun fichier partiel.
  ///
  /// Refonte 2026-10-20 (§6) : [cancelToken] rend le transfert annulable
  /// (testé **entre** les chunks, en un seul GET streamé), [onProgress]
  /// publie la progression réelle à chaque chunk ([DownloadProgress] portant
  /// `receivedBytes` / `totalBytes` / `fraction`). Une annulation aboutit à
  /// `DownloadFailure(DownloadFailureReason.cancelled)` ; les paramètres
  /// omis gardent l'ancien comportement — aucun appel existant ne casse.
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  });

  /// Liste les morceaux réellement présents sur le disque ; dossier vide →
  /// `Ok([])` (jamais de contenu inventé). Un fichier disparu n'apparaît
  /// plus, même si l'index le référence encore.
  Future<Result<List<DownloadedTrack>, Failure>> list();

  /// Morceau [id] réellement présent sur le disque, ou `null` s'il n'y est
  /// pas — regard **ciblé** par identifiant, sans relire la liste complète.
  ///
  /// Le disque fait foi comme [list] : fichier absent ou entrée d'index
  /// orpheline → `Ok(null)` ; index illisible → échec typé. C'est l'opération
  /// de la lecture hors-ligne (`LocalFirstStreamResolver`) : un morceau non
  /// téléchargé ne doit coûter qu'une vérification, pas la lecture de tous
  /// les téléchargements sur le hot path de lecture.
  Future<Result<DownloadedTrack?, Failure>> find(String id);

  /// Supprime le fichier de [id] et son entrée.
  ///
  /// Idempotent : `Ok(true)` si [id] était téléchargé (fichier et/ou entrée
  /// retirés), `Ok(false)` sinon — jamais une erreur pour une cible absente.
  Future<Result<bool, Failure>> remove(String id);

  /// Espace réellement occupé par les téléchargements, en octets.
  Future<Result<int, Failure>> bytesUsed();
}

/// Énumère les qualités de flux offertes pour un morceau.
///
/// Collaboreur du repli de qualité : `StreamResolver` ne rend que **le**
/// meilleur flux, jamais la gamme complète dont le repli sur « la plus basse »
/// a besoin. Une seule requête `GET` du détail du morceau (aucun nouvel
/// endpoint), bornée comme le reste de la couche réseau.
abstract interface class QualityStreamSource {
  /// Flux offerts pour [song], **du meilleur au plus bas**, ou échec typé.
  ///
  /// Seules les entrées réellement jouables (URL absolue `.mp4`) sont
  /// rendues ; liste vide → [StreamFailure] `stream_missing`.
  Future<Result<List<MediaStream>, Failure>> streams(Song song);
}

/// Égalité de contenu pour les listes immuables (pas d'import Flutter ici).
bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Conversion `DownloadedTrack → Song` **partagée** par toutes les vues qui
/// affichent un morceau téléchargé (Bibliothèque, écran de gestion des
/// téléchargements) — le helper unique du domaine, jamais recopié par
/// écran (correction revue T8).
///
/// Porte uniquement l'affichage : pochette, artistes + ids, album, année,
/// durée et l'identifiant source commun. `resolvedStream` reste `null` — la
/// lecture d'un titre téléchargé repasse par le résolveur **local-d'abord**
/// (câblé au montage) : ce mappage n'est pas le chemin de lecture, uniquement
/// celui de l'affichage.
extension DownloadedTrackToSong on DownloadedTrack {
  /// Vue [Song] du morceau téléchargé, sans flux résolu.
  Song toSong() => Song(
    id: id,
    title: title,
    artists: artists,
    artistIds: artistIds,
    albumName: albumName,
    durationSeconds: durationSeconds,
    coverUrl: coverUrl,
    year: year,
  );
}
