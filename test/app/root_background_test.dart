// Tests du montage racine du fond LinerPageBackground (design refonte 2026-11-16) :
// _RootLinerBackground monté dans le builder de MaterialApp.router, et
// background: des GlassScaffold opaques remplacé par LinerPageBackground.
//
// Chaque test demonte l'arbre en fin de parcours : le watch Drift de la
// playlist racine planifie un timer de fermeture au démontage, qui doit
// s'exécuter avant le controle de fin de test (« !timersPending »).
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/shared/widgets/liner_page_background.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../helpers/app.dart';

/// [testWidgets] + demontage de l'arbre en fin de test : le timer Drift du
/// watch de la playlist racine s execute avant le controle de fin de test.
void bgTest(String description, Future<void> Function(WidgetTester t) body) {
  testWidgets(description, (t) async {
    Object? bodyError;
    StackTrace? bodyStack;
    try {
      await body(t);
    } catch (error, stack) {
      bodyError = error;
      bodyStack = stack;
    }
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(milliseconds: 10));
    if (bodyError != null) Error.throwWithStackTrace(bodyError, bodyStack!);
  });
}

void main() {
  group('Montage racine du fond LinerPageBackground', () {
    bgTest("appAt('/playlists') : LinerPageBackground monte a la racine", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/playlists'));
      await tester.pumpAndSettle();
      // Le fond racine + celui du GlassScaffold = 2 instances
      expect(find.byType(LinerPageBackground), findsWidgets);
    });

    bgTest("appAt('/settings') : fond neutre monte", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/settings'));
      await tester.pumpAndSettle();
      expect(find.byType(LinerPageBackground), findsWidgets);
    });
  });

  group('GlassScaffold background remplacé par LinerPageBackground', () {
    bgTest("detail de playlist : background du GlassScaffold = LinerPageBackground", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/playlist/test-id'));
      await tester.pumpAndSettle();
      final glassScaffoldFinder = find.descendant(
        of: find.byType(PlaylistDetailScreen),
        matching: find.byType(GlassScaffold),
      );
      expect(glassScaffoldFinder, findsOneWidget);
      final glassScaffold = tester.widget<GlassScaffold>(glassScaffoldFinder);
      expect(glassScaffold.background, isA<LinerPageBackground>());
    });

    bgTest("ecran lecteur : background du GlassScaffold = LinerPageBackground (neutre)", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/player'));
      await tester.pumpAndSettle();
      final glassScaffoldFinder = find.descendant(
        of: find.byType(PlayerScreen),
        matching: find.byType(GlassScaffold),
      );
      expect(glassScaffoldFinder, findsOneWidget);
      final glassScaffold = tester.widget<GlassScaffold>(glassScaffoldFinder);
      expect(glassScaffold.background, isA<LinerPageBackground>());
    });

    bgTest("fiche artiste : background du GlassScaffold = LinerPageBackground", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/artist/test-id'));
      await tester.pumpAndSettle();
      final glassScaffoldFinder = find.descendant(
        of: find.byType(ArtistScreen),
        matching: find.byType(GlassScaffold),
      );
      expect(glassScaffoldFinder, findsOneWidget);
      final glassScaffold = tester.widget<GlassScaffold>(glassScaffoldFinder);
      expect(glassScaffold.background, isA<LinerPageBackground>());
    });
  });
}
