// Squelette Liner (rapport §6.7, E-28/E-16) : carte à deux barres
// (13/78 % alpha33 + 11/56 % alpha14), pulse, anti-flash 400 ms.
import 'package:anymusic/core/theme/liner_theme.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/widgets/liner_skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: buildLinerTheme(LinerThemeMode.light),
    home: Scaffold(body: Center(child: SizedBox(width: 300, child: child))),
  );

  testWidgets('carte : vignette alpha14, barre 13/78 % alpha33, 11/56 % alpha14', (
    t,
  ) async {
    await t.pumpWidget(wrap(const LinerSkeletonCard()));

    final tokens = LinerTokens.light;

    // Vignette carrée.
    final thumb = t.widget<Container>(
      find
          .descendant(
            of: find.byType(LinerSkeletonCard),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration as BoxDecoration).color ==
                      tokens.borderWhiteAlpha14,
            ),
          )
          .first,
    );
    expect(thumb.constraints?.minWidth, thumb.constraints?.maxWidth,
        reason: 'vignette aspect-square');

    // Barre haute : h-13 w-78 % en alpha33.
    final barA = find.byKey(const Key('skeleton-bar-a'));
    final sizeA = t.getSize(barA);
    expect(sizeA.height, 13);
    final boxA = t.widget<Container>(
      find.descendant(of: barA, matching: find.byType(Container)).first,
    );
    expect(
      (boxA.decoration! as BoxDecoration).color,
      tokens.borderWhiteAlpha33,
    );

    // Barre basse : h-11 w-56 % en alpha14.
    final barB = find.byKey(const Key('skeleton-bar-b'));
    final sizeB = t.getSize(barB);
    expect(sizeB.height, 11);

    final width = t.getSize(find.byType(LinerSkeletonCard)).width;
    expect(sizeA.width, closeTo(width * 0.78, 1));
    expect(sizeB.width, closeTo(width * 0.56, 1));
    expect(t.takeException(), isNull);
  });

  testWidgets('pulse : opacité animée en boucle, coupée en reduced motion', (
    t,
  ) async {
    await t.pumpWidget(wrap(const LinerSkeletonCard()));
    await t.pump(const Duration(milliseconds: 300));

    final animated = t.widget<AnimatedOpacity>(
      find
          .descendant(
            of: find.byType(LinerSkeletonCard),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    );
    expect(animated.duration, greaterThan(Duration.zero),
        reason: 'animate-pulse actif');
    expect(animated.opacity, lessThan(1), reason: 'pulsation en cours');

    // Reduced motion : le pulse est coupé (opacité fixe).
    await t.pumpWidget(
      wrap(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: LinerSkeletonCard(),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    final still = t.widget<AnimatedOpacity>(
      find
          .descendant(
            of: find.byType(LinerSkeletonCard),
            matching: find.byType(AnimatedOpacity),
          )
          .first,
    );
    expect(still.opacity, 1, reason: 'aucun clignotement sans animation');
    expect(t.takeException(), isNull);
  });

  testWidgets('anti-flash : rien avant 400 ms, squelette ensuite', (t) async {
    await t.pumpWidget(
      wrap(
        const LinerSkeletonDelay(child: LinerSkeletonCard()),
      ),
    );

    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(LinerSkeletonCard), findsNothing,
        reason: 'pas de flash avant 400 ms');

    await t.pump(const Duration(milliseconds: 200));
    expect(find.byType(LinerSkeletonCard), findsOneWidget,
        reason: 'chargement long : le squelette apparaît');
    expect(t.takeException(), isNull);
  });

  testWidgets('anti-flash : contenu rapide, le squelette ne monte jamais', (
    t,
  ) async {
    await t.pumpWidget(
      wrap(
        const LinerSkeletonDelay(child: Text('Contenu')),
      ),
    );

    await t.pump(const Duration(milliseconds: 600));
    expect(find.byType(LinerSkeletonCard), findsNothing);
    expect(find.text('Contenu'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
