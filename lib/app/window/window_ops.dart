/// Couture fenêtre (retour 2026-10-25, P6) : la barre de titre ne parle
/// qu'à [WindowOps], jamais à `window_manager` directement.
///
/// Le provider par défaut **jette** : toute lecture hors Windows (ou sans
/// surcharge de test) échoue au montage, haute et explicite — la barre
/// n'est posée que par le chemin Windows de `main()`, et les tests
/// injectent leur faux par la même couture.
library;

import 'dart:async';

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

  /// Entre en plein écran (barre des tâches couverte) ou en sort.
  Future<void> setFullscreen(bool value);

  /// Ferme la fenêtre (et l'application avec).
  Future<void> close();

  /// Passe la fenêtre en mode glisser : le déplacement suit le pointeur
  /// jusqu'au prochain relâchement.
  Future<void> startDragging();

  /// État agrandi actuel, lu de façon synchrone par la barre.
  bool get maximized;

  /// État agrandi diffusé (agrandi puis restauré, venu du système).
  Stream<bool> get maximizedChanged;

  /// État plein écran, lu de façon synchrone, et ses changements.
  bool get fullscreen;
  Stream<bool> get fullscreenChanged;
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

  static const _channel = MethodChannel('anymusic/window');
  final StreamController<bool> _fullscreenChanged =
      StreamController<bool>.broadcast();
  bool _fullscreen = false;

  @override
  bool get fullscreen => _fullscreen;

  @override
  Stream<bool> get fullscreenChanged => _fullscreenChanged.stream;

  /// Géré par notre fenêtre native, pas par le plugin : celui-ci suppose une
  /// barre de titre et laisserait la marge de redimensionnement visible.
  @override
  Future<void> setFullscreen(bool value) async {
    if (value == _fullscreen) return;
    await _channel.invokeMethod<void>('setFullscreen', value);
    _fullscreen = value;
    _fullscreenChanged.add(value);
  }

  @override
  bool get maximized => _maximized;

  @override
  Stream<bool> get maximizedChanged => _maximizedChanged.stream;

  @override
  Future<void> close() => windowManager.close();

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  Future<void> startDragging() => windowManager.startDragging();

  /// Bascule 100 % native (retour 2026-10-26) : `maximize()` / `unmaximize()`
  /// du plugin postent `WM_SYSCOMMAND` (`SC_MAXIMIZE` / `SC_RESTORE`) —
  /// Windows gère les animations, la zone de travail (barre des tâches
  /// visible), l'état snap et les limites de restauration.
  ///
  /// Jamais d'animation Dart par `setBounds` (ancien bug 2026-10-26) :
  /// elle écrasait les limites de restauration de Windows et remplaçait
  /// les animations natives. La suspicion historique « maximize() réinitialise
  /// WS_CAPTION + WS_THICKFRAME » est infirmée par la source du plugin —
  /// seuls `SetResizable` et le plein écran mutent les styles.
  @override
  Future<void> toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    } else {
      await windowManager.maximize();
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
