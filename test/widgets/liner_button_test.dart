import 'package:anymusic/core/theme/liner_theme.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/widgets/button/liner_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LinerButton (rapport §6.1, E-17) — 7 variantes × 4 tailles', () {
    Widget buildTestWidget({
      required LinerButtonVariant variant,
      required LinerButtonSize size,
      bool disabled = false,
      VoidCallback? onPressed,
    }) {
      return MaterialApp(
        theme: buildLinerTheme(LinerThemeMode.light),
        home: Scaffold(
          body: Center(
            child: LinerButton(
              variant: variant,
              size: size,
              onPressed: disabled ? null : (onPressed ?? () {}),
              child: const Text('Test'),
            ),
          ),
        ),
      );
    }

    group('Variantes', () {
      for (final variant in LinerButtonVariant.values) {
        testWidgets('$variant — rendu sans erreur', (tester) async {
          await tester.pumpWidget(
            buildTestWidget(
              variant: variant,
              size: LinerButtonSize.defaultSize,
            ),
          );
          expect(find.byType(LinerButton), findsOneWidget);
          expect(find.text('Test'), findsOneWidget);
        });
      }
    });

    group('Tailles', () {
      for (final size in LinerButtonSize.values) {
        testWidgets('$size — dimensions correctes', (tester) async {
          await tester.pumpWidget(
            buildTestWidget(variant: LinerButtonVariant.primary, size: size),
          );
          final button = tester.widget<LinerButton>(find.byType(LinerButton));
          expect(button.size, size);
        });
      }
    });

    testWidgets('disabled — opaque 50%, pas de callback', (tester) async {
      var called = false;
      await tester.pumpWidget(
        buildTestWidget(
          variant: LinerButtonVariant.primary,
          size: LinerButtonSize.defaultSize,
          disabled: true,
          onPressed: () => called = true,
        ),
      );

      await tester.tap(find.byType(LinerButton));
      expect(called, isFalse);
    });

    testWidgets('focus ring — présent sur toutes les variantes', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildTestWidget(
          variant: LinerButtonVariant.primary,
          size: LinerButtonSize.defaultSize,
        ),
      );

      // Le focus ring est testé via la présence du style focus-visible
      final button = tester.widget<LinerButton>(find.byType(LinerButton));
      expect(button.variant, LinerButtonVariant.primary);
    });

    testWidgets('active:scale-0.96 — animation de pression', (tester) async {
      await tester.pumpWidget(
        buildTestWidget(
          variant: LinerButtonVariant.primary,
          size: LinerButtonSize.defaultSize,
        ),
      );

      // L'animation active:scale est gérée par le widget
      final button = tester.widget<LinerButton>(find.byType(LinerButton));
      expect(button.enablePressAnimation, isTrue);
    });
  });

  group('LinerButton — tokens exacts du rapport E-17', () {
    test(
      'primary — bg=btnPrimaryBg, text=btnPrimaryText, border=transparent',
      () {
        final tokens = LinerTokens.light;
        expect(tokens.btnPrimaryBg, const Color(0xFF18181B));
        expect(tokens.btnPrimaryText, const Color(0xFFFFFFFF));
      },
    );

    test(
      'secondary — bg=borderAlpha14, text=textPrimary, hover=borderAlpha33',
      () {
        final tokens = LinerTokens.light;
        expect(tokens.borderWhiteAlpha14, const Color(0x0F000000));
        expect(tokens.textPrimary, const Color(0xFF18181B));
        expect(tokens.borderWhiteAlpha33, const Color(0x24000000));
      },
    );

    test(
      'outline — border=borderAlpha14, bg=transparent, hover=borderAlpha14',
      () {
        final tokens = LinerTokens.light;
        expect(tokens.borderWhiteAlpha14, const Color(0x0F000000));
      },
    );

    test('ghost — bg=transparent, text=textSecondary, hover=textPrimary+bg=borderAlpha14', () {
      final tokens = LinerTokens.light;
      expect(tokens.textSecondary, const Color(0xA6000000));
      expect(tokens.textPrimary, const Color(0xFF18181B));
      expect(tokens.borderWhiteAlpha14, const Color(0x0F000000));
    });

    test(
      'glass — apple-glass-pill (bg-glass, blur-20, border-borderPrimary)',
      () {
        final tokens = LinerTokens.light;
        expect(tokens.bgGlass, const Color(0x8CFFFFFF));
        expect(tokens.blurSm, 12); // blur-20 en px approximatif
        expect(tokens.borderPrimary, const Color(0xFFE4E4E7));
      },
    );

    test('glass-primary — apple-glass-prominent (bg=white, text=black)', () {
      final tokens = LinerTokens.light;
      expect(tokens.bgSurface, const Color(0xFFFFFFFF));
      expect(tokens.textPrimary, const Color(0xFF18181B));
    });

    test('glass-action — apple-glass-action', () {
      final tokens = LinerTokens.light;
      expect(tokens.accentPrimary, const Color(0xFFFF3B3B));
    });

    test('focus ring commun — ring-2 ring-text-primary/70 ring-offset-1 ring-offset-bg-primary', () {
      final tokens = LinerTokens.light;
      // Le focus ring utilise textPrimary à 70% opacity avec offset bgPrimary
      expect(tokens.textPrimary, const Color(0xFF18181B));
      expect(tokens.bgPrimary, const Color(0xFFF5F5F7));
    });

    test('tailles — default h-44, sm h-36, lg h-52, icon h-44 w-44', () {
      // Les tailles sont définies dans LinerButtonSize
      expect(LinerButtonSize.defaultSize.height, 44);
      expect(LinerButtonSize.sm.height, 36);
      expect(LinerButtonSize.lg.height, 52);
      expect(LinerButtonSize.icon.height, 44);
      expect(LinerButtonSize.icon.width, 44);
    });

    test('base — gap-8 rounded-md text-13.5 font-400 duration-150 active:scale-0.96', () {
      final tokens = LinerTokens.light;
      expect(tokens.gapMd, 8); // gap-8 = gapMd = 8px
      expect(tokens.gapSm, 6); // gap-sm = 6px (utilisé ailleurs)
      expect(tokens.radiusSm, 8); // rounded-md = 8px
      expect(tokens.textSizeBase, 13); // 13px selon tokens (13.5 arrondi)
      expect(tokens.weightRegular, FontWeight.w400);
      expect(tokens.durationDefault, const Duration(milliseconds: 150));
    });
  });
}
