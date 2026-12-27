// Tests widget du mini-lecteur persistant (plan Phase D, tâche 3 — spec
// §8.2) : présence/absence selon l'état, lecture/pause, ouverture du lecteur
// complet, barre de progression fine **non interactive**, sémantique et
// cibles ≥ 44 px, largeurs 360/800/1440 px, reduced motion. Montage =
// production : vrai thème AnyMusic, moteur et résolveur surchargés par les
// faux (jamais media_kit, jamais réseau).
import 'dart:async';

import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/main.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/shared/icons/play_glyph.dart';
import 'package:anymusic/shared/widgets/icon_control_button.dart';
import 'package:flutter/foundation.dart';
// `hide RepeatMode` : le domaine porte le seul `RepeatMode` utile ici (celui
// de Flutter concerne `RepeatingAnimationBuilder`, jamais monté dans ces
// tests) — même convention que `player_screen.dart`.
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import 'fake_playback_engine.dart';
import '../../shared/find_icon.dart';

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

/// Deuxième morceau pour les tests de file (suivante/précédente).
const Song _songB = Song(
  id: 'song-b',
  title: 'Rolling in the Deep',
  artists: ['Adele'],
  durationSeconds: 220,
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
  // La barre monte en se dépliant (AppMotion.slow) : on attend la fin de
  // son entrée avant de viser ses commandes.
  await t.pump(const Duration(milliseconds: 500));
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
      find.byWidgetPredicate((w) => w is PlayGlyph && w.playing == true),
      findsOneWidget, reason: 'en lecture');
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
      find.byWidgetPredicate((w) => w is PlayGlyph && w.playing == false),
      findsOneWidget, reason: 'en pause');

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

    final bar = t.getSize(find.byKey(const Key('mini-player-seek-zone')));
    final filled = t.getSize(
      find.byKey(const Key('mini-player-progress-fill')),
    );
    expect(
      filled.width,
      moreOrLessEquals(bar.width / 2, epsilon: 2),
      reason: '143 s sur 286 s = moitié de la barre (zone de geste)',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('barre : les deux temps sont affichés (position / total)', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    engine.emitPosition(const Duration(seconds: 143));
    engine.emitDuration(const Duration(seconds: 286));
    await t.pump();
    await t.pump();

    expect(find.byKey(const Key('mini-player-position')), findsOneWidget);
    expect(
      t.widget<Text>(find.byKey(const Key('mini-player-position'))).data,
      '2:23',
      reason: 'temps écoulé affiché',
    );
    expect(find.byKey(const Key('mini-player-duration')), findsOneWidget);
    expect(
      t.widget<Text>(find.byKey(const Key('mini-player-duration'))).data,
      '4:46',
      reason: 'temps total affiché',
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
    expect(
      t
          .widget<Semantics>(find.byKey(const Key('mini-player-progress')))
          .properties
          .slider,
      isTrue,
      reason: 'rôle slider : la barre se pilote au doigt (spec 2026-10-25)',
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
    // Fin de l'entrée dépliée de la barre (AppMotion.slow).
    await t.pump(const Duration(milliseconds: 500));

    final bar = t.getSemantics(find.byKey(const Key('mini-player-progress')));
    expect(bar.label, 'Progression de la lecture');
    expect(
      bar.value,
      isEmpty,
      reason:
          'durée inconnue : rien n’est annoncé, une durée fabriquée '
          'mentirait sur l’avancement',
    );

    // Sans durée : aucun seek possible (tap sur la zone → aucun appel).
    await t.tap(find.byKey(const Key('mini-player-seek-zone')));
    await t.pump();
    expect(
      engine.seeks,
      isEmpty,
      reason: 'sans durée, la zone de seek est inerte',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('transport : présence des cinq commandes et du bouton muet', (
    t,
  ) async {
    // Spec 2026-10-25 : le mini reprend le transport complet de la maquette
    // (l'ancien contrat §8.2 « aucune commande fantôme » est abandonné).
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    for (final key in const [
      'mini-player-shuffle',
      'mini-player-previous',
      'mini-player-play-toggle',
      'mini-player-next',
      'mini-player-repeat',
      'mini-player-mute',
    ]) {
      expect(
        find.byKey(Key(key)),
        findsOneWidget,
        reason: '$key présent dans le transport',
      );
    }
    expect(t.takeException(), isNull);
  });

  uiTest('transport : mélange et répétition basculent état et affichage', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);
    final container = ProviderScope.containerOf(
      t.element(find.byType(MiniPlayer)),
    );
    PlayerState state() => container.read(playerControllerProvider);

    // Mélange : off → on → off, libellé d'état, pastille or.
    expect(state().shuffle, isFalse);
    expect(
      t.getSemantics(find.byKey(const Key('mini-player-shuffle'))).label,
      'Activer le mode aléatoire',
    );
    await t.tap(find.byKey(const Key('mini-player-shuffle')));
    await t.pump();
    expect(state().shuffle, isTrue, reason: 'le mélange s’allume');
    expect(
      t.getSemantics(find.byKey(const Key('mini-player-shuffle'))).label,
      "Activer l'aléatoire intelligent",
      reason: 'libellé du prochain appui',
    );
    await t.tap(find.byKey(const Key('mini-player-shuffle')));
    await t.pump();
    expect(state().smartShuffle, isTrue, reason: 'deuxième appui');
    expect(state().shuffle, isTrue);
    expect(find.byKey(const Key('icon-control-badge')), findsOneWidget);
    await t.tap(find.byKey(const Key('mini-player-shuffle')));
    await t.pump();
    expect(state().shuffle, isFalse);

    // Répétition : off → liste (touche « répéter ») → morceau (touche « 1 »)
    // → off.
    expect(state().repeatMode, RepeatMode.off);
    await t.tap(find.byKey(const Key('mini-player-repeat')));
    await t.pump();
    expect(state().repeatMode, RepeatMode.all);
    expect(findIcon(ControlIcons.repeatAll), findsOneWidget);
    await t.tap(find.byKey(const Key('mini-player-repeat')));
    await t.pump();
    expect(state().repeatMode, RepeatMode.one);
    expect(
      findIcon(ControlIcons.repeatOne),
      findsOneWidget,
      reason: "la boucle sur le morceau change l'icône (« 1 »)",
    );
    expect(
      t.getSemantics(find.byKey(const Key('mini-player-repeat'))).label,
      'Répéter le morceau en cours',
      reason: 'libellé d’état de la répétition',
    );
    await t.tap(find.byKey(const Key('mini-player-repeat')));
    await t.pump();
    expect(state().repeatMode, RepeatMode.off);
    expect(t.takeException(), isNull);
  });

  uiTest('transport : le bouton muet coupe puis rétablit le son (moteur)', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    expect(engine.mutedCalls, isEmpty, reason: 'son actif par défaut');
    expect(
      t.getSemantics(find.byKey(const Key('mini-player-mute'))).label,
      'Couper le son',
    );
    expect(findIcon(ControlIcons.volumeOn), findsOneWidget);

    await t.tap(find.byKey(const Key('mini-player-mute')));
    await t.pump();
    expect(engine.mutedCalls, [true], reason: 'le moteur reçoit la coupure');
    expect(
      t.getSemantics(find.byKey(const Key('mini-player-mute'))).label,
      'Rétablir le son',
    );
    expect(
      findIcon(ControlIcons.volumeOff),
      findsOneWidget,
      reason: 'icône de coupure affichée',
    );

    await t.tap(find.byKey(const Key('mini-player-mute')));
    await t.pump();
    expect(engine.mutedCalls, [true, false]);
    expect(t.takeException(), isNull);
  });

  uiTest('transport : suivante ouvre la piste suivante, précédente revient '
      'au début (position > 3 s)', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    final container = ProviderScope.containerOf(
      t.element(find.byType(MiniPlayer)),
    );
    final notifier = container.read(playerControllerProvider.notifier);

    await notifier.setQueue([_song, _songB], startIndex: 0);
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    await t.pump();
    // Fin de l'entrée dépliée de la barre (AppMotion.slow).
    await t.pump(const Duration(milliseconds: 500));
    expect(container.read(playerControllerProvider).song, _song);

    await t.tap(find.byKey(const Key('mini-player-next')));
    await t.pump();
    await t.pump();
    expect(
      container.read(playerControllerProvider).song,
      _songB,
      reason: 'la suivante ouvre la seconde piste de la file',
    );

    // La piste B devient prête (événements du moteur, comme en production :
    // sans `ready`, le contrôleur refuse tout seek pendant l'ouverture).
    engine.emitProcessingState(PlaybackProcessingState.ready);
    engine.emitPlaying(true);
    engine.emitPosition(const Duration(seconds: 10));
    await t.pump();
    await t.pump();

    // Position > 3 s : la précédente ramène au début (seek zéro), sans
    // invention de piste.
    await t.tap(find.byKey(const Key('mini-player-previous')));
    await t.pump();
    expect(
      engine.seeks,
      contains(Duration.zero),
      reason: 'retour au début du morceau courant',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('barre interactive : glisser prévisualise puis seek au relâchement', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    engine.emitPosition(const Duration(seconds: 143));
    engine.emitDuration(const Duration(seconds: 286));
    await t.pump();
    await t.pump();

    // La zone de geste : 44 px de haut au moins, largeur libre entre les
    // temps — position et durée mesurées, jamais devinées.
    final zone = t.getRect(find.byKey(const Key('mini-player-seek-zone')));
    final targetDx = zone.center.dx - 120;
    final gesture = await t.startGesture(Offset(targetDx, zone.center.dy));
    await gesture.moveBy(const Offset(-20, 0));
    await t.pump();

    // Aperçu local pendant le geste : l'affichage suit le doigt, pas le
    // moteur (2:23) — le seek n'est envoyé qu'au relâchement.
    expect(
      t.widget<Text>(find.byKey(const Key('mini-player-position'))).data,
      isNot('2:23'),
      reason: 'aperçu local pendant le glisser',
    );
    expect(
      t.widget<Text>(find.byKey(const Key('mini-player-duration'))).data,
      '4:46',
      reason: 'le total reste affiché pendant le geste',
    );
    expect(
      engine.seeks,
      isEmpty,
      reason: 'aucun seek pendant le geste (uniquement au relâchement)',
    );

    await gesture.up();
    await t.pump();

    expect(engine.seeks, hasLength(1), reason: 'un seul seek à la fin');
    // Le doigt finit sa course à `targetDx − 20` (le moveBy) : c'est cette
    // fraction relâchée qui est visée, pas la position de départ.
    final expectedDx = targetDx - 20;
    final expectedMs = ((expectedDx - zone.left) / zone.width * 286000).round();
    expect(
      engine.seeks.single.inMilliseconds,
      moreOrLessEquals(expectedMs.toDouble(), epsilon: 2),
      reason: 'le seek vise la fraction exacte relâchée',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('barre interactive : appui → seek à la fraction touchée', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    engine.emitPosition(const Duration(seconds: 143));
    engine.emitDuration(const Duration(seconds: 286));
    await t.pump();
    await t.pump();

    final zone = t.getRect(find.byKey(const Key('mini-player-seek-zone')));
    final tapDx = zone.right - 2;
    await t.tapAt(Offset(tapDx, zone.center.dy));
    await t.pump();

    expect(engine.seeks, hasLength(1), reason: 'un seek par appui');
    final expectedMs = ((tapDx - zone.left) / zone.width * 286000).round();
    expect(
      engine.seeks.single.inMilliseconds,
      moreOrLessEquals(expectedMs.toDouble(), epsilon: 2),
      reason: 'l’appui vise la fraction touchée',
    );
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
    expect(
      t.getSize(find.byKey(const Key('mini-player-seek-zone'))).height,
      greaterThanOrEqualTo(44),
      reason: 'zone de seek (appui et glisser)',
    );
    for (final key in const [
      'mini-player-shuffle',
      'mini-player-previous',
      'mini-player-next',
      'mini-player-repeat',
      'mini-player-mute',
    ]) {
      expect(
        t.getSize(find.byKey(Key(key))).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'cible ≥ 44 px pour $key',
      );
    }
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
    // verre via `MiniPlayer.barHeight(tokens, width)` : la mesure réelle au
    // rendu DOIT égaler cette valeur, sinon le contenu passe sous la barre.
    // Barre montée comme dans la coquille (slot du `Column(min)` → hauteur
    // libre) : les contraintes tight de la racine de test écraseraient la
    // boîte à la hauteur de la surface, comme le ferait un montage hors slot.
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver, anchored: true));
    await _startPlaying(t);

    final tokens = AmTokens.dark;
    final width = t.view.physicalSize.width / t.view.devicePixelRatio;
    expect(
      t.getSize(find.byKey(const Key('mini-player'))).height,
      MiniPlayer.barHeight(tokens, width),
      reason: 'hauteur annoncée à la coquille = hauteur au rendu',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('adaptatif : ≥ 640 px = 2 lignes (transport sur la ligne de titre)', (
    t,
  ) async {
    // Contrainte de largeur, jamais plateforme (spec 2026-10-25) : au-delà
    // de 640 px, le transport tient sur la ligne de métadonnées — deux
    // lignes au lieu de trois, moins de hauteur gâchée sur tablette/bureau.
    t.view.physicalSize = const Size(800, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    final seek = t.getRect(find.byKey(const Key('mini-player-seek-zone')));
    final shuffle = t.getRect(find.byKey(const Key('mini-player-shuffle')));
    expect(
      shuffle.bottom <= seek.top,
      isTrue,
      reason: 'transport AU-DESSUS de la progression : layout 2 lignes',
    );
    for (final key in const [
      'mini-player-shuffle',
      'mini-player-previous',
      'mini-player-play-toggle',
      'mini-player-next',
      'mini-player-repeat',
      'mini-player-mute',
    ]) {
      expect(
        find.byKey(Key(key)),
        findsOneWidget,
        reason: '$key présent en layout large',
      );
    }
    expect(t.takeException(), isNull, reason: 'aucun débordement à 800 px');
  });

  uiTest('adaptatif : < 640 px = 3 lignes (transport sous la progression)', (
    t,
  ) async {
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    final seek = t.getRect(find.byKey(const Key('mini-player-seek-zone')));
    final shuffle = t.getRect(find.byKey(const Key('mini-player-shuffle')));
    expect(
      shuffle.top >= seek.bottom,
      isTrue,
      reason: 'transport SOUS la progression : layout 3 lignes (téléphone)',
    );
    for (final key in const [
      'mini-player-shuffle',
      'mini-player-previous',
      'mini-player-play-toggle',
      'mini-player-next',
      'mini-player-repeat',
      'mini-player-mute',
    ]) {
      expect(
        find.byKey(Key(key)),
        findsOneWidget,
        reason: '$key présent en layout étroit',
      );
    }
    expect(t.takeException(), isNull, reason: 'aucun débordement à 360 px');
  });

  uiTest('layout large : transport centre geometriquement sur la barre', (
    t,
  ) async {
    // Retour utilisateur 2026-10-25 (P2) : en layout 2 lignes le transport
    // était collé à droite de la ligne métadonnées — il doit occuper le
    // centre exact de la barre (façon Spotify desktop), le muet restant à
    // droite. Les deux colonnes flex équivalentes encadrent le transport.
    t.view.physicalSize = const Size(800, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    final bar = t.getRect(find.byKey(const Key('mini-player')));
    final play = t.getRect(find.byKey(const Key('mini-player-play-toggle')));
    final shuffle = t.getRect(find.byKey(const Key('mini-player-shuffle')));
    final repeat = t.getRect(find.byKey(const Key('mini-player-repeat')));
    final mute = t.getRect(find.byKey(const Key('mini-player-mute')));
    expect(
      (play.center.dx - bar.center.dx).abs(),
      lessThan(1),
      reason: 'lecture/pause au centre geometrique de la barre',
    );
    expect(shuffle.left, lessThan(play.left), reason: 'melange a gauche');
    expect(
      repeat.right,
      greaterThan(play.right),
      reason: 'repetition a droite',
    );
    expect(
      mute.center.dx,
      greaterThan(play.center.dx),
      reason: 'muet a droite',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('layout etroit : cluster transport+muet centre', (t) async {
    // Retour utilisateur (P2) : en 3 lignes le muet, hors du groupe centré,
    // décalait visuellement les contrôles — le cluster complet [transport,
    // muet] doit être centré ensemble.
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    final bar = t.getRect(find.byKey(const Key('mini-player')));
    final shuffle = t.getRect(find.byKey(const Key('mini-player-shuffle')));
    final mute = t.getRect(find.byKey(const Key('mini-player-mute')));
    expect(
      (((shuffle.left + mute.right) / 2) - bar.center.dx).abs(),
      lessThan(1),
      reason: 'centre du cluster [transport + muet] = centre de la barre',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('timeline : temps insères de spaceLg du cadre du verre', (t) async {
    // Retour utilisateur (P3) : la rangée [temps — barre — durée] occupait
    // toute la largeur, les temps frôlaient le cadre — gouttière interne
    // `spaceLg` de chaque côté (mesurée depuis le bord du conteneur, marge
    // du verre comprise).
    t.view.physicalSize = const Size(360, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    final tokens = AmTokens.dark;
    final bar = t.getRect(find.byKey(const Key('mini-player')));
    final pos = t.getRect(find.byKey(const Key('mini-player-position')));
    final dur = t.getRect(find.byKey(const Key('mini-player-duration')));
    expect(
      pos.left - bar.left,
      greaterThanOrEqualTo(AppGlass.panelGap + tokens.spaceLg - 0.1),
      reason: 'temps ecoule a gouttiere spaceLg du cadre',
    );
    expect(
      bar.right - dur.right,
      greaterThanOrEqualTo(AppGlass.panelGap + tokens.spaceLg - 0.1),
      reason: 'duree a gouttiere spaceLg du cadre',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('shuffle : bascule trois fois sans jamais perdre l’icône', (t) async {
    // Retour utilisateur (P4) : « première fois c'est bon, deuxième il
    // disparaît » — contrat de toggle complet : à chaque état, l'icône est
    // rendue, la sémantique nomme l'état et la pastille (canal forme) suit.
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    final shuffle = find.byKey(const Key('mini-player-shuffle'));
    final dot = find.descendant(
      of: shuffle,
      matching: find.byKey(const Key('icon-control-active-dot')),
    );
    final glyph = findIcon(ControlIcons.shuffle);

    expect(t.getSemantics(shuffle).label, 'Activer le mode aléatoire');
    expect(dot, findsNothing, reason: 'inactif : pas de pastille');

    await t.tap(shuffle);
    await t.pump();
    expect(t.getSemantics(shuffle).label, "Activer l'aléatoire intelligent");
    expect(dot, findsOneWidget, reason: 'actif : pastille presente');
    expect(glyph, findsWidgets, reason: 'icône rendue a l activation');

    await t.tap(shuffle);
    await t.pump();
    expect(t.getSemantics(shuffle).label, 'Désactiver le mode aléatoire');
    expect(dot, findsOneWidget, reason: 'intelligent : toujours actif');

    await t.tap(shuffle);
    await t.pump();
    expect(t.getSemantics(shuffle).label, 'Activer le mode aléatoire');
    expect(dot, findsNothing, reason: 'retour inactif : pastille retiree');
    expect(glyph, findsWidgets, reason: 'icône TOUJOURS rendue (le bug)');

    await t.tap(shuffle);
    await t.pump();
    expect(t.getSemantics(shuffle).label, "Activer l'aléatoire intelligent");
    expect(dot, findsOneWidget);
    expect(glyph, findsWidgets);
    expect(t.takeException(), isNull);
  });

  uiTest('muet et répétition exposent leur état en pastille', (t) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    await _startPlaying(t);

    Future<Finder> dotOf(String key) async {
      final button = find.byKey(Key(key));
      return find.descendant(
        of: button,
        matching: find.byKey(const Key('icon-control-active-dot')),
      );
    }

    expect(await dotOf('mini-player-repeat'), findsNothing);
    await t.tap(find.byKey(const Key('mini-player-repeat')));
    await t.pump();
    expect(await dotOf('mini-player-repeat'), findsOneWidget);

    expect(await dotOf('mini-player-mute'), findsNothing);
    await t.tap(find.byKey(const Key('mini-player-mute')));
    await t.pump();
    expect(await dotOf('mini-player-mute'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  uiTest('contrôles désactivés : couleur lisible, jamais de fantôme', (
    t,
  ) async {
    // P4 : statut hors playing/paused/completed → commandes neutralisées —
    // la couleur désactivée doit rester la secondaire du DA (lecture d'un
    // morceau sans démarrer le moteur = statut `loading`).
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    final container = ProviderScope.containerOf(
      t.element(find.byType(MiniPlayer)),
    );
    await container.read(playerControllerProvider.notifier).playSong(_song);
    await t.pump();

    final tokens = AmTokens.dark;
    const disabled = {WidgetState.disabled};
    // Le bouton lecture/pause EST l'IconButton porteur de la clé.
    final play = t.widget<IconButton>(
      find.byKey(const Key('mini-player-play-toggle')),
    );
    expect(
      play.style?.foregroundColor?.resolve(disabled),
      tokens.textSecondary,
      reason: 'lecture/pause desactivee = secondaire lisible',
    );
    for (final key in const [
      'mini-player-shuffle',
      'mini-player-repeat',
      'mini-player-mute',
    ]) {
      final iconButton = t.widget<IconButton>(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(IconButton),
        ),
      );
      expect(
        iconButton.style?.foregroundColor?.resolve(disabled),
        tokens.textSecondary,
        reason: '$key desactive = secondaire lisible',
      );
    }
    expect(t.takeException(), isNull);
  });

  uiTest('lecture en pastille blanche, etats actifs blancs pas accent', (
    t,
  ) async {
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver));
    final container = ProviderScope.containerOf(
      t.element(find.byType(MiniPlayer)),
    );
    await container.read(playerControllerProvider.notifier).playSong(_song);
    await t.pump();

    final tokens = AmTokens.dark;
    const enabled = <WidgetState>{};
    // Lecture/pause : variante `primary` AnyMusic — pastille claire, icône
    // sombre, jamais l'accent sur une commande de lecture (E-17).
    final play = t.widget<IconButton>(
      find.byKey(const Key('mini-player-play-toggle')),
    );
    expect(
      play.style?.backgroundColor?.resolve(enabled),
      tokens.btnPrimaryBg,
      reason: 'lecture = bouton primary AnyMusic',
    );
    expect(
      play.style?.foregroundColor?.resolve(enabled),
      tokens.btnPrimaryText,
    );

    // Etats actifs (mélange, répétition, muet) : blanc — l'accent reste
    // réservé aux états d'alerte, jamais aux toggles du transport.
    for (final key in const [
      'mini-player-shuffle',
      'mini-player-repeat',
      'mini-player-mute',
    ]) {
      final control = t.widget<IconControlButton>(find.byKey(Key(key)));
      expect(
        control.activeColor,
        tokens.textPrimary,
        reason: '$key actif = blanc (AnyMusic), pas accent',
      );
    }
    expect(t.takeException(), isNull);
  });

  uiTest('adaptatif : hauteur annoncée = hauteur rendue à chaque largeur', (
    t,
  ) async {
    // La coquille annonce `barHeight(tokens, width)` avec la largeur de
    // fenêtre : la mesure au rendu doit suivre EXACTEMENT, à gauche comme à
    // droite du seuil 640 px (une hauteur figée passerait sous la barre).
    final engine = FakePlaybackEngine();
    final resolver = FakeStreamResolver.resolving(kFakeStream);
    await t.pumpWidget(_harness(engine, resolver, anchored: true));
    await _startPlaying(t);

    final tokens = AmTokens.dark;
    final wide = MiniPlayer.barHeight(tokens, 800);
    expect(
      t.getSize(find.byKey(const Key('mini-player'))).height,
      wide,
      reason: '800 px (≥ 640) : hauteur du layout 2 lignes',
    );
    expect(
      MiniPlayer.barHeight(tokens, 639),
      greaterThan(wide),
      reason: 'sous le seuil : 3 lignes, donc plus haut',
    );

    // Redimensionnement sous le seuil : la hauteur suit la largeur.
    t.view.physicalSize = const Size(639, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pump();
    expect(
      t.getSize(find.byKey(const Key('mini-player'))).height,
      MiniPlayer.barHeight(tokens, 639),
      reason: '639 px : hauteur du layout 3 lignes au rendu',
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
      for (final key in const [
        'mini-player-shuffle',
        'mini-player-previous',
        'mini-player-next',
        'mini-player-repeat',
        'mini-player-mute',
      ]) {
        expect(
          t.getSize(find.byKey(Key(key))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: '$key ≥ 44 px sous Windows (densité compacte)',
        );
      }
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
    // Fin de l'entrée dépliée de la barre (AppMotion.slow).
    await t.pump(const Duration(milliseconds: 500));

    await t.tap(find.byKey(const Key('mini-player-open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));

    expect(find.byType(PlayerScreen), findsOneWidget, reason: '/player ouvert');
    expect(find.byKey(const Key('player-title')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
