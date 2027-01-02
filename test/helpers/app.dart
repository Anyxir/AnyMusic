import 'dart:async';
import 'dart:io';

import 'package:anymusic/app/composition.dart';
import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/core/backdrop/cover_palette.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/glass_theme.dart';
import 'package:anymusic/data/local/app_database.dart';
import 'package:anymusic/data/local/connection.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/import/import_wiring.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// `Override` n'est pas exporté par `flutter_riverpod.dart` (API interne) :
// il passe par `misc.dart`.
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/player/fake_playback_engine.dart';

/// Extracteur de palette neutre pour les tests : renvoie toujours null
/// (pas de réseau, pas de décodage). Le fond reste neutre (AnymusicBackground).
class _NeutralPaletteExtractor implements CoverPaletteExtractor {
  @override
  Future<Color?> extract(String imageUrl) async => null;
}

/// Faux dépôt d'artistes aimés pour les tests — stocke en mémoire,
/// émet un flux broadcast (même contrat que l'implémentation réelle).
/// L'émission initiale se fait via `onListen` pour garantir que le premier
/// auditeur reçoit l'état courant.
class FakeLikedArtistsRepository implements LikedArtistsRepository {
  FakeLikedArtistsRepository() {
    _controller = StreamController<List<LikedArtist>>.broadcast(
      onListen: () => _controller.add(_list),
    );
  }

  final List<LikedArtist> _list = [];
  late final StreamController<List<LikedArtist>> _controller;

  @override
  Future<Result<List<LikedArtist>, Failure>> list() async => Ok(_list);

  @override
  Stream<List<LikedArtist>> watch() => _controller.stream;

  @override
  Future<Result<LikedArtist, Failure>> add(LikedArtist artist) async {
    final idx = _list.indexWhere((a) => a.id == artist.id);
    if (idx >= 0) {
      _list[idx] = artist;
    } else {
      _list.add(artist);
    }
    _controller.add(List.from(_list));
    return Ok(artist);
  }

  @override
  Future<Result<void, Failure>> remove(String id) async {
    _list.removeWhere((a) => a.id == id);
    _controller.add(List.from(_list));
    return const Ok(null);
  }
}

/// Composition du lecteur **et des features hors-ligne** pour les tests de
/// bout en bout, à l'image de `main()` : le moteur y est toujours un faux
/// (jamais `media_kit`), et les overrides hors-ligne viennent des **mêmes
/// builders que la production** (`buildDownloadOverrides` /
/// `buildPlaylistOverrides`) — vraies implémentations ouvertes sur une base
/// mémoire et un dossier temporaire (même chemin de code qu'en production,
/// sans fichier durable ni réseau : le client `MockClient` répond 500 et
/// n'est jamais réellement appelé dans la pratique). Seule différence de
/// montage : le résolveur réseau délégué est [FakeStreamResolver] — le
/// résolveur local-d'abord le décore donc aussi ici, et un morceau non
/// téléchargé (tous, ici) lui est délégué : la lecture de test reçoit toujours
/// [kFakeStream]. Sans ces surcharges, les placeholders « non configuré »
/// lèveraient dès le montage des écrans `/downloads` et `/playlists`.
Widget _withPlayerComposition(
  Widget child, {
  List<Override> extraOverrides = const [],
}) {
  // Base mémoire réelle (règle projet : jamais un DAO mocké) + dossier
  // temporaire supprimé à la fin du test — aucun état laissé sur disque.
  // La fermeture de la base en `addTearDown` suit le pattern T5 : elle doit
  // précéder la construction de la base du test suivant (avertissement drift
  // « multiple databases ») et intervient après le démontage garanti par
  // `shellTest`, donc sans timer d'attente résiduel.
  final storage = Directory.systemTemp.createTempSync('anymusic-harness');
  addTearDown(() => storage.deleteSync(recursive: true));
  final database = AppDatabase(memoryConnection());
  addTearDown(database.close);
  final client = MockClient((_) async => http.Response('', 500));
  final apiClient = ListenFreeApiClient(client: client);
  final downloads = buildDownloadWiring(
    apiClient: apiClient,
    networkResolver: FakeStreamResolver.resolving(kFakeStream),
    storageDirectory: storage,
  );
  final playlists = buildPlaylistWiring(database: database);
  final importOverrides = buildImportTestOverrides(mockClient: client);
  // Préférences vides : la sync est désactivée et non appairée dans les
  // tests, donc aucun socket n'est ouvert ; les valeurs ne fuient pas entre
  // tests (chaque harnais les réinitialise).
  SharedPreferences.setMockInitialValues({});
  return _glassHarness(
    ProviderScope(
      overrides: [
        playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
        coverPaletteExtractorProvider.overrideWithValue(
          _NeutralPaletteExtractor(),
        ),
        likedArtistsRepositoryProvider.overrideWithValue(
          FakeLikedArtistsRepository(),
        ),
        ...downloads.overrides,
        ...playlists.overrides,
        ...buildSyncOverrides(playlistRepo: playlists.playlists),
        ...importOverrides,
        ...extraOverrides,
      ],
      child: child,
    ),
  );
}

