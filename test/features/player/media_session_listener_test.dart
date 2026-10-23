// TDD du montage du pont média système (vague 2026-10-23) : le widget
// racine [MediaSessionListener] relie le contrôleur du lecteur au port
// système — publication de l'état vers les contrôles média de l'OS, et
// redirection des actions système vers le contrôleur. Le port est injecté
// (faux capturant tout) : aucun canal méthode, aucune plateforme réelle.
//
// Montage headless : faux moteur `implements PlaybackEngine`, faux
// résolveur, aucun media_kit, aucun réseau. `UncontrolledProviderScope`
// sur un container que le test dispose lui-même : le démontage du widget
// ne détruit pas le container (on vérifie que le pont se ferme
// réellement, pas que l'container entier a disparu).
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/media_session_bridge.dart';
import 'package:anymusic/features/player/media_session_listener.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_media_session_port.dart';
import 'fake_playback_engine.dart';

const Song _a = Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']);
const Song _b = Song(id: 'BBB', title: 'Hello', artists: ['Adele']);

void main() {
  testWidgets('le listener publie le morceau en lecture vers le port système '
      '(métadonnées + lecture)', (tester) async {
    final harness = await _mount(tester);

    await harness.play(_a);

    expect(harness.port.tracks, hasLength(1));
    expect(harness.port.tracks.single.title, 'Skyfall');
    expect(harness.port.tracks.single.artist, 'Adele');
    // Deux publications d'état : le chargement (piste annoncée, pas encore
    // audible) puis la lecture confirmée par le moteur.
    expect(harness.port.states.first.playing, isFalse);
    expect(harness.port.states.last.playing, isTrue);
    expect(harness.port.clearTrackCalls, 0);
  });

  testWidgets('les actions système reçues du port sont exécutées par le '
      'contrôleur (pause)', (tester) async {
    final harness = await _mount(tester);
    await harness.play(_a);
    expect(harness.engine.pauseCalls, 0);

    harness.port.emit(const MediaSessionCommand(MediaSessionCommandType.pause));
    await tester.pumpAndSettle();

    expect(harness.engine.pauseCalls, 1);
  });

  testWidgets('les actions système « suivant » et « précédent » changent de '
      'morceau par le contrôleur', (tester) async {
    final harness = await _mount(tester);
    // File de deux morceaux : suivant puis précédent ont où aller.
    await harness.container.read(playerControllerProvider.notifier).setQueue([
      _a,
      _b,
    ], startIndex: 0);
    harness.engine
      ..emitProcessingState(PlaybackProcessingState.ready)
      ..emitPlaying(true);
    await tester.pump();
    final openedBefore = harness.engine.opened.length;

    harness.port.emit(const MediaSessionCommand(MediaSessionCommandType.next));
    await tester.pumpAndSettle();
    harness.port.emit(
      const MediaSessionCommand(MediaSessionCommandType.previous),
    );
    await tester.pumpAndSettle();

    expect(harness.engine.opened.length, openedBefore + 2);
  });

  testWidgets('la recherche système (seekTo) se traduit en seek moteur', (
    tester,
  ) async {
    final harness = await _mount(tester);
    await harness.play(_a);

    harness.port.emit(
      const MediaSessionCommand(
        MediaSessionCommandType.seekTo,
        position: Duration(seconds: 42),
      ),
    );
    await tester.pumpAndSettle();

    expect(harness.engine.seeks, [const Duration(seconds: 42)]);
  });

  testWidgets(
    'le démontage du listener ferme le pont : le contrôleur tourne encore, '
    'rien n\'est plus publié',
    (tester) async {
      final harness = await _mount(tester);
      await harness.play(_a);
      final publishedBefore = harness.port.states.length;

      // Démontage du listener seul : le container (et le contrôleur) restent
      // vivants — seuls le pont et son abonnement doivent mourir.
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: harness.container,
          child: const MaterialApp(home: SizedBox()),
        ),
      );
      harness.engine.emitPlaying(false);
      await tester.pumpAndSettle();

      expect(harness.port.states.length, publishedBefore);
    },
  );
}

/// Harnais de montage : container contrôlé par le test, faux moteur /
/// résolveur / port injectés, listener au-dessus d'un `MaterialApp`
/// minimal. Le container est disposé automatiquement en fin de test.
class _Harness {
  _Harness._(this.tester, this.container, this.engine, this.port);

  final WidgetTester tester;
  final ProviderContainer container;
  final FakePlaybackEngine engine;
  final FakeMediaSessionPort port;

  /// Joue [song] via le contrôleur, puis confirme la lecture côté moteur.
  Future<void> play(Song song) async {
    await container.read(playerControllerProvider.notifier).playSong(song);
    engine
      ..emitProcessingState(PlaybackProcessingState.ready)
      ..emitPlaying(true);
    await tester.pump();
  }
}

/// Monte le listener avec les faux du harnais.
Future<_Harness> _mount(WidgetTester tester) async {
  final engine = FakePlaybackEngine();
  final port = FakeMediaSessionPort();
  final container = ProviderContainer(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(
        FakeStreamResolver.resolving(kFakeStream),
      ),
      mediaSessionPortProvider.overrideWithValue(port),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MediaSessionListener(child: MaterialApp(home: SizedBox())),
    ),
  );
  await tester.pump();
  return _Harness._(tester, container, engine, port);
}
