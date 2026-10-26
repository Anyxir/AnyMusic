/// Couture fenêtre (retour 2026-10-25, P6) : la barre de titre ne parle
/// qu'à [WindowOps], jamais à `window_manager` directement.
///
/// Le provider par défaut **jette** : toute lecture hors Windows (ou sans
/// surcharge de test) échoue au montage, haute et explicite — la barre
/// n'est posée que par le chemin Windows de `main()`, et les tests
/// injectent leur faux par la même couture.
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter/animation.dart';
import 'package:flutter/services.dart';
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

  /// Bornes de restauration mémorisées avant agrandissement (vides =
  /// jamais mémorisé).
  Rect _restoreBounds = Rect.zero;

  /// Écran principal en pixels logiques (taille physique ÷ DPR).
  ///
  /// Utilise la **zone de travail** (écran moins barre des tâches) via le
  /// canal `anymusic/window` — sans elle, agrandir masquait la barre des
  /// tâches (retour 2026-10-26). Repli sur l'écran complet si le canal
  /// est indisponible.
  Future<Rect> _screenBounds() async {
    final dpr = windowManager.getDevicePixelRatio();
    // Zone de travail (canal natif) — écran moins barre des tâches.
    try {
      const channel = MethodChannel('anymusic/window');
      final result = await channel.invokeMapMethod<String, num>('getWorkArea');
      if (result != null) {
        final left = (result['left'] ?? 0).toDouble();
        final top = (result['top'] ?? 0).toDouble();
        final right = (result['right'] ?? 0).toDouble();
        final bottom = (result['bottom'] ?? 0).toDouble();
        return Rect.fromLTRB(left / dpr, top / dpr, right / dpr, bottom / dpr);
      }
    } catch (_) {
      // Canal indisponible → repli écran complet ci-dessous.
    }
    final size = PlatformDispatcher.instance.displays.first.size;
    return Rect.fromLTWH(0, 0, size.width / dpr, size.height / dpr);
  }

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
      final screen = await _screenBounds();
      final result = toggleMaximizeBounds(
        current: current,
        maximized: _maximized,
        screenBounds: screen,
        restoreBounds: _restoreBounds,
      );
      _restoreBounds = result.restoreBounds;
      _maximized = result.newMaximized;
      _maximizedChanged.add(result.newMaximized);
      // Jamais de maximize()/unmaximize() : ils réinitialisent
      // WS_CAPTION + WS_THICKFRAME et le cadre natif réapparaît
      // pendant l'animation (bug 2026-10-26). Seul setBounds anime.
      await _animateBounds(current, result.target);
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

/// Résultat de [toggleMaximizeBounds] : cible, nouvelles bornes de
/// restauration, et nouvel état agrandi.
typedef ToggleMaximizeResult = ({
  Rect target,
  Rect restoreBounds,
  bool newMaximized,
});

/// Décision de bascule agrandir ↔ restaurer — fonction pure, sans appel
/// natif. Bug 2026-10-26 : `maximize()`/`unmaximize()` réinitialisent
/// `WS_CAPTION` + `WS_THICKFRAME`, le cadre natif réapparaît pendant
/// l'animation. Le fix supprime ces appels : on animer `setBounds` vers
/// les bornes écran (agrandir) ou les bornes mémorisées (restaurer).
///
/// [restoreBounds] = `Rect.zero` si jamais mémorisé → repli centré
/// (écran/4).
ToggleMaximizeResult toggleMaximizeBounds({
  required Rect current,
  required bool maximized,
  required Rect screenBounds,
  required Rect restoreBounds,
}) {
  if (maximized) {
    // Restaurer : cible = position mémorisée avant l'agrandissement.
    final target = restoreBounds == Rect.zero
        ? Rect.fromCenter(
            center: screenBounds.center,
            width: screenBounds.width / 4,
            height: screenBounds.height / 4,
          )
        : restoreBounds;
    return (target: target, restoreBounds: restoreBounds, newMaximized: false);
  }
  // Agrandir : mémoriser la position actuelle puis viser l'écran entier.
  return (target: screenBounds, restoreBounds: current, newMaximized: true);
}
