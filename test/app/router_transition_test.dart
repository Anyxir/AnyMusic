// Transition de page bureau (rapport §5 / E-15, keyframe `page-enter`) :
// le wrapper de route AnyMusic est un fondu + léger zoom avant de 280 ms
// (retour 200 ms) — pas le slide du thème Material. Reduced motion : durée nulle.
// Android (`desktop: false`) garde `MaterialPage`.
import 'package:anymusic/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('desktop : entrée 280 ms (fondu + zoom), retour 200 ms', () {
    final page = amTopLevelPage(
      desktop: true,
      reduceMotion: false,
      pageKey: 'k',
      child: const Text('contenu'),
    ) as CustomTransitionPage<void>;

    expect(
      page.transitionDuration,
      const Duration(milliseconds: 280),
      reason: 'entrée fondu + zoom 280 ms',
    );
    expect(page.reverseTransitionDuration, const Duration(milliseconds: 200));
  });

  testWidgets('desktop : fondu + zoom avant, jamais de slide', (t) async {
    final page = amTopLevelPage(
      desktop: true,
      reduceMotion: false,
      pageKey: 'k',
      child: const Text('contenu'),
    ) as CustomTransitionPage<void>;

    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          key: const Key('transition-host'),
          builder: (context) => page.transitionsBuilder(
            context,
            const AlwaysStoppedAnimation<double>(0.5),
            kAlwaysDismissedAnimation,
            const Text('contenu'),
          ),
        ),
      ),
    );

    final host = find.byKey(const Key('transition-host'));
    final fade = t.widget<FadeTransition>(
      find.descendant(of: host, matching: find.byType(FadeTransition)).first,
    );
    expect(
      fade.opacity.value,
      Curves.easeOutCubic.transform(0.5),
      reason: 'opacité pilotée par le route, courbe ease-out-cubic',
    );
    final zoom = t.widget<ScaleTransition>(
      find.descendant(of: host, matching: find.byType(ScaleTransition)).first,
    );
    expect(
      zoom.scale.value,
      closeTo(0.97 + 0.03 * Curves.easeOutCubic.transform(0.5), 1e-9),
    );
    expect(
      find.descendant(of: host, matching: find.byType(SlideTransition)),
      findsNothing,
    );
  });

  test('reduce motion : durée nulle', () {
    final page = amTopLevelPage(
      desktop: true,
      reduceMotion: true,
      pageKey: 'k',
      child: const Text('contenu'),
    ) as CustomTransitionPage<void>;

    expect(page.transitionDuration, Duration.zero);
  });

  test('Android : MaterialPage, jamais de CustomTransitionPage', () {
    final page = amTopLevelPage(
      desktop: false,
      reduceMotion: false,
      pageKey: 'k',
      child: const Text('contenu'),
    );
    expect(page, isA<MaterialPage<void>>());
  });
}
