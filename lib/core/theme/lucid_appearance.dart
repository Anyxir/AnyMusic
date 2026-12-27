/// Réglages d'apparence « Lucid » : fond animé, panneaux et mise en page.
///
/// Repris du panneau de réglages du thème Spicetify Lucid (fond, filtres,
/// contours, écarts, panneau de droite). L'accent reste l'or d'AnyMusic : il
/// n'est pas réglable.
///
/// [LucidAppearance] est une valeur immuable persistée en JSON sous une clé
/// stable. L'arbre la lit par [LucidAppearanceScope] ; sans portée (montage
/// isolé, tests), les valeurs par défaut s'appliquent.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé de préférences stable.
const String kLucidAppearancePrefKey = 'appearance.lucid';

/// Style du fond de l'app.
enum LucidBackground {
  /// Pochette floutée en mouvement.
  animated,

  /// Même rendu, figé.
  still,

  /// Noir uni.
  solid,
}

/// Image dont le fond tire ses couleurs.
enum LucidImageSource {
  /// Pochette du morceau en cours.
  track,

  /// Pochette de la page ouverte (playlist, artiste).
  page,
}

@immutable
class LucidAppearance {
  const LucidAppearance({
    this.background = LucidBackground.animated,
    this.imageSource = LucidImageSource.track,
    this.pauseWhenInactive = false,
    this.speed = 1,
    this.blur = 32,
    this.brightness = 60,
    this.saturation = 160,
    this.contrast = 100,
    this.goldGlow = 100,
    this.panelOpacity = 50,
    this.borderWidth = 1,
    this.panelGap = 8,
    this.panelRadius = 12,
    this.nowPlayingPanel = true,
    this.pageBanner = true,
    this.canvas = true,
  });

  final LucidBackground background;
  final LucidImageSource imageSource;

  /// Fige le fond quand la fenêtre n'a pas le focus.
  final bool pauseWhenInactive;

  /// Vitesse du fond (1 = vitesse de Lucid).
  final double speed;

  /// Filtres de l'image (px, puis pourcentages).
  final double blur;
  final double brightness;
  final double saturation;
  final double contrast;

  /// Intensité des lueurs dorées (%).
  final double goldGlow;

  /// Opacité des panneaux (%).
  final double panelOpacity;

  /// Contour, écart et arrondi des panneaux (px).
  final double borderWidth;
  final double panelGap;
  final double panelRadius;

  /// Affiche le panneau « À l'écoute » à droite.
  final bool nowPlayingPanel;

  /// Affiche la pochette en grand derrière l'en-tête d'une page.
  final bool pageBanner;

  /// Remplace la pochette par la petite vidéo en boucle du morceau, quand
  /// il en a une.
  final bool canvas;

  /// Bornes des réglages numériques : `(min, max)`.
  static const speedRange = (0.25, 3.0);
  static const blurRange = (8.0, 100.0);
  static const brightnessRange = (10.0, 120.0);
  static const saturationRange = (0.0, 250.0);
  static const contrastRange = (50.0, 150.0);
  static const goldGlowRange = (0.0, 200.0);
  static const panelOpacityRange = (0.0, 100.0);
  static const borderWidthRange = (0.0, 4.0);
  static const panelGapRange = (0.0, 24.0);
  static const panelRadiusRange = (0.0, 28.0);

  LucidAppearance copyWith({
    LucidBackground? background,
    LucidImageSource? imageSource,
    bool? pauseWhenInactive,
    double? speed,
    double? blur,
    double? brightness,
    double? saturation,
    double? contrast,
    double? goldGlow,
    double? panelOpacity,
    double? borderWidth,
    double? panelGap,
    double? panelRadius,
    bool? nowPlayingPanel,
    bool? pageBanner,
    bool? canvas,
  }) => LucidAppearance(
    background: background ?? this.background,
    imageSource: imageSource ?? this.imageSource,
    pauseWhenInactive: pauseWhenInactive ?? this.pauseWhenInactive,
    speed: speed ?? this.speed,
    blur: blur ?? this.blur,
    brightness: brightness ?? this.brightness,
    saturation: saturation ?? this.saturation,
    contrast: contrast ?? this.contrast,
    goldGlow: goldGlow ?? this.goldGlow,
    panelOpacity: panelOpacity ?? this.panelOpacity,
    borderWidth: borderWidth ?? this.borderWidth,
    panelGap: panelGap ?? this.panelGap,
    panelRadius: panelRadius ?? this.panelRadius,
    nowPlayingPanel: nowPlayingPanel ?? this.nowPlayingPanel,
    pageBanner: pageBanner ?? this.pageBanner,
    canvas: canvas ?? this.canvas,
  );

