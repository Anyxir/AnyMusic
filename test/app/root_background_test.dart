// Tests du montage racine du fond AmPageBackground (design refonte 2026-11-16) :
// _RootAmBackground monté dans le builder de MaterialApp.router, seul fond
// de l'app : les écrans restent transparents.
//
// Chaque test demonte l'arbre en fin de parcours : le watch Drift de la
// playlist racine planifie un timer de fermeture au démontage, qui doit
// s'exécuter avant le controle de fin de test (« !timersPending »).
import 'package:anymusic/features/artist/presentation/artist_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/shared/widgets/am_page_background.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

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
  group('Montage racine du fond AmPageBackground', () {
    bgTest("appAt('/playlists') : AmPageBackground monte a la racine", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/playlists'));
      await tester.pumpAndSettle();
      expect(find.byType(AmPageBackground), findsOneWidget);
    });

    bgTest("appAt('/settings') : fond neutre monte", (
      tester,
    ) async {
      await tester.pumpWidget(appAt('/settings'));
      await tester.pumpAndSettle();
      expect(find.byType(AmPageBackground), findsWidgets);
    });
  });

  for (final (path, screen) in [
    ('/playlist/test-id', PlaylistDetailScreen),
    ('/player', PlayerScreen),
    ('/artist/test-id', ArtistScreen),
  ]) {
    bgTest('$path : transparent, seul le fond racine peint', (tester) async {
      await tester.pumpWidget(appAt(path));
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsOneWidget);
      expect(find.byType(AmPageBackground), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(screen),
          matching: find.byType(AmPageBackground),
        ),
        findsNothing,
      );
    });
  }
}
