// TDD du montage du pont barre des tâches (correction 2026-10-26) : le
// widget racine [TaskbarListener] relie le contrôleur du lecteur au port
// mini-lecteur. Ce fichier éprouve la **redirection des actions** du
// mini-lecteur vers le contrôleur, en particulier le retour utilisateur
// « play au repos lance les titres aimés » — `togglePlayPause()` reste
// neutre au repos (contrat du contrôleur inchangé) ; c'est l'écouteur qui,
// sur playPause sans morceau, charge la file aimée.
//
// Montage headless : faux moteur `implements PlaybackEngine`, faux
// résolveur, faux port (aucun canal méthode). `UncontrolledProviderScope`
// sur un container que le test dispose lui-même (même discipline que
// `media_session_listener_test.dart`).
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/window/noop_taskbar_port.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/library/library_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/taskbar_bridge.dart';
import 'package:anymusic/features/player/taskbar_listener.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_playback_engine.dart';
import 'fake_taskbar_port.dart';

const Song _a = Song(id: 'AAA', title: 'Skyfall', artists: ['Adele']);
const Song _b = Song(id: 'BBB', title: 'Hello', artists: ['Adele']);

void main() {
  testWidgets('NoopTaskbarPort : le pont se monte sans override et laisse '
      'les appels (montage hors Windows)', (tester) async {
    // Régression du « fond gris » Android (2026-10-28) : hors Windows le port
    // réel n'est pas surchargé. L'écouteur doit pouvoir monter avec le port
    // neutre de production sans lever, et la publication devient un no-op.
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    final container = ProviderContainer(
      overrides: [
        playbackEngineProvider.overrideWithValue(engine),
        streamResolverProvider.overrideWithValue(resolver),
        taskbarPortProvider.overrideWithValue(NoopTaskbarPort()),
        libraryControllerProvider.overrideWith(() {
          return _FixedLibraryNotifier(const []);
        }),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const TaskbarListener(child: MaterialApp(home: SizedBox())),
      ),
    );
    // Monte sans lever : un port absent ferait échouer `initState`.
    expect(tester.takeException(), isNull);

    // Le contrôleur tourne toujours : lire son état ne lève pas.
    expect(container.read(playerControllerProvider).status, PlayerStatus.idle);
  });

  testWidgets('NoopTaskbarPort : la publication du pont est ignoree (aucun '
      'appel plateforme)', (tester) async {
    // Le port neutre de production absorbe tout : ni `setNowPlaying` ni
    // `clearNowPlaying` ne lèvent, et rien n'est rejeté vers la plateforme.
    final port = NoopTaskbarPort();
    await expectLater(
      port.setNowPlaying(title: 'Skyfall', artist: 'Adele', playing: true),
      completes,
    );
    await expectLater(port.clearNowPlaying(), completes);
  });

  testWidgets('play au repos (idle) lance la lecture des titres aimés', (
    tester,
  ) async {
    final harness = await _mount(tester, liked: [_a, _b]);
    expect(
      harness.container.read(playerControllerProvider).status,
      PlayerStatus.idle,
    );

    harness.port.emit(const TaskbarCommand(TaskbarCommandType.playPause));
    await tester.pumpAndSettle();

    // La file est devenue celle des aimés, départ au premier morceau, et le
    // flux du premier aimé a été résolu puis ouvert sur le moteur.
    final state = harness.container.read(playerControllerProvider);
    expect(state.queue.map((song) => song.id), ['AAA', 'BBB']);
    expect(state.currentIndex, 0);
    expect(harness.resolver.resolved.single.id, 'AAA');
    expect(harness.engine.opened, hasLength(1));
  });

  testWidgets('play-pause en cours de lecture met en pause (inchangé)', (
    tester,
  ) async {
    final harness = await _mount(tester, liked: [_a]);
    await harness.play(_a);
    expect(harness.engine.pauseCalls, 0);

    harness.port.emit(const TaskbarCommand(TaskbarCommandType.playPause));
    await tester.pumpAndSettle();

    expect(harness.engine.pauseCalls, 1);
  });

  testWidgets('play au repos sans titres aimés : neutre, aucun appel moteur', (
    tester,
  ) async {
    final harness = await _mount(tester, liked: const []);

    harness.port.emit(const TaskbarCommand(TaskbarCommandType.playPause));
    await tester.pumpAndSettle();

    expect(harness.resolver.resolved, isEmpty);
    expect(harness.engine.opened, isEmpty);
    expect(
      harness.container.read(playerControllerProvider).status,
      PlayerStatus.idle,
    );
  });

  testWidgets('les actions « suivant » et « précédent » sont redirigées vers '
      'le contrôleur', (tester) async {
    final harness = await _mount(tester, liked: const []);
    await harness.container.read(playerControllerProvider.notifier).setQueue([
      _a,
      _b,
    ], startIndex: 0);
    harness.engine
      ..emitProcessingState(PlaybackProcessingState.ready)
      ..emitPlaying(true);
    await tester.pump();
    final openedBefore = harness.engine.opened.length;

    harness.port.emit(const TaskbarCommand(TaskbarCommandType.next));
    await tester.pumpAndSettle();
    harness.port.emit(const TaskbarCommand(TaskbarCommandType.previous));
    await tester.pumpAndSettle();

    expect(harness.engine.opened.length, openedBefore + 2);
  });

  testWidgets('cœur : actif dès le montage si un morceau est déjà là', (
    tester,
  ) async {
    final harness = await _mount(tester, liked: const [], restored: _a);
    expect(harness.port.liked, [false]);
    // Titre suivant, pas aimé non plus : le bouton reste actif.
    await harness.play(_b);
    expect(harness.port.liked, [false]);
  });

  testWidgets('cœur : état publié au changement de morceau, clic redirigé', (
    tester,
  ) async {
    final harness = await _mount(tester, liked: [_b]);
    harness.port.emit(const TaskbarCommand(TaskbarCommandType.toggleLike));
    await tester.pump();
    expect(harness.likes.toggled, isEmpty, reason: 'aucun morceau');

    await harness.play(_a);
    await harness.play(_b);
    expect(harness.port.liked, [false, true]);

    harness.port.emit(const TaskbarCommand(TaskbarCommandType.toggleLike));
    await tester.pump();
    expect(harness.likes.toggled, ['BBB']);
  });
}

