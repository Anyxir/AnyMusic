// Paroles hors ligne : enregistrées au téléchargement, lues sans réseau,
// supprimées avec le morceau.
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/lyrics/lyrics_repository.dart';
import 'package:anymusic/data/remote/lrclib_client.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeLrclib implements LrclibClient {
  Result<LrclibLyrics, Failure> result = const Ok(
    LrclibLyrics(syncedLyrics: '[00:01.00] Bonjour'),
  );
  int calls = 0;
  final artists = <String>[];

  /// Réponse propre à un artiste, sinon [result].
  final byArtist = <String, Result<LrclibLyrics, Failure>>{};

  @override
  Future<Result<LrclibLyrics, Failure>> fetchLyrics({
    required String trackName,
    required String artistName,
    int? durationSeconds,
  }) async {
    calls++;
    artists.add(artistName);
    return byArtist[artistName] ?? result;
  }
}

void main() {
  late Directory dir;
  late _FakeLrclib client;
  late LyricsRepository repo;
  const song = Song(id: 'yt:a/b', title: 'T', artists: ['A']);

  setUp(() {
    dir = Directory.systemTemp.createTempSync('lyrics_test');
    client = _FakeLrclib();
    repo = LyricsRepository(client, OfflineLyricsStore(dir));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('téléchargement : paroles enregistrées puis lues sans réseau', () async {
    await repo.saveForDownload(song);
    expect(client.calls, 1);
    client.result = const Err(NoConnectionFailure());
    final offline = await repo.load(song);
    expect(offline?.syncedLyrics, '[00:01.00] Bonjour');
    expect(client.calls, 1, reason: 'copie locale, aucun appel réseau');
  });

  test('suppression du téléchargement : paroles supprimées', () async {
    await repo.saveForDownload(song);
    await repo.removeForDownload(song.id);
    client.result = const Err(NoConnectionFailure());
    expect(await repo.load(song), isNull);
  });

  test('id assaini : aucun fichier hors du dossier paroles', () async {
    await repo.saveForDownload(song);
    final files = Directory('${dir.path}/lyrics').listSync();
    expect(files.single.path, endsWith('yt_a_b.json'));
  });

  test('lecture non téléchargée : rien enregistré', () async {
    await repo.load(song);
    expect(Directory('${dir.path}/lyrics').existsSync(), isFalse);
  });

  group('cache des morceaux non téléchargés', () {
    late OfflineLyricsStore cache;
    setUp(() {
      cache = OfflineLyricsStore(dir, folder: 'lyrics-cache', maxFiles: 2);
      repo = LyricsRepository(client, OfflineLyricsStore(dir), cache: cache);
    });

    test('préchargées puis lues sans réseau', () async {
      await repo.preload(song);
      client.result = const Err(NoConnectionFailure());
      expect((await repo.load(song))?.syncedLyrics, '[00:01.00] Bonjour');
      expect(client.calls, 1);
      expect(Directory('${dir.path}/lyrics').existsSync(), isFalse);
    });

    test(
      'texte simple : nouvel essai après le délai, gardé si échec',
      () async {
        client.result = const Ok(LrclibLyrics(plainLyrics: 'Bonjour'));
        await repo.load(song);
        await repo.load(song);
        expect(client.calls, 1);
        File(
          '${cache.directory.path}/yt_a_b.json',
        ).setLastModifiedSync(DateTime.now().subtract(kPlainLyricsRetry * 2));
        client.result = const Err(NoConnectionFailure());
        expect((await repo.load(song))?.plainLyrics, 'Bonjour');
        expect(client.calls, 2);
        client.result = const Ok(
          LrclibLyrics(syncedLyrics: '[00:01.00] Mieux'),
        );
        expect((await repo.load(song))?.syncedLyrics, '[00:01.00] Mieux');
      },
    );

    test('taille bornée : le plus ancien part', () async {
      for (final (i, id) in ['a', 'b', 'c'].indexed) {
        await cache.write(id, const LrclibLyrics(plainLyrics: 'x'));
        final file = File('${cache.directory.path}/$id.json');
        if (file.existsSync()) {
          file.setLastModifiedSync(DateTime(2026, 1, 1 + i));
        }
      }
      expect(await cache.exists('a'), isFalse);
      expect(await cache.exists('b'), isTrue);
      expect(await cache.exists('c'), isTrue);
    });
  });

  group('duo', () {
    const duo = Song(id: 'd', title: 'T', artists: ['A', 'B']);

    test('introuvable à deux : cherché avec le premier artiste', () async {
      client.byArtist['A, B'] = const Err(NotFoundFailure('T'));
      expect((await repo.load(duo))?.syncedLyrics, '[00:01.00] Bonjour');
      expect(client.artists, ['A, B', 'A']);
    });

    test('réseau coupé : un seul appel', () async {
      client.result = const Err(NoConnectionFailure());
      expect(await repo.load(duo), isNull);
      expect(client.calls, 1);
    });
  });
}
