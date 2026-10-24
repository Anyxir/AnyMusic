// Tests widget du mini-lecteur persistant (plan Phase D, tâche 3 — spec
// §8.2) : présence/absence selon l'état, lecture/pause, ouverture du lecteur
// complet, barre de progression fine **non interactive**, sémantique et
// cibles ≥ 44 px, largeurs 360/800/1440 px, reduced motion. Montage =
// production : vrai thème AnyMusic, moteur et résolveur surchargés par les
// faux (jamais media_kit, jamais réseau).
import 'dart:async';

import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/main.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import 'fake_playback_engine.dart';
import '../../shared/find_sficon.dart';

/// Wrapper de test Drift-compatible (pattern T5, playlists_ui_test) :
/// après le corps du test, on démonte l'arbre (pump SizedBox.shrink) puis
/// on laisse 10 ms pour que les timers Drift (Duration.zero) se résolvent.
/// Toute erreur du corps est relancée après le nettoyage.
void uiTest(String description, Future<void> Function(WidgetTester t) body) {
  testWidgets(description, (t) async {
    Object? bodyError;
    StackTrace? bodyStack;
    try {
      await body(t);
    } catch (error, stack) {
      bodyError = error;
      bodyStack = stack;
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(milliseconds: 10));
    if (bodyError != null) Error.throwWithStackTrace(bodyError, bodyStack!);
  });
}

const Song _song = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
);

/// Mini-lecteur seul, sous le vrai thème AnyMusic. [anchored] : la barre est
/// alignée en bas (contraintes relâchées) — équivalent du slot `Column(min)`
/// de la coquille ; sans ancrage, la racine de test impose des contraintes
/// tight qui étirent la boîte à la hauteur de la surface (600 px).
Widget _harness(
  FakePlaybackEngine engine,
  FakeStreamResolver resolver, {
  bool anchored = false,
}) {
  final database = AppDatabase(memoryConnection());
  return ProviderScope(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      ...buildPlaylistOverrides(database: database),
    ],
    child: app(
      anchored
          ? Align(alignment: Alignment.bottomCenter, child: const MiniPlayer())
          : const MiniPlayer(),
    ),
  );
}

/// Pousse la lecture jusqu'à l'état « en lecture » sur le harnais donné.
Future<void> _startPlaying(WidgetTester t) async {
  final container = ProviderScope.containerOf(
    t.element(find.byType(MiniPlayer)),
  );
  await container.read(playerControllerProvider.notifier).playSong(_song);
  final engine = container.read(playbackEngineProvider);
  engine as FakePlaybackEngine;
  engine.emitProcessingState(PlaybackProcessingState.ready);
  engine.emitPlaying(true);
  await t.pump();
}

