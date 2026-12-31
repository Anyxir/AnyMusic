/// Couleurs de l'écran des paroles, prises dans la pochette du morceau : la
/// lueur des lettres et les teintes du fond.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anymusic/core/backdrop/cover_palette.dart';
import 'package:anymusic/shared/widgets/cover_image.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Lueur de la pochette à cette adresse ; `null` si elle est illisible.
final lyricsGlowProvider = FutureProvider.autoDispose.family<Color?, String>((
  ref,
  url,
) async {
  final cover = await _pixels(url);
  if (cover == null) return null;
  final color = dominantColorFromRgba(cover.rgba, cover.width, cover.height);
  return color == null ? null : glowFromCover(color);
});

/// Teintes du fond pour la pochette à cette adresse ; vide si illisible.
final lyricsTonesProvider = FutureProvider.autoDispose
    .family<List<Color>, String>((ref, url) async {
      final cover = await _pixels(url);
      if (cover == null) return const [];
      return [for (final c in coverColors(cover.rgba)) backdropTone(c)];
    });

/// Trois couleurs lumineuses pour la timeline ; vide si la pochette est
/// illisible.
final timelineColorsProvider = FutureProvider.autoDispose
    .family<List<Color>, String>((ref, url) async {
      final cover = await _pixels(url);
      return cover == null
          ? const []
          : timelineColors(coverColors(cover.rgba));
    });

/// Trois teintes vives tirées des couleurs [cover]. Le gris ne sert que si la
/// pochette n'a rien d'autre, et une pochette d'une seule couleur donne trois
/// clartés de cette couleur : aucune teinte n'est inventée.
List<Color> timelineColors(List<Color> cover) {
  if (cover.isEmpty) return const [];
  bool vivid(Color c) {
    final channels = [c.r, c.g, c.b]..sort();
    return channels.last - channels.first >= 0.12;
  }

  final colorful = cover.where(vivid).toList();
  const lightness = [0.66, 0.77, 0.58];
  return [
    for (var i = 0; i < 3; i++)
      if (colorful.isEmpty)
        HSLColor.fromAHSL(1, 0, 0, lightness[i] + 0.1).toColor()
      else
        HSLColor.fromColor(
          glowFromCover(colorful[i % colorful.length]),
        ).withLightness(lightness[i]).toColor(),
  ];
}

/// Jusqu'à [count] couleurs bien distinctes de l'image, la plus présente
/// d'abord. Les couleurs vives passent avant les ternes de même surface.
List<Color> coverColors(Uint8List rgba, {int count = 5}) {
  final groups = <int, List<double>>{};
  for (var i = 0; i + 3 < rgba.length; i += 4) {
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final sum = groups.putIfAbsent(
      (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5),
      () => [0, 0, 0, 0],
    );
    sum[0] += r;
    sum[1] += g;
    sum[2] += b;
    sum[3]++;
  }
  final found = <(double, List<double>)>[
    for (final s in groups.values)
      () {
        final c = [s[0] / s[3], s[1] / s[3], s[2] / s[3]];
        final chroma = c.reduce(math.max) - c.reduce(math.min);
        return (s[3] * (0.25 + chroma / 90), c);
      }(),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  final kept = <List<double>>[];
  if (found.isEmpty) return const [];
  for (final (score, c) in found) {
    // Une couleur minuscule n'est pas celle de la pochette.
    if (kept.length == count || score < found.first.$1 * 0.03) break;
    final near = kept.any((k) {
      final dr = k[0] - c[0], dg = k[1] - c[1], db = k[2] - c[2];
      return dr * dr + dg * dg + db * db < 52 * 52;
    });
    if (!near) kept.add(c);
  }
  return [
    for (final c in kept)
      Color.fromARGB(255, c[0].round(), c[1].round(), c[2].round()),
  ];
}

/// Assombrit [color] pour le fond, en gardant sa teinte : riche, mais assez
/// sombre pour que les paroles claires se lisent toujours.
Color backdropTone(Color color) {
  final hsl = HSLColor.fromColor(color);
  final channels = [color.r, color.g, color.b]..sort();
  final grey = channels.last - channels.first < 0.05;
  var tone = hsl
      .withSaturation(
        grey ? hsl.saturation * 0.5 : (hsl.saturation * 1.25).clamp(0.35, 0.88),
      )
      .withLightness(0.07 + 0.34 * hsl.lightness);
  // À clarté égale, un jaune éclaire bien plus qu'un bleu.
  while (tone.toColor().computeLuminance() > kBackdropLuminance) {
    tone = tone.withLightness(tone.lightness * 0.94);
  }
  return tone.toColor();
}

/// Lumière maximale du fond : un texte ivoire y garde un contraste ≥ 4,5.
const double kBackdropLuminance = 0.15;

/// Rend [cover] lumineuse sans changer sa teinte. Une pochette grise donne une
/// lueur presque blanche : aucune teinte n'est inventée.
Color glowFromCover(Color cover) {
  final hsl = HSLColor.fromColor(cover);
  final chroma = [cover.r, cover.g, cover.b]..sort();
  final grey = chroma.last - chroma.first < 0.05;
  return hsl
      .withSaturation(grey ? 0.12 : (hsl.saturation * 1.5).clamp(0.55, 0.95))
      .withLightness(grey ? 0.8 : 0.66)
      .toColor();
}

typedef _Pixels = ({Uint8List rgba, int width, int height});

/// Passe par le cache d'images : la pochette marche aussi hors ligne.
Future<_Pixels?> _pixels(String url) async {
  final image = await _load(url);
  if (image == null) return null;
  try {
    final data = await image.toByteData();
    if (data == null) return null;
    return (
      rgba: data.buffer.asUint8List(),
      width: image.width,
      height: image.height,
    );
  } finally {
    image.dispose();
  }
}

Future<ui.Image?> _load(String url) {
  final done = Completer<ui.Image?>();
  final stream = coverImage(url, cacheWidth: 64).resolve(
    ImageConfiguration.empty,
  );
  late final ImageStreamListener listener;
  void finish(ui.Image? image) {
    stream.removeListener(listener);
    done.isCompleted ? image?.dispose() : done.complete(image);
  }

  listener = ImageStreamListener((info, _) {
    final image = info.image.clone();
    info.dispose();
    finish(image);
  }, onError: (_, _) => finish(null));
  stream.addListener(listener);
  return done.future;
}
