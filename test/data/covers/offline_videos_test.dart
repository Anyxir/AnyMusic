// Vidéos des morceaux téléchargés : enregistrement, absence, panne,
// suppression, lecture sans réseau.
import 'dart:io';

import 'package:anymusic/data/covers/offline_videos.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _playlist =
    '#EXTM3U\n'
    '#EXT-X-MAP:URI="clip-.mp4",BYTERANGE="4@0"\n'
    '#EXTINF:3.5,\n#EXT-X-BYTERANGE:6@4\nclip-.mp4\n'
    '#EXTINF:3.5,\n#EXT-X-BYTERANGE:6@10\nclip-.mp4\n#EXT-X-ENDLIST\n';

Song _song(String id) => Song(id: id, title: 'T$id', artists: const ['A']);

void main() {
  late Directory dir;
  late List<String> asked;
  late String? address;
  late bool cut;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('videos');
    asked = [];
    address = 'https://video.test/a/clip.m3u8';
    cut = false;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  OfflineVideos open() => OfflineVideos(
    dir,
    MockClient((request) async {
      asked.add(request.url.path);
      if (cut) throw http.ClientException('coupure');
      return request.url.path.endsWith('.m3u8')
          ? http.Response(_playlist, 200)
          : http.Response.bytes(List.filled(16, 7), 200);
    }),
    find: (song) async {
      asked.add('recherche ${song.id}');
      return address;
    },
  );

  test('enregistrée une fois, relue au démarrage suivant', () async {
    final videos = open();
    expect(await videos.save(_song('a')), VideoSaveResult.saved);
    expect(asked, ['recherche a', '/a/clip.m3u8', '/a/clip-.mp4']);
    expect(File(videos.pathOf('a')!).lengthSync(), 16);
    expect(videos.bytesUsed, 16);

    asked.clear();
    final later = open();
    expect(later.pathOf('a'), isNotNull);
    expect(await later.save(_song('a')), VideoSaveResult.saved);
    expect(asked, isEmpty);
  });

  test('sans vidéo : noté, pas recherché à chaque démarrage', () async {
    address = null;
    expect(await open().save(_song('a')), VideoSaveResult.none);
    asked.clear();
    final later = open();
    expect(await later.save(_song('a')), VideoSaveResult.none);
    expect(later.pathOf('a'), isNull);
    expect(asked, isEmpty);
  });

  test('panne : rien ne reste, le rattrapage s arrête puis reprend', () async {
    final videos = open();
    cut = true;
    bool all(String id) => true;
    final songs = [_song('a'), _song('b')];
    expect(await videos.saveAll(songs, stillWanted: all), isFalse);
    expect(asked.where((a) => a.startsWith('recherche')), ['recherche a']);
    expect(videos.bytesUsed, 0);

    cut = false;
    expect(await videos.saveAll(songs, stillWanted: (id) => id != 'b'), isTrue);
    expect(videos.pathOf('a'), isNotNull);
    expect(videos.pathOf('b'), isNull);
  });

  test('supprimée avec le morceau, même pendant l enregistrement', () async {
    final videos = open();
    final saving = videos.save(_song('a'));
    await videos.delete('a');
    await saving;
    expect(videos.pathOf('a'), isNull);
    expect(videos.directory.listSync(), isEmpty);
  });

  test('vidéo protégée ou en plusieurs fichiers : pas enregistrée', () {
    final base = Uri.parse('https://video.test/a/clip.m3u8');
    expect(singleFileOf(_playlist, base)?.path, '/a/clip-.mp4');
    expect(
      singleFileOf('#EXT-X-KEY:METHOD=SAMPLE-AES,URI="k"\n$_playlist', base),
      isNull,
    );
    expect(singleFileOf('un.mp4\ndeux.mp4', base), isNull);
  });
}
