// Tests widget de l'écran de lecture (spec §9/§10) : largeurs 360 / 800 /
// 1440 px sans débordement, cibles ≥ 44 px, rôles et libellés sémantiques,
// état d'erreur lisible, états chargement/désactivé. Montage = production :
// vrai thème AnyMusic, moteur et résolveur surchargés par les faux (jamais
// media_kit, jamais réseau).
import 'dart:async';

import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import 'fake_playback_engine.dart';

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

({FakePlaybackEngine engine, FakeStreamResolver resolver}) _fakes({
  Result<MediaStream, Failure>? resolveResult,
}) {
  final engine = FakePlaybackEngine();
  final resolver = resolveResult == null
      ? FakeStreamResolver.resolving(kFakeStream)
      : FakeStreamResolver((_) => resolveResult);
  return (engine: engine, resolver: resolver);
}

Widget _harness(FakePlaybackEngine engine, StreamResolver resolver) {
  final database = AppDatabase(memoryConnection());
  return ProviderScope(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      ...buildPlaylistOverrides(database: database),
    ],
    child: app(const PlayerScreen()),
  );
}

/// Pousse la lecture jusqu'à l'état « en lecture » sur le harnais donné.
Future<void> _startPlaying(WidgetTester tester) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(PlayerScreen)),
  );
  await container.read(playerControllerProvider.notifier).playSong(_song);
  final engine = container.read(playbackEngineProvider);
  engine as FakePlaybackEngine;
  engine.emitProcessingState(PlaybackProcessingState.ready);
  engine.emitPlaying(true);
  await tester.pump();
}

