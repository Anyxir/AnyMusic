/// Barre de titre Windows (retour 2026-10-25, P6) — contrat de la barre
/// posée au-dessus du routeur.
///
/// La barre ne connaît QUE [WindowOps] : `window_manager` n'apparaît
/// jamais ici, le faux de poche tient le journal des appels et le flux
/// `maximizedChanged`, et le provider par défaut qui jette prouve que
/// rien d'autre ne lit la barre (« aucune barre par defaut »).
library;

import 'dart:async';

import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/app/window/window_title_bar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

/// Faux de poche : journal des appels + flux `maximizedChanged` piloté
/// par le test (aucun plugin de fenêtre n'est monté).
class FakeWindowOps implements WindowOps {
  /// Appels reçus, dans l'ordre.
  final List<String> calls = <String>[];

  final StreamController<bool> _maximizedChanged =
      StreamController<bool>.broadcast();

  bool _maximized = false;

  @override
  bool get maximized => _maximized;

  @override
  Stream<bool> get maximizedChanged => _maximizedChanged.stream;

  @override
  Future<void> close() async => calls.add('close');

  @override
  Future<void> minimize() async => calls.add('minimize');

  @override
  Future<void> startDragging() async => calls.add('startDragging');

  @override
  Future<void> toggleMaximize() async => calls.add('toggleMaximize');

  /// Pousse l'état agrandi « venu du système » (barre d'état Windows).
  void setMaximized(bool value) {
    _maximized = value;
    _maximizedChanged.add(value);
  }

  /// Ferme le flux (addTearDown) — jamais de timer ni de controller ouvert.
  void dispose() {
    _maximizedChanged.close();
  }
}

/// Monte la barre seule dans le harnais thématisé (vrais jetons), la
/// couture [WindowOps] surchargée par [ops] : `windowOpsProvider` par
/// défaut jette, donc seule l'injection rend la barre lisible.
Future<void> _pumpBar(WidgetTester tester, WindowOps ops) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [windowOpsProvider.overrideWithValue(ops)],
      child: app(Column(children: const [WindowTitleBar()])),
    ),
  );
}

void main() {
  group('barre de titre Windows', () {
    testWidgets('titre et boutons presents', (t) async {
      final ops = FakeWindowOps();
      addTearDown(ops.dispose);
      await _pumpBar(t, ops);

      expect(find.text('AnyMusic'), findsOneWidget);
      expect(
        t.getSize(find.byType(WindowTitleBar)).height,
        44,
        reason: 'hauteur de barre : jeton size44',
      );

      // Trois emplacements visibles dans l'état agrandi=false ; les quatre
      // icônes du contrat sont couvertes par « agrandir puis restaurer ».
      const visible = {
        'window-minimize': 'Réduire',
        'window-maximize': 'Agrandir',
        'window-close': 'Fermer',
      };
      for (final entry in visible.entries) {
        final target = find.byKey(Key(entry.key));
        expect(target, findsOneWidget, reason: '${entry.key} présent');
        expect(
          t.getSize(target).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'cible ≥ 44 px pour ${entry.key}',
        );
        expect(
          t.getSemantics(target).flagsCollection.isButton,
          isTrue,
          reason: 'rôle button pour ${entry.key}',
        );
        expect(
          t.getSemantics(target).label,
          contains(entry.value),
          reason: 'libellé explicite pour ${entry.key}, jamais une icône nue',
        );
      }
      expect(
        find.byKey(const Key('window-restore')),
        findsNothing,
        reason: 'la restauration ne remplace l agrandissement qu agrandi',
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('reduire', (t) async {
      final ops = FakeWindowOps();
      addTearDown(ops.dispose);
      await _pumpBar(t, ops);

      await t.tap(find.byKey(const Key('window-minimize')));
      await t.pump();

      expect(ops.calls, ['minimize']);
    });

    testWidgets('agrandir puis restaurer', (t) async {
      final ops = FakeWindowOps();
      addTearDown(ops.dispose);
      await _pumpBar(t, ops);

      await t.tap(find.byKey(const Key('window-maximize')));
      await t.pump();
      expect(ops.calls, ['toggleMaximize'], reason: 'premier appui');

      // La barre suit l'état venu du système : l'icône bascule.
      ops.setMaximized(true);
      await t.pump();
      expect(find.byKey(const Key('window-maximize')), findsNothing);
      final restore = find.byKey(const Key('window-restore'));
      expect(restore, findsOneWidget, reason: 'icône restaurer agrandi');
      expect(
        t.getSemantics(restore).label,
        contains('Restaurer'),
        reason: 'le libellé suit l état, jamais la couleur seule',
      );

      await t.tap(restore);
      await t.pump();
      expect(ops.calls, [
        'toggleMaximize',
        'toggleMaximize',
      ], reason: 'le second appui restaure par la même couture');
    });

    testWidgets('fermer', (t) async {
      final ops = FakeWindowOps();
      addTearDown(ops.dispose);
      await _pumpBar(t, ops);

      await t.tap(find.byKey(const Key('window-close')));
      await t.pump();

      expect(ops.calls, ['close']);
    });

    testWidgets('double-tap sur la barre', (t) async {
      final ops = FakeWindowOps();
      addTearDown(ops.dispose);
      await _pumpBar(t, ops);

      // Pas de `doubleTap` sur `tester.tap` (API inexistante, voir ruling) :
      // le protocole du SDK — appui, délai minimum entre les deux, appui.
      await t.tap(find.text('AnyMusic'));
      await t.pump(kDoubleTapMinTime);
      await t.tap(find.text('AnyMusic'));
      // Le `DoubleTapGestureRecognizer` laisse un timer de décompte armé
      // (ruling T5) : `pumpAndSettle` vide l'horloge avant le contrôle.
      await t.pumpAndSettle();

      expect(ops.calls, ['toggleMaximize']);
    });

    testWidgets('glisser la barre', (t) async {
      final ops = FakeWindowOps();
      addTearDown(ops.dispose);
      await _pumpBar(t, ops);

      await t.drag(find.text('AnyMusic'), const Offset(0, 40));
      // Le `DoubleTapGestureRecognizer` de la zone de titre laisse un
      // timer de décompte armé (ruling T5) : `pumpAndSettle` vide
      // l'horloge avant le contrôle.
      await t.pumpAndSettle();

      expect(ops.calls, ['startDragging']);
    });

    shellTest('aucune barre par defaut', (t) async {
      // Application complète, `AnymusicApp` SANS le drapeau : le provider
      // par défaut qui jette n'est jamais lu, la barre n'existe pas — et
      // toute la suite existante reste montée sur ce même chemin.
      await t.pumpWidget(app());
      await t.pumpAndSettle();

      expect(find.byType(WindowTitleBar), findsNothing);
      expect(t.takeException(), isNull);
    });
  });
}
