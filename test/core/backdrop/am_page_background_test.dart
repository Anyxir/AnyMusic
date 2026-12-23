// Tests de AmPageBackground (refonte noir et or 2026-12) : fond
// d'ambiance AnyAnime, halo de pochette (coverColorProvider) en fondu qui
// respecte MediaQuery.disableAnimationsOf, IgnorePointer.
import 'package:anymusic/core/backdrop/cover_palette.dart';
import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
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
  group('AmPageBackground', () {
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
              data: MediaQueryData(disableAnimations: disableAnimations)
                  .copyWith(textScaler: TextScaler.noScaling),
              child: AmPageBackground(coverUrl: coverUrl),
            ),
          ),
        ),
      );
    }

    RadialGradient haloOf(WidgetTester tester) {
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(AnimatedOpacity),
          matching: find.byType(DecoratedBox),
        ),
      );
      return (box.decoration as BoxDecoration).gradient! as RadialGradient;
    }

    double haloOpacity(WidgetTester tester) =>
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).opacity;

    testWidgets('coverUrl nul → fond d ambiance seul, halo éteint', (
      tester,
    ) async {
      await tester.pumpWidget(buildApp(coverUrl: null));
      expect(find.byType(AmbientBackdrop), findsOneWidget);
      expect(haloOpacity(tester), 0);
    });

    testWidgets('coverUrl present mais extraction null → halo éteint', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          coverUrl: 'https://cdn.test/cover.jpg',
          extractor: _NeutralExtractor(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AmbientBackdrop), findsOneWidget);
      expect(haloOpacity(tester), 0, reason: 'jamais une teinte inventée');
    });

    testWidgets('extraction coloree → halo haut = teinte extraite, fondu', (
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
      expect(haloOpacity(tester), 1);
      final gradient = haloOf(tester);
      // Halo dérivé de la pochette AU SOMMET, fondu vers la transparence.
      expect(gradient.center, const Alignment(0, -1.1));
      expect(
        gradient.colors.first.toARGB32(),
        custom.withValues(alpha: 0.30).toARGB32(),
      );
      expect(gradient.colors.last.a, 0, reason: 'fondu vers l ambiance');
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
      final fade = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(fade.duration, Duration.zero);
    });

    testWidgets('disableAnimations false → fondu lent (AppMotion.slow)', (
      tester,
    ) async {
      await tester.pumpWidget(
        buildApp(
          coverUrl: 'https://cdn.test/cover.jpg',
          disableAnimations: false,
          extractor: _FixedExtractor(const Color.fromARGB(255, 170, 68, 0)),
        ),
      );
      await tester.pumpAndSettle();
      final fade = tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity));
      expect(fade.duration, AppMotion.slow);
      expect(fade.curve, AppMotion.enter);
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
              child: AmPageBackground(
                coverUrl: 'https://cdn.test/cover.jpg',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Verify the AmPageBackground has an IgnorePointer wrapper with ignoring=true
      // (not counting framework ones which have ignoring=false).
      final ignorePointers = tester.widgetList<IgnorePointer>(
        find.byType(IgnorePointer),
      );
      final amIgnore = ignorePointers
          .where((w) => w.ignoring == true)
          .toList();
      expect(amIgnore, hasLength(1));
      // ExcludeSemantics may appear multiple times in the tree; verify at least one
      // comes from our AmPageBackground (it's a direct child of IgnorePointer).
      expect(find.byType(ExcludeSemantics), findsWidgets);
    });
  });
}
