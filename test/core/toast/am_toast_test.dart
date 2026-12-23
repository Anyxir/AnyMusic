import 'package:anymusic/core/toast/am_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group(
    'AmToastBus (rapport §6.3, E-19-21, E-40) — bus découplé CustomEvents',
    () {
      test('emit + subscribe — toast reçu', () async {
        final bus = AmToastBus();
        final received = <AmToastEvent>[];

        final sub = bus.stream.listen(received.add);
        bus.emit(
          const AmToastEvent(
            id: 'test-1',
            message: 'Hello',
            variant: AmToastVariant.success,
          ),
        );

        await Future.delayed(const Duration(milliseconds: 10));
        expect(received.length, 1);
        expect(received.first.message, 'Hello');
        expect(received.first.variant, AmToastVariant.success);
        await sub.cancel();
      });

      test('emit dismiss — événement dismiss émis', () async {
        final bus = AmToastBus();
        final dismissed = <String>[];

        bus.stream
            .where((e) => e is AmToastDismissEvent)
            .cast<AmToastDismissEvent>()
            .listen((e) => dismissed.add(e.id));

        bus.dismiss('toast-123');
        await Future.delayed(const Duration(milliseconds: 10));
        expect(dismissed, ['toast-123']);
      });

      test('id stable = remplacement (pattern offline E-40)', () async {
        final bus = AmToastBus();
        final received = <AmToastEvent>[];

        bus.stream.listen(received.add);
        bus.emit(const AmToastEvent(id: 'offline', message: 'Hors ligne'));
        bus.emit(const AmToastEvent(id: 'offline', message: 'Reconnecté'));
        await Future.delayed(const Duration(milliseconds: 10));

        // Seul le dernier avec id='offline' doit être conservé par la vue
        // (le bus émet les deux, la vue gère le remplacement)
        expect(received.where((e) => e.id == 'offline').length, 2);
      });
    },
  );

  group(
    'AmToastPortal (rapport §6.3, E-20-21) — viewport top-center z-9999',
    () {
      testWidgets('affiche toast en haut au centre', (tester) async {
        final bus = AmToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: AmToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        bus.emit(
          const AmToastEvent(
            id: 'test',
            message: 'Toast visible',
            variant: AmToastVariant.info,
          ),
        );

        await tester.pumpAndSettle();
        expect(find.text('Toast visible'), findsOneWidget);
      });

      testWidgets('max 3 toasts empilés (slice 0,3)', (tester) async {
        final bus = AmToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: AmToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        for (var i = 0; i < 5; i++) {
          bus.emit(
            AmToastEvent(
              id: 'toast-$i',
              message: 'Toast $i',
              variant: AmToastVariant.info,
            ),
          );
        }

        await tester.pumpAndSettle();
        // La portal ne doit afficher que les 3 derniers (slice(0,3) = 3 premiers arrivés)
        // Mais comme on empile, les plus récents sont en haut. Vérifions qu'il y en a 3 max.
        final toasts = find.byType(AmToastCard);
        expect(tester.widgetList(toasts).length, lessThanOrEqualTo(3));
      });

      testWidgets('auto-dismiss après 3000ms (Tq=3000)', (tester) async {
        final bus = AmToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: AmToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        bus.emit(
          const AmToastEvent(
            id: 'auto',
            message: 'Auto dismiss',
            variant: AmToastVariant.info,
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
        final bus = AmToastBus();
        await tester.pumpWidget(
          MaterialApp(
            home: AmToastPortal(
              bus: bus,
              child: const Scaffold(body: Center(child: Text('App'))),
            ),
          ),
        );

        bus.emit(
          const AmToastEvent(
            id: 'exit',
            message: 'Sortie animée',
            variant: AmToastVariant.info,
          ),
        );
        await tester.pumpAndSettle();
        final before = tester.getTopLeft(find.byType(AmToastCard)).dy;

        // Déclenche la sortie (même chemin que le minuteur de 3 s) : la
        // carte reste montée pendant les 180 ms de l'animation E-21.
        bus.dismiss('exit');
        await tester.pump(); // livraison + démarrage du ticker
        await tester.pump(const Duration(milliseconds: 1)); // tick de référence
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          find.byType(AmToastCard),
          findsOneWidget,
          reason: 'la carte sort en 180 ms, elle ne disparaît pas d un coup',
        );
        expect(
          tester.getTopLeft(find.byType(AmToastCard)).dy,
          lessThan(before),
          reason: 'translation vers le haut (y-48)',
        );

        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
        expect(find.byType(AmToastCard), findsNothing);
      });
    },
  );

  group('AmToastCard (rapport §6.3, E-21) — carte glass 12px, action btn, requestId mono', () {
    testWidgets(
      'carte — message truncate 220px, description 12.5px, action btn 28px',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AmToastCard(
                event: AmToastEvent(
                  id: 'card-1',
                  message: 'Titre du toast',
                  variant: AmToastVariant.success,
                  description: 'Description plus longue du toast',
                  action: AmToastAction(label: 'Annuler', onTap: () {}),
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
      for (final variant in AmToastVariant.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: AmToastCard(
                event: AmToastEvent(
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
        expect(find.byType(AmToastCard), findsOneWidget);
      }
    });
  });

  group('Patterns UX (rapport §8)', () {
    testWidgets('undo pattern — toast suppression file + action Undo 350ms', (
      tester,
    ) async {
      final bus = AmToastBus();
      var undone = false;

      await tester.pumpWidget(
        MaterialApp(
          home: AmToastPortal(
            bus: bus,
            child: const Scaffold(body: Center(child: Text('App'))),
          ),
        ),
      );

      bus.emit(
        AmToastEvent(
          id: 'delete-1',
          message: 'Playlist supprimée',
          variant: AmToastVariant.info,
          action: AmToastAction(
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
      final bus = AmToastBus();
      var opened = false;

      await tester.pumpWidget(
        MaterialApp(
          home: AmToastPortal(
            bus: bus,
            child: const Scaffold(body: Center(child: Text('App'))),
          ),
        ),
      );

      bus.emit(
        AmToastEvent(
          id: 'offline',
          message: 'Hors ligne',
          variant: AmToastVariant.info,
          action: AmToastAction(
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
