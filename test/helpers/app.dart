import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Deux harnais de test, selon l'usage :
///
/// - `app(enfant)` — MaterialApp thématisé AnyMusic avec un seul composant
///   dedans : le thème entre ici une seule fois, donc tout composant qui lit
///   `AnymusicTokens.of(context)` est testé contre les vrais jetons, jamais
///   contre un repli fabriqué pour le test. `[TextDirection.ltr]` est posé
///   explicitement : le rendu ne dépend jamais de la locale de la machine qui
///   exécute les tests.
/// - `app()` sans argument — l'application complète routée (shell GoRouter),
///   telle que lancée par `main()`, pour tester la navigation de bout en bout.
Widget app([Widget? child]) {
  if (child != null) {
    return MaterialApp(
      theme: buildAnymusicTheme(AnymusicAppearance.standard),
      home: Directionality(textDirection: TextDirection.ltr, child: child),
    );
  }
  return const ProviderScope(child: AnymusicApp());
}

/// Application complète routée, démarrant sur [initialLocation] — pour tester
/// un deep link (ex. `appAt('/library')`) sans passer par la barre de nav.
/// La clé porte le chemin : chaque `pumpWidget` construit une vraie instance
/// fraîche (l'App garde son routeur propre à sa vie propre).
Widget appAt(String initialLocation) => ProviderScope(
  child: AnymusicApp(
    key: ValueKey<String>(initialLocation),
    initialLocation: initialLocation,
  ),
);
