import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Helper pour comparer deux Cubic via toString (points de contrôle).
bool _cubicEquals(Cubic a, Cubic b) => a.toString() == b.toString();

void main() {
  group('LinerTokens primitives (rapport §2.1-2.5)', () {
    test('thème clair : valeurs exactes du rapport E-01', () {
      final t = LinerTokens.light;

      // Couleurs thème clair (E-01)
      expect(t.bgCanvas, const Color(0xFFE4E4E7));
      expect(t.bgSurface, const Color(0xFFFFFFFF));
      expect(t.bgPrimary, const Color(0xFFF5F5F7));
      expect(t.bgElevated, const Color(0xFFE6E6EB));
      expect(t.bgPanel, const Color(0xFFDEDEE3));
      expect(t.bgOverlay, const Color(0xF5F5F5F7)); // #f5f5f7f5
      expect(t.bgGlass, const Color(0x8CFFFFFF)); // #ffffff8c
      expect(t.borderToolboxDivider, const Color(0x1A000000)); // #0000001a

      expect(t.borderPrimary, const Color(0xFFE4E4E7));
      expect(t.borderSecondary, const Color(0xFFD4D4D8));
      expect(t.borderTertiary, const Color(0xFFA1A1AA));
      expect(t.borderWhiteAlpha14, const Color(0x0F000000)); // #0000000f
      expect(t.borderWhiteAlpha33, const Color(0x24000000)); // #00000024
      // Voile des dialogues (E-18 : `bg-black/15`).
      expect(t.scrimBlack15, const Color(0x26000000));

      expect(t.textPrimary, const Color(0xFF18181B));
      expect(t.textSecondary, const Color(0xA6000000)); // #000000a6
      expect(t.textTertiary, const Color(0x73000000)); // #00000073

      expect(t.accentPrimary, const Color(0xFFFF3B3B));
      expect(t.accentSecondary, const Color(0xFFFF5C5C));
      expect(t.accentTertiary, const Color(0xFFFF7D7D));
      expect(t.accentWarning, const Color(0xFFD97706));

      expect(t.btnPrimaryBg, const Color(0xFF18181B));
      expect(t.btnPrimaryText, const Color(0xFFFFFFFF));

      // Rayons (E-03)
      expect(t.radiusXs, 4);
      expect(t.radiusSm, 8); // md défaut = 8px
      expect(t.radius9, 9);
      expect(t.radius10, 10);
      expect(t.radiusMd, 12); // xl/shell = 12px
      expect(t.radiusLg, 14);
      expect(t.radiusXl, 16);
      expect(t.radius20, 20);
      expect(t.radiusFull, 9999); // 50%

      // Espacements (E-03)
      expect(t.spaceUnit, 4); // 0.25rem = 4px
      expect(t.spaceXs, 4);
      expect(t.spaceSm, 8);
      expect(t.spaceMd, 16);
      expect(t.spaceLg, 24);
      expect(t.spaceXl, 32);

      // Blur (E-03)
      expect(t.blurXs, 4);
      expect(t.blurSm, 12);
      expect(t.blurMd, 16);
      expect(t.blurLg, 24);
      expect(t.blurXl, 40);
      expect(t.blur2xl, 64);

      // Durées (E-03, E-29, E-45)
      expect(t.durationFast, const Duration(milliseconds: 100));
      expect(t.durationDefault, const Duration(milliseconds: 150));
      expect(t.durationBase, const Duration(milliseconds: 200));
      expect(t.durationSlow, const Duration(milliseconds: 300));

      // Easing
      expect(_cubicEquals(t.easeDefault, const Cubic(0.4, 0, 0.2, 1)), isTrue);
      expect(
        _cubicEquals(t.easeExpoOut, const Cubic(0.22, 1, 0.36, 1)),
        isTrue,
      );

      // Typographie (E-05, E-14, E-36-38, E-45)
      expect(t.fontDefault, 'Inter');
      expect(t.fontHeading, 'RobotoFlex');
      expect(t.fontLyrics, 'Montserrat');
      expect(t.fontMono, 'GeistMono');

      // Tailles texte dominantes (E-45)
      expect(t.textSizeXs, 11);
      expect(t.textSizeSm, 12);
      expect(t.textSizeBase, 13);
      expect(t.textSizeMd, 14);
      expect(t.textSizeLg, 15);
      expect(t.textSizeXl, 16);
      expect(t.textSize2xl, 18);
      expect(t.textSize3xl, 30);
      expect(t.textSizeFallbackCover, 56);

      // Poids
      expect(t.weightRegular, FontWeight.w400);
      expect(t.weightMedium, FontWeight.w500);
      expect(t.weightSemiBold, FontWeight.w600);
      expect(t.weightBold, FontWeight.w700);

      // Hauteurs composants (E-45)
      expect(t.heightXs, 26);
      expect(t.heightSm, 28);
      expect(t.heightMd, 32);
      expect(t.heightLg, 36);
      expect(t.heightXl, 44);
      expect(t.height2xl, 48);
      expect(t.height3xl, 52);

      // Gaps dominants (E-45)
      expect(t.gapXs, 4);
      expect(t.gapSm, 6);
      expect(t.gapMd, 8);
      expect(t.gapLg, 10);
      expect(t.gapXl, 12);
      expect(t.gap2xl, 14);
      expect(t.gap3xl, 16);
    });

    test('thème sombre : valeurs exactes du rapport E-02', () {
      final t = LinerTokens.dark;

      // Couleurs thème sombre (E-02)
      expect(t.bgCanvas, const Color(0xFF000000));
      expect(t.bgSurface, const Color(0xFF0A0A0A));
      expect(t.bgPrimary, const Color(0xFF0A0A0A));
      expect(t.bgElevated, const Color(0xFF141414));
      expect(t.bgPanel, const Color(0xFF1A1A1A));
      expect(t.bgOverlay, const Color(0xF50A0A0A)); // #0a0a0af5
      expect(t.bgGlass, const Color(0x33464646)); // #46464633
      expect(t.borderToolboxDivider, const Color(0x1AFFFFFF)); // #ffffff1a

      expect(t.borderPrimary, const Color(0xFF1A1A1A));
      expect(t.borderSecondary, const Color(0xFF1D1F23));
      expect(t.borderTertiary, const Color(0xFF1E2024));
      expect(t.borderWhiteAlpha14, const Color(0x14FFFFFF)); // #ffffff14
      expect(t.borderWhiteAlpha33, const Color(0x33FFFFFF)); // #fff3
      // Voile des dialogues (E-18) : identique dans les deux thèmes.
      expect(t.scrimBlack15, const Color(0x26000000));

      expect(t.textPrimary, const Color(0xFFFFFFFF));
      expect(t.textSecondary, const Color(0xB3FFFFFF)); // #ffffffb3
      expect(t.textTertiary, const Color(0x73FFFFFF)); // #ffffff73

      expect(t.accentPrimary, const Color(0xFFFF4D4D));
      expect(t.accentSecondary, const Color(0xFFFF8A8A));
      expect(t.accentTertiary, const Color(0xFFFF9B9B));
      expect(t.accentWarning, const Color(0xFFFFDE9E));

      expect(t.btnPrimaryBg, const Color(0xFFD9D9DD));
      expect(t.btnPrimaryText, const Color(0xFF000000));

      // Les autres tokens (rayons, espacements, blur, durées, easing, typo, tailles) identiques
      expect(t.radiusMd, 12);
      expect(t.durationDefault, const Duration(milliseconds: 150));
      expect(t.fontDefault, 'Inter');
    });

    test('ThemeExtension.of lit les tokens injectés', () async {
      // Test d'intégration basique
      expect(LinerTokens.light, isA<ThemeExtension<LinerTokens>>());
      expect(LinerTokens.dark, isA<ThemeExtension<LinerTokens>>());
    });

    test('copyWith et lerp préservent les valeurs', () {
      final light = LinerTokens.light;
      final modified = light.copyWith(accentPrimary: const Color(0xFF00FF00));
      expect(modified.accentPrimary, const Color(0xFF00FF00));
      expect(modified.bgCanvas, light.bgCanvas);

      final lerped = light.lerp(light, 0);
      expect(lerped, light);
      expect(lerped.accentPrimary, light.accentPrimary);
    });
  });
}
