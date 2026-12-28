/// Page ouverte et fenêtre, enregistrées chaque minute et rendues au
/// démarrage suivant.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String kLastPagePrefKey = 'am_last_page';
const String kLastWindowPrefKey = 'am_last_window';

const _window = MethodChannel('anymusic/window');

/// Chemin de la page affichée. Après un `push`, l'URI du routeur reste celle
/// de la page de base : la page poussée se lit sur la dernière correspondance.
String visibleLocation(GoRouter router) {
  final config = router.routerDelegate.currentConfiguration;
  final last = config.lastOrNull;
  final uri = last is ImperativeRouteMatch ? last.matches.uri : config.uri;
  return uri.toString();
}

/// Enregistre la page de base et la page affichée : rouvrir les deux garde
/// le bouton retour utile.
Future<void> saveLastPage(SharedPreferences prefs, GoRouter router) async {
  final config = router.routerDelegate.currentConfiguration;
  if (config.isEmpty || config.isError) return;
  final pages = [config.uri.toString(), visibleLocation(router)];
  if (listEquals(pages, prefs.getStringList(kLastPagePrefKey))) return;
  await prefs.setStringList(kLastPagePrefKey, pages);
}

/// Dernière page enregistrée : base, puis page posée par-dessus (ou `null`).
(String, String?)? loadLastPage(SharedPreferences prefs) =>
    switch (prefs.getStringList(kLastPagePrefKey)) {
      [final base, final top] => (base, top == base ? null : top),
      _ => null,
    };

/// Enregistre position, taille et état agrandi (Windows).
Future<void> saveLastWindow(SharedPreferences prefs) async {
  final placement = await _window.invokeMethod<Object>('getPlacement');
  final json = jsonEncode(placement);
  if (placement == null || json == prefs.getString(kLastWindowPrefKey)) return;
  await prefs.setString(kLastWindowPrefKey, json);
}

/// Rend la fenêtre enregistrée, avant qu'elle soit montrée. Un échec laisse
/// la taille par défaut : il ne doit jamais empêcher l'app de démarrer.
Future<void> restoreLastWindow(SharedPreferences prefs) async {
  final json = prefs.getString(kLastWindowPrefKey);
  if (json == null) return;
  try {
    await _window.invokeMethod<void>('setPlacement', jsonDecode(json));
  } on Object catch (error) {
    debugPrint('[anymusic][fenêtre] position non rendue : $error');
  }
}
