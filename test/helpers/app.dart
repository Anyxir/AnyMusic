import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:flutter/material.dart';

/// MaterialApp thématisé AnyMusic pour tester un composant partagé isolément.
///
/// Le thème entre ici une seule fois : tout composant qui lit
/// `AnymusicTokens.of(context)` est donc testé contre les vrais jetons, jamais
/// contre un repli fabriqué pour le test.
///
/// [TextDirection.ltr] est posé explicitement : le rendu ne dépend jamais de
/// la locale de la machine qui exécute les tests.
Widget app(Widget child) => MaterialApp(
  theme: buildAnymusicTheme(AnymusicAppearance.standard),
  home: Directionality(textDirection: TextDirection.ltr, child: child),
);
