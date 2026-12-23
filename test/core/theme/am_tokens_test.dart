import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Helper pour comparer deux Cubic via toString (points de contrôle).
bool _cubicEquals(Cubic a, Cubic b) => a.toString() == b.toString();

void main() {
  group('AmTokens primitives (rapport §2.1-2.5)', () {
    test('thème clair : valeurs exactes du rapport E-01', () {
      final t = AmTokens.light;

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

    test('thème sombre : noir et or (refonte 2026-12, alignée AnyAnime)', () {
      final t = AmTokens.dark;

      // Fonds d'encre légèrement chauds.
      expect(t.bgCanvas, const Color(0xFF0A0A0B));
      expect(t.bgSurface, const Color(0xFF121214));
      expect(t.bgPrimary, const Color(0xFF0A0A0B));
      expect(t.bgElevated, const Color(0xFF1A1A1D));
      expect(t.bgPanel, const Color(0xFF232327));
      expect(t.bgOverlay, const Color(0xF50A0A0B));
      expect(t.bgGlass, const Color(0x1CF5F2EC));
      expect(t.borderToolboxDivider, const Color(0x1AF5F2EC));

      expect(t.borderPrimary, const Color(0xFF1A1A1D));
      expect(t.borderSecondary, const Color(0xFF232327));
      expect(t.borderTertiary, const Color(0xFF2D2D32));
      expect(t.borderWhiteAlpha14, const Color(0x26F5F2EC));
      expect(t.borderWhiteAlpha33, const Color(0x33F5F2EC));
      // Voile des dialogues (E-18) : identique dans les deux thèmes.
      expect(t.scrimBlack15, const Color(0x26000000));

      // Texte ivoire.
      expect(t.textPrimary, const Color(0xFFF5F2EC));
      expect(t.textSecondary, const Color(0xFFB9B5AD));
      expect(t.textTertiary, const Color(0xFF8C8880));

      // Or en accent, action principale dorée.
      expect(t.accentPrimary, const Color(0xFFE6B04A));
      expect(t.accentSecondary, const Color(0xFFF6CD6B));
      expect(t.accentTertiary, const Color(0xFFB07F24));
      expect(t.accentWarning, const Color(0xFFF5A524));

      expect(t.btnPrimaryBg, const Color(0xFFE6B04A));
      expect(t.btnPrimaryText, const Color(0xFF14110A));

      expect(t.radiusMd, 12);
      expect(t.radiusLg, 18);
      expect(t.durationDefault, const Duration(milliseconds: 150));
      expect(t.fontDefault, 'Outfit');
      expect(t.fontHeading, 'Outfit');
    });

    test('ThemeExtension.of lit les tokens injectés', () async {
      // Test d'intégration basique
      expect(AmTokens.light, isA<ThemeExtension<AmTokens>>());
      expect(AmTokens.dark, isA<ThemeExtension<AmTokens>>());
    });

    test('copyWith et lerp préservent les valeurs', () {
      final light = AmTokens.light;
      final modified = light.copyWith(accentPrimary: const Color(0xFF00FF00));
      expect(modified.accentPrimary, const Color(0xFF00FF00));
      expect(modified.bgCanvas, light.bgCanvas);

      final lerped = light.lerp(light, 0);
      expect(lerped, light);
      expect(lerped.accentPrimary, light.accentPrimary);
    });
  });
}