void main() {
  uiTest('aucun morceau : invite honnête, aucun contrôle fantôme', (t) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));

    expect(find.byKey(const Key('player-idle')), findsOneWidget);
    expect(find.byKey(const Key('player-play-toggle')), findsNothing);
    expect(find.byKey(const Key('player-seek-bar')), findsNothing);
    expect(t.takeException(), isNull);
  });

  uiTest('lecture : titre/artiste, barre, positions et durée affichées', (
    t,
  ) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    expect(find.byKey(const Key('player-title')), findsOneWidget);
    expect(find.text('Skyfall'), findsOneWidget);
    expect(find.text('Adele'), findsOneWidget);
    expect(find.byKey(const Key('player-seek-bar')), findsOneWidget);
    expect(find.byKey(const Key('player-position')), findsOneWidget);
    expect(find.text('0:00'), findsOneWidget);
    expect(
      find.byKey(const Key('player-duration')),
      findsOneWidget,
      reason: 'durée du catalogue affichée tant que le moteur n’a pas publié',
    );
    expect(find.text('4:46'), findsOneWidget);
    expect(f.engine.playCalls, 1);
    expect(t.takeException(), isNull);
  });

  uiTest('glisser la barre appelle seekTo sur le moteur', (t) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    // Largeur de la barre : glissement vers la droite = position avancée.
    await t.drag(
      find.byKey(const Key('player-seek-bar')),
      const Offset(240, 0),
    );
    await t.pumpAndSettle();

    expect(f.engine.seeks, isNotEmpty, reason: 'le drag déclenche seekTo');
    expect(f.engine.seeks.last, greaterThan(Duration.zero));
    expect(t.takeException(), isNull);
  });

  uiTest('appui sur play/pause : bascule d’état via le moteur', (t) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    expect(
      find.byIcon(Icons.pause),
      findsOneWidget,
      reason: 'en lecture : pause affichée',
    );

    await t.tap(find.byKey(const Key('player-play-toggle')));
    await t.pump();
    expect(f.engine.pauseCalls, 1, reason: 'le tap met en pause');

    f.engine.emitPlaying(false);
    await t.pump();
    expect(
      find.byIcon(Icons.play_arrow),
      findsOneWidget,
      reason: 'en pause : lecture affichée',
    );
    expect(
      find.text('En pause'),
      findsOneWidget,
      reason: 'statut en texte, pas en couleur seule',
    );
    expect(t.takeException(), isNull);
  });

  uiTest('chargement : état visible, contrôles désactivés', (t) async {
    // Résolution en vol : le test ne la libère jamais.
    final f = _fakes();
    final resolver = PendingStreamResolver();
    await t.pumpWidget(_harness(f.engine, resolver));

    final container = ProviderScope.containerOf(
      t.element(find.byType(PlayerScreen)),
    );
    unawaited(
      container.read(playerControllerProvider.notifier).playSong(_song),
    );
    await t.pump();

    expect(find.text('Chargement du morceau…'), findsOneWidget);
    final slider = t.widget<Slider>(find.byKey(const Key('player-seek-bar')));
    expect(
      slider.onChanged,
      isNull,
      reason: 'barre désactivée pendant le chargement',
    );
    expect(t.takeException(), isNull);
  });

  uiTest(
    'échec de résolution : message lisible + réessai, contrôles désactivés',
    (t) async {
      final f = _fakes(
        resolveResult: const Err<MediaStream, Failure>(
          StreamFailure(StreamFailureReason.expired),
        ),
      );
      await t.pumpWidget(_harness(f.engine, f.resolver));

      final container = ProviderScope.containerOf(
        t.element(find.byType(PlayerScreen)),
      );
      await container.read(playerControllerProvider.notifier).playSong(_song);
      await t.pump();

      expect(find.byKey(const Key('player-error')), findsOneWidget);
      expect(
        find.textContaining('Le lien de lecture a expiré'),
        findsOneWidget,
        reason: 'message lisible issu de la table de la feature',
      );
      expect(find.byKey(const Key('player-status')), findsOneWidget);
      expect(find.text('Échec de lecture'), findsOneWidget);

      // Sans flux lisible, il n'y a rien à positionner : le panneau d'erreur
      // remplace la barre (plancher de hauteur tenu sur fenêtre compacte) et
      // la lecture reste neutralisée.
      expect(
        find.byKey(const Key('player-seek-bar')),
        findsNothing,
        reason: 'aucune progression sans flux lisible',
      );
      final button = t.widget<IconButton>(
        find.byKey(const Key('player-play-toggle')),
      );
      expect(button.onPressed, isNull, reason: 'lecture désactivée en échec');

      // Réessai : la résolution est relancée (une seconde tentative réelle).
      await t.tap(find.text('Réessayer'));
      await t.pump();
      expect(f.resolver.resolved, hasLength(2));
      expect(t.takeException(), isNull);
    },
  );

  uiTest('sémantique : rôles et libellés sur chaque commande', (t) async {
    final f = _fakes();
    // `testWidgets` active la sémantique par défaut (comme les tests de la
    // Recherche) : aucun handle à tenir ni à libérer.
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    final toggle = t.getSemantics(
      find.byKey(const Key('player-play-semantics')),
    );
    expect(toggle.flagsCollection.isButton, isTrue, reason: 'rôle button');
    expect(
      toggle.label,
      'Mettre en pause',
      reason: 'libellé explicite de l’état',
    );

    final seek = t.getSemantics(find.byKey(const Key('player-seek-bar')));
    expect(seek, isNotNull, reason: 'la barre expose une sémantique');

    // État transmis par texte + icône, jamais par la couleur seule.
    expect(find.text('En lecture'), findsOneWidget);
    expect(find.byIcon(Icons.graphic_eq), findsOneWidget);
  });

  uiTest('cibles ≥ 44 px sur les contrôles', (t) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    expect(
      t.getSize(find.byKey(const Key('player-play-toggle'))).shortestSide,
      greaterThanOrEqualTo(44),
      reason: 'bouton play/pause',
    );
    expect(
      t.getSize(find.byKey(const Key('player-seek-bar'))).height,
      greaterThanOrEqualTo(44),
      reason: 'barre de progression',
    );
    expect(t.takeException(), isNull);
  });

  for (final size in const [(360, 640), (800, 900), (1440, 900)]) {
    uiTest('${size.$1}×${size.$2} px : sans débordement', (t) async {
      t.view.physicalSize = Size(size.$1.toDouble(), size.$2.toDouble());
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      final f = _fakes();
      await t.pumpWidget(_harness(f.engine, f.resolver));
      await _startPlaying(t);

      expect(find.byKey(const Key('player-title')), findsOneWidget);
      expect(
        t.takeException(),
        isNull,
        reason: 'aucun débordement ni exception',
      );

      // L’échec aussi, à chaque largeur : le message reste visible.
      f.engine.emitError(const PlaybackFailure(PlaybackFailureReason.decode));
      // L'événement de flux, la publication d'état et le rebuild sont trois
      // temps : pumpAndSettle attend la stabilisation complète de l'arbre.
      await t.pumpAndSettle();
      expect(find.byKey(const Key('player-error')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  uiTest('sous Windows : cible play/pause ≥ 44 px (densité compacte)', (
    t,
  ) async {
    // Même condition que le round de fix T5 : la densité compacte desktop
    // rabaisse un `minimumSize` de 48 px à 40 px mesurés — sous Android le
    // thème imposerait déjà `padded` et masquerait la régression.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      final f = _fakes();
      await t.pumpWidget(_harness(f.engine, f.resolver));
      await _startPlaying(t);

      expect(
        t.getSize(find.byKey(const Key('player-play-toggle'))).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'bouton play/pause ≥ 44 px sous Windows',
      );
      expect(t.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  uiTest('reduced motion : chargement statique, zéro animation en attente', (
    t,
  ) async {
    final f = _fakes();
    final resolver = PendingStreamResolver();
    final database = AppDatabase(memoryConnection());
    // `MediaQuery.disableAnimations` appliqué à l'arbre du lecteur.
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(f.engine),
          streamResolverProvider.overrideWithValue(resolver),
          ...buildPlaylistOverrides(database: database),
        ],
        child: app(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: PlayerScreen(),
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(
      t.element(find.byType(PlayerScreen)),
    );
    unawaited(
      container.read(playerControllerProvider.notifier).playSong(_song),
    );
    await t.pump();

    expect(
      find.byKey(const Key('static-loading-indicator')),
      findsOneWidget,
      reason: 'anneau immobile : StateView réduit sa motion à zéro',
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      t.hasRunningAnimations,
      isFalse,
      reason: 'aucune animation en attente',
    );
    expect(t.takeException(), isNull);
  });
}
