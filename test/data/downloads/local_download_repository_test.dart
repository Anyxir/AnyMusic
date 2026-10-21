// Tests du dépôt de téléchargement local (Phase D, tâche 4) — cycle 1 :
// chemin heureux (flux résolu → copie → fichier présent) et gestion
// (liste, suppression, espace utilisé).
//
// Tout se passe en MockClient (package:http/testing) avec des faux pour le
// résolveur et la source de qualités : aucun réseau réel, aucun fichier hors
// du dossier temporaire du test.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../features/player/fake_playback_engine.dart';
import 'listen_free_quality_stream_source_test.dart' show kTransportHeaders;

const MediaStream kStream320 = MediaStream(
  url: 'https://cdn.example/track_320.mp4',
  qualityLabel: '320kbps',
  bitrateKbps: 320,
  container: 'mp4',
);

const MediaStream kStream160 = MediaStream(
  url: 'https://cdn.example/track_160.mp4',
  qualityLabel: '160kbps',
  bitrateKbps: 160,
  container: 'mp4',
);

const MediaStream kStream12 = MediaStream(
  url: 'https://cdn.example/track_12.mp4',
  qualityLabel: '12kbps',
  bitrateKbps: 12,
  container: 'mp4',
);

/// Morceau de catalogue sans flux résolu (le résolveur devra le faire).
const Song kCatalogSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

/// Même morceau dont le flux est **déjà résolu** (rattaché après lecture).
const Song kResolvedSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
  resolvedStream: kStream320,
);

final List<int> kBody320 = List<int>.generate(4096, (i) => i % 251);
final List<int> kBody12 = List<int>.generate(512, (i) => (i * 7) % 251);

/// Faux source de qualités : répond [handler] et enregistre les appels.
class FakeQualityStreamSource implements QualityStreamSource {
  FakeQualityStreamSource(this.handler);

  /// Gamme complète de l'audit (12/48/96/160/320 kbps).
  factory FakeQualityStreamSource.range() => FakeQualityStreamSource(
    (_) => const Ok<List<MediaStream>, Failure>([
      kStream320,
      kStream160,
      kStream12,
    ]),
  );

  final Result<List<MediaStream>, Failure> Function(Song song) handler;

  /// Morceaux réellement soumis, dans l'ordre (la sobriété C2 se lit ici).
  final calls = <Song>[];

  @override
  Future<Result<List<MediaStream>, Failure>> streams(Song song) {
    calls.add(song);
    return Future<Result<List<MediaStream>, Failure>>.value(handler(song));
  }
}

String _codeOf<T>(Result<T, Failure> result) => result.when(
  ok: (_) => fail('Ok inattendu'),
  err: (failure) => failure.code,
);

