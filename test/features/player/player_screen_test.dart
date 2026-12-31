// Tests widget de l'écran de lecture (spec §9/§10) : largeurs 360 / 800 /
// 1440 px sans débordement, cibles ≥ 44 px, rôles et libellés sémantiques,
// état d'erreur lisible, états chargement/désactivé. Montage = production :
// vrai thème AnyMusic, moteur et résolveur surchargés par les faux (jamais
// media_kit, jamais réseau).
import 'dart:async';
import 'dart:math' as math;

import 'package:anymusic/app/composition.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/data/remote/lrclib_client.dart';
import 'package:anymusic/features/player/lyrics_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lyrics_screen.dart';
import 'package:anymusic/features/player/presentation/lyrics_view.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anymusic/shared/icons/play_glyph.dart';

import '../../features/downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;
import '../../helpers/app.dart';
import 'fake_playback_engine.dart';
import '../../shared/find_icon.dart';


import 'package:flutter_mingcute/flutter_mingcute.dart';

/// Assure que le widget est visible (scroll si nécessaire) avant l'action.
/// Nécessaire avec le layout scrollable du lecteur.
Future<void> _ensureVisibleAndTap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.tap(finder);
}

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

Widget _harness(
  FakePlaybackEngine engine,
  StreamResolver resolver, {
  LrclibClient? lyricsClient,
}) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  return ProviderScope(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      ...buildPlaylistOverrides(database: database),
      // Le lecteur enrichi (tâche 9) monte un bouton de téléchargement : le
      // dépôt faux, aucun réseau.
      downloadsRepositoryProvider.overrideWithValue(FakeDownloadRepository()),
      if (lyricsClient != null)
        lrclibClientProvider.overrideWithValue(lyricsClient),
    ],
    child: app(const PlayerScreen()),
  );
}

/// Variante avec dépôt de téléchargement surchargé (tâche 9 : le bouton de
/// téléchargement du lecteur presse le contrôleur via le dépôt).
Widget _harnessWithDownloads(
  FakePlaybackEngine engine,
  StreamResolver resolver,
  FakeDownloadRepository repository,
) {
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  return ProviderScope(
    overrides: [
      playbackEngineProvider.overrideWithValue(engine),
      streamResolverProvider.overrideWithValue(resolver),
      ...buildPlaylistOverrides(database: database),
      downloadsRepositoryProvider.overrideWithValue(repository),
    ],
    child: app(const PlayerScreen()),
  );
}

/// L'onde de la timeline ne s'arrête jamais en lecture : `pumpAndSettle`
/// n'en finirait pas. Deux secondes suffisent aux autres animations.
Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 40; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Ratio de contraste WCAG 2.2 : `(L1 + 0.05) / (L2 + 0.05)` où L est la
/// luminance relative sRGB. Helper de test — voir le même calcul dans
/// `responsive_test.dart` et `theme_test.dart`.
double _contrast(Color a, Color b) {
  double channel(double s) =>
      s <= 0.04045 ? s / 12.92 : math.pow((s + 0.055) / 1.055, 2.4).toDouble();

  double luminance(Color c) =>
      0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);

  final la = luminance(a);
  final lb = luminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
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

/// `AnimatedScale` de compression d'un bouton du lecteur : descendant quand
/// la clé est portée par le widget enveloppé (`IconControlButton` — repeat,
/// prev, next, shuffle), ancêtre quand elle est portée par l'`IconButton`
/// (play/pause, favori — le wrappe est au-dessus).
AnimatedScale _pressScaleOf(WidgetTester t, Finder button, String key) {
  final inside = find.descendant(
    of: button,
    matching: find.byType(AnimatedScale),
  );
  if (inside.evaluate().isNotEmpty) {
    return t.widget<AnimatedScale>(inside);
  }
  final outside = find.ancestor(
    of: button,
    matching: find.byType(AnimatedScale),
  );
  expect(outside, findsOneWidget, reason: '$key : compression au press montée');
  return t.widget<AnimatedScale>(outside);
}

/// Client LRCLIB factice : reponse preprogrammee, aucun reseau.
class _FakeLrclibClient extends LrclibClient {
  _FakeLrclibClient(this.result);

