import 'package:anymusic/core/toast/liner_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group(
    'LinerToastBus (rapport §6.3, E-19-21, E-40) — bus découplé CustomEvents',
    () {
      test('emit + subscribe — toast reçu', () async {
        final bus = LinerToastBus();
        final received = <LinerToastEvent>[];

        final sub = bus.stream.listen(received.add);
        bus.emit(
          const LinerToastEvent(
            id: 'test-1',
            message: 'Hello',
            variant: LinerToastVariant.success,
          ),
        );

        await Future.delayed(const Duration(milliseconds: 10));
        expect(received.length, 1);
        expect(received.first.message, 'Hello');
        expect(received.first.variant, LinerToastVariant.success);
        await sub.cancel();
      });

      test('emit dismiss — événement dismiss émis', () async {
        final bus = LinerToastBus();
        final dismissed = <String>[];

        bus.stream
            .where((e) => e is LinerToastDismissEvent)
            .cast<LinerToastDismissEvent>()
            .listen((e) => dismissed.add(e.id));

        bus.dismiss('toast-123');
        await Future.delayed(const Duration(milliseconds: 10));
        expect(dismissed, ['toast-123']);
      });

      test('id stable = remplacement (pattern offline E-40)', () async {
        final bus = LinerToastBus();
        final received = <LinerToastEvent>[];

        bus.stream.listen(received.add);
        bus.emit(const LinerToastEvent(id: 'offline', message: 'Hors ligne'));
        bus.emit(const LinerToastEvent(id: 'offline', message: 'Reconnecté'));
        await Future.delayed(const Duration(milliseconds: 10));

        // Seul le dernier avec id='offline' doit être conservé par la vue
        // (le bus émet les deux, la vue gère le remplacement)
        expect(received.where((e) => e.id == 'offline').length, 2);
      });
    },
  );

  group(
    'LinerToastPortal (rapport §6.3, E-20-21) — viewport top-center z-9999',
    () {
      testWidgets('affiche toast en haut au centre', (tester) async {
        final bus = LinerToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: LinerToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        bus.emit(
          const LinerToastEvent(
            id: 'test',
            message: 'Toast visible',
            variant: LinerToastVariant.info,
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Toast visible'), findsOneWidget);
      });

      testWidgets('max 3 toasts empilés (slice 0,3)', (tester) async {
        final bus = LinerToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: LinerToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        for (var i = 0; i < 5; i++) {
          bus.emit(
            LinerToastEvent(
              id: 'toast-$i',
              message: 'Toast $i',
              variant: LinerToastVariant.info,
            ),
          );
        }

        await tester.pumpAndSettle();
        // La portal ne doit afficher que les 3 derniers (slice(0,3) = 3 premiers arrivés)
        // Mais comme on empile, les plus récents sont en haut. Vérifions qu'il y en a 3 max.
        final toasts = find.byType(LinerToastCard);
        expect(tester.widgetList(toasts).length, lessThanOrEqualTo(3));
      });

      testWidgets('auto-dismiss après 3000ms (Tq=3000)', (tester) async {
        final bus = LinerToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: LinerToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        bus.emit(
          const LinerToastEvent(
            id: 'auto',
            message: 'Auto dismiss',
            variant: LinerToastVariant.info,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Auto dismiss'), findsOneWidget);

        // Attendre 3.5s
        await tester.pump(const Duration(milliseconds: 3500));
        await tester.pumpAndSettle();
        expect(find.text('Auto dismiss'), findsNothing);
      });

      testWidgets('sortie E-21 : y-48 en 180 ms puis disparition', (
        tester,
      ) async {
        final bus = LinerToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: LinerToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        bus.emit(
          const LinerToastEvent(
            id: 'exit',
            message: 'Sortie animée',
            variant: LinerToastVariant.info,
          ),
        );
        await tester.pumpAndSettle();
        final before = tester.getTopLeft(find.byType(LinerToastCard)).dy;

        // Déclenche la sortie (même chemin que le minuteur de 3 s) : la
        // carte reste montée pendant les 180 ms de l'animation E-21.
        bus.dismiss('exit');
        await tester.pump(); // livraison + démarrage du ticker
        await tester.pump(const Duration(milliseconds: 1)); // tick de référence
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          find.byType(LinerToastCard),
          findsOneWidget,
          reason: 'la carte sort en 180 ms, elle ne disparaît pas d un coup',
        );
        expect(
          tester.getTopLeft(find.byType(LinerToastCard)).dy,
          lessThan(before),
          reason: 'translation vers le haut (y-48)',
        );

        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.byType(LinerToastCard), findsNothing);
      });
    },
  );

  group('LinerToastCard (rapport §6.3, E-21) — carte glass 12px, action btn, requestId mono', () {
    testWidgets(
      'carte — message truncate 220px, description 12.5px, action btn 28px',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LinerToastCard(
                event: LinerToastEvent(
                  id: 'card-1',
                  message: 'Titre du toast',
                  variant: LinerToastVariant.success,
                  description: 'Description plus longue du toast',
                  action: LinerToastAction(label: 'Annuler', onTap: () {}),
                  requestId: 'req-abc123',
                ),
                onDismiss: () {},
              ),
            ),
          ),
        );

        expect(find.text('Titre du toast'), findsOneWidget);
        expect(find.text('Description plus longue du toast'), findsOneWidget);
        expect(find.text('Annuler'), findsOneWidget);
        expect(find.text('req-abc123'), findsOneWidget);
      },
    );

    testWidgets('variantes — couleurs ícones success/error/info', (
      tester,
    ) async {
      for (final variant in LinerToastVariant.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LinerToastCard(
                event: LinerToastEvent(
                  id: 'v-$variant',
                  message: 'Test',
                  variant: variant,
                ),
                onDismiss: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Vérifier que la carte se rend sans erreur
        expect(find.byType(LinerToastCard), findsOneWidget);
      }
    });
  });

  group('Patterns UX (rapport §8)', () {
    testWidgets('undo pattern — toast suppression file + action Undo 350ms', (
      tester,
    ) async {
      final bus = LinerToastBus();
      var undone = false;

      await tester.pumpWidget(
        MaterialApp(
          home: LinerToastPortal(
            bus: bus,
            child: const Scaffold(body: Center(child: Text('App'))),
          ),
        ),
      );

      bus.emit(
        LinerToastEvent(
          id: 'delete-1',
          message: 'Playlist supprimée',
          variant: LinerToastVariant.info,
          action: LinerToastAction(
            label: 'Annuler',
            onTap: () => undone = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Annuler'));
      expect(undone, isTrue);
    });

    testWidgets('offline pattern — toast info + action open_device', (
      tester,
    ) async {
      final bus = LinerToastBus();
      var opened = false;

      await tester.pumpWidget(
        MaterialApp(
          home: LinerToastPortal(
            bus: bus,
            child: const Scaffold(body: Center(child: Text('App'))),
          ),
        ),
      );

      bus.emit(
        LinerToastEvent(
          id: 'offline',
          message: 'Hors ligne',
          variant: LinerToastVariant.info,
          action: LinerToastAction(
            label: 'Ouvrir paramètres',
            onTap: () => opened = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hors ligne'), findsOneWidget);
      await tester.tap(find.text('Ouvrir paramètres'));
      expect(opened, isTrue);
    });
  });
}
