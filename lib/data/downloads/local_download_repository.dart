/// Dépôt de téléchargement local : transfert GET unique + écriture fichier
/// dans le dossier de l'application (Phase D, tâche 4).
///
/// Premier périmètre d'**écriture locale** du projet : le réseau reste en
/// lecture seule (C1 — uniquement `GET`, aucun en-tête secret, aucun verbe
/// d'écriture distante) et seuls `dart:io` + `http` sont mobilisés, dans
/// `lib/data/downloads/` — le domaine et les features ne voient que le
/// contrat [DownloadRepository].
///
/// Flux de travail d'un téléchargement :
/// 1. réutilise `song.resolvedStream` (déjà résolu par `StreamResolver`)
///    ou résout une fois via le contrat [StreamResolver] — jamais de nouvel
///    endpoint ;
/// 2. **un seul GET** du flux choisi, timeout borné (C2, 8 s par défaut) ;
/// 3. copie dans le dossier local, puis index `downloads.json` mis à jour.
///
/// Les chemins de fichier sont dérivés de l'id source, sanitisés
/// (`[^A-Za-z0-9._-]` → `_`) : aucun séparateur ne peut s'infiltrer, donc
/// aucune écriture hors du dossier.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:http/http.dart' as http;

/// Implémentation `dart:io` + `http` du contrat [DownloadRepository].
class LocalDownloadRepository implements DownloadRepository {
  /// Dépôt écrivant dans [directory], transférant via [client] (MockClient
  /// en test), résolvant les flux via [resolver] et enumerant les qualités
  /// offertes via [qualitySource] (repli borné).
  LocalDownloadRepository({
    required this.resolver,
    required this.qualitySource,
    required this.client,
    required this.directory,
    this.timeout = const Duration(seconds: 8),
  });

  /// Résolveur de flux du domaine : n'est appelé que si [Song.resolvedStream]
  /// est absent.
  final StreamResolver resolver;

  /// Source des qualités offertes, consultée **seulement** quand la
  /// politique de qualité en a besoin (une seule fois par téléchargement).
  final QualityStreamSource qualitySource;

  /// Client HTTP injecté (GET uniquement ; MockClient en test).
  final http.Client client;

  /// Dossier local de l'application recevant les fichiers et l'index.
  final Directory directory;

  /// Timeout borné appliqué au transfert (8 s par défaut, C2).
  final Duration timeout;

