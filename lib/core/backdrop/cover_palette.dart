/// Extraction de la couleur dominante d'une pochette (design refonte
/// 2026-11-16, approche A retenue) : URL → `Color` teintant le dégradé de
/// fond de page.
///
/// Pipeline volontairement maison (aucun package ajouté, `palette_generator`
/// écarté) :
///
/// 1. [paletteFromImageBytes] décode les octets de l'image ;
/// 2. [dominantColorFromRgba] échantillonne en grille au plus 32×32, filtre
///    les pixels gris/blancs et trop sombres/trop clairs (luminance +
///    saturation), quantifie en buckets 4 bits par canal et retient le bucket
///    le mieux scoré (fréquence × saturation) ;
/// 3. [HttpCoverPaletteExtractor] relie le tout à l'URL, échec → `null` ;
/// 4. [coverColorProvider] met en cache par URL ([CoverPaletteCache]) : une
///    seule extraction par pochette, jamais de page cassée (repli géré par
///    `LinerPageBackground`).
///
/// L'échantillonnage 32×32 tient en quelques centaines de pixels : aucune
/// isolation n'est nécessaire (la spec prévoyait un isolate, l'arbitrage du
/// plan retient le chemin synchrone, mesuré triviale).
library;

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

/// Couleur dominante d'un tampon RGBA [width]×[height], ou `null` sans pixel.
///
/// Échantillonnage en grille (pas au plus 32×32), filtre par pixel
/// (luminance dans `[0.15, 0.92]`, saturation ≥ `0.18`), quantification en
/// buckets `(r>>4, g>>4, b>>4)`, score du bucket =
/// `compte × (0.5 + saturation moyenne du bucket)`. Si aucun pixel ne passe
/// le filtre → moyenne de tous ; sans pixel → `null`.
Color? dominantColorFromRgba(Uint8List rgba, int width, int height) {
  if (width <= 0 || height <= 0 || rgba.isEmpty) return null;
  final stepX = math.max(width ~/ 32, 1);
  final stepY = math.max(height ~/ 32, 1);

  final buckets = <int, _Bucket>{};
  var totalR = 0, totalG = 0, totalB = 0, totalN = 0;
  var keptN = 0;

  for (var y = 0; y < height; y += stepY) {
    for (var x = 0; x < width; x += stepX) {
      final index = (y * width + x) * 4;
      if (index + 2 >= rgba.length) continue;
      final r = rgba[index];
      final g = rgba[index + 1];
      final b = rgba[index + 2];
      totalR += r;
      totalG += g;
      totalB += b;
      totalN++;

      final max = math.max(r, math.max(g, b));
      final min = math.min(r, math.min(g, b));
      final luminance = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
      final saturation = max == 0 ? 0.0 : (max - min) / max;
      if (luminance < 0.15 ||
          luminance > 0.92 ||
          saturation < 0.18) {
        continue;
      }
      keptN++;

      final key = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4);
      final bucket = buckets.putIfAbsent(key, _Bucket.new);
      bucket.count++;
      bucket.r += r;
      bucket.g += g;
      bucket.b += b;
      bucket.saturationSum += saturation;
    }
  }

  if (totalN == 0) return null;
  if (keptN == 0 || buckets.isEmpty) {
    return Color.fromARGB(255, totalR ~/ totalN, totalG ~/ totalN, totalB ~/ totalN);
  }

  _Bucket? winner;
  var bestScore = -1.0;
  for (final bucket in buckets.values) {
    final meanSaturation = bucket.saturationSum / bucket.count;
    final score = bucket.count * (0.5 + meanSaturation);
    if (score > bestScore) {
      bestScore = score;
      winner = bucket;
    }
  }
  return Color.fromARGB(
    255,
    winner!.r ~/ winner.count,
    winner.g ~/ winner.count,
    winner.b ~/ winner.count,
  );
}

/// Couleur dominante d'un fichier image (octets), `null` si le décodage
/// échoue — jamais d'exception propagée.
Future<Color?> paletteFromImageBytes(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final width = image.width;
    final height = image.height;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (data == null) return null;
    return dominantColorFromRgba(data.buffer.asUint8List(), width, height);
  } catch (_) {
    return null;
  }
}

/// Source de couleur d'une pochette (injectée, testable sans réseau).
abstract class CoverPaletteExtractor {
  /// Teinte dominante de l'image à [imageUrl], `null` en cas d'échec.
  Future<Color?> extract(String imageUrl);
}

/// Extraction réelle : `http.get` puis décodage. Toute erreur (réseau,
/// statut ≠ 200, décodage) → `null`.
class HttpCoverPaletteExtractor implements CoverPaletteExtractor {
  @override
  Future<Color?> extract(String imageUrl) async {
    try {
      final response = await http.get(Uri.parse(imageUrl));
      if (response.statusCode != 200) return null;
      return await paletteFromImageBytes(response.bodyBytes);
    } catch (_) {
      return null;
    }
  }
}

/// Cache mémoire par URL d'image : la seconde demande d'une même pochette ne
/// décode plus rien.
class CoverPaletteCache {
  final Map<String, Color> _byUrl = {};

  /// Teinte déjà extraite pour [url], ou `null`.
  Color? get(String url) => _byUrl[url];

  /// Mémorise [color] pour [url].
  void put(String url, Color color) => _byUrl[url] = color;
}

/// Extracteur actif (surchargé en test par un faux sans réseau).
final coverPaletteExtractorProvider = Provider<CoverPaletteExtractor>(
  (ref) => HttpCoverPaletteExtractor(),
);

/// Cache de teintes partagé (durée de vie du conteneur).
final coverPaletteCacheProvider = Provider<CoverPaletteCache>(
  (ref) => CoverPaletteCache(),
);

/// Teinte de [url] : cache → extraction → `Color?` (l'échec publie `null`,
/// jamais une exception ; le repli est porté par `LinerPageBackground`).
final coverColorProvider = FutureProvider.autoDispose.family<Color?, String>((
  ref,
  url,
) async {
  final cache = ref.read(coverPaletteCacheProvider);
  final cached = cache.get(url);
  if (cached != null) return cached;
  final color = await ref.read(coverPaletteExtractorProvider).extract(url);
  if (color != null) cache.put(url, color);
  return color;
});

/// Compteur + sommes d'un bucket de quantification.
class _Bucket {
  int count = 0;
  int r = 0;
  int g = 0;
  int b = 0;
  double saturationSum = 0;
}
