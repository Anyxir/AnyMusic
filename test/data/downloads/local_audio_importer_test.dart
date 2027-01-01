// Musiques du téléphone : métadonnées, pochette et rangement avec les
// téléchargements.
import 'dart:io';
import 'dart:typed_data';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/covers/offline_covers.dart';
import 'package:anymusic/data/downloads/local_audio_importer.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/data/downloads/local_file_sync.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../features/player/fake_playback_engine.dart';
import 'local_download_repository_test.dart' show FakeQualityStreamSource;

void main() {
  late Directory directory;
  late LocalDownloadRepository downloads;
  late OfflineCovers covers;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anymusic-import');
    addTearDown(() => directory.deleteSync(recursive: true));
    final client = MockClient((_) async => http.Response('', 500));
    downloads = LocalDownloadRepository(
      resolver: FakeStreamResolver.resolving(kFakeStream),
      qualitySource: FakeQualityStreamSource.range(),
      client: client,
      directory: directory,
    );
    covers = OfflineCovers(directory, client);
  });

  Map<Object?, Object?> file(
    String hash, [
    Map<Object?, Object?> tags = const {},
  ]) {
    final copy = File('${directory.path}/$hash.tmp')..writeAsStringSync('son');
    return {'path': copy.path, 'hash': hash, ...tags};
  }

  Future<({List<Object?> titles, int failed})> import(
    List<Object?> files,
  ) async {
    final result = await LocalAudioImporter(
      downloads,
      covers,
      pick: () async => files,
    ).pick();
    return (
      titles: [for (final s in result!.songs) s.title],
      failed: result.failed,
    );
  }

  Future<List<DownloadedTrack>> tracks() async =>
      (await downloads.list() as Ok<List<DownloadedTrack>, Failure>).value;

  test('sur PC, le fichier d’origine reste en place', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('anymusic/window');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final original = File('${directory.path}/Mon titre.mp3')
      ..writeAsStringSync('son');
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => [
        {'path': original.path, 'name': 'Mon titre.mp3'},
        {'path': '${directory.path}/absent.mp3', 'name': 'absent.mp3'},
      ],
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final result = await LocalAudioImporter(downloads, covers).pick();
    expect(result!.songs.single.title, 'Mon titre');
    expect(result.failed, 1);
    expect(original.readAsStringSync(), 'son');
    final stored = (await tracks()).single;
    expect(stored.id, 'local_${await sha1OfFile(original.path)}');
    expect(File(stored.localPath).readAsStringSync(), 'son');
  }, skip: !Platform.isWindows);

  test('lit les métadonnées et la pochette du fichier', () async {
    final png = Uint8List.fromList([
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
    ]);
    await import([
      file('aa', {
        'name': 'piste.mp3',
        'title': ' Skyfall ',
        'artist': 'Adele',
        'album': 'Bond',
        'year': '20121005T000000',
        'durationMs': 286400,
        'bitrate': 320000,
        'cover': png,
      }),
    ]);
    final track = (await tracks()).single;
    expect(track.title, 'Skyfall');
    expect(track.artists, ['Adele']);
    expect(track.albumName, 'Bond');
    expect(track.year, '2012');
    expect(track.durationSeconds, 286);
    expect(track.bitrateKbps, 320);
    expect(File(track.localPath).readAsStringSync(), 'son');
    expect(covers.pathOf(track.coverUrl!), isNotNull);
  });

  test('sans métadonnées, le nom du fichier sert de titre', () async {
    final result = await import([
      file('bb', {'name': 'Mon son.v2.mp3', 'title': ''}),
    ]);
    expect(result.titles, ['Mon son.v2']);
    expect((await tracks()).single.artists, isEmpty);
  });

  test('même fichier : pas de doublon ; fichier illisible : compté', () async {
    await import([
      file('cc', {'name': 'a.mp3'}),
    ]);
    final result = await import([
      file('cc', {'name': 'a.mp3'}),
      <Object?, Object?>{},
    ]);
    expect(result.failed, 1);
    expect(await tracks(), hasLength(1));
  });
}
