// Pochettes des morceaux téléchargés : enregistrement, partage par album,
// pannes, rattrapage des anciens téléchargements, affichage hors ligne.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// PNG de 1 × 1.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGA'
  'WjR9awAAAABJRU5ErkJggg==',
);

const _album = 'https://img.test/album.jpg';
const _other = 'https://img.test/autre.jpg';

Song _song(String id, String cover) => Song(
  id: id,
  title: 'Titre $id',
  artists: const ['Artiste'],
  albumName: 'Album',
  year: '2024',
  coverUrl: cover,
  resolvedStream: MediaStream(
    url: 'https://cdn.test/$id.mp4',
    qualityLabel: '320kbps',
    bitrateKbps: 320,
    container: 'mp4',
  ),
);

class _NoResolver implements StreamResolver, QualityStreamSource {
  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) =>
      throw UnimplementedError();

  @override
  Future<Result<List<MediaStream>, Failure>> streams(Song song) =>
      throw UnimplementedError();
}

void main() {
  late Directory dir;
  late List<String> asked;
  late Future<http.Response> Function(Uri uri) image;
  late http.Client client;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anymusic_covers_');
    asked = [];
    image = (_) async => http.Response.bytes(_png, 200);
    client = MockClient((request) async {
      if (request.url.host == 'cdn.test') {
        return http.Response.bytes(List.filled(64, 7), 200);
      }
      if (request.url.host != 'img.test') return http.Response('', 404);
      asked.add('${request.url}');
      return image(request.url);
    });
  });

  tearDown(() {
    OfflineCovers.current = null;
    dir.deleteSync(recursive: true);
  });

  List<String> files() {
    final covers = Directory('${dir.path}/covers');
    if (!covers.existsSync()) return [];
    return [for (final f in covers.listSync()) f.path];
  }

  test('enregistre une fois, retrouve la copie après un redémarrage', () async {
    final covers = OfflineCovers(dir, client);
    expect(covers.pathOf(_album), isNull);
    final both = await Future.wait([covers.save(_album), covers.save(_album)]);
    expect(both, everyElement(CoverSaveResult.saved));
    await covers.save(_album);
    expect(asked, [_album]);

    final path = OfflineCovers(dir, client).pathOf(_album);
    expect(File(path!).readAsBytesSync(), _png);
  });

  test('page d erreur, 404 et adresse vide : rien n est écrit', () async {
    final covers = OfflineCovers(dir, client);
    image = (_) async => http.Response('<html>erreur du serveur</html>', 200);
    expect(await covers.save(_album), CoverSaveResult.unavailable);
    image = (_) async => http.Response.bytes(_png, 404);
    expect(await covers.save(_album), CoverSaveResult.unavailable);
    expect(await covers.save(''), CoverSaveResult.unavailable);
    expect(await covers.save(null), CoverSaveResult.unavailable);
    expect(files(), isEmpty);
  });

  test('sans réseau : s arrête au premier, puis reprend plus tard', () async {
    final covers = OfflineCovers(dir, client);
    image = (_) async => throw http.ClientException('hors ligne');
    await covers.saveAll([_album, _other]);
    expect(asked, [_album]);

    image = (_) async => http.Response.bytes(_png, 200);
    await covers.saveAll([_album, null, _other, _album]);
    expect(files(), hasLength(2));
  });

  group('avec les téléchargements', () {
    late OfflineCovers covers;
    late ProviderContainer container;

    setUp(() {
      covers = OfflineCovers(dir, client);
      container = ProviderContainer(
        overrides: [
          offlineCoversProvider.overrideWithValue(covers),
          downloadsRepositoryProvider.overrideWithValue(
            LocalDownloadRepository(
              resolver: _NoResolver(),
              qualitySource: _NoResolver(),
              client: client,
              directory: dir,
            ),
          ),
        ],
      );
    });
    tearDown(() => container.dispose());

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(done(), isTrue);
    }

    test('la pochette suit le morceau, partagée par l album', () async {
      final downloads = container.read(downloadsControllerProvider.notifier);
      await downloads.downloadSong(_song('a', _album));
      await downloads.downloadSong(_song('b', _album));
      await until(() => covers.pathOf(_album) != null);
      expect(asked, [_album]);

      // Infos du morceau relues sans réseau.
      final track = container.read(downloadsControllerProvider).tracks.first;
      expect((track.title, track.albumName), ('Titre a', 'Album'));
      expect(track.artists, ['Artiste']);
      expect(track.year, '2024');

      await downloads.removeDownload('a');
      expect(covers.pathOf(_album), isNotNull);
      await downloads.removeDownload('b');
      expect(covers.pathOf(_album), isNull);
      expect(files(), isEmpty);
    });

    test('un ancien téléchargement reçoit sa pochette au chargement', () async {
      final downloads = container.read(downloadsControllerProvider.notifier);
      image = (_) async => throw http.ClientException('coupure');
      await downloads.downloadSong(_song('a', _album));
      expect(
        container.read(downloadsControllerProvider).statusOf('a'),
        SongDownloadStatus.downloaded,
        reason: 'une pochette manquée ne fait pas échouer le morceau',
      );
      await until(() => asked.isNotEmpty);
      expect(covers.pathOf(_album), isNull);

      image = (_) async => http.Response.bytes(_png, 200);
      await downloads.load();
      await until(() => covers.pathOf(_album) != null);
    });
  });

  testWidgets('affichage : fichier local si présent, réseau sinon', (t) async {
    await t.runAsync(() async {
      final covers = OfflineCovers.current = OfflineCovers(dir, client);
      await covers.save(_album);
      expect(coverImage(_other), const NetworkImage(_other));
      final local = coverImage(_album, cacheWidth: 40) as ResizeImage;
      expect(local.imageProvider, isA<FileImage>());

      // Image réellement décodée depuis le disque, sans requête.
      final done = Completer<int>();
      local
          .resolve(ImageConfiguration.empty)
          .addListener(
            ImageStreamListener(
              (info, _) => done.complete(info.image.width),
              onError: (e, s) => done.completeError(e, s),
            ),
          );
      expect(await done.future.timeout(const Duration(seconds: 5)), 1);
      expect(asked, [_album]);
    });
  });
}