/// Enveloppe Liquid Glass des harnais de test — le même `wrap` que la
/// production ([LiquidGlassWidgets.wrap] au-dessus de `ProviderScope`, avec
/// `brightnessResolver: Theme.maybeBrightnessOf`), mais la qualité du verre
/// est **forcée à [GlassQuality.minimal]** : le thème de verre est construit
/// avec `buildAnymusicGlassTheme(quality: GlassQuality.minimal)` et
/// `minimal` n'exécute **aucun shader** (BackdropFilter seul, extension
/// `usesAnyShader = false`). En test, aucun `FragmentShader` n'est donc
/// compilé ni exécuté — là où la production démarre en standard.
Widget _glassHarness(Widget child) {
  return LiquidGlassWidgets.wrap(
    child: child,
    theme: buildAnymusicGlassTheme(quality: GlassQuality.minimal),
    brightnessResolver: Theme.maybeBrightnessOf,
  );
}

/// Deux harnais de test, selon l'usage :
///
/// - `app(enfant)` — MaterialApp thématisé AnyMusic avec un seul composant
///   dedans : le thème entre ici une seule fois, donc tout composant qui lit
///   `AnymusicTokens.of(context)` est testé contre les vrais jetons, jamais
///   contre un repli fabriqué pour le test. `[TextDirection.ltr]` est posé
///   explicitement : le rendu ne dépend jamais de la locale de la machine qui
///   exécute les tests. Ce composant est **déjà enveloppé** par le verre
///   minimal (voir [_glassHarness]) : un composant Glass n'a donc pas besoin
///   d'être enveloppé à la main dans le test (voir [pumpGlass] pour un
///   montage à la main).
/// - `app()` sans argument — l'application complète routée (shell GoRouter),
///   telle que lancée par `main()` (composition du lecteur et des dépôts
///   hors-ligne comprises), pour tester la navigation de bout en bout.
Widget app([Widget? child]) {
  if (child != null) {
    return _glassHarness(
      MaterialApp(
        theme: buildAnymusicTheme(AnymusicAppearance.standard),
        home: Directionality(textDirection: TextDirection.ltr, child: child),
      ),
    );
  }
  return _withPlayerComposition(const AnymusicApp());
}

/// Composant simple dans la composition PLAYER complète (mêmes surcharges
/// hors-ligne qu'[appAt] : moteur factice, dépôts mémoire) — pour tester un
/// widget qui lit les providers réels (`ProviderScope.containerOf`) sans
/// monter l'application routée.
Widget appWithPlayer(Widget child) => _withPlayerComposition(
  MaterialApp(
    theme: buildAnymusicTheme(AnymusicAppearance.standard),
    home: Directionality(textDirection: TextDirection.ltr, child: child),
  ),
);

/// Monte [widget] dans le harnais de composants en verre :
/// `MaterialApp` thémé AnyMusic (le VRAI thème Material — la luminosité du
/// verre est ainsi résolue `dark` par `Theme.maybeBrightnessOf`, la cascade
/// du package plafonne le `GlassTheme`), le tout enveloppé dans
/// `LiquidGlassWidgets.wrap` avec le thème de verre en `GlassQuality.minimal`
/// (zéro shader — même harnais que [_glassHarness]).
///
/// Usage : `pumpGlass(tester, GlassScaffold(body: Text('x')))` — un
/// `GlassScaffold` se pose directement comme contenu du `home`, sans
/// `Scaffold` supplémentaire.
Future<void> pumpGlass(WidgetTester tester, Widget widget) {
  return tester.pumpWidget(
    _glassHarness(
      MaterialApp(
        theme: buildAnymusicTheme(AnymusicAppearance.standard),
        home: widget,
      ),
    ),
  );
}

