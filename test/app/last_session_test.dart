// Page et fenêtre enregistrées, puis rouvertes au démarrage.
import 'package:anymusic/app/last_session.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/player/presentation/player_screen.dart';
import 'package:anymusic/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/app.dart';

void main() {
  shellTest('la page affichée est enregistrée avec sa page de base', (t) async {
    await t.pumpWidget(appAt('/library'));
    await t.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter.of(t.element(find.byType(LibraryScreen)));

    await saveLastPage(prefs, router);
    expect(loadLastPage(prefs), ('/library', null));

    router.push('/player');
    await t.pumpAndSettle();
    await saveLastPage(prefs, router);
    expect(loadLastPage(prefs), ('/library', '/player'));
  });

  shellTest('au démarrage : la page rouvre et le retour ramène à la base', (
    t,
  ) async {
    await t.pumpWidget(
      appWithPlayer(
        const AnymusicApp(
          initialLocation: '/library',
          pushedLocation: '/player',
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(PlayerScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('player-back')));
    await t.pumpAndSettle();
    expect(find.byType(PlayerScreen), findsNothing);
    expect(find.byType(LibraryScreen), findsOneWidget);
  });

  testWidgets('fenêtre : enregistrée puis rendue ; un échec ne bloque pas', (
    t,
  ) async {
    const channel = MethodChannel('anymusic/window');
    final messenger = t.binding.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final placement = [true, -1900, 120, -700, 900];
    Object? restored;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getPlacement') return placement;
      restored = call.arguments;
      return null;
    });

    await restoreLastWindow(prefs);
    expect(restored, isNull, reason: 'rien d enregistré');
    await saveLastWindow(prefs);
    await restoreLastWindow(prefs);
    expect(restored, placement);

    await prefs.setString(kLastWindowPrefKey, 'illisible');
    await restoreLastWindow(prefs);
  });
}