  Map<String, Object> toJson() => {
    'background': background.name,
    'imageSource': imageSource.name,
    'pauseWhenInactive': pauseWhenInactive,
    'speed': speed,
    'blur': blur,
    'brightness': brightness,
    'saturation': saturation,
    'contrast': contrast,
    'goldGlow': goldGlow,
    'panelOpacity': panelOpacity,
    'borderWidth': borderWidth,
    'panelGap': panelGap,
    'panelRadius': panelRadius,
    'nowPlayingPanel': nowPlayingPanel,
    'pageBanner': pageBanner,
    'canvas': canvas,
  };

  /// Lecture tolérante : champ absent, mal typé ou hors bornes → défaut ou
  /// valeur ramenée dans les bornes, jamais d'exception.
  factory LucidAppearance.fromJson(Map<String, Object?> json) {
    const d = LucidAppearance();
    double number(String key, double fallback, (double, double) range) {
      final v = json[key];
      if (v is! num || !v.isFinite) return fallback;
      return v.toDouble().clamp(range.$1, range.$2);
    }

    bool flag(String key, bool fallback) {
      final v = json[key];
      return v is bool ? v : fallback;
    }

    return LucidAppearance(
      background:
          LucidBackground.values.asNameMap()[json['background']] ??
          d.background,
      imageSource:
          LucidImageSource.values.asNameMap()[json['imageSource']] ??
          d.imageSource,
      pauseWhenInactive: flag('pauseWhenInactive', d.pauseWhenInactive),
      speed: number('speed', d.speed, speedRange),
      blur: number('blur', d.blur, blurRange),
      brightness: number('brightness', d.brightness, brightnessRange),
      saturation: number('saturation', d.saturation, saturationRange),
      contrast: number('contrast', d.contrast, contrastRange),
      goldGlow: number('goldGlow', d.goldGlow, goldGlowRange),
      panelOpacity: number('panelOpacity', d.panelOpacity, panelOpacityRange),
      borderWidth: number('borderWidth', d.borderWidth, borderWidthRange),
      panelGap: number('panelGap', d.panelGap, panelGapRange),
      panelRadius: number('panelRadius', d.panelRadius, panelRadiusRange),
      nowPlayingPanel: flag('nowPlayingPanel', d.nowPlayingPanel),
      pageBanner: flag('pageBanner', d.pageBanner),
      canvas: flag('canvas', d.canvas),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LucidAppearance &&
      jsonEncode(other.toJson()) == jsonEncode(toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}

/// Contrôleur des réglages : valeur par défaut immédiate, puis relecture du
/// disque. L'écriture est différée : un curseur glissé ne persiste qu'une
/// fois relâché.
class LucidAppearanceNotifier extends Notifier<LucidAppearance> {
  Timer? _save;
  bool _touched = false;

  @override
  LucidAppearance build() {
    ref.onDispose(() => _save?.cancel());
    unawaited(_restore());
    return const LucidAppearance();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(kLucidAppearancePrefKey);
    if (raw == null || _touched || !ref.mounted) return;
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, Object?>) state = LucidAppearance.fromJson(json);
    } on FormatException {
      // Préférence illisible : les valeurs par défaut restent en place.
    }
  }

  void change(LucidAppearance Function(LucidAppearance current) edit) {
    _touched = true;
    state = edit(state);
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 300), _persist);
  }

  void reset() => change((_) => const LucidAppearance());

  /// Écrit les réglages en cours s'ils ont été modifiés depuis l'ouverture
  /// (sauvegarde périodique de l'app). Jamais avant : la relecture du disque
  /// peut encore être en route et les valeurs par défaut l'écraseraient.
  Future<void> flush() async {
    if (!_touched) return;
    _save?.cancel();
    await _persist();
  }

  Future<void> _persist() async {
    final json = jsonEncode(state.toJson());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kLucidAppearancePrefKey, json);
  }
}

final lucidAppearanceProvider =
    NotifierProvider<LucidAppearanceNotifier, LucidAppearance>(
      LucidAppearanceNotifier.new,
    );

/// Autorise les animations sans fin (fond animé). Désactivé par défaut et
/// activé par `main()` : une animation perpétuelle empêcherait
/// `pumpAndSettle` d'aboutir dans les tests.
final ambientMotionProvider = Provider<bool>((ref) => false);

/// Diffuse les réglages d'apparence à l'arbre.
class LucidAppearanceScope extends InheritedWidget {
  const LucidAppearanceScope({
    required this.appearance,
    required super.child,
    super.key,
  });

  final LucidAppearance appearance;

  static LucidAppearance of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<LucidAppearanceScope>()
          ?.appearance ??
      const LucidAppearance();

  @override
  bool updateShouldNotify(LucidAppearanceScope oldWidget) =>
      oldWidget.appearance != appearance;
}