  /// Nom de l'index des téléchargements, dans [directory].
  static const String indexFileName = 'downloads.json';

  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) async {
    // 0. Index lisible : un index corrompu **refuse** le téléchargement
    //    (échec typé) plutôt que d'être reparsé à vide — sinon les autres
    //    morceaux resteraient sur disque (et dans `bytesUsed()`) tout en
    //    disparaissant de `list()`.
    final indexCheck = _readIndexChecked();
    final indexFailure = indexCheck.when(ok: (_) => null, err: (f) => f);
    if (indexFailure != null) {
      return Err<DownloadedTrack, Failure>(indexFailure);
    }

    // 1. Flux choisi : le déjà-résolu d'abord, puis une résolution unique
    //    via le contrat du domaine (échec typé, jamais une exception).
    final Result<MediaStream, Failure> primaryResult;
    try {
      final attached = song.resolvedStream;
      primaryResult = attached != null
          ? Ok<MediaStream, Failure>(attached)
          : await resolver.resolve(song);
    } catch (error) {
      return Err<DownloadedTrack, Failure>(_boundaryFailure(error));
    }
    final primaryFailure = primaryResult.when(ok: (_) => null, err: (f) => f);
    if (primaryFailure != null) {
      return Err<DownloadedTrack, Failure>(primaryFailure);
    }
    final primary = (primaryResult as Ok<MediaStream, Failure>).value;
    final primaryUri = Uri.tryParse(primary.url);
    if (primaryUri == null || !primaryUri.isAbsolute) {
      // Cible inexploitable : refusée avant tout transfert (le résolveur
      // filtre déjà ; garde défensive contre un morceau rattaché à la main).
      return const Err<DownloadedTrack, Failure>(
        StreamFailure(StreamFailureReason.missing),
      );
    }

    // 2. Gamme des qualités offertes : consultée **seulement** si la
    //    politique en a besoin — une seule fois au plus (C2, pas de boucle).
    var candidates = <MediaStream>[primary];
    var sourceConsulted = false;
    if (quality == DownloadQuality.lowest ||
        primary.bitrateKbps != kDownloadTargetBitrateKbps) {
      final consulted = await _consultQualitySource(song);
      final consultFailure = consulted.when(ok: (_) => null, err: (f) => f);
      if (consultFailure != null) {
        return Err<DownloadedTrack, Failure>(consultFailure);
      }
      candidates = _merged(
        candidates,
        (consulted as Ok<List<MediaStream>, Failure>).value,
      );
      sourceConsulted = true;
    }

    // 3. Tentatives bornées, dans l'ordre de la politique (au plus 2). Une
    //    annulation est **définitive** : le repli de qualité ne relance pas
    //    un transfert que l'utilisateur vient d'arrêter.
    final attempts = _attemptsFor(candidates, quality);
    if (attempts.isEmpty) {
      return const Err<DownloadedTrack, Failure>(
        StreamFailure(StreamFailureReason.missing),
      );
    }
    Failure? firstFailure;
    for (var i = 0; i < attempts.length; i++) {
      final stream = attempts[i];
      final attempt = await _transfer(
        song,
        stream,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
      final attemptFailure = attempt.when(ok: (_) => null, err: (f) => f);
      if (attemptFailure == null) return attempt;
      if (_isCancelled(attemptFailure, cancelToken)) return attempt;
      firstFailure ??= attemptFailure;

      // Repli tardif : la cible 320 a raté et la gamme n'était pas connue →
      // une seule consultation, les tentatives restantes s'y ajoutent.
      if (!sourceConsulted &&
          stream.bitrateKbps == kDownloadTargetBitrateKbps) {
        final consulted = await _consultQualitySource(song);
        sourceConsulted = true;
        if (consulted.when(ok: (_) => null, err: (f) => f) == null) {
          candidates = _merged(
            candidates,
            (consulted as Ok<List<MediaStream>, Failure>).value,
          );
          for (final extra in _attemptsFor(candidates, quality)) {
            if (!attempts.any((s) => s.url == extra.url)) attempts.add(extra);
          }
        }
      }
    }
    return Err<DownloadedTrack, Failure>(
      firstFailure ?? const DownloadFailure(DownloadFailureReason.unknown),
    );
  }

  /// Consulte [qualitySource] pour [song] ; une exception du collègue devient
  /// un échec typé au lieu de traverser la frontière.
  Future<Result<List<MediaStream>, Failure>> _consultQualitySource(
    Song song,
  ) async {
    try {
      return await qualitySource.streams(song);
    } catch (error) {
      return Err<List<MediaStream>, Failure>(_boundaryFailure(error));
    }
  }

  /// Candidats de [candidates] puis de [extra], dédupliqués par URL (l'ordre
  /// du premier est conservé).
  List<MediaStream> _merged(
    List<MediaStream> candidates,
    List<MediaStream> extra,
  ) {
    final seen = <String>{for (final s in candidates) s.url};
    return <MediaStream>[
      ...candidates,
      for (final s in extra)
        if (seen.add(s.url)) s,
    ];
  }

  /// Tentatives à mener, **au plus deux**, dans l'ordre de la politique :
  /// - `best` avec un 320 offert → le 320, puis la plus basse (repli) ;
  /// - `best` sans 320 → la plus basse d'abord, la meilleure en dernier
  ///   recours (« 320 indisponible → plus basse », exigence 3 du brief) ;
  /// - `lowest` → la plus basse seule, sans repli vers le haut.
  List<MediaStream> _attemptsFor(
    List<MediaStream> candidates,
    DownloadQuality quality,
  ) {
    if (candidates.isEmpty) return const <MediaStream>[];
    final sorted = [...candidates]
      ..sort((a, b) => (b.bitrateKbps ?? -1).compareTo(a.bitrateKbps ?? -1));
    final lowest = sorted.last;
    if (quality == DownloadQuality.lowest) return <MediaStream>[lowest];
    MediaStream? target320;
    for (final stream in sorted) {
      if (stream.bitrateKbps == kDownloadTargetBitrateKbps) {
        target320 = stream;
        break;
      }
    }
    if (target320 != null) {
      return <MediaStream>[target320, if (lowest.url != target320.url) lowest];
    }
    final best = sorted.first;
    return <MediaStream>[lowest, if (best.url != lowest.url) best];
  }

  /// Frontière : un échec déjà typé fait foi, tout le reste devient une panne
  /// de téléchargement non classée — jamais une exception au-delà.
  Failure _boundaryFailure(Object error) => error is Failure
      ? error
      : const DownloadFailure(DownloadFailureReason.unknown);

  /// Une demande d'annulation fait foi : le drapeau du jeton prime sur
  /// l'échec renvoyé (même après un repli de qualité entamé).
  /// Corps du transfert interrompu dès la demande d'annulation — **même
  /// pendant l'attente** d'un chunk qui n'en finit pas d'arriver (pulse de
  /// 50 ms) : le `await for` seul ne verrait une annulation qu'au prochain
  /// chunk, ce qui laisserait le transfert bloqué indéfiniment. Après
  /// interruption, le `.part` est nettoyé par le `finally` de [_transfer].
  Stream<List<int>> _interruptible(
    Stream<List<int>> source,
    DownloadCancelToken? cancelToken,
  ) {
    if (cancelToken == null) return source.timeout(timeout);
    late StreamController<List<int>> controller;
    late StreamSubscription<List<int>> sourceSub;
    Timer? pulse;
    controller = StreamController<List<int>>(
      onListen: () {
        sourceSub = source
            .timeout(timeout)
            .listen(
              controller.add,
              onError: controller.addError,
              onDone: controller.close,
            );
        pulse = Timer.periodic(const Duration(milliseconds: 50), (_) {
          if (cancelToken.isCancelled) {
            pulse?.cancel();
            // Clôture du flux : le `await for` de [_transfer] s'achève sans
            // chunk supplémentaire, l'annulation est ensuite traitée là.
            controller.close();
          }
        });
      },
      // Fin du transfert (fait ou abandon du `await for`) : le pulse et le
      // sous-abonnement source sont libérés entièrement.
      onCancel: () {
        pulse?.cancel();
        // Abandon de la source sans attendre la fin de son propre abandon :
        // un flux sans fin (découpe réseau morte) n'a pas de complétion
        // d'annulation à attendre — le nettoyage du `.part` du `finally` de
        // [_transfer] n'en dépend pas.
        sourceSub.cancel();
      },
    );
    return controller.stream;
  }

  bool _isCancelled(Failure failure, DownloadCancelToken? cancelToken) =>
      (cancelToken?.isCancelled ?? false) ||
      (failure is DownloadFailure &&
          failure.reason == DownloadFailureReason.cancelled);

  /// Transfert **unique** de [stream] vers le fichier de [song] : un GET
  /// streamé borné, écriture dans `.part` par chunks, progression réelle
  /// (`Content-Length` quand la source la publie), publication par
  /// renommage, index à jour.
  ///
  /// Aucun fichier n'existe à l'entrée : le fichier final n'apparaît qu'après
  /// un transfert complet (écriture atomique), et tout échec repart sans
  /// laisser de partiel. L'annulation est testée **entre** les chunks —
  /// le dernier chunk écrit n'est jamais le début d'une publication.
  Future<Result<DownloadedTrack, Failure>> _transfer(
    Song song,
    MediaStream stream, {
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) async {
    final finalPath = pathFor(song.id);
    final partFile = File('$finalPath.part');
    IOSink? sink;
    var published = false;

    try {
      final uri = Uri.tryParse(stream.url);
      if (uri == null || !uri.isAbsolute) {
        return const Err<DownloadedTrack, Failure>(
          StreamFailure(StreamFailureReason.missing),
        );
      }

      // Un seul GET du flux choisi, timeout borné (C2 : 8 s par défaut).
      final response = await client
          .send(http.Request('GET', uri))
          .timeout(timeout);
      if (cancelToken?.isCancelled ?? false) {
        await _discardQuietly(response);
        return const Err<DownloadedTrack, Failure>(
          DownloadFailure(DownloadFailureReason.cancelled),
        );
      }
      if (response.statusCode < 200 || response.statusCode > 299) {
        await _discardQuietly(response);
        return Err<DownloadedTrack, Failure>(HttpFailure(response.statusCode));
      }

      // Total fiable : `Content-Length` quand la source le publie. Sans
      // total, la progression porte les octets seuls (`totalBytes: null`).
      final totalBytes =
          response.contentLength ??
          _intHeader(response.headers['content-length']);

      if (!directory.existsSync()) {
        directory.createSync(recursive: true);
      }

      // Écriture dans `.part` : ni le fichier final ni l'index ne sont
      // touchés tant que le corps n'est pas intégralement reçu. Chaque
      // chunk est écrit puis publié en progression, et l'annulation est
      // testée **entre** deux chunks — un chunk reçu n'est jamais coupé.
      sink = partFile.openWrite();
      var received = 0;
      var lastReported = -1;
      await for (final chunk in _interruptible(response.stream, cancelToken)) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<DownloadedTrack, Failure>(
            DownloadFailure(DownloadFailureReason.cancelled),
          );
        }
        sink.add(chunk);
        received += chunk.length;
        if (onProgress != null && received > 0 && received != lastReported) {
          lastReported = received;
          onProgress(
            DownloadProgress(receivedBytes: received, totalBytes: totalBytes),
          );
        }
      }
      // Dernier état de progression : certifié complet (100 % quand un
      // total était connu) — publié une seule fois, sans doublon d'octets.
      if (cancelToken?.isCancelled ?? false) {
        // Annulation intervenue pendant l'attente : le flux a été clôturé
        // par [_interruptible] — rien n'est publié, jamais un partiel.
        return const Err<DownloadedTrack, Failure>(
          DownloadFailure(DownloadFailureReason.cancelled),
        );
      }
      if (onProgress != null && received != lastReported) {
        onProgress(
          DownloadProgress(receivedBytes: received, totalBytes: totalBytes),
        );
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (await partFile.length() == 0) {
        return const Err<DownloadedTrack, Failure>(
          DownloadFailure(DownloadFailureReason.empty),
        );
      }

      // Publication : remplace un éventuel fichier précédent, puis index.
      final file = File(finalPath);
      if (await file.exists()) await file.delete();
      await partFile.rename(finalPath);
      published = true;

      final track = DownloadedTrack(
        id: song.id,
        title: song.title,
        artists: List<String>.unmodifiable(song.artists),
        albumName: song.albumName,
        durationSeconds: song.durationSeconds,
        coverUrl: song.coverUrl,
        localPath: file.path,
        qualityLabel: stream.qualityLabel,
        bitrateKbps: stream.bitrateKbps,
        bytes: file.lengthSync(),
        year: song.year,
        artistIds: List<String>.unmodifiable(song.artistIds),
      );
      final index = _readIndex()..removeWhere((e) => e['id'] == song.id);
      index.add(_trackToJson(track));
      _writeIndex(index);
      return Ok<DownloadedTrack, Failure>(track);
    } on TimeoutException {
      return const Err<DownloadedTrack, Failure>(TimeoutFailure());
    } on SocketException {
      return const Err<DownloadedTrack, Failure>(NoConnectionFailure());
    } on http.ClientException {
      return const Err<DownloadedTrack, Failure>(NoConnectionFailure());
    } on FormatException {
      // Index devenu illisible pendant le transfert : même discipline que
      // pour l'index refusé — rien n'est publié, jamais un fichier invisible.
      if (published) _deleteQuietly(finalPath);
      return const Err<DownloadedTrack, Failure>(InvalidJsonFailure());
    } on FileSystemException {
      // Index refusé après publication : on retire le fichier pour ne pas
      // laisser un téléchargement invisible de `list()` (orphelin).
      if (published) _deleteQuietly(finalPath);
      return const Err<DownloadedTrack, Failure>(
        DownloadFailure(DownloadFailureReason.storage),
      );
    } catch (error) {
      // Frontière : aucune exception ne traverse. Un échec déjà typé est
      // conservé tel quel, tout le reste devient une panne non classée.
      if (error is Failure) return Err<DownloadedTrack, Failure>(error);
      return const Err<DownloadedTrack, Failure>(
        DownloadFailure(DownloadFailureReason.unknown),
      );
    } finally {
      // Nettoyage : le sink est refermé **avant** la suppression (Windows
      // refuse de supprimer un fichier ouvert), puis `.part` disparaît —
      // jamais de partiel, même après coupure.
      final pending = sink;
      if (pending != null) {
        try {
          await pending.close();
        } catch (_) {
          // Sink déjà en erreur : sa fermeture est déjà acquise.
        }
      }
      if (!published && partFile.existsSync()) _deleteQuietly(partFile.path);
    }
  }

  /// Range [source], une musique du téléphone, parmi les téléchargements de
  /// [song]. [source] est déplacé.
  Future<Result<DownloadedTrack, Failure>> importFile(
    File source,
    Song song, {
    int? bitrateKbps,
  }) async {
    final target = File(pathFor(song.id));
    var moved = false;
    try {
      // Lu d'abord : un index illisible refuse l'import, comme un transfert.
      _readIndex();
      if (!directory.existsSync()) directory.createSync(recursive: true);
      try {
        await source.rename(target.path);
      } on FileSystemException {
        // Autre volume : copie puis suppression.
        await source.copy(target.path);
        await source.delete();
      }
      moved = true;
      final track = DownloadedTrack(
        id: song.id,
        title: song.title,
        artists: song.artists,
        albumName: song.albumName,
        durationSeconds: song.durationSeconds,
        coverUrl: song.coverUrl,
        localPath: target.path,
        qualityLabel: 'Fichier du téléphone',
        bitrateKbps: bitrateKbps,
        bytes: target.lengthSync(),
        year: song.year,
        artistIds: song.artistIds,
      );
      _writeIndex(
        _readIndex()
          ..removeWhere((e) => e['id'] == song.id)
          ..add(_trackToJson(track)),
      );
      return Ok<DownloadedTrack, Failure>(track);
    } on FormatException {
      if (moved) _deleteQuietly(target.path);
      return const Err<DownloadedTrack, Failure>(InvalidJsonFailure());
    } on FileSystemException {
      if (moved) _deleteQuietly(target.path);
      return const Err<DownloadedTrack, Failure>(
        DownloadFailure(DownloadFailureReason.storage),
      );
    }
  }

  @override
  Future<Result<List<DownloadedTrack>, Failure>> list() async {
    try {
      final tracks = <DownloadedTrack>[];
      for (final entry in _readIndex()) {
        final parsed = _trackFromJson(entry);
        if (parsed == null) continue;
        // La réalité du disque prime sur l'index : un fichier disparu n'est
        // plus listé (jamais de contenu fantôme).
        final file = File(pathFor(parsed.id));
        if (!file.existsSync()) continue;
        tracks.add(_withRealBytes(parsed, file.lengthSync()));
      }
      return Ok<List<DownloadedTrack>, Failure>(List.unmodifiable(tracks));
    } on FormatException {
      return const Err<List<DownloadedTrack>, Failure>(InvalidJsonFailure());
    } on FileSystemException {
      return const Err<List<DownloadedTrack>, Failure>(
        DownloadFailure(DownloadFailureReason.storage),
      );
    } catch (error) {
      if (error is Failure) return Err<List<DownloadedTrack>, Failure>(error);
      return const Err<List<DownloadedTrack>, Failure>(
        DownloadFailure(DownloadFailureReason.unknown),
      );
    }
  }

  @override
  Future<Result<DownloadedTrack?, Failure>> find(String id) async {
    try {
      final file = File(pathFor(id));
      // Regard ciblé : le morceau absent (le cas courant sur le hot path de
      // lecture) ne coûte qu'une vérification — l'index n'est pas relu.
      if (!file.existsSync()) {
        return const Ok<DownloadedTrack?, Failure>(null);
      }
      for (final entry in _readIndex()) {
        final parsed = _trackFromJson(entry);
        if (parsed == null || parsed.id != id) continue;
        // Entrée **et** fichier : le disque fait foi (une entrée orpheline
        // n'est pas un morceau téléchargé).
        return Ok<DownloadedTrack?, Failure>(
          _withRealBytes(parsed, file.lengthSync()),
        );
      }
      return const Ok<DownloadedTrack?, Failure>(null);
    } on FormatException {
      return const Err<DownloadedTrack?, Failure>(InvalidJsonFailure());
    } on FileSystemException {
      return const Err<DownloadedTrack?, Failure>(
        DownloadFailure(DownloadFailureReason.storage),
      );
    } catch (error) {
      if (error is Failure) return Err<DownloadedTrack?, Failure>(error);
      return const Err<DownloadedTrack?, Failure>(
        DownloadFailure(DownloadFailureReason.unknown),
      );
    }
  }

  @override
  Future<Result<bool, Failure>> remove(String id) async {
    try {
      // L'index est lu **avant** toute suppression : un index corrompu rend
      // un échec typé plutôt qu'une suppression muette et inachevée.
      final index = _readIndex();
      final kept = index.where((e) => e['id'] != id).toList();
      final file = File(pathFor(id));
      var removedAnything = false;
      if (file.existsSync()) {
        file.deleteSync();
        removedAnything = true;
      }
      if (kept.length != index.length) {
        _writeIndex(kept);
        removedAnything = true;
      }
      return Ok<bool, Failure>(removedAnything);
    } on FormatException {
      return const Err<bool, Failure>(InvalidJsonFailure());
    } on FileSystemException {
      return const Err<bool, Failure>(
        DownloadFailure(DownloadFailureReason.storage),
      );
    } catch (error) {
      if (error is Failure) return Err<bool, Failure>(error);
      return const Err<bool, Failure>(
        DownloadFailure(DownloadFailureReason.unknown),
      );
    }
  }

  @override
  Future<Result<int, Failure>> bytesUsed() async {
    if (!directory.existsSync()) return const Ok<int, Failure>(0);
    var total = 0;
    for (final entry in directory.listSync()) {
      // Seuls les fichiers finalisés comptent : un `.part` n'est jamais un
      // téléchargement.
      if (entry is File && entry.path.endsWith('.mp4')) {
        total += entry.lengthSync();
      }
    }
    return Ok<int, Failure>(total);
  }

  /// Chemin absolu du fichier de [id] : id sanitisé, aucune traversal.
  String pathFor(String id) {
    final safe = id.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return '${directory.path}${Platform.pathSeparator}$safe.mp4';
  }

  // ----------------------------------------------------------- index JSON

  /// Index lu **avant** toute écriture : un index illisible devient un
  /// échec typé (jamais une reconstruction à vide qui effacerait les autres
  /// morceaux de `list()` alors qu'ils sont toujours sur disque).
  Result<List<Map<String, dynamic>>, Failure> _readIndexChecked() {
    try {
      return Ok<List<Map<String, dynamic>>, Failure>(_readIndex());
    } on FormatException {
      return const Err<List<Map<String, dynamic>>, Failure>(
        InvalidJsonFailure(),
      );
    } on FileSystemException {
      return const Err<List<Map<String, dynamic>>, Failure>(
        DownloadFailure(DownloadFailureReason.storage),
      );
    } catch (error) {
      if (error is Failure) {
        return Err<List<Map<String, dynamic>>, Failure>(error);
      }
      return const Err<List<Map<String, dynamic>>, Failure>(
        DownloadFailure(DownloadFailureReason.unknown),
      );
    }
  }

  /// Corps HTTP déjà refusé : on le consomme (ou on tente de) pour libérer
  /// la connexion, sans jamais laisser une erreur asynchrane non traitée.
  Future<void> _discardQuietly(http.StreamedResponse response) async {
    try {
      await response.stream.drain<void>();
    } catch (_) {
      // Corps lui-même défaillant : l'échec HTTP retenu fait foi.
    }
  }

  /// `Content-Length` transporté en en-tête texte → entier, ou `null`.
  int? _intHeader(String? raw) {
    if (raw == null) return null;
    return int.tryParse(raw.trim());
  }

  /// Suppression best-effort (nettoyage déjà en cours d'un échec).
  void _deleteQuietly(String path) {
    try {
      final file = File(path);
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // Un nettoyage qui échoue ne doit pas masquer l'échec d'origine.
    }
  }

  /// Index brut (`downloads.json`) ; absent → vide.
  List<Map<String, dynamic>> _readIndex() {
    final file = File(indexFilePath);
    if (!file.existsSync()) return <Map<String, dynamic>>[];
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! List) return <Map<String, dynamic>>[];
    return [
      for (final item in decoded)
        if (item is Map<String, dynamic>) item,
    ];
  }

  /// Chemin de l'index dans [directory].
  String get indexFilePath =>
      '${directory.path}${Platform.pathSeparator}$indexFileName';

  /// Écriture **atomique** de l'index : `.part` puis renommage, la même
  /// discipline que les fichiers de morceau — jamais d'index tronqué par une
  /// écriture interrompue. Un échec nettoie son `.part` puis se propage
  /// (l'appelant annule la publication), l'index antérieur restant intact.
  void _writeIndex(List<Map<String, dynamic>> entries) {
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    final part = File('$indexFilePath.part');
    try {
      part.writeAsStringSync(jsonEncode(entries));
      part.renameSync(indexFilePath);
    } on FileSystemException {
      _deleteQuietly(part.path);
      rethrow;
    }
  }

  Map<String, Object?> _trackToJson(DownloadedTrack track) => <String, Object?>{
    'id': track.id,
    'title': track.title,
    'artists': track.artists,
    'albumName': track.albumName,
    'durationSeconds': track.durationSeconds,
    'coverUrl': track.coverUrl,
    'localPath': track.localPath,
    'qualityLabel': track.qualityLabel,
    'bitrateKbps': track.bitrateKbps,
    'bytes': track.bytes,
    'year': track.year,
    'artistIds': track.artistIds,
  };

  /// Entrée d'index → piste, ou `null` si la forme est inexploitable.
  ///
  /// Les clés `year` / `artistIds` sont tolérantes : absentes ou d'un type
  /// inattendu (index ancien) → `null` / liste vide, entrée lisible quand
  /// même.
  DownloadedTrack? _trackFromJson(Map<String, dynamic> entry) {
    final id = entry['id'];
    final title = entry['title'];
    final artists = entry['artists'];
    if (id is! String || id.isEmpty) return null;
    if (title is! String) return null;
    if (artists is! List) return null;
    return DownloadedTrack(
      id: id,
      title: title,
      artists: List<String>.unmodifiable([
        for (final artist in artists)
          if (artist is String) artist,
      ]),
      albumName: entry['albumName'] is String
          ? entry['albumName'] as String
          : null,
      durationSeconds: entry['durationSeconds'] is int
          ? entry['durationSeconds'] as int
          : null,
      coverUrl: entry['coverUrl'] is String
          ? entry['coverUrl'] as String
          : null,
      // Le chemin est **re-dérivé** de l'id : l'index ne peut pas faire
      // pointer la lecture hors du dossier courant.
      localPath: pathFor(id),
      qualityLabel: entry['qualityLabel'] is String
          ? entry['qualityLabel'] as String
          : '',
      bitrateKbps: entry['bitrateKbps'] is int
          ? entry['bitrateKbps'] as int
          : null,
      bytes: 0,
      year: entry['year'] is String ? entry['year'] as String : null,
      artistIds: entry['artistIds'] is List
          ? List<String>.unmodifiable([
              for (final id in entry['artistIds'] as List)
                if (id is String) id,
            ])
          : const [],
    );
  }

  DownloadedTrack _withRealBytes(DownloadedTrack track, int bytes) =>
      DownloadedTrack(
        id: track.id,
        title: track.title,
        artists: track.artists,
        albumName: track.albumName,
        durationSeconds: track.durationSeconds,
        coverUrl: track.coverUrl,
        localPath: track.localPath,
        qualityLabel: track.qualityLabel,
        bitrateKbps: track.bitrateKbps,
        bytes: bytes,
        year: track.year,
        artistIds: track.artistIds,
      );
}
