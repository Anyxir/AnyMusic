// Tests du montage racine du fond LinerPageBackground (design refonte 2026-11-16) :
// _RootLinerBackground monté dans le builder de MaterialApp.router, et
// background: des GlassScaffold opaques remplacé par LinerPageBackground.
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/shared/widgets/liner_page_background.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../helpers/app.dart';

void main() {
  group('Montage racine du fond LinerPageBackground', () {
    testWidgets("appAt('/playlists') : LinerPageBackground monte a la racine", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/playlists'));
      await tester.pumpAndSettle();
      // Le fond racine + celui du GlassScaffold = 2 instances
      expect(find.byType(LinerPageBackground), findsWidgets);
    });

    testWidgets("appAt('/settings') : fond neutre monte", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/settings'));
      await tester.pumpAndSettle();
      expect(find.byType(LinerPageBackground), findsWidgets);
    });
  });

  group('GlassScaffold background remplacé par LinerPageBackground', () {
    testWidgets("detail de playlist : background du GlassScaffold = LinerPageBackground", (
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

    testWidgets("ecran lecteur : background du GlassScaffold = LinerPageBackground (neutre)", (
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

    testWidgets("fiche artiste : background du GlassScaffold = LinerPageBackground", (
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