void main() {
  uiTest('aucun morceau : rien n’est peint, aucun contrôle fantôme', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));

    expect(find.byKey(const Key('mini-player')), findsNothing);
    expect(find.byKey(const Key('mini-player-play-toggle')), findsNothing);
    expect(t.takeException(), isNull);
  });

  uiTest('lecture : pochette, titre/artiste, lecture/pause, progression', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    expect(find.byKey(const Key('mini-player')), findsOneWidget);
    expect(find.byKey(const Key('mini-player-cover')), findsOneWidget);
    expect(find.byKey(const Key('mini-player-title')), findsOneWidget);
    expect(find.text('Skyfall'), findsOneWidget);
    expect(find.byKey(const Key('mini-player-artist')), findsOneWidget);
    expect(find.text('Adele'), findsOneWidget);
    expect(find.byKey(const Key('mini-player-play-toggle')), findsOneWidget);
    expect(
      findSfIcon(SFIcons.sf_pause_fill),
      findsOneWidget,
      reason: 'en lecture',
    );
    expect(
      find.byKey(const Key('mini-player-progress')),
      findsOneWidget,
      reason: 'barre de progression fine',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('appui sur lecture/pause : bascule d’état via le moteur', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    await t.tap(find.byKey(const Key('mini-player-play-toggle')));
    await t.pump();
    expect(engine.pauseCalls, 1, reason: 'le tap met en pause');

    engine.emitPlaying(false);
    await t.pump();
    expect(
      findSfIcon(SFIcons.sf_play_fill),
      findsOneWidget,
      reason: 'en pause',
    );

    await t.tap(find.byKey(const Key('mini-player-play-toggle')));
    await t.pump();
    expect(engine.playCalls, 2, reason: 'le second tap relance la lecture');
    expect(t.takeException(), isNull);
  });

  uiTest('barre de progression : reflète position et durée réelles', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    engine.emitPosition(const Duration(seconds: 143));
    engine.emitDuration(const Duration(seconds: 286));
    // La livraison des événements du flux moteur est asynchrone : le premier
    // pump vide la file (l'état reçoit position/durée), le second repeint la
    // barre sur le nouvel état.
    await t.pump();
    await t.pump();

    final bar = t.getSize(find.byKey(const Key('mini-player-progress')));
    final filled = t.getSize(
      find.byKey(const Key('mini-player-progress-fill')),
    );
    expect(
      filled.width,
      moreOrLessEquals(bar.width / 2, epsilon: 2),
      reason: '143 s sur 286 s = moitié de la barre',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('barre : la sémantique annonce position et durée réelles', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    engine.emitPosition(const Duration(seconds: 143));
    engine.emitDuration(const Duration(seconds: 286));
    await t.pump();
    await t.pump();

    final bar = t.getSemantics(find.byKey(const Key('mini-player-progress')));
    expect(bar.label, 'Progression de la lecture');
    expect(
      bar.value,
      '2:23 sur 4:46',
      reason:
          'la barre du mini-lecteur annonce la position et la durée '
          '(relecture T3 : le lecteur d’écran n’avait qu’un libellé statique)',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('barre : durée inconnue → aucune durée annoncée (jamais '
      'inventée)', (t) async {
    const songWithoutDuration = Song(
      id: 'no-duration',
      title: 'Sans durée',
      artists: ['Inconnu'],
    );
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    final container = ProviderScope.containerOf(
      t.element(find.byType(MiniPlayer)),
    );
    await container
        .read(playerControllerProvider.notifier)
        .playSong(songWithoutDuration);
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    await t.pump();

    final bar = t.getSemantics(find.byKey(const Key('mini-player-progress')));
    expect(bar.label, 'Progression de la lecture');
    expect(
      bar.value,
      isEmpty,
      reason:
          'durée inconnue : rien n’est annoncé, une durée fabriquée '
          'mentirait sur l’avancement',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('aucun contrôle réservé au lecteur complet', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    expect(find.byType(Slider), findsNothing, reason: 'pas de seek glissé');
    expect(findSfIcon(SFIcons.sf_backward_fill), findsNothing);
    expect(findSfIcon(SFIcons.sf_forward_fill), findsNothing);
    expect(findSfIcon(SFIcons.sf_repeat), findsNothing);
    expect(findSfIcon(SFIcons.sf_shuffle), findsNothing);
    expect(
      find.byKey(const Key('player-seek-bar')),
      findsNothing,
      reason: 'la barre du lecteur complet n’est pas réutilisée',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('barre non interactive : aucun drag n’interrompt la lecture', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    await t.drag(
      find.byKey(const Key('mini-player-progress')),
      const Offset(80, 0),
    );
    await t.pump();

    expect(engine.seeks, isEmpty, reason: 'aucun seek demandé au moteur');
    expect(t.takeException(), isNull);
  });

  uiTest('sémantique : rôles et libellés sur chaque commande', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    final toggle = t.getSemantics(
      find.byKey(const Key('mini-player-play-semantics')),
    );
    expect(toggle.flagsCollection.isButton, isTrue, reason: 'rôle button');
    expect(
      toggle.label,
      'Mettre en pause',
      reason: 'libellé explicite de l’état',
    );

    final open = t.getSemantics(find.byKey(const Key('mini-player-open')));
    expect(open.flagsCollection.isButton, isTrue, reason: 'rôle button');
    expect(
      open.label,
      contains('Skyfall'),
      reason: 'la cible d’ouverture nomme le morceau',
    );

    final bar = t.getSemantics(find.byKey(const Key('mini-player-progress')));
    expect(bar, isNotNull, reason: 'la barre expose une sémantique');
  });

  uiTest('cibles ≥ 44 px sur les contrôles', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    expect(
      t.getSize(find.byKey(const Key('mini-player-play-toggle'))).shortestSide,
      greaterThanOrEqualTo(44),
      reason: 'bouton play/pause',
    );
    expect(
      t.getSize(find.byKey(const Key('mini-player-open'))).height,
      greaterThanOrEqualTo(44),
      reason: 'cible d’ouverture du lecteur complet',
    );
    expect(t.takeException(), isNull);
  });

  for (final size in const [(360, 640), (800, 900), (1440, 900)]) {
    uiTest('${size.$1}×${size.$2} px : sans débordement', (t) async {
      t.view.physicalSize = Size(size.$1.toDouble(), size.$2.toDouble());
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      final engine = FakePlaybackEngine();
      final resolver = FakeStreamResolver.resolving(kFakeStream);
      await t.pumpWidget(_harness(engine, resolver));
      await _startPlaying(t);

      expect(find.byKey(const Key('mini-player')), findsOneWidget);
      expect(
        t.takeException(),
        isNull,
        reason: 'aucun débordement ni exception',
      );
    });
  }

  uiTest('la barre mesure exactement la hauteur annoncée à la coquille', (
    t,
  ) async {
    // `AppShell` réserve la hauteur du mini-lecteur dans la barre basse en
    // verre via `MiniPlayer.barHeight(tokens)` : la mesure réelle au rendu
    // DOIT égaler cette valeur, sinon le contenu passe sous la barre.
    // Barre montée comme dans la coquille (slot du `Column(min)` → hauteur
    // libre) : les contraintes tight de la racine de test écraseraient la
    // boîte à la hauteur de la surface, comme le ferait un montage hors slot.
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver, anchored: true));
    await _startPlaying(t);

    final tokens = AnymusicTokens.of(
      t.element(find.byKey(const Key('mini-player'))),
    );
    expect(
      t.getSize(find.byKey(const Key('mini-player'))).height,
      MiniPlayer.barHeight(tokens),
      reason: 'hauteur annoncée à la coquille = hauteur au rendu',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('sous Windows : cible play/pause ≥ 44 px (densité compacte)', (
    t,
  ) async {
    // Même condition que le round de fix T5 : la densité compacte desktop
    // rabaisse un `minimumSize` de 48 px à 40 px mesurés — sous Android le
    // thème imposerait déjà `padded` et masquerait la régression.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final engine = FakePlaybackEngine();
      final resolver = FakeStreamResolver.resolving(kFakeStream);
      await t.pumpWidget(_harness(engine, resolver));
      await _startPlaying(t);

      expect(
        t
            .getSize(find.byKey(const Key('mini-player-play-toggle')))
            .shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'bouton play/pause ≥ 44 px sous Windows',
      );
      expect(
        t.getSize(find.byKey(const Key('mini-player-open'))).height,
        greaterThanOrEqualTo(44),
        reason: 'cible d’ouverture ≥ 44 px sous Windows',
      );
      expect(t.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  uiTest('reduced motion : aucune animation en attente', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          streamResolverProvider.overrideWithValue(resolver),
        ],
        child: app(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: MiniPlayer(),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      t.element(find.byType(MiniPlayer)),
    );
    await container.read(playerControllerProvider.notifier).playSong(_song);
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    await t.pump();

    expect(find.byKey(const Key('mini-player')), findsOneWidget);
    expect(t.hasRunningAnimations, isFalse, reason: 'zéro motion ajoutée');
    expect(t.takeException(), isNull);
  });

  uiTest('tap sur la barre : ouvre le lecteur complet', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    final database = AppDatabase(memoryConnection());
    // Application complète routée : le mini-lecteur vit dans la coquille et
    // doit ouvrir `/player` par-dessus la branche courante.
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(engine),
          streamResolverProvider.overrideWithValue(resolver),
          ...buildPlaylistOverrides(database: database),
        ],
        child: const AnymusicApp(key: Key('app')),
      ),
    );
    await t.pumpAndSettle();

    final container = ProviderScope.containerOf(
      t.element(find.byType(MiniPlayer)),
    );
    unawaited(
      container.read(playerControllerProvider.notifier).playSong(_song),
    );
    await t.pump();

    await t.tap(find.byKey(const Key('mini-player-open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    expect(find.byType(PlayerScreen), findsOneWidget, reason: '/player ouvert');
    expect(find.byKey(const Key('player-title')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