/// [testWidgets] avec nettoyage garanti pour tout harnais qui ouvre la base
/// drift via les providers de production (`app()` / `appAt()`).
///
/// À la fermeture de l'arbre, l'annulation d'un abonnement à un flux drift
/// planifie un **timer zéro** en interne (cache de key-stream conservé « un
/// tour d'événement de plus », voir `StreamQueryStore.markAsClosed`) ; l'
/// invariant `!timersPending` du harnais le détecterait après le corps, où
/// `database.close()` (en `addTearDown`) n'a plus de zone pour le consommer.
/// Ce wrapper démonte l'arbre (`SizedBox.shrink()`) et consomme les timers
/// drift **dans** le test ; une assertion du corps est re-lancée après
/// nettoyage — rien n'est masqué ni absorbé.
void shellTest(String description, Future<void> Function(WidgetTester t) body) {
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

/// Application complète routée, démarrant sur [initialLocation] — pour tester
/// un deep link (ex. `appAt('/library')`) sans passer par la barre de nav.
/// La clé porte le chemin : chaque `pumpWidget` construit une vraie instance
/// fraîche (l'App garde son routeur propre à sa vie propre).
Widget appAt(String initialLocation) => _withPlayerComposition(
  AnymusicApp(
    key: ValueKey<String>(initialLocation),
    initialLocation: initialLocation,
  ),
);

/// Application complète routée **avec surcharges supplémentaires**
/// (ex. mode bureau AnyMusic, fausse couture de fenêtre).
///
/// Mêmes surcharges hors-ligne que [appAt] — seul le lot fourni en plus
/// change : la composition de production reste identique.
Widget appAtWithOverrides(String initialLocation, List<Override> overrides) =>
    _withPlayerComposition(
      AnymusicApp(
        key: ValueKey<String>('$initialLocation-$overrides'),
        initialLocation: initialLocation,
      ),
      extraOverrides: overrides,
    );

/// Fausse couture de fenêtre : journalise les appels, ne touche jamais la
/// fenêtre native (aucun plugin invoqué).
class FakeWindowOps implements WindowOps {
  int fullscreenCalls = 0;
  bool _isFullscreen = false;
  final StreamController<bool> _fullscreen = StreamController<bool>.broadcast();

  @override
  bool get fullscreen => _isFullscreen;

  @override
  Stream<bool> get fullscreenChanged => _fullscreen.stream;

  @override
  Future<void> setFullscreen(bool value) async {
    fullscreenCalls++;
    _isFullscreen = value;
    _fullscreen.add(value);
  }

  int minimizeCalls = 0;
  int maximizeCalls = 0;
  int closeCalls = 0;
  int dragCalls = 0;

  final StreamController<bool> _maximized = StreamController<bool>.broadcast();
  bool _isMaximized = false;

  @override
  bool get maximized => _isMaximized;

  @override
  Stream<bool> get maximizedChanged => _maximized.stream;

  @override
  Future<void> minimize() async => minimizeCalls++;

  @override
  Future<void> toggleMaximize() async {
    maximizeCalls++;
    _isMaximized = !_isMaximized;
    _maximized.add(_isMaximized);
  }

  @override
  Future<void> close() async => closeCalls++;

  @override
  Future<void> startDragging() async => dragCalls++;
}

/// Surcharges du mode bureau AnyMusic : coquille frameless + fausse couture
/// de fenêtre (le provider de fenêtre jette sans surcharge).
List<Override> amDesktopOverrides() => [
  amDesktopModeProvider.overrideWithValue(true),
  windowOpsProvider.overrideWithValue(FakeWindowOps()),
];

class _NoDownloads extends DownloadsNotifier {
  @override
  DownloadsState build() => const DownloadsState();
}

/// Lecteur et téléchargements vides, pour un écran monté seul.
List<Override> idlePlayerOverrides() => [
  playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
  streamResolverProvider.overrideWithValue(
    FakeStreamResolver.resolving(kFakeStream),
  ),
  downloadsControllerProvider.overrideWith(_NoDownloads.new),
];