T _valueOf<T>(Result<T, Failure> result) => result.when(
  ok: (value) => value,
  err: (f) => fail('Err inattendu: ${f.code}'),
);

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anymusic_downloads_');
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  LocalDownloadRepository repository({
    required http.Client client,
    StreamResolver? resolver,
    QualityStreamSource? qualitySource,
    Directory? directory,
  }) => LocalDownloadRepository(
    resolver: resolver ?? FakeStreamResolver.resolving(kStream320),
    qualitySource: qualitySource ?? FakeQualityStreamSource.range(),
    client: client,
    directory: directory ?? dir,
  );

  /// MockClient servant [body] sur l'URL du 320, 404 ailleurs.
  MockClient clientServing320({required List<String> requests}) =>
      MockClient((request) async {
        requests.add('${request.method} ${request.url}');
        if (request.url.toString() == kStream320.url) {
          return http.Response.bytes(kBody320, 200);
        }
        return http.Response('absent', 404);
      });

  group('LocalDownloadRepository — chemin heureux', () {
    test(
      'flux résolu → copie octet à octet → fichier présent et indexé',
      () async {
        final requests = <String>[];
        final resolver = FakeStreamResolver.resolving(kStream320);
        final repo = repository(
          client: clientServing320(requests: requests),
          resolver: resolver,
        );

        final result = await repo.download(kCatalogSong);

        final track = _valueOf(result);
        expect(track.id, kCatalogSong.id);
        expect(track.title, 'Skyfall');
        expect(
          track.qualityLabel,
          '320kbps',
          reason: 'qualité réelle téléchargée',
        );
        expect(
          track.bytes,
          kBody320.length,
          reason: 'taille réelle du fichier',
        );
        expect(
          File(track.localPath).existsSync(),
          isTrue,
          reason: 'fichier final présent',
        );
        expect(
          File(track.localPath).readAsBytesSync(),
          kBody320,
          reason: 'contenu identique au flux servi',
        );
        expect(
          basenameOf(track.localPath),
          'WQhKX4KX.mp4',
          reason: 'nom dérivé de l’id source',
        );
        expect(
          resolver.resolved,
          hasLength(1),
          reason:
              'résolution via StreamResolver quand aucun flux n’est rattaché',
        );
        expect(requests, [
          'GET ${kStream320.url}',
        ], reason: 'un téléchargement = un GET du flux choisi (C2)');
      },
    );

    test('flux déjà résolu réutilisé : zéro résolution réseau', () async {
      final requests = <String>[];
      final resolver = FakeStreamResolver.resolving(kStream320);
      final repo = repository(
        client: clientServing320(requests: requests),
        resolver: resolver,
      );

      final result = await repo.download(kResolvedSong);

      expect(_valueOf(result).bytes, kBody320.length);
      expect(
        resolver.resolved,
        isEmpty,
        reason: 'le flux déjà résolu par StreamResolver est réutilisé tel quel',
      );
      expect(requests, hasLength(1), reason: 'un seul GET, celui du fichier');
    });
    test('GET du transfert sans aucun en-tête secret (C1)', () async {
      final captured = <http.Request>[];
      final repo = repository(
        client: MockClient((request) async {
          captured.add(request);
          return http.Response.bytes(kBody320, 200);
        }),
      );

      await repo.download(kResolvedSong);

      expect(captured, hasLength(1), reason: 'un téléchargement = un GET');
      expect(
        captured.single.method,
        'GET',
        reason: 'GET seul, aucun verbe d’écriture',
      );
      final headers = captured.single.headers;
      expect(
        headers.keys
            .map((k) => k.toLowerCase())
            .where((k) => !kTransportHeaders.contains(k)),
        isEmpty,
        reason: 'aucun en-tête ajouté par l’application (donc aucun secret)',
      );
      expect(
        headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
        reason: 'aucune authentification en en-tête',
      );
    });
  });

  group('LocalDownloadRepository — gestion', () {
    test('dossier vide → liste vide explicite et espace à zéro', () async {
      final repo = repository(
        client: MockClient((_) async => http.Response('', 404)),
      );

      final list = await repo.list();
      final bytes = await repo.bytesUsed();

      expect(
        _valueOf(list),
        isEmpty,
        reason: 'Ok([]), jamais de contenu inventé',
      );
      expect(_valueOf(bytes), 0);
    });

    test('list() restitue le morceau avec sa taille réelle', () async {
      final repo = repository(client: clientServing320(requests: <String>[]));
      await repo.download(kCatalogSong);

      final entries = _valueOf(await repo.list());

      expect(entries, hasLength(1));
      expect(entries.single.id, kCatalogSong.id);
      expect(entries.single.title, 'Skyfall');
      expect(entries.single.artists, ['Adele']);
      expect(entries.single.qualityLabel, '320kbps');
      expect(entries.single.bytes, kBody320.length);
      expect(entries.single.durationSeconds, 286);
    });

    test(
      'l’index survit à une nouvelle instance sur le même dossier',
      () async {
        final first = repository(
          client: clientServing320(requests: <String>[]),
        );
        await first.download(kCatalogSong);

        final second = repository(
          client: MockClient((_) async => http.Response('', 404)),
        );
        final entries = _valueOf(await second.list());

        expect(
          entries,
          hasLength(1),
          reason: 'l’index est persisté sur le disque',
        );
        expect(entries.single.id, kCatalogSong.id);
      },
    );

    test(
      'remove() libère le fichier ; espace ; id absent → Ok(false)',
      () async {
        final repo = repository(client: clientServing320(requests: <String>[]));
        final track = _valueOf(await repo.download(kCatalogSong));
        expect(_valueOf(await repo.bytesUsed()), kBody320.length);

        final removed = await repo.remove(track.id);

        expect(removed, isA<Ok<bool, Failure>>());
        expect(_valueOf(removed), isTrue);
        expect(
          File(track.localPath).existsSync(),
          isFalse,
          reason: 'fichier libéré',
        );
        expect(_valueOf(await repo.bytesUsed()), 0, reason: 'espace libéré');
        expect(_valueOf(await repo.list()), isEmpty);

        final again = await repo.remove(track.id);
        expect(
          _valueOf(again),
          isFalse,
          reason: 'idempotent : rien à supprimer',
        );
      },
    );

    test('bytesUsed() suit la réalité du disque, pas l’index', () async {
      final repo = repository(client: clientServing320(requests: <String>[]));
      final track = _valueOf(await repo.download(kCatalogSong));

      // Disparition extérieure du fichier : l’espace affiché ne doit pas
      // continuer d’affirmer une chose fausse.
      File(track.localPath).deleteSync();

      expect(_valueOf(await repo.bytesUsed()), 0);
      expect(
        _valueOf(await repo.list()),
        isEmpty,
        reason:
            'un fichier disparu n’est plus listé (jamais de contenu fantôme)',
      );
    });
  });

  group('LocalDownloadRepository — échecs et écriture atomique', () {
    test('HTTP 500 → échec typé http_500, aucun fichier publié', () async {
      final repo = repository(
        client: MockClient((_) async => http.Response('boom', 500)),
      );

      final result = await repo.download(kResolvedSong);

      expect(_codeOf(result), 'http_500');
      expect(
        dir.listSync(),
        isEmpty,
        reason: 'aucun fichier derrière un échec',
      );
      expect(_valueOf(await repo.list()), isEmpty);
    });

    test('coupure réseau → no_connection, jamais une exception', () async {
      final repo = repository(
        client: MockClient((_) async => throw const SocketException('offline')),
      );

      final result = await repo.download(kResolvedSong);

      expect(_codeOf(result), 'no_connection');
      expect(
        dir.listSync(),
        isEmpty,
        reason: 'rien n’est publié en cas de panne',
      );
    });

    test('transfert interrompu → aucun fichier partiel laissé', () async {
      Stream<List<int>> brokenBody() async* {
        yield kBody320.sublist(0, 1024);
        throw const SocketException('lien rompu en plein transfert');
      }

      final repo = repository(
        client: MockClient.streaming(
          (request, body) async => http.StreamedResponse(brokenBody(), 200),
        ),
      );

      final result = await repo.download(kResolvedSong);

      expect(
        _codeOf(result),
        'no_connection',
        reason: 'panne typée, pas une levée',
      );
      expect(
        dir.listSync(),
        isEmpty,
        reason:
            'écriture atomique : ni fichier final partiel, ni .part orphelin',
      );
      expect(_valueOf(await repo.list()), isEmpty);
    });

    test('200 avec corps vide → download_empty, aucun fichier', () async {
      final repo = repository(
        client: MockClient((_) async => http.Response('', 200)),
      );

      final result = await repo.download(kResolvedSong);

      expect(_codeOf(result), 'download_empty');
      expect(dir.listSync(), isEmpty, reason: 'jamais un fichier vide publié');
    });

    test('timeout borné appliqué au transfert (C2)', () async {
      final never = Completer<http.Response>();
      final repo = LocalDownloadRepository(
        resolver: FakeStreamResolver.resolving(kStream320),
        qualitySource: FakeQualityStreamSource.range(),
        client: MockClient((_) => never.future),
        directory: dir,
        timeout: const Duration(milliseconds: 50),
      );

      final result = await repo.download(kResolvedSong);

      expect(_codeOf(result), 'timeout');
      expect(dir.listSync(), isEmpty);
    }, timeout: const Timeout(Duration(seconds: 5)));

    test('timeout par défaut posé à 8 s (C2)', () {
      final repo = repository(
        client: MockClient((_) async => http.Response('', 404)),
      );

      expect(
        repo.timeout,
        const Duration(seconds: 8),
        reason:
            'défaut C2 : tout GET de transfert est borné à 8 s, sans '
            'surcharge du dépôt',
      );
    });

    test('index corrompu → échec typé, jamais un crash', () async {
      final repo = repository(
        client: MockClient((_) async => http.Response('', 404)),
      );
      File('${dir.path}${Platform.pathSeparator}downloads.json')
          .writeAsStringSync('{corrompu');

      final list = await repo.list();

      expect(_codeOf(list), 'invalid_json');
      // L’espace utilisé ne dépend pas de l’index : il reste la vérité du disque.
      expect(_valueOf(await repo.bytesUsed()), 0);
    });

    test(
      'index illisible → téléchargement refusé, jamais une recompilation',
      () async {
        final repo = repository(client: clientServing320(requests: <String>[]));
        File('${dir.path}${Platform.pathSeparator}downloads.json')
            .writeAsStringSync('{corrompu');

        final result = await repo.download(kResolvedSong);

        expect(
          _codeOf(result),
          'invalid_json',
          reason:
              'un index illisible refuse le téléchargement plutôt que de '
              'reparséer à vide (les autres morceaux restent sur disque)',
        );
        expect(
          dir.listSync().whereType<File>().where(
            (f) => f.path.endsWith('.mp4'),
          ),
          isEmpty,
          reason: 'aucun fichier publié derrière un index refusé',
        );
        expect(_codeOf(await repo.list()), 'invalid_json');
      },
    );

    test(
      'index écrit via .part : un blocage laisse l’index antérieur intact',
      () async {
        final repo = repository(client: clientServing320(requests: <String>[]));
        await repo.download(kResolvedSong);
        expect(_valueOf(await repo.list()).map((t) => t.id), [
          kCatalogSong.id,
        ], reason: 'index de référence avant l’essai bloqué');

        // Blocage du fichier temporaire de l’index : un dossier porte son nom
        // — l’écriture atomique (`.part` puis renommage) se heurte donc au
        // blocage, l’écriture directe non.
        Directory('${dir.path}${Platform.pathSeparator}downloads.json.part')
            .createSync();

        final second = await repo.download(
          const Song(
            id: 'OTHER001',
            title: 'Other',
            artists: ['X'],
            resolvedStream: kStream320,
          ),
        );

        expect(
          _codeOf(second),
          'download_storage',
          reason:
              'l’index ne peut pas être écrit : échec typé, pas d’affichage '
              'de réussite',
        );
        expect(_valueOf(await repo.list()).map((t) => t.id), [
          kCatalogSong.id,
        ], reason: 'l’index antérieur est intact, jamais tronqué');
        expect(
          dir.listSync().whereType<File>().where(
            (f) => f.path.endsWith('OTHER001.mp4'),
          ),
          isEmpty,
          reason: 'aucun fichier publié derrière un échec d’index',
        );
      },
    );

    test(
      'échec puis reprise : aucun .part résiduel, second essai publié',
      () async {
        // Phase « lien rompu » : **toutes** les tentatives échouent (le repli
        // de qualité reste borné à deux), puis le test rétablit le service.
        var broken = true;
        Stream<List<int>> brokenBody() async* {
          yield kBody320.sublist(0, 1024);
          throw const SocketException('lien rompu en plein transfert');
        }

        final repo = repository(
          client: MockClient.streaming((request, body) async {
            if (broken) return http.StreamedResponse(brokenBody(), 200);
            return http.StreamedResponse(
              Stream<List<int>>.value(kBody320),
              200,
            );
          }),
        );

        final first = await repo.download(kResolvedSong);
        expect(_codeOf(first), 'no_connection');
        expect(
          dir.listSync().whereType<File>().where(
            (f) => f.path.endsWith('.part'),
          ),
          isEmpty,
          reason: 'après l’échec : ni fichier ni index en .part',
        );
        expect(
          dir.listSync().whereType<File>().where(
            (f) => f.path.endsWith('.mp4'),
          ),
          isEmpty,
        );

        broken = false;
        final replay = await repo.download(kResolvedSong);

        expect(
          _valueOf(replay).bytes,
          kBody320.length,
          reason: 'le replay réussit',
        );
        expect(
          dir.listSync().whereType<File>().where(
            (f) => f.path.endsWith('.part'),
          ),
          isEmpty,
          reason: 'après la reprise : aucun .part résiduel',
        );
        expect(_valueOf(await repo.list()).map((t) => t.id), [kCatalogSong.id]);
      },
    );

    test(
      'URL de flux non absolue → échec typé, jamais une exception',
      () async {
        const brokenSong = Song(
          id: 'broken',
          title: 'Broken',
          artists: ['Adele'],
          resolvedStream: MediaStream(
            url: '',
            qualityLabel: '320kbps',
            bitrateKbps: 320,
            container: 'mp4',
          ),
        );
        final repo = repository(
          client: MockClient((_) async => http.Response('', 200)),
        );

        final result = await repo.download(brokenSong);

        expect(_codeOf(result), 'stream_missing');
        expect(dir.listSync(), isEmpty);
      },
    );

    test(
      'échec d’écriture de l’index → aucune publication orpheline',
      () async {
        // Un dossier nommé comme l'index rend son écriture impossible.
        Directory('${dir.path}${Platform.pathSeparator}downloads.json')
            .createSync();
        final repo = repository(client: clientServing320(requests: <String>[]));

        final result = await repo.download(kResolvedSong);

        expect(_codeOf(result), 'download_storage');
        expect(
          dir.listSync(recursive: true).whereType<File>(),
          isEmpty,
          reason: 'fichier publié puis index refusé : tout est retiré, aucun orphelin',
        );
        expect(_valueOf(await repo.list()), isEmpty);
      },
    );
  });

  group('LocalDownloadRepository — repli de qualité', () {
    /// Client routant par URL : 320 / 12 servis selon [status320]/[status12],
    /// 404 ailleurs (le 160 n'est jamais censé être téléchargé).
    MockClient router({
      required List<String> requests,
      int status320 = 200,
      int status12 = 200,
    }) => MockClient((request) async {
      final url = request.url.toString();
      requests.add(url);
      if (url == kStream320.url) {
        return status320 == 200
            ? http.Response.bytes(kBody320, 200)
            : http.Response('refusé', status320);
      }
      if (url == kStream12.url) {
        return status12 == 200
            ? http.Response.bytes(kBody12, 200)
            : http.Response('refusé', status12);
      }
      return http.Response('absent', 404);
    });

    test(
      '320 offert → le 320 est pris, la source de qualités reste muette (C2)',
      () async {
        final requests = <String>[];
        final source = FakeQualityStreamSource.range();
        final repo = repository(
          client: router(requests: requests),
          qualitySource: source,
        );

        final track = _valueOf(await repo.download(kResolvedSong));

        expect(track.qualityLabel, '320kbps');
        expect(requests, [kStream320.url], reason: 'un seul GET, celui du 320');
        expect(source.calls, isEmpty, reason: 'pas de consultation inutile');
      },
    );

    test(
      '320 indisponible → la qualité offerte la plus basse est prise',
      () async {
        final requests = <String>[];
        final source = FakeQualityStreamSource(
          (_) => const Ok<List<MediaStream>, Failure>([kStream160, kStream12]),
        );
        final repo = repository(
          client: router(requests: requests),
          resolver: FakeStreamResolver(
            (_) => const Ok<MediaStream, Failure>(kStream160),
          ),
          qualitySource: source,
        );

        final result = await repo.download(kCatalogSong);

        final track = _valueOf(result);
        expect(track.qualityLabel, '12kbps', reason: 'repli sur la plus basse');
        expect(track.bytes, kBody12.length);
        expect(requests, [
          kStream12.url,
        ], reason: 'une seule tentative, celle de la cible');
        expect(source.calls, hasLength(1), reason: 'une seule consultation');
      },
    );

    test('transfert du 320 en échec → repli borné sur la plus basse', () async {
      final requests = <String>[];
      final source = FakeQualityStreamSource.range();
      final repo = repository(
        client: router(requests: requests, status320: 500),
        qualitySource: source,
      );

      final result = await repo.download(kResolvedSong);

      final track = _valueOf(result);
      expect(
        track.qualityLabel,
        '12kbps',
        reason: 'repli : plus basse offerte',
      );
      expect(track.bytes, kBody12.length);
      expect(requests, [
        kStream320.url,
        kStream12.url,
      ], reason: 'deux GET au maximum, jamais de boucle');
      expect(source.calls, hasLength(1), reason: 'consultation unique');
    });

    test('toutes les qualités échouent → panne typée, aucun fichier', () async {
      final requests = <String>[];
      final source = FakeQualityStreamSource.range();
      final repo = repository(
        client: router(requests: requests, status320: 500, status12: 503),
        qualitySource: source,
      );

      final result = await repo.download(kResolvedSong);

      expect(_codeOf(result), 'http_500', reason: 'échec de la cible d’abord');
      expect(requests, [
        kStream320.url,
        kStream12.url,
      ], reason: 'borné à deux tentatives');
      expect(
        dir.listSync(),
        isEmpty,
        reason: 'rien n’est publié quand tout échoue',
      );
      expect(_valueOf(await repo.list()), isEmpty);
    });

    test('quality: lowest vise directement la plus basse', () async {
      final requests = <String>[];
      final source = FakeQualityStreamSource.range();
      final repo = repository(
        client: router(requests: requests),
        qualitySource: source,
      );

      final result = await repo.download(
        kResolvedSong,
        quality: DownloadQuality.lowest,
      );

      final track = _valueOf(result);
      expect(track.qualityLabel, '12kbps');
      expect(requests, [kStream12.url], reason: 'le 320 n’est même pas essayé');
      expect(source.calls, hasLength(1));
    });

    test(
      'source de qualités en échec → panne typée, aucun transfert',
      () async {
        final requests = <String>[];
        final repo = repository(
          client: router(requests: requests),
          resolver: FakeStreamResolver(
            (_) => const Ok<MediaStream, Failure>(kStream160),
          ),
          qualitySource: FakeQualityStreamSource(
            (_) => const Err<List<MediaStream>, Failure>(NoConnectionFailure()),
          ),
        );

        final result = await repo.download(kCatalogSong);

        expect(_codeOf(result), 'no_connection');
        expect(
          requests,
          isEmpty,
          reason: 'aucun GET de fichier sans gamme connue',
        );
        expect(dir.listSync(), isEmpty);
      },
    );
  });

  // T3 — métadonnées : year et artistIds portés dans downloads.json, avec
  // relecture tolérante des index anciens (champs absents → repli).
  group('LocalDownloadRepository — métadonnées (year, artistIds)', () {
    const songWithMeta = Song(
      id: 'WQhKX4KX',
      title: 'Skyfall',
      artists: ['Adele'],
      durationSeconds: 286,
      year: '2012',
      artistIds: ['610905'],
      resolvedStream: kStream320,
    );

    test('le téléchargement inscrit year et artistIds dans l’index', () async {
      final repo = repository(client: clientServing320(requests: <String>[]));

      final track = _valueOf(await repo.download(songWithMeta));

      expect(track.year, '2012', reason: 'la piste porte l’année de la Song');
      expect(track.artistIds, ['610905']);

      final entries = _valueOf(await repo.list());
      expect(entries.single.year, '2012');
      expect(entries.single.artistIds, ['610905']);

      final index =
          jsonDecode(File(repo.indexFilePath).readAsStringSync()) as List;
      final entry = index.single as Map<String, dynamic>;
      expect(
        entry['year'],
        '2012',
        reason: 'l’index brut contient les nouvelles clés',
      );
      expect(entry['artistIds'], ['610905']);
    });

    test('index ancien sans year/artistIds → relecture avec repli', () async {
      final repo = repository(
        client: MockClient((_) async => http.Response('', 404)),
      );
      // Fichier réel présent, entrée d'index à l'ancienne forme (sans les
      // nouvelles clés).
      File(repo.pathFor('WQhKX4KX')).writeAsBytesSync(kBody320);
      File(repo.indexFilePath).writeAsStringSync(
        '[{"id":"WQhKX4KX","title":"Skyfall","artists":["Adele"],'
        '"qualityLabel":"320kbps","bytes":1024}]',
      );

      final entries = _valueOf(await repo.list());

      expect(entries, hasLength(1), reason: 'un index ancien reste lisible');
      expect(entries.single.year, isNull, reason: 'champ absent → repli null');
      expect(
        entries.single.artistIds,
        isEmpty,
        reason: 'champ absent → repli vide',
      );
      expect(entries.single.title, 'Skyfall');
      expect(entries.single.artists, ['Adele']);
      expect(entries.single.qualityLabel, '320kbps');
      expect(entries.single.id, 'WQhKX4KX');
    });
  });

  // T4 (refonte 2026-10-20, §6) — progression streamée et annulation propre :
  // un GET unique, écriture par chunks, test d'annulation ENTRE chunks, et
  // publication atomique inchangée (le fichier final et l'index ne sont
  // jamais touchés par une annulation).
  group('LocalDownloadRepository — progression et annulation (T4)', () {
    test(
      'progression croissante : total depuis Content-Length, fraction fiable',
      () async {
        Stream<List<int>> body() async* {
          yield kBody320.sublist(0, 1024);
          yield kBody320.sublist(1024, 2048);
          yield kBody320.sublist(2048);
        }

        final repo = repository(
          client: MockClient.streaming(
            (request, bodyStream) async => http.StreamedResponse(
              body(),
              200,
              contentLength: kBody320.length,
            ),
          ),
        );
        final progressions = <DownloadProgress>[];

        final track = _valueOf(
          await repo.download(kResolvedSong, onProgress: progressions.add),
        );

        expect(
          track.bytes,
          kBody320.length,
          reason: 'transfert complet réussi',
        );
        expect(
          progressions,
          isNotEmpty,
          reason: 'la progression est publiée (au moins à chaque chunk)',
        );
        var previous = 0;
        for (final progress in progressions) {
          expect(
            progress.receivedBytes,
            greaterThan(previous),
            reason: 'receivedBytes croissant, un point par chunk',
          );
          previous = progress.receivedBytes;
        }
        final last = progressions.last;
        expect(last.receivedBytes, kBody320.length);
        expect(last.totalBytes, kBody320.length, reason: 'Content-Length lu');
        expect(last.fraction, closeTo(1.0, 0.0001), reason: 'fraction = 1');
      },
    );

    test(
      'sans Content-Length : totalBytes et fraction à null, octets croissants',
      () async {
        Stream<List<int>> body() async* {
          yield kBody320.sublist(0, 1024);
          yield kBody320.sublist(1024);
        }

        final repo = repository(
          client: MockClient.streaming(
            (request, bodyStream) async =>
                http.StreamedResponse(body(), 200, contentLength: null),
          ),
        );
        final progressions = <DownloadProgress>[];

        await repo.download(kResolvedSong, onProgress: progressions.add);

        final last = progressions.last;
        expect(last.receivedBytes, kBody320.length);
        expect(
          last.totalBytes,
          isNull,
          reason: 'total inconnu : null, jamais inventé',
        );
        expect(
          last.fraction,
          isNull,
          reason: 'fraction incalculable sans total',
        );
      },
    );

    test('annulation entre chunks → download_cancelled, .part supprimé, '
        'fichier final et index intacts', () async {
      final token = DownloadCancelToken();
      Stream<List<int>> body() async* {
        yield kBody320.sublist(0, 1024);
        // Le flux n'en finit jamais : l'annulation demandée dans le callback
        // de progression doit mourir ENTRE les chunks, pas après la fin.
        await Completer<void>().future;
      }

      final progressions = <DownloadProgress>[];
      final repo = repository(
        client: MockClient.streaming(
          (request, bodyStream) async =>
              http.StreamedResponse(body(), 200, contentLength: 4096),
        ),
      );

      // Index de référence : un autre morceau déjà téléchargé.
      final keeper = repository(
        client: MockClient((_) async => http.Response.bytes(kBody320, 200)),
      );
      const keeperSong = Song(
        id: 'KEEP001',
        title: 'Keeper',
        artists: ['Adele'],
        resolvedStream: kStream320,
      );
      expect(
        _valueOf(await keeper.download(keeperSong)).bytes,
        kBody320.length,
      );

      final result = await repo.download(
        const Song(
          id: 'CANCEL01',
          title: 'Canceled',
          artists: ['Adele'],
          resolvedStream: kStream320,
        ),
        cancelToken: token,
        onProgress: (progress) {
          progressions.add(progress);
          token.cancel();
        },
      );

      expect(
        _codeOf(result),
        'download_cancelled',
        reason: 'échec typé d’annulation, jamais une exception',
      );
      expect(
        progressions,
        isNotEmpty,
        reason: 'l’annulation ne supprime pas la progression reçue',
      );
      final entries =
          dir
              .listSync()
              .whereType<File>()
              .map((entity) => basenameOf(entity.path))
              .toList()
            ..sort();
      expect(
        entries,
        ['KEEP001.mp4', 'downloads.json'],
        reason:
            'ni .part ni fichier du morceau annulé, l’index et les autres '
            'téléchargements intacts',
      );
      expect(_valueOf(await repo.list()).map((t) => t.id), [
        keeperSong.id,
      ], reason: 'l’index reste celui d’avant l’annulation');
    });

    test(
      'annulation avant tout chunk → download_cancelled, aucun fichier',
      () async {
        final token = DownloadCancelToken()..cancel();
        final repo = repository(
          client: MockClient.streaming(
            (request, bodyStream) async => http.StreamedResponse(
              Stream<List<int>>.value(kBody320),
              200,
              contentLength: kBody320.length,
            ),
          ),
        );

        final result = await repo.download(kResolvedSong, cancelToken: token);

        expect(_codeOf(result), 'download_cancelled');
        expect(dir.listSync(), isEmpty, reason: 'rien d’écrit sans annulation');
        expect(_valueOf(await repo.list()), isEmpty);
      },
    );

    test('échec après publication partielle de progression : rien n’est '
        'publié (index et fichier intacts)', () async {
      Stream<List<int>> brokenBody() async* {
        yield kBody320.sublist(0, 1024);
        throw const SocketException('lien rompu après un chunk');
      }

      final repo = repository(
        client: MockClient.streaming(
          (request, bodyStream) async =>
              http.StreamedResponse(brokenBody(), 200),
        ),
      );
      final received = <DownloadProgress>[];
      final result = await repo.download(
        kResolvedSong,
        onProgress: received.add,
      );

      expect(
        received,
        isNotEmpty,
        reason: 'un premier chunk au moins a été reçu avant la coupure',
      );
      expect(_codeOf(result), 'no_connection');
      expect(dir.listSync(), isEmpty, reason: 'ni fichier ni .part');
      expect(_valueOf(await repo.list()), isEmpty);
    });
  });
}

/// Nom de fichier seul, sans dépendance à `package:path`.
String basenameOf(String path) => path.replaceAll('\\', '/').split('/').last;
