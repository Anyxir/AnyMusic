import 'dart:typed_data';

import 'package:anymusic/features/lyrics/lyrics_glow.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la lueur garde la teinte de la pochette, en plus lumineux', () {
    const cover = Color(0xFF17405A);
    final glow = HSLColor.fromColor(glowFromCover(cover));
    expect(glow.hue, closeTo(HSLColor.fromColor(cover).hue, 1));
    expect(glow.lightness, closeTo(0.66, 0.01));
  });

  test('une pochette grise ne reçoit pas de teinte inventée', () {
    final glow = HSLColor.fromColor(glowFromCover(const Color(0xFF555556)));
    expect(glow.saturation, lessThan(0.15));
    expect(glow.lightness, greaterThan(0.75));
  });

  test('les couleurs du fond viennent de la pochette, sans doublon', () {
    final rgba = Uint8List.fromList([
      for (var i = 0; i < 60; i++) ...[200, 30, 40, 255],
      for (var i = 0; i < 30; i++) ...[205, 34, 44, 255],
      for (var i = 0; i < 30; i++) ...[20, 60, 190, 255],
    ]);
    expect(coverColors(rgba), hasLength(2));
    expect(coverColors(Uint8List(0)), isEmpty);
  });

  test('le fond reste assez sombre pour les paroles', () {
    for (final c in const [
      Color(0xFFFFFFFF),
      Color(0xFFFFEE00),
      Color(0xFF00FF66),
      Color(0xFF2040FF),
    ]) {
      expect(
        backdropTone(c).computeLuminance(),
        lessThanOrEqualTo(kBackdropLuminance),
      );
    }
  });
}
