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

  @override
  Future<Result<LrclibLyrics, Failure>> fetchLyrics({
    required String trackName,
    required String artistName,
    int? durationSeconds,
  }) async {
    calls++;
    return result;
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
}
