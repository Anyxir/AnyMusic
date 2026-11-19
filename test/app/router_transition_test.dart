// Transition de page bureau (rapport §5 / E-15, keyframe `page-enter`) :
// le wrapper de route Liner est une **opacité** de 200 ms `ease-out` — pas
// le slide 300 ms du thème Material. Reduced motion : durée nulle.
// Android (`desktop: false`) garde `MaterialPage`.
import 'package:anymusic/app/router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('desktop : entrée page-enter 200 ms en opacité', () {
    final page = linerTopLevelPage(
      desktop: true,
      reduceMotion: false,
      pageKey: 'k',
      child: const Text('contenu'),
    ) as CustomTransitionPage<void>;

    expect(
      page.transitionDuration,
      const Duration(milliseconds: 200),
      reason: 'page-enter 200 ms (E-15)',
    );
    expect(page.reverseTransitionDuration, const Duration(milliseconds: 200));
  });

  testWidgets('desktop : la transition est un fade, pas un slide', (t) async {
    final page = linerTopLevelPage(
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
      find.descendant(of: host, matching: find.byType(FadeTransition)),
    );
    expect(
      fade.opacity.value,
      Curves.easeOut.transform(0.5),
      reason: 'opacité pilotée par le route, courbe ease-out',
    );
    expect(
      find.descendant(of: host, matching: find.byType(SlideTransition)),
      findsNothing,
    );
  });

  test('reduce motion : durée nulle', () {
    final page = linerTopLevelPage(
      desktop: true,
      reduceMotion: true,
      pageKey: 'k',
      child: const Text('contenu'),
    ) as CustomTransitionPage<void>;

    expect(page.transitionDuration, Duration.zero);
  });

  test('Android : MaterialPage, jamais de CustomTransitionPage', () {
    final page = linerTopLevelPage(
      desktop: false,
      reduceMotion: false,
      pageKey: 'k',
      child: const Text('contenu'),
    );
    expect(page, isA<MaterialPage<void>>());
  });
}
