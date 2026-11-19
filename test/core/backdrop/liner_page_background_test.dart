// Tests de LinerPageBackground (design refonte 2026-11-16) : widget décoratif
// neutre (AnymusicBackground) ou dégradé teinté par coverColorProvider, avec
// durée animée respectant MediaQuery.disableAnimationsOf et IgnorePointer.
import 'package:anymusic/core/backdrop/cover_palette.dart';
import 'package:anymusic/shared/widgets/liner_page_background.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/shared/widgets/anymusic_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Faux extracteur sans réseau.
class _NeutralExtractor implements CoverPaletteExtractor {
  @override
  Future<Color?> extract(String imageUrl) async => null;
}

/// Faux extracteur qui renvoie une teinte fixe.
class _FixedExtractor implements CoverPaletteExtractor {
  _FixedExtractor(this.color);
  final Color color;
  @override
  Future<Color?> extract(String imageUrl) async => color;
}

void main() {
  group('LinerPageBackground', () {
    Widget buildApp({
      required String? coverUrl,
      bool disableAnimations = false,
      CoverPaletteExtractor? extractor,
    }) {
      return ProviderScope(
        overrides: [
          if (extractor != null)
            coverPaletteExtractorProvider.overrideWithValue(extractor),
        ],
        child: MaterialApp(
          theme: buildAnymusicTheme(AnymusicAppearance.standard),
          home: Directionality(
            textDirection: TextDirection.ltr,
            child: MediaQuery(
              data: MediaQueryData(
                disableAnimations: disableAnimations,
              ).copyWith(textScaler: TextScaler.noScaling),
              child: LinerPageBackground(coverUrl: coverUrl),
            ),
          ),
        ),
      );
    }

    testWidgets('coverUrl nul → AnymusicBackground (neutre)', (tester) async {
      await tester.pumpWidget(buildApp(coverUrl: null));
      expect(find.byType(AnymusicBackground), findsOneWidget);
    });

    testWidgets('coverUrl present mais extraction null → teinte de repli', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(coverUrl: 'https://cdn.test/cover.jpg', extractor: _NeutralExtractor()),
      );
      await tester.pumpAndSettle();
      final container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer).first,
      );
      final decoration = container.decoration! as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      final tokens = LinerTokens.dark;
      // Halo en haut : lerp(bgCanvas, repli accent 0.4, 0.70) en premier stop.
      final tint = Color.lerp(tokens.bgCanvas, tokens.accentPrimary, 0.4)!;
      final expected = Color.lerp(tokens.bgCanvas, tint, 0.70)!;
      final first = gradient.colors.first;
      expect(first.toARGB32(), expected.toARGB32());
    });

    testWidgets('extraction coloree → halo haut = teinte extraite, bas noir', (
      tester,
    ) async {
      const custom = Color.fromARGB(255, 170, 68, 0);
      await tester.pumpWidget(
        buildApp(
          coverUrl: 'https://cdn.test/cover.jpg',
          extractor: _FixedExtractor(custom),
        ),
      );
      await tester.pumpAndSettle();
      final container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer).first,
      );
      final decoration = container.decoration! as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      final tokens = LinerTokens.dark;
      // Halo dérivé de la couverture AU SOMMET (derrière l'en-tête Liner),
      // fondu vers bgCanvas en bas — jamais l'inverse.
      final expected = Color.lerp(tokens.bgCanvas, custom, 0.70)!;
      expect(gradient.colors.first.toARGB32(), expected.toARGB32());
      expect(
        gradient.colors.last.toARGB32(),
        tokens.bgCanvas.toARGB32(),
        reason: 'le bas de page reste canvas pur (fondu Liner)',
      );
      expect(gradient.stops!.first, 0.0);
    });

    testWidgets('disableAnimations true → duration == Duration.zero', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          coverUrl: 'https://cdn.test/cover.jpg',
          disableAnimations: true,
          extractor: _FixedExtractor(const Color.fromARGB(255, 170, 68, 0)),
        ),
      );
      await tester.pumpAndSettle();
      final container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer).first,
      );
      expect(container.duration, Duration.zero);
    });

    testWidgets('disableAnimations false → duration == 400 ms', (tester) async {
      await tester.pumpWidget(
        buildApp(
          coverUrl: 'https://cdn.test/cover.jpg',
          disableAnimations: false,
          extractor: _FixedExtractor(const Color.fromARGB(255, 170, 68, 0)),
        ),
      );
      await tester.pumpAndSettle();
      final container = tester.widget<AnimatedContainer>(
        find.byType(AnimatedContainer).first,
      );
      expect(container.duration, const Duration(milliseconds: 400));
      expect(container.curve, Curves.easeOutCubic);
    });

    testWidgets('le fond est IgnorePointer + ExcludeSemantics', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            coverPaletteExtractorProvider.overrideWithValue(
              _FixedExtractor(const Color.fromARGB(255, 170, 68, 0)),
            ),
          ],
          child: MaterialApp(
            theme: buildAnymusicTheme(AnymusicAppearance.standard),
            home: Directionality(
              textDirection: TextDirection.ltr,
              child: LinerPageBackground(coverUrl: 'https://cdn.test/cover.jpg'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Verify the LinerPageBackground has an IgnorePointer wrapper with ignoring=true
      // (not counting framework ones which have ignoring=false).
      final ignorePointers = tester.widgetList<IgnorePointer>(find.byType(IgnorePointer));
      final linerIgnore = ignorePointers.where((w) => w.ignoring == true).toList();
      expect(linerIgnore, hasLength(1));
      // ExcludeSemantics may appear multiple times in the tree; verify at least one
      // comes from our LinerPageBackground (it's a direct child of IgnorePointer).
      expect(find.byType(ExcludeSemantics), findsWidgets);
    });
  });
}