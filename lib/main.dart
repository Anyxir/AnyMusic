import 'package:anymusic/app/router.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/data/audio/media_kit_playback_engine.dart';
import 'package:anymusic/data/remote/listenfree_api_client.dart';
import 'package:anymusic/data/repositories/music_catalog_repository_impl.dart';
import 'package:anymusic/data/repositories/stream_resolver_impl.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/search/search_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;

/// Point d'entrée : composition des dépendances + scope de providers +
/// routeur unique + thème Liquid Glass.
///
/// La composition est délibérément ici (racine) : le vrai catalogue
/// `ListenFreeMusicCatalogRepository` — sur un `http.Client` créé une seule
/// fois et fermé avec le scope — est injecté dans le provider surchargeable
/// de la feature Recherche. La feature ne dépend que des contrats du
/// domaine, et les tests surchargent ce même provider par un faux (jamais
/// de réseau réel en test).
///
/// Phase D, tâche 2 : le lecteur est composé de la même manière —
/// [MediaKitPlaybackEngine] (moteur `media_kit`) derrière
/// `playbackEngineProvider`, `ListenFreeStreamResolver` derrière
/// `streamResolverProvider`. `MediaKit.ensureInitialized()` (via
/// [ensureMediaKitInitialized], idempotent) charge les bibliothèques natives
/// **une seule fois, avant** toute création de `Player` : appelé ici au
/// montage, avant `runApp`. Les tests ne passent jamais par `main()` —
/// ils surchargent les deux providers et n'instancient jamais `media_kit`.
void main() {
  ensureMediaKitInitialized();
  final httpClient = http.Client();
  final apiClient = ListenFreeApiClient(client: httpClient);
  runApp(
    ProviderScope(
      overrides: [
        searchRepositoryProvider.overrideWith((ref) {
          ref.onDispose(httpClient.close);
          return ListenFreeMusicCatalogRepository(apiClient);
        }),
        streamResolverProvider.overrideWithValue(
          ListenFreeStreamResolver(apiClient),
        ),
        playbackEngineProvider.overrideWith((ref) {
          final engine = MediaKitPlaybackEngine();
          // Le contrôleur lecteur est le seul consommateur du moteur et le
          // libère à son propre dispose (voir player_controller.dart) ; le
          // repli ici couvre le cas — monté sans contrôleur — où le moteur
          // serait créé puis jamais lu.
          ref.onDispose(engine.dispose);
          return engine;
        }),
      ],
      child: const AnymusicApp(),
    ),
  );
}

/// Application AnyMusic — un seul routeur ([AnymusicRouter.create]) derrière
/// `MaterialApp.router`, thème sombre/doré posé une fois pour toutes.
class AnymusicApp extends StatefulWidget {
  const AnymusicApp({super.key, this.initialLocation});

  /// Chemin de départ du routeur ; `'/'` = accueil. Sert surtout aux tests
  /// (deep link direct).
  final String? initialLocation;

  @override
  State<AnymusicApp> createState() => _AnymusicAppState();
}

class _AnymusicAppState extends State<AnymusicApp> {
  // Une seule instance de routeur pour toute la vie du widget : la créer dans
  // `build()` réinitialiserait la position de navigation à chaque rebuild.
  late final GoRouter _router = AnymusicRouter.create(
    initialLocation: widget.initialLocation ?? '/',
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'AnyMusic',
      debugShowCheckedModeBanner: false,
      theme: buildAnymusicTheme(AnymusicAppearance.standard),
      routerConfig: _router,
    );
  }
}
