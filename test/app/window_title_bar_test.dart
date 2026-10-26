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
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/utils/fade.dart';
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

/// Monte la barre **sans aucun ancêtre Overlay**, à l'image de son
/// emplacement réel : dans le `builder` de `MaterialApp.router`, en frère
/// du routeur (le Navigator — porteur de l'Overlay — est le `child`
/// étendu à côté, jamais au-dessus de la barre).
///
/// C'est la condition qui casse un `IconButton(tooltip:)` : `Tooltip`
/// exige un `Overlay`, absent ici (retour 2026-10-26). Le **thème réel**
/// AnyMusic est posé (jetons lus par `AnymusicTokens.of`) mais par un
/// simple `Theme`, pas un `MaterialApp` : aucun routeur, donc aucun
/// Overlay. [Material] de transparence est présent — c'est l'exigence de
/// l'`InkWell`, pas celle du `Tooltip`.
Future<void> _pumpBarSansOverlay(WidgetTester tester, WindowOps ops) {
  return tester.pumpWidget(
    ProviderScope(
      overrides: [windowOpsProvider.overrideWithValue(ops)],
      child: Theme(
        data: buildAnymusicTheme(AnymusicAppearance.standard),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Material(
            type: MaterialType.transparency,
            child: Column(children: const [WindowTitleBar()]),
          ),
        ),
      ),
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

      // La réduction est animée : le fondu précède l'appel réel.
      expect(ops.calls, isEmpty, reason: 'la réduction attend la fin du fondu');

      await t.pump(const Duration(milliseconds: 300));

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

      // La fermeture est animée : le fondu précède l'appel réel.
      expect(ops.calls, isEmpty, reason: 'la fermeture attend la fin du fondu');

      await t.pump(const Duration(milliseconds: 300));

      expect(ops.calls, ['close']);
    });

    // Retour 2026-10-26 : les 3 boutons étaient MORTS en production.
    // Cause : `IconButton(tooltip:)` crée un `Tooltip` qui exige un
    // ancêtre `Overlay`. La barre vit dans le `builder` AU-DESSUS du
    // routeur — or le routeur (Navigator) porte l'Overlay, la barre est
    // son FRÈRE : sans Overlay. En debug l'assertion casse les boutons,
    // en release l'Overlay.of() du tooltip lève au tap. Le double-clic
    // marchait (pas de tooltip). On prouve ici le contrat réel : les
    // boutons doivent répondre SANS Overlay.
    testWidgets('les boutons repondent sans ancetre Overlay', (t) async {
      final ops = FakeWindowOps();
      addTearDown(ops.dispose);
      await _pumpBarSansOverlay(t, ops);

      // Aucun montage ne doit lever (Tooltip sans Overlay = exception
      // au build en debug).
      expect(t.takeException(), isNull, reason: 'montage sans Overlay');

      await t.tap(find.byKey(const Key('window-minimize')));
      await t.pump();
      // La réduction est animée : le fondu précède l'appel réel.
      await t.pump(const Duration(milliseconds: 300));
      expect(ops.calls, ['minimize'], reason: 'reduire repond sans Overlay');

      await t.tap(find.byKey(const Key('window-maximize')));
      await t.pump();
      expect(ops.calls, [
        'minimize',
        'toggleMaximize',
      ], reason: 'agrandir repond sans Overlay');

      await t.tap(find.byKey(const Key('window-close')));
      await t.pump();
      // La fermeture est animée : le fondu précède l'appel réel.
      await t.pump(const Duration(milliseconds: 300));
      expect(ops.calls, [
        'minimize',
        'toggleMaximize',
        'close',
      ], reason: 'fermer repond sans Overlay');

      expect(t.takeException(), isNull);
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

  group('animation de dimension', () {
    test('nombre de frames et bornes', () {
      final from = Rect.fromLTWH(0, 0, 100, 100);
      final to = Rect.fromLTWH(0, 0, 200, 200);
      final frames = windowAnimationFrames(from, to, 10);

      expect(frames.length, 10, reason: 'nombre de frames demandé');
      expect(
        frames.last,
        to,
        reason: 'la dernière frame est exactement la cible',
      );
      expect(
        frames.first.width,
        greaterThan(from.width),
        reason: 'la première frame est déjà en mouvement',
      );
      expect(
        frames.first.width,
        lessThan(to.width),
        reason: 'mais pas encore arrivée à la cible',
      );
    });

    test('interpolation monotone (ease-out)', () {
      final from = Rect.fromLTWH(0, 0, 100, 100);
      final to = Rect.fromLTWH(0, 0, 300, 300);
      final frames = windowAnimationFrames(from, to, 8);

      for (var i = 1; i < frames.length; i++) {
        expect(
          frames[i].width,
          greaterThan(frames[i - 1].width),
          reason: 'frame $i strictement plus large que ${i - 1}',
        );
      }
    });

    test('ease-out : rapide au début, lent à la fin', () {
      final from = Rect.fromLTWH(0, 0, 0, 0);
      final to = Rect.fromLTWH(0, 0, 100, 100);
      final frames = windowAnimationFrames(from, to, 10);

      final firstDelta = frames[0].width - from.width;
      final lastDelta = to.width - frames[8].width;
      expect(
        firstDelta,
        greaterThan(lastDelta),
        reason: 'ease-out : le premier pas est plus grand que le dernier',
      );
    });
  });

  group('toggleMaximizeBounds', () {
    // Bug 2026-10-26 : maximize()/unmaximize() réinitialisent WS_CAPTION +
    // WS_THICKFRAME → cadre natif visible pendant l'animation. Le fix
    // supprime ces appels : la décision est une fonction pure.

    test('agrandir : cible = écran, restoreBounds = position actuelle', () {
      final current = Rect.fromLTWH(100, 100, 800, 600);
      final screen = Rect.fromLTWH(0, 0, 1920, 1080);
      final result = toggleMaximizeBounds(
        current: current,
        maximized: false,
        screenBounds: screen,
        restoreBounds: Rect.zero,
      );

      expect(result.target, screen, reason: 'la cible est l écran entier');
      expect(
        result.restoreBounds,
        current,
        reason: 'la position actuelle est mémorisée',
      );
      expect(result.newMaximized, isTrue, reason: 'on passe en agrandie');
    });

    test('restaurer : cible = restoreBounds mémorisées', () {
      final current = Rect.fromLTWH(0, 0, 1920, 1080);
      final restore = Rect.fromLTWH(100, 100, 800, 600);
      final screen = Rect.fromLTWH(0, 0, 1920, 1080);
      final result = toggleMaximizeBounds(
        current: current,
        maximized: true,
        screenBounds: screen,
        restoreBounds: restore,
      );

      expect(
        result.target,
        restore,
        reason: 'la cible est la position mémorisée',
      );
      expect(result.newMaximized, isFalse, reason: 'on repasse en restaurée');
    });

    test('restaurer sans mémorisation : cible = écran/4 centré', () {
      final current = Rect.fromLTWH(0, 0, 1920, 1080);
      final screen = Rect.fromLTWH(0, 0, 1920, 1080);
      final result = toggleMaximizeBounds(
        current: current,
        maximized: true,
        screenBounds: screen,
        restoreBounds: Rect.zero,
      );

      expect(
        result.target.width,
        closeTo(480, 1),
        reason: 'largeur de repli = écran/4',
      );
      expect(
        result.target.center.dx,
        closeTo(960, 1),
        reason: 'centré horizontalement',
      );
      expect(
        result.target.center.dy,
        closeTo(540, 1),
        reason: 'centré verticalement',
      );
    });
  });

  group('fadeVolumeFrames', () {
    // Retour 2026-10-26 : fondu audio sur pause/play/changement de piste.
    // Courbe quadratique t² : l'oreille perçoit logarithmiquement, une
    // linéaire s'entend en saccades (grésillements).

    test('fondu de 0 à 100 en 5 étapes, quadratique', () {
      final frames = fadeVolumeFrames(from: 0, to: 100, steps: 5);

      expect(frames.length, 5, reason: 'nombre d étapes demandé');
      expect(frames.first, 0, reason: 'départ à 0');
      expect(frames.last, 100, reason: 'arrivée à 100');
      for (var i = 1; i < frames.length; i++) {
        expect(
          frames[i],
          greaterThan(frames[i - 1]),
          reason: 'monotone croissant (fondu entrant)',
        );
      }
      // Courbe t² : le premier pas est plus petit qu'un pas linéaire
      // (lent au départ, rapide à la fin).
      expect(
        frames[1],
        lessThan(25),
        reason: 'courbe quadratique : premier pas < linéaire (25)',
      );
    });

    test('fondu de 100 à 0 en 5 étapes (sortant)', () {
      final frames = fadeVolumeFrames(from: 100, to: 0, steps: 5);

      expect(frames.first, 100, reason: 'départ à 100');
      expect(frames.last, 0, reason: 'arrivée à 0');
      for (var i = 1; i < frames.length; i++) {
        expect(
          frames[i],
          lessThan(frames[i - 1]),
          reason: 'monotone décroissant (fondu sortant)',
        );
      }
    });

    test('une seule étape = valeur cible', () {
      final frames = fadeVolumeFrames(from: 0, to: 100, steps: 1);
      expect(frames, [100], reason: 'une étape = directement la cible');
    });
  });
}
