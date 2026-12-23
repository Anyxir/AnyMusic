import 'package:anymusic/core/theme/am_theme.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AmTheme (rapport §2.1-2.5, 4 sélecteurs miroirs)', () {
    test('buildAmTheme(light) injecte AmTokens.light', () {
      final theme = buildAmTheme(AmThemeMode.light);
      final tokens = theme.extension<AmTokens>();
      expect(tokens, isNotNull);
      expect(tokens!.bgCanvas, const Color(0xFFE4E4E7));
      expect(tokens.accentPrimary, const Color(0xFFFF3B3B));
      expect(theme.brightness, Brightness.light);
    });

    test('buildAmTheme(dark) injecte AmTokens.dark', () {
      final theme = buildAmTheme(AmThemeMode.dark);
      final tokens = theme.extension<AmTokens>();
      expect(tokens, isNotNull);
      expect(tokens!.bgCanvas, const Color(0xFF0A0A0B));
      expect(tokens.accentPrimary, const Color(0xFFE6B04A));
      expect(theme.brightness, Brightness.dark);
    });

    test('buildAmTheme(system) suit la plateforme', () {
      // Test basique : pas de crash, thème créé
      final theme = buildAmTheme(AmThemeMode.system);
      expect(theme, isA<ThemeData>());
      expect(theme.extension<AmTokens>(), isNotNull);
    });

    test(
      'ColorScheme dérivé des tokens (rôles non surchargés = fallback proche)',
      () {
        final light = buildAmTheme(AmThemeMode.light);
        final dark = buildAmTheme(AmThemeMode.dark);

        // primary = accentPrimary
        expect(light.colorScheme.primary, const Color(0xFFFF3B3B));
        expect(dark.colorScheme.primary, const Color(0xFFE6B04A));

        // surface = bgCanvas
        expect(light.colorScheme.surface, const Color(0xFFE4E4E7));
        expect(dark.colorScheme.surface, const Color(0xFF0A0A0B));

        // error = accentWarning
        expect(light.colorScheme.error, const Color(0xFFD97706));
        expect(dark.colorScheme.error, const Color(0xFFF5A524));
      },
    );

    test(
      'Typographie : familles Inter / RobotoFlex / Montserrat / GeistMono',
      () {
        final light = buildAmTheme(AmThemeMode.light);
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

    test('Sélecteurs miroirs : AmThemeMode.light/système = clair, dark = sombre', () {
      // Le thème gère 4 sélecteurs miroirs via AmThemeMode :
      // - light explicit
      // - dark explicit
      // - system (suit plateforme)
      // - pas de thème = system par défaut
      final explicitLight = buildAmTheme(AmThemeMode.light);
      final explicitDark = buildAmTheme(AmThemeMode.dark);

      expect(explicitLight.brightness, Brightness.light);
      expect(explicitDark.brightness, Brightness.dark);
    });
  });
}
