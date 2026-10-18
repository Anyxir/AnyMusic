// Tests du résolveur « local d'abord » (Phase D, tâche 4 — exigence 5) :
// un morceau téléchargé est ouvert par le moteur **sans résolution réseau**.
//
// Le montage est exactement celui du brief : faux moteur + faux résolveur
// réseau qui échoue — la lecture doit réussir grâce au fichier local. Aucun
// media_kit, aucun réseau réel.
import 'dart:io';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/downloads/local_download_repository.dart';
import 'package:anymusic/data/downloads/local_first_stream_resolver.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../features/player/fake_playback_engine.dart';
import 'local_download_repository_test.dart'
    show FakeQualityStreamSource, kBody320, kStream320;

/// Morceau téléchargé dans les tests de ce fichier.
const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

/// Résolveur réseau qui échoue toujours : toute réussite vient donc du
/// fichier local, jamais du réseau.
class _AlwaysFailingResolver implements StreamResolver {
  final calls = <Song>[];

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) async {
    calls.add(song);
    return const Err<MediaStream, Failure>(
      StreamFailure(StreamFailureReason.network),
    );
  }
}

/// Dépôt réel monté sur un dossier temporaire, pré-chargé d'un téléchargement
/// complet (MockClient servant le corps du flux).
Future<DownloadRepository> _downloadsWithOneSong() async {
  final directory = Directory.systemTemp.createTempSync('anymusic_resolver_');
  addTearDown(() => directory.deleteSync(recursive: true));
  final client = MockClient((request) async => http.Response.bytes(
        kBody320,
        200,
        headers: {'content-type': 'audio/mp4'},
      ));
  final repository = LocalDownloadRepository(
    client: client,
    directory: directory,
    resolver: FakeStreamResolver.resolving(kStream320),
    qualitySource: FakeQualityStreamSource.range(),
  );
  final result = await repository.download(kSong);
  expect(result, isA<Ok<DownloadedTrack, Failure>>(),
      reason: 'le téléchargement de préparation doit réussir');
  return repository;
}

void main() {
  test('morceau téléchargé : résolution locale, le réseau n\'est jamais appelé', () async {
    final repository = await _downloadsWithOneSong();
    final network = _AlwaysFailingResolver();
    final resolver = LocalFirstStreamResolver(
      downloads: repository,
      network: network,
    );

    final result = await resolver.resolve(kSong);

    final ok = result as Ok<MediaStream, Failure>;
    expect(ok.value.url, contains('.mp4'), reason: 'chemin local du fichier');
    expect(File(ok.value.url).existsSync(), isTrue,
        reason: 'le fichier local doit réellement exister');
    expect(network.calls, isEmpty, reason: 'aucun appel réseau pour un morceau téléchargé');
  });

  test('morceau non téléchargé : délégation au résolveur réseau', () async {
    final repository = await _downloadsWithOneSong();
    final network = _AlwaysFailingResolver();
    final resolver = LocalFirstStreamResolver(
      downloads: repository,
      network: network,
    );
    const other = Song(id: 'OTHER000', title: 'Autre', artists: ['X']);

    final result = await resolver.resolve(other);

    // Le réseau échoue : c'est sa défaie qui revient, jamais un inventé.
    expect(result, isA<Err<MediaStream, Failure>>());
    expect(network.calls, [other]);
  });

  test('lecture hors-ligne de bout en bout : moteur ouvre le fichier local', () async {
    // Brief, exigence 5, verbatim : faux moteur + faux résolveur qui échoue —
    // la lecture doit réussir par fichier local.
    final repository = await _downloadsWithOneSong();
    final network = _AlwaysFailingResolver();
    final resolver = LocalFirstStreamResolver(
      downloads: repository,
      network: network,
    );
    final engine = FakePlaybackEngine();
    final container = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(resolver),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(engine.close);

    await container.read(playerControllerProvider.notifier).playSong(kSong);
    await pumpEventQueue();

    expect(network.calls, isEmpty, reason: 'aucune résolution réseau');
    expect(engine.opened, hasLength(1), reason: 'le moteur ouvre un média');
    final opened = engine.opened.single;
    expect(File(opened.url).existsSync(), isTrue,
        reason: 'le média ouvert est bien le fichier local');
    // Le faux moteur publie ses événements à la main (comme le vrai le
    // ferait) : média prêt puis lecture en cours.
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    await pumpEventQueue();
    final state = container.read(playerControllerProvider);
    expect(state.status, PlayerStatus.playing,
        reason: 'la lecture hors-ligne arrive à bon port');
    expect(engine.isAudible, isTrue);
  });
}
