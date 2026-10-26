/// Couture fenêtre (retour 2026-10-25, P6) : la barre de titre ne parle
/// qu'à [WindowOps], jamais à `window_manager` directement.
///
/// Le provider par défaut **jette** : toute lecture hors Windows (ou sans
/// surcharge de test) échoue au montage, haute et explicite — la barre
/// n'est posée que par le chemin Windows de `main()`, et les tests
/// injectent leur faux par la même couture.
library;

import 'dart:async';

import 'package:flutter/animation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

/// Opérations de fenêtre exposées à l'interface Windows.
///
/// `maximized` est **synchrone** (l'icône agrandir/restaurer se décide à
/// chaque build) : l'état est tenu à jour par les événements
/// [WindowListener] (`onWindowMaximize` / `onWindowUnmaximize`) et
/// diffusé sur [maximizedChanged] pour reconstruire la barre.
abstract interface class WindowOps {
  /// Réduit la fenêtre dans la barre des tâches.
  Future<void> minimize();

  /// Bascule agrandir ↔ restaurer.
  Future<void> toggleMaximize();

  /// Ferme la fenêtre (et l'application avec).
  Future<void> close();

  /// Passe la fenêtre en mode glisser : le déplacement suit le pointeur
  /// jusqu'au prochain relâchement.
  Future<void> startDragging();

  /// État agrandi actuel, lu de façon synchrone par la barre.
  bool get maximized;

  /// État agrandi diffusé (agrandi puis restauré, venu du système).
  Stream<bool> get maximizedChanged;
}

/// Implémentation réelle déléguée à `window_manager`, montée **uniquement**
/// par le chemin Windows de `main()` (gate `Platform.isWindows`).
///
/// Hérite de [WindowListener] : les événements de fenêtre du plugin
/// écrivent le cache local `maximized` et republient sur le flux — le
/// premier build lit un état faux-négatif possible (la fenêtre de
/// production démarre non agrandie, `center: true`), les bascules du
/// système suivantes sont exactes.
final class WindowManagerOps with WindowListener implements WindowOps {
  WindowManagerOps() {
    windowManager.addListener(this);
  }

  final StreamController<bool> _maximizedChanged =
      StreamController<bool>.broadcast();

  bool _maximized = false;

  @override
  bool get maximized => _maximized;

  @override
  Stream<bool> get maximizedChanged => _maximizedChanged.stream;

  /// Verrou anti-reentrée : une animation en cours bloque les appels
  /// suivants (évite les animations superposées).
  bool _animating = false;

  /// Anime les dimensions de la fenêtre de [from] vers [to] sur
  /// [windowAnimationDuration], en appelant `setBounds` à chaque frame.
  Future<void> _animateBounds(Rect from, Rect to) async {
    const frameDuration = Duration(milliseconds: 16);
    final totalFrames =
        windowAnimationDuration.inMilliseconds ~/ frameDuration.inMilliseconds;
    final frames = windowAnimationFrames(from, to, totalFrames);
    for (var i = 0; i < frames.length; i++) {
      await windowManager.setBounds(frames[i]);
      if (i < frames.length - 1) {
        await Future<void>.delayed(frameDuration);
      }
    }
  }

  @override
  Future<void> close() => windowManager.close();

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  Future<void> startDragging() => windowManager.startDragging();

  @override
  Future<void> toggleMaximize() async {
    if (_animating) return;
    _animating = true;
    try {
      final current = await windowManager.getBounds();
      if (_maximized) {
        await windowManager.unmaximize();
      } else {
        await windowManager.maximize();
      }
      final target = await windowManager.getBounds();
      // Snap-back immédiat puis animation : la fenêtre est déjà dans le
      // bon état natif, seule la géométrie suit en douceur.
      await windowManager.setBounds(current);
      await _animateBounds(current, target);
    } finally {
      _animating = false;
    }
  }

  @override
  void onWindowMaximize() {
    _maximized = true;
    _maximizedChanged.add(true);
  }

  @override
  void onWindowUnmaximize() {
    _maximized = false;
    _maximizedChanged.add(false);
  }
}

/// Barre de titre lisible uniquement sous surcharge (Windows réel ou faux
/// de test) : oublier la couture casse au montage, jamais en silence.
final windowOpsProvider = Provider<WindowOps>(
  (ref) => throw UnimplementedError(
    'windowOpsProvider : surcharge requise (WindowManagerOps en '
    'production Windows, faux en test)',
  ),
);

/// État d'animation de fenêtre : la barre le passe à `true` quand Fermer
/// ou Réduire est enfoncé, l'écorce Windows le regarde pour animer le
/// fondu avant l'opération réelle (retour 2026-10-26).
///
/// La réduction ne redimensionne **jamais** la fenêtre : `setBounds`
/// écraserait les limites de restauration de Windows (la fenêtre se
/// restaurerait en petit). Le fondu Flutter est le seul mécanisme.
final windowAnimatingProvider = NotifierProvider<WindowAnimatingNotifier, bool>(
  WindowAnimatingNotifier.new,
);

/// Notifier d'animation — `true` une fois la séquence lancée.
class WindowAnimatingNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  /// Lance la séquence de fondu.
  void startAnimating() => state = true;

  /// Termine la séquence (après réduction — la fenêtre restaurée doit
  /// être visible à nouveau).
  void stopAnimating() => state = false;
}

/// Durée des animations de fenêtre (agrandir, restaurer, réduire) —
/// alignée sur `durationBase` du design system.
const windowAnimationDuration = Duration(milliseconds: 250);

/// Génère les rectangles d'une animation de dimension : [frames]
/// interpolations entre [from] et [to] avec une courbe ease-out cubic.
///
/// La dernière frame est exactement [to] ; la première est déjà en
/// mouvement (pas de pause au départ). Séparé de l'appel plateforme pour
/// être testé sans fenêtre réelle.
List<Rect> windowAnimationFrames(Rect from, Rect to, int frames) {
  return List.generate(frames, (i) {
    final t = (i + 1) / frames;
    final eased = Curves.easeOutCubic.transform(t);
    return Rect.lerp(from, to, eased)!;
  });
}
