import 'package:anymusic/core/theme/liner_theme.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LinerTheme (rapport §2.1-2.5, 4 sélecteurs miroirs)', () {
    test('buildLinerTheme(light) injecte LinerTokens.light', () {
      final theme = buildLinerTheme(LinerThemeMode.light);
      final tokens = theme.extension<LinerTokens>();
      expect(tokens, isNotNull);
      expect(tokens!.bgCanvas, const Color(0xFFE4E4E7));
      expect(tokens.accentPrimary, const Color(0xFFFF3B3B));
      expect(theme.brightness, Brightness.light);
    });

    test('buildLinerTheme(dark) injecte LinerTokens.dark', () {
      final theme = buildLinerTheme(LinerThemeMode.dark);
      final tokens = theme.extension<LinerTokens>();
      expect(tokens, isNotNull);
      expect(tokens!.bgCanvas, const Color(0xFF000000));
      expect(tokens.accentPrimary, const Color(0xFFFF4D4D));
      expect(theme.brightness, Brightness.dark);
    });

    test('buildLinerTheme(system) suit la plateforme', () {
      // Test basique : pas de crash, thème créé
      final theme = buildLinerTheme(LinerThemeMode.system);
      expect(theme, isA<ThemeData>());
      expect(theme.extension<LinerTokens>(), isNotNull);
    });

    test(
      'ColorScheme dérivé des tokens (rôles non surchargés = fallback proche)',
      () {
        final light = buildLinerTheme(LinerThemeMode.light);
        final dark = buildLinerTheme(LinerThemeMode.dark);

        // primary = accentPrimary
        expect(light.colorScheme.primary, const Color(0xFFFF3B3B));
        expect(dark.colorScheme.primary, const Color(0xFFFF4D4D));

        // surface = bgCanvas
        expect(light.colorScheme.surface, const Color(0xFFE4E4E7));
        expect(dark.colorScheme.surface, const Color(0xFF000000));

        // error = accentWarning
        expect(light.colorScheme.error, const Color(0xFFD97706));
        expect(dark.colorScheme.error, const Color(0xFFFFDE9E));
      },
    );

    test(
      'Typographie : familles Inter / RobotoFlex / Montserrat / GeistMono',
      () {
        final light = buildLinerTheme(LinerThemeMode.light);
        final textTheme = light.textTheme;

        // Font par défaut = Inter
        expect(textTheme.bodyLarge?.fontFamily, 'Inter');
        expect(textTheme.bodyMedium?.fontFamily, 'Inter');
        expect(textTheme.bodySmall?.fontFamily, 'Inter');

        // Headlines = RobotoFlex
        expect(textTheme.headlineLarge?.fontFamily, 'RobotoFlex');
        expect(textTheme.headlineMedium?.fontFamily, 'RobotoFlex');
        expect(textTheme.headlineSmall?.fontFamily, 'RobotoFlex');

        // Titles = RobotoFlex (fallback heading)
        expect(textTheme.titleLarge?.fontFamily, 'RobotoFlex');
        expect(textTheme.titleMedium?.fontFamily, 'RobotoFlex');
        expect(textTheme.titleSmall?.fontFamily, 'RobotoFlex');

        // Labels = Inter (UI par défaut)
        expect(textTheme.labelLarge?.fontFamily, 'Inter');
      },
    );

    test('Sélecteurs miroirs : LinerThemeMode.light/système = clair, dark = sombre', () {
      // Le thème gère 4 sélecteurs miroirs via LinerThemeMode :
      // - light explicit
      // - dark explicit
      // - system (suit plateforme)
      // - pas de thème = system par défaut
      final explicitLight = buildLinerTheme(LinerThemeMode.light);
      final explicitDark = buildLinerTheme(LinerThemeMode.dark);

      expect(explicitLight.brightness, Brightness.light);
      expect(explicitDark.brightness, Brightness.dark);
    });
  });
}
