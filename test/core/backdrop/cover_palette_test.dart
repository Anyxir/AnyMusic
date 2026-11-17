// Tests de l extraction de couleur dominante (design refonte 2026-11-16,
// approche A) : fonction pure sur pixels RGBA (filtre luminance/saturation +
// quantification en buckets), decodage PNG en memoire (fixture generee, jamais
// de fichier ni de reseau), cache par URL derriere `coverColorProvider`
// (une seule extraction par URL, echec = null sans exception).
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anymusic/core/backdrop/cover_palette.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Image RGBA [width]×[height] : pixel (200,30,30) partout, bandeau sombre
/// (10,10,10) sur les [bandRows] dernieres lignes — le filtre doit ecarter le
/// bandeau et retenir le rouge.
Uint8List _redWithBand({int width = 64, int height = 64, int bandRows = 8}) {
  final bytes = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final dark = y >= height - bandRows;
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      bytes[i] = dark ? 10 : 200;
      bytes[i + 1] = dark ? 10 : 30;
      bytes[i + 2] = dark ? 10 : 30;
      bytes[i + 3] = 255;
    }
  }
  return bytes;
}

/// Image RGBA 8×8 100 % gris (128,128,128) : aucun pixel retenu (saturation
/// nulle) → repli sur la moyenne generale.
Uint8List _allGray({int size = 8}) {
  final bytes = Uint8List(size * size * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes[i] = 128;
    bytes[i + 1] = 128;
    bytes[i + 2] = 128;
    bytes[i + 3] = 255;
  }
  return bytes;
}

/// PNG 32×32 uni rouge (204,34,34) encode en memoire via [ui.PictureRecorder].
Future<Uint8List> _redPng() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 32, 32),
    Paint()..color = const Color.fromARGB(255, 204, 34, 34),
  );
  final image = await recorder.endRecording().toImage(32, 32);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Distance RGB maximale entre deux couleurs.
int _distance(Color a, Color b) {
  final dr = (_c(a.r) - _c(b.r)).abs();
  final dg = (_c(a.g) - _c(b.g)).abs();
  final db = (_c(a.b) - _c(b.b)).abs();
  return mathMax(dr, mathMax(dg, db));
}

int mathMax(int a, int b) => a > b ? a : b;

int _c(double v) => (v * 255.0).round().clamp(0, 255);

/// Extracteur factice compteur : [calls] mesure le cache, [result] simule le
/// reseau (couleur, ou null pour un echec d extraction).
class _CountingExtractor implements CoverPaletteExtractor {
  _CountingExtractor({this.result});

  final Color? result;
  int calls = 0;

  @override
  Future<Color?> extract(String imageUrl) async {
    calls++;
    return result;
  }
}

void main() {
  group('dominantColorFromRgba', () {
    test('pochette majoritairement rouge → rouge dominant, bandeau ignore', () {
      final color = dominantColorFromRgba(_redWithBand(), 64, 64);
      expect(color, isNotNull);
      expect(
        _distance(color!, const Color.fromARGB(255, 200, 30, 30)),
        lessThan(40),
        reason: 'le bandeau sombre filtre ne doit pas deplacer la teinte',
      );
    });

    test('image 100 % gris → repli sur la moyenne (aucun pixel retenu)', () {
      final color = dominantColorFromRgba(_allGray(), 8, 8);
      expect(color, isNotNull);
      expect(_c(color!.r), inInclusiveRange(118, 138));
      expect(_c(color.g), inInclusiveRange(118, 138));
      expect(_c(color.b), inInclusiveRange(118, 138));
    });

    test('aucun pixel → null', () {
      expect(dominantColorFromRgba(Uint8List(0), 0, 0), isNull);
    });
  });

  group('paletteFromImageBytes', () {
    test('PNG rouge genere en memoire → couleur proche du rouge', () async {
      final color = await paletteFromImageBytes(await _redPng());
      expect(color, isNotNull);
      expect(_c(color!.r), greaterThan(160));
      expect(_c(color.g), lessThan(80));
      expect(_c(color.b), lessThan(80));
    });

    test('octets invalides → null sans exception', () async {
      expect(
        await paletteFromImageBytes(Uint8List.fromList(const [1, 2, 3])),
        isNull,
      );
    });
  });

  group('coverColorProvider', () {
    test('cache : une seule extraction par URL', () async {
      final fake = _CountingExtractor(
        result: const Color.fromARGB(255, 170, 68, 0),
      );
      final container = ProviderContainer(
        overrides: [coverPaletteExtractorProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      final first = await container.read(
        coverColorProvider('https://cdn.test/a.jpg').future,
      );
      final second = await container.read(
        coverColorProvider('https://cdn.test/a.jpg').future,
      );

      expect(first, const Color.fromARGB(255, 170, 68, 0));
      expect(second, first, reason: 'le cache renvoie la meme teinte');
      expect(fake.calls, 1, reason: 'une seule extraction par URL');
    });

    test('extraction qui echoue → null publie, aucune exception', () async {
      final fake = _CountingExtractor(result: null);
      final container = ProviderContainer(
        overrides: [coverPaletteExtractorProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      final color = await container.read(
        coverColorProvider('https://cdn.test/morte.jpg').future,
      );
      expect(color, isNull);
      expect(fake.calls, 1);
    });
  });
}
