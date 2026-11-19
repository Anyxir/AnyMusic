// Test de fumée de la tâche 1 (plan refonte Liquid Glass 2026-10-20) :
// le thème de verre expose l'or attendu, et les surfaces du package se
// montent dans le harnais `pumpGlass` **sans shader** (qualité `minimal`
// appliquée par le harnais, jamais `GlassQuality.premium`/`standard`).
import 'package:anymusic/core/theme/app_colors.dart';
import 'package:anymusic/core/theme/glass_theme.dart';
import 'package:anymusic/shared/widgets/anymusic_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../helpers/app.dart';

void main() {
  group('thème de verre AnyMusic', () {
    test("le thème expose l'or attendu et la standard en qualité", () {
      final theme = buildAnymusicGlassTheme();
      final dark = theme.dark;

      // Glow doré : l'accent principal du design system, jamais une teinte
      // fabriquée hors `lib/core/theme/`.
      expect(dark.glowColors?.primary, AppColors.accent79);
      // Le rouge d'erreur reste le danger du design system (distinct de l'or).
      expect(dark.glowColors?.danger, AppColors.danger68);
      // Qualité standard en production (spec §4).
      expect(dark.quality, GlassQuality.standard);
      // Flou 20 / saturate 160 (E-34 : backdrop-blur-[20px] saturate(160%)),
      // épaisseur 28, verre = voile translucide du design system.
      expect(dark.settings?.blur, 20);
      expect(dark.settings?.saturation, 1.6);
      expect(dark.settings?.thickness, 28);
      expect(dark.settings?.glassColor, AppColors.white08);
      // L'app est sombre par design : la variante claire reprend la matière.
      expect(theme.light == theme.dark, isTrue);
    });

    test('le harnais force la qualité minimal (zéro shader en test)', () {
      final testTheme = buildAnymusicGlassTheme(quality: GlassQuality.minimal);
      expect(testTheme.dark.quality, GlassQuality.minimal);
      expect(GlassQuality.minimal.usesAnyShader, isFalse);
    });
  });

  group('montage des surfaces Liquid Glass (harnais minimal)', () {
    testWidgets('GlassScaffold se monte et affiche son contenu', (
      tester,
    ) async {
      await pumpGlass(tester, GlassScaffold(body: Text('x')));
      expect(find.text('x'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('GlassCard se monte dans la coque minimal', (tester) async {
      await pumpGlass(tester, const GlassCard(child: Text('carte')));
      expect(find.text('carte'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AnymusicBackground peint sans exception', (tester) async {
      await pumpGlass(tester, const AnymusicBackground());
      expect(find.byType(AnymusicBackground), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
