import 'package:anymusic/app/router.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Point d'entrée : scope de providers + routeur unique + thème Liquid Glass.
void main() {
  runApp(const ProviderScope(child: AnymusicApp()));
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