  final Result<LrclibLyrics, Failure> result;

  @override
  Future<Result<LrclibLyrics, Failure>> fetchLyrics({
    required String trackName,
    required String artistName,
    int? durationSeconds,
  }) async => result;
}

void main() {
  uiTest('paroles : le bouton affiche le panneau avec les lignes LRCLIB', (
    t,
  ) async {
    final f = _fakes();
    await t.pumpWidget(
      _harness(
        f.engine,
        f.resolver,
        lyricsClient: _FakeLrclibClient(
          const Ok(
            LrclibLyrics(
              syncedLyrics:
                  '[00:00.15] Is this the real life?\n'
                  '[00:07.13] Caught in a landslide',
            ),
          ),
        ),
      ),
    );
    await _startPlaying(t);

    await _ensureVisibleAndTap(
      t,
      find.byKey(const Key('player-lyrics-toggle')),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));

    // Écran plein écran des paroles : chaque ligne est annoncée en entier
    // (les mots sont rendus un à un pour le remplissage).
    expect(find.byType(LyricsScreen), findsOneWidget);
    expect(find.byType(LyricsView), findsOneWidget);
    expect(
      find.semantics.byLabel('Is this the real life?'),
      findsOne,
    );
    expect(t.takeException(), isNull);
  });

  uiTest('paroles indisponibles : etat honnete, jamais de contenu invente', (
    t,
  ) async {
    final f = _fakes();
    await t.pumpWidget(
      _harness(
        f.engine,
        f.resolver,
        lyricsClient: _FakeLrclibClient(const Err(NotFoundFailure('Skyfall'))),
      ),
    );
    await _startPlaying(t);

    await _ensureVisibleAndTap(
      t,
      find.byKey(const Key('player-lyrics-toggle')),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));

    expect(find.byType(LyricsView), findsNothing);
    expect(find.text('Paroles indisponibles pour ce morceau'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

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
    await _settle(t);

    expect(f.engine.seeks, isNotEmpty, reason: 'le drag déclenche seekTo');
    expect(f.engine.seeks.last, greaterThan(Duration.zero));
    expect(t.takeException(), isNull);
  });

  uiTest('appui sur play/pause : bascule d’état via le moteur', (t) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    expect(
      find.byWidgetPredicate((w) => w is PlayGlyph && w.playing == true),
      findsOneWidget,
      reason: 'en lecture : pause affichée',
    );

    await _ensureVisibleAndTap(t, find.byKey(const Key('player-play-toggle')));
    await t.pump();
    expect(f.engine.pauseCalls, 1, reason: 'le tap met en pause');

    f.engine.emitPlaying(false);
    await t.pump();
    expect(
      find.byWidgetPredicate((w) => w is PlayGlyph && w.playing == false),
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
      // Un seul nœud d'état annoncé : le refus ci-dessous couvre le libellé
      // via la sémantique (`player-status` enveloppe le Text 'Échec de
      // lecture') — jamais une assertion de texte redondante sur le même
      // contenu rendu une seule fois.
      expect(find.byKey(const Key('player-status')), findsOneWidget);
      expect(
        t.getSemantics(find.byKey(const Key('player-status'))).label,
        contains('Échec de lecture'),
        reason: 'région vivante : état annoncé aux lecteurs d’écran',
      );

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
      await _ensureVisibleAndTap(t, find.text('Réessayer'));
      await t.pump();
      expect(f.resolver.resolved, hasLength(2));
      expect(t.takeException(), isNull);
    },
  );

  uiTest(
    'réessai après échec en cours d’écoute : reprise à la position, pas à zéro',
    (t) async {
      final f = _fakes();
      await t.pumpWidget(_harness(f.engine, f.resolver));
      await _startPlaying(t);

      const at = Duration(seconds: 42);
      f.engine.emitPosition(at);
      await t.pump();
      f.engine.emitError(const PlaybackFailure(PlaybackFailureReason.decode));
      // L'événement de flux, la publication d'état et le rebuild sont trois
      // temps : pumpAndSettle attend la stabilisation complète de l'arbre.
      await t.pumpAndSettle();
      expect(find.byKey(const Key('player-error')), findsOneWidget);

      await _ensureVisibleAndTap(t, find.text('Réessayer'));
      // Écran de chargement : animation en boucle → pumpAndSettle ne se
      // stabilise jamais ; quelques frames suffisent à parcourir la séquence
      // (résolution → ouverture → seek → lecture), tout est synchrone.
      for (var i = 0; i < 5; i++) {
        await t.pump();
      }

      expect(
        f.engine.seeks,
        contains(at),
        reason: 'le moteur reprend à la position de l’échec, jamais à zéro',
      );
      expect(
        f.resolver.resolved,
        hasLength(2),
        reason: 'le flux est résolu à nouveau',
      );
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
    expect(findIcon(MingCuteIcons.waveLine), findsOneWidget);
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

  uiTest('contraste : l’icône du play/pause reste lisible sur sa pastille', (
    t,
  ) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    // La couleur DÉCLARÉE ne prouve pas le rendu : sous le
    // `CupertinoPageScaffold` du verre, le `CupertinoTheme` implique un
    // `IconTheme(color: primaryColor)` (SDK cupertino/theme.dart:126) dont
    // la valeur est `colorScheme.primary` or (theme_data.dart:3000) ; cet
    // IconTheme ambiant **écrase** le défaut M3 `onPrimary` du
    // `IconButton.filled` (icon_button.dart:1031-1043). On mesure donc la
    // couleur RÉELLEMENT peinte par le symbole — « or sur or » tombe.
    final toggle = find.byKey(const Key('player-play-toggle'));
    final iconColor = t
        .widgetList<CustomPaint>(
          find.descendant(of: toggle, matching: find.byType(CustomPaint)),
        )
        .map((w) => w.painter)
        .whereType<PlayGlyphPainter>()
        .single
        .color;
    final scheme = Theme.of(t.element(toggle)).colorScheme;

    // Contraste non-texte WCAG 2.2 (1.4.11) : ≥ 3:1 entre l’icône et la
    // couleur compositée de la pastille qui la porte.
    expect(
      _contrast(iconColor, scheme.primary),
      greaterThanOrEqualTo(3.0),
      reason:
          'icône play/pause peinte sur pastille primary : contraste mesuré '
          '${_contrast(iconColor, scheme.primary).toStringAsFixed(2)}',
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

  group('tâche 9 — lecteur enrichi', () {
    uiTest('pochette : SongCover grand format, repli honnête sans URL', (
      t,
    ) async {
      final f = _fakes();
      await t.pumpWidget(_harness(f.engine, f.resolver));
      await _startPlaying(t);

      final cover = find.byKey(const Key('player-cover'));
      expect(cover, findsOneWidget);
      // La pochette du lecteur : le composant du kit, côté affiché lisible à
      // la taille réelle (le repli note-dorée signifie "pas de pochette").
      expect(t.widget<SongCover>(cover).url, isNull);
      expect(findIcon(MingCuteIcons.musicLine), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    uiTest('pochette : l URL du morceau est demandée, titre pochette nommé', (
      t,
    ) async {
      const complete = Song(
        id: 'WQhKX4KX',
        title: 'Skyfall',
        artists: ['Adele'],
        coverUrl: 'https://cdn.test/skyfall.jpg',
      );
      final engine = FakePlaybackEngine();
      final database = AppDatabase(memoryConnection());
      addTearDown(database.close);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            playbackEngineProvider.overrideWithValue(engine),
            streamResolverProvider.overrideWithValue(
              FakeStreamResolver.resolving(kFakeStream),
            ),
            ...buildPlaylistOverrides(database: database),
            // Bouton de téléchargement du lecteur enrichi (tâche 9) :
            // dépôt faux, aucun réseau.
            downloadsRepositoryProvider.overrideWithValue(
              FakeDownloadRepository(),
            ),
          ],
          child: app(const PlayerScreen()),
        ),
      );
      final container = ProviderScope.containerOf(
        t.element(find.byType(PlayerScreen)),
      );
      await container
          .read(playerControllerProvider.notifier)
          .playSong(complete);
      engine.emitProcessingState(PlaybackProcessingState.ready);
      engine.emitPlaying(true);
      await t.pump();

      expect(
        t.widget<SongCover>(find.byKey(const Key('player-cover'))).url,
        complete.coverUrl,
      );
      // Sémantique « Pochette de X » (spec §10).
      expect(find.text('Pochette de Skyfall'), findsNothing);
      final semantics = t.getSemantics(find.byKey(const Key('player-cover')));
      expect(
        semantics.label,
        'Pochette de Skyfall',
        reason: 'la pochette du lecteur porte le libellé nommé',
      );
      expect(t.takeException(), isNull);
    });

    uiTest(
      'métadonnées : album et année affichés sous le titre (jamais inventés '
      'si absents)',
      (t) async {
        const complete = Song(
          id: 'WQhKX4KX',
          title: 'Skyfall',
          artists: ['Adele'],
          artistIds: ['a1'],
          albumName: 'Skyfall',
          year: '2012',
        );
        final engine = FakePlaybackEngine();
        final database = AppDatabase(memoryConnection());
        addTearDown(database.close);
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              playbackEngineProvider.overrideWithValue(engine),
              streamResolverProvider.overrideWithValue(
                FakeStreamResolver.resolving(kFakeStream),
              ),
              ...buildPlaylistOverrides(database: database),
              // Bouton de téléchargement du lecteur enrichi (tâche 9) :
              // dépôt faux, aucun réseau.
              downloadsRepositoryProvider.overrideWithValue(
                FakeDownloadRepository(),
              ),
            ],
            child: app(const PlayerScreen()),
          ),
        );
        final container = ProviderScope.containerOf(
          t.element(find.byType(PlayerScreen)),
        );
        await container
            .read(playerControllerProvider.notifier)
            .playSong(complete);
        engine.emitProcessingState(PlaybackProcessingState.ready);
        engine.emitPlaying(true);
        await t.pump();

        // Album + année vus seulement si la source les fournit (l'année vient
        // de la donnée : jamais un « [--] » placeholder). Le titre et l'album
        // portent le même nom : deux Text « Skyfall ».
        expect(find.text('Skyfall'), findsNWidgets(2), reason: 'titre + album');
        expect(find.text('2012'), findsOneWidget, reason: 'année');
        // artistes cliquables : le lien de kit rend le nom et la cible.
        expect(find.byKey(const Key('artist-link-Adele')), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    uiTest('aucun album ni année : la ligne de métadonnées reste honnête', (
      t,
    ) async {
      final f = _fakes();
      await t.pumpWidget(_harness(f.engine, f.resolver));
      await _startPlaying(t);
      // `_song` n'a ni album ni année : aucun segment construit (les
      // seuls artistes restent rendus par les liens du kit).
      expect(find.text('--'), findsNothing);
      expect(find.text('Inconnu'), findsNothing);
      expect(t.takeException(), isNull);
    });

    uiTest('bouton téléchargement : présent pour le morceau courant, retrait '
        'après succès (showRemove)', (t) async {
      final f = _fakes();
      final repository = FakeDownloadRepository();
      await t.pumpWidget(
        _harnessWithDownloads(f.engine, f.resolver, repository),
      );
      await _startPlaying(t);

      expect(
        find.byKey(const Key('download-button')),
        findsOneWidget,
        reason: 'le morceau courant est téléchargeable depuis le lecteur',
      );

      // Télécharger : le dépôt reçoit le morceau, l état passe à downloaded
      // et la sanction de retrait (showRemove) s affiche.
      await _ensureVisibleAndTap(t, find.byKey(const Key('download-button')));
      await _settle(t);
      expect(repository.downloads.map((s) => s.id), ['WQhKX4KX']);
      expect(find.byKey(const Key('downloaded-badge')), findsOneWidget);
      expect(
        find.byKey(const Key('download-remove')),
        findsOneWidget,
        reason: 'showRemove : retirer depuis le lecteur',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('bouton téléchargement : échec typé — réessayer proposé', (t) async {
      final f = _fakes();
      final repository = FakeDownloadRepository()
        ..onDownload = (_) => const Err<DownloadedTrack, Failure>(
          DownloadFailure(DownloadFailureReason.unknown),
        );
      await t.pumpWidget(
        _harnessWithDownloads(f.engine, f.resolver, repository),
      );
      await _startPlaying(t);

      await _ensureVisibleAndTap(t, find.byKey(const Key('download-button')));
      await _settle(t);
      expect(
        find.byKey(const Key('download-error-message')),
        findsOneWidget,
        reason: 'un échec ne se dit jamais par la couleur seule',
      );
      expect(t.takeException(), isNull);
    });

    uiTest('cible ≥ 44 px : bouton de téléchargement du lecteur', (t) async {
      final f = _fakes();
      final repository = FakeDownloadRepository();
      await t.pumpWidget(
        _harnessWithDownloads(f.engine, f.resolver, repository),
      );
      await _startPlaying(t);

      expect(
        t.getSize(find.byKey(const Key('download-button'))).height,
        greaterThanOrEqualTo(44),
        reason: 'téléchargement au lecteur : cible ≥ 44 px',
      );
      expect(t.takeException(), isNull);
    });
  });

  // ===========================================================================
  // Animations des boutons (retour 2026-11-18) : les boutons du lecteur
  // portent la compression au press AnyMusic (`.96`, rapport §6.1
  // `active:scale-0.96`) comme le rail et les contrôles de fenêtre — au
  // repos l'échelle vaut 1, pendant l'appui la cible descend à 0.96, et
  // `disableAnimations` ramène la durée à zéro.
  // ===========================================================================

  uiTest('boutons du lecteur : compression au press style AnyMusic', (t) async {
    final f = _fakes();
    await t.pumpWidget(_harness(f.engine, f.resolver));
    await _startPlaying(t);

    for (final key in const [
      'player-previous',
      'player-next',
      'player-repeat',
      'player-shuffle',
      'player-play-toggle',
      'player-like-toggle',
    ]) {
      final button = find.byKey(Key(key));
      expect(button, findsOneWidget, reason: key);
      final scale = _pressScaleOf(t, button, key);
      expect(scale.scale, 1, reason: '$key : échelle au repos');
      expect(
        scale.duration,
        greaterThan(Duration.zero),
        reason: '$key : animation de press montée',
      );
    }

    // Appui maintenu : la cible de l'animation passe à 0.96.
    final previous = find.byKey(const Key('player-previous'));
    // Typographie Outfit (refonte noir et or) : à 800×600 le transport passe
    // sous le pli — on le fait défiler à l'écran avant l'appui.
    await t.ensureVisible(previous);
    await _settle(t);
    final gesture = await t.startGesture(t.getCenter(previous));
    await t.pump();
    final pressed = t.widget<AnimatedScale>(
      find.descendant(of: previous, matching: find.byType(AnimatedScale)),
    );
    expect(
      pressed.scale,
      closeTo(0.96, 0.001),
      reason: 'compression pendant l’appui',
    );

    await gesture.up();
    await _settle(t);
    expect(t.takeException(), isNull);
  });

  uiTest('reduced motion : compression des boutons sans animation', (t) async {
    final f = _fakes();
    final database = AppDatabase(memoryConnection());
    addTearDown(database.close);
    // `MediaQuery.disableAnimations` appliqué à l'arbre du lecteur (même
    // montage que le test « reduced motion » du chargement).
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          playbackEngineProvider.overrideWithValue(f.engine),
          streamResolverProvider.overrideWithValue(f.resolver),
          ...buildPlaylistOverrides(database: database),
          downloadsRepositoryProvider.overrideWithValue(
            FakeDownloadRepository(),
          ),
        ],
        child: app(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: PlayerScreen(),
          ),
        ),
      ),
    );
    await _startPlaying(t);

    final scale = t.widget<AnimatedScale>(
      find.descendant(
        of: find.byKey(const Key('player-previous')),
        matching: find.byType(AnimatedScale),
      ),
    );
    expect(
      scale.duration,
      Duration.zero,
      reason: 'disableAnimations → durée nulle, aucun mouvement',
    );
    expect(t.takeException(), isNull);
  });
}