/// Playlists factices : note les bascules « J'aime ».
class _LikeRecorder extends PlaylistsNotifier {
  final List<String> toggled = [];

  @override
  PlaylistsState build() => const PlaylistsState();

  @override
  Future<Result<Playlist, Failure>> toggleLike(Song song) async {
    toggled.add(song.id);
    return const Err(PlaylistFailure(PlaylistFailureReason.unknown));
  }
}

/// Harnais de montage : container contrôlé par le test, faux moteur /
/// résolveur / port injectés, bibliothèque surchargée par les aimés du test.
class _Harness {
  _Harness._(
    this.tester,
    this.container,
    this.engine,
    this.resolver,
    this.port,
    this.likes,
  );

  final WidgetTester tester;
  final ProviderContainer container;
  final FakePlaybackEngine engine;
  final FakeStreamResolver resolver;
  final FakeTaskbarPort port;
  final _LikeRecorder likes;

  /// Joue [song] via le contrôleur, puis confirme la lecture côté moteur.
  Future<void> play(Song song) async {
    await container.read(playerControllerProvider.notifier).playSong(song);
    engine
      ..emitProcessingState(PlaybackProcessingState.ready)
      ..emitPlaying(true);
    await tester.pump();
  }
}

/// Bibliothèque factice : publie uniquement les aimés du test (aucun dépôt,
/// aucun watch — la dérivation réelle n'est pas le sujet ici).
class _FixedLibraryNotifier extends LibraryNotifier {
  _FixedLibraryNotifier(this._liked);

  final List<Song> _liked;

  @override
  LibraryState build() => LibraryState(liked: _liked, isLoading: false);
}

/// Monte l'écouteur avec les faux du harnais.
Future<_Harness> _mount(
  WidgetTester tester, {
  required List<Song> liked,
  Song? restored,
}) async {
  final engine = FakePlaybackEngine();
  final resolver = FakeStreamResolver.resolving(kFakeStream);
  final port = FakeTaskbarPort();
  final likes = _LikeRecorder();
  final container = ProviderContainer(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      taskbarPortProvider.overrideWithValue(port),
      libraryControllerProvider.overrideWith(() {
        return _FixedLibraryNotifier(liked);
      }),
      playlistsControllerProvider.overrideWith(() => likes),
    ],
  );
  addTearDown(container.dispose);
  if (restored != null) {
    await container.read(playerControllerProvider.notifier).playSong(restored);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const TaskbarListener(child: MaterialApp(home: SizedBox())),
    ),
  );
  await tester.pump();
  return _Harness._(tester, container, engine, resolver, port, likes);
}
