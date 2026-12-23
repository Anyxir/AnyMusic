/// Fenêtre bureau AnyMusic (rapport §3.1, checklist §10.3).
///
/// La fenêtre native est **sans barre de titre** (`TitleBarStyle.hidden`),
/// **transparente** (le fond de la carte flottante laisse voir le bureau
/// dans la marge OS), dimensionnée 1200×780 avec un minimum de 1100×705.
///
/// Les bords de redimensionnement natifs sont **conservés** : le rapport
/// Electron partait d'une fenêtre `frame:false` sans bordure, mais ici la
/// fenêtre reste redimensionnable à la souris — un garde-fou de confort
/// que la fenêtre native offre gratuitement. Le chrome visuel (barre de
/// titre, boutons) est entièrement dessiné par le header AnyMusic.
library;

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

/// Taille par défaut de la fenêtre bureau AnyMusic (1200×780).
const Size amWindowDefaultSize = Size(1200, 780);

/// Taille minimale de la fenêtre bureau AnyMusic (1100×705).
const Size amWindowMinimumSize = Size(1100, 705);

/// Options de fenêtre AnyMusic — appliquées **avant** le premier frame (la
/// fenêtre n'est jamais montrée avec l'ancienne taille ni avec la barre de
/// titre système).
///
/// Le fond est **opaque** : `window_manager` applique sur Windows un accent
/// DWM « transparent gradient » qui rend la fenêtre **blanche** et casse le
/// rendu Flutter (constaté sur le build release du 2026-11-15). La carte
/// flottante garde son rayon grâce au contraste fond fenêtre (#000) ↔ carte
/// (#0A0A0A), pas grâce à la transparence du système.
WindowOptions amWindowOptions() => const WindowOptions(
  size: amWindowDefaultSize,
  minimumSize: amWindowMinimumSize,
  center: true,
  titleBarStyle: TitleBarStyle.hidden,
  title: 'AnyMusic',
  backgroundColor: Color(0xFF000000),
);

/// Applique les options AnyMusic à la fenêtre native (Windows/macOS/Linux).
///
/// Idempotent : peut être rappelé sans effet de bord (dimensions et style
/// de barre sont réécrits à l'identique).
Future<void> applyAmWindow() async {
  await windowManager.setSize(amWindowDefaultSize);
  await windowManager.setMinimumSize(amWindowMinimumSize);
  await windowManager.setTitleBarStyle(TitleBarStyle.hidden);
  await windowManager.setBackgroundColor(const Color(0xFF000000));
}
