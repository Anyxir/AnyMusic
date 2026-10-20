import 'package:anymusic/features/home/presentation/home_screen.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/search/presentation/search_screen.dart';
import 'package:anymusic/features/settings/presentation/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

void main() {
  testWidgets('navigation entre les 4 branches conserve la branche', (t) async {
    await t.pumpWidget(app());
    expect(find.byType(HomeScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('nav-library')));
    await t.pumpAndSettle();
    expect(find.byType(LibraryScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('nav-home')));
    await t.pumpAndSettle();
    expect(
      find.byType(HomeScreen),
      findsOneWidget,
    ); // retour possible, branche conservée
  });

  testWidgets('route inconnue -> 404 lisible + retour accueil', (t) async {
    await t.pumpWidget(appAt('/route-inconnue'));
    expect(find.text('Page introuvable'), findsOneWidget);
    await t.tap(find.byKey(const Key('back-home')));
    await t.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('sous Windows : bouton « Retour à l accueil » du 404 >= 44 px', (
    t,
  ) async {
    // Fix-round T6 : `tapTargetSize: padded` seul mesure 40 px sous Windows
    // (densité compacte −8), sous le plancher de 44 — même défaut que le
    // bouton « Réessayer » du StateView (rouge : t6fix-cycle1-red.txt).
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await t.pumpWidget(appAt('/route-inconnue'));
      expect(
        t.getSize(find.byKey(const Key('back-home'))).shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'retour à l’accueil ≥ 44 px sous Windows',
      );
      expect(t.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'les 4 cibles de navigation font >= 44 px et portent une Semantics',
    (t) async {
      await t.pumpWidget(app());
      for (final k in [
        'nav-home',
        'nav-search',
        'nav-library',
        'nav-settings',
      ]) {
        final f = find.byKey(Key(k));
        expect(t.getSize(f).height, greaterThanOrEqualTo(44), reason: k);
        expect(t.getSemantics(f), isNotNull, reason: k);
      }
    },
  );

  testWidgets('les 4 branches sont atteignables, sans débordement', (t) async {
    await t.pumpWidget(app());
    final targets = <String, Type>{
      'nav-search': SearchScreen,
      'nav-library': LibraryScreen,
      'nav-settings': SettingsScreen,
      'nav-home': HomeScreen,
    };
    for (final target in targets.entries) {
      await t.tap(find.byKey(Key(target.key)));
      await t.pumpAndSettle();
      expect(find.byType(target.value), findsOneWidget, reason: target.key);
      expect(
        t.takeException(),
        isNull,
        reason: 'débordement sur ${target.key}',
      );
    }
  });

  testWidgets('deep link: chaque chemin ouvre directement son écran', (
    t,
  ) async {
    final routes = <String, Type>{
      '/': HomeScreen,
      '/search': SearchScreen,
      '/library': LibraryScreen,
      '/settings': SettingsScreen,
    };
    for (final route in routes.entries) {
      await t.pumpWidget(appAt(route.key));
      await t.pumpAndSettle();
      expect(find.byType(route.value), findsOneWidget, reason: route.key);
      expect(t.takeException(), isNull, reason: route.key);
    }
  });
}
