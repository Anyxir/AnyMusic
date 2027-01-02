// Réglages AnyMusic (rapport §7.4, E-30) : aside de 240 px listant les
// groupes, panneau de droite affichant le groupe choisi.
//
// Bureau : la disposition AnyMusic remplace la liste unique. Mobile : la liste
// existante reste (rien de cassé hors bureau).
import 'dart:ui' show Tristate;

import 'package:anymusic/features/settings/presentation/settings_screen.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app.dart';

void main() {
  late SyncConfig config;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    config = await SyncConfig.load();
  });

  Widget screen({bool desktop = true}) => ProviderScope(
    overrides: [
      syncConfigProvider.overrideWith((ref) async => config),
      syncServerProvider.overrideWith((ref) async => null),
      ...idlePlayerOverrides(),
      syncSchedulerProvider.overrideWithValue(null),
      if (desktop) ...amDesktopOverrides(),
    ],
    child: app(const SettingsScreen()),
  );

  shellTest('bureau : un aside de 240 px liste les groupes', (t) async {
    await t.pumpWidget(screen());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('am-settings-aside')), findsOneWidget);
    expect(
      t.getSize(find.byKey(const Key('am-settings-aside'))).width,
      240,
      reason: 'aside AnyMusic = 240 px',
    );
    for (final title in const [
      'Lecture',
      'Son',
      'Mini-lecteur',
      'Raccourcis clavier',
      'Apparence',
      'Synchronisation',
      'Téléchargements',
      'À propos',
    ]) {
      expect(
        find.byKey(Key('am-settings-group-$title')),
        findsOneWidget,
        reason: title,
      );
    }
    expect(t.takeException(), isNull);
  });

  shellTest('bureau : le groupe choisi s\'ouvre dans le panneau de droite', (
    t,
  ) async {
    await t.pumpWidget(screen());
    await t.pumpAndSettle();

    // Première page : la lecture.
    expect(find.byKey(const Key('sleep-30')), findsOneWidget);

    for (final (page, key) in const [
      ('Mini-lecteur', 'mini-auto-switch'),
      ('Apparence', 'appearance-panel'),
      ('Synchronisation', 'sync-enabled-switch'),
      ('Téléchargements', 'downloads-auto-switch'),
    ]) {
      await t.tap(find.byKey(Key('am-settings-group-$page')));
      await t.pumpAndSettle();
      expect(find.byKey(Key(key)), findsOneWidget, reason: page);
      expect(find.byKey(const Key('sleep-30')), findsNothing);
    }
    expect(t.takeException(), isNull);
  });

  shellTest('le groupe actif est annoncé comme sélectionné', (t) async {
    await t.pumpWidget(screen());
    await t.pumpAndSettle();

    final selected = t.getSemantics(
      find.byKey(const Key('am-settings-group-Lecture')),
    );
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(
      t
          .getSemantics(
            find.byKey(const Key('am-settings-group-Synchronisation')),
          )
          .flagsCollection
          .isSelected,
      Tristate.isFalse,
    );
    expect(t.takeException(), isNull);
  });

  shellTest('chercher un réglage ouvre la page qui le contient', (t) async {
    await t.pumpWidget(screen());
    await t.pumpAndSettle();
    final field = find.byKey(const Key('am-settings-search'));

    await t.enterText(field, 'luminosite');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('appearance-panel')), findsOneWidget);
    expect(find.byKey(const Key('am-settings-group-Lecture')), findsNothing);

    await t.enterText(field, 'zzz');
    await t.pumpAndSettle();
    expect(find.text('Aucun réglage trouvé.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('mobile : la liste existante reste, aucun aside', (t) async {
    await t.pumpWidget(screen(desktop: false));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('am-settings-aside')), findsNothing);
    expect(find.text('Téléchargements'), findsOneWidget);
    expect(find.byKey(const Key('downloads-auto-switch')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final desktop in [true, false]) {
    shellTest('${desktop ? 'bureau' : 'mobile'} : signature tout en bas', (
      t,
    ) async {
      await t.pumpWidget(screen(desktop: desktop));
      await t.pumpAndSettle();
      if (desktop) {
        await t.tap(find.byKey(const Key('am-settings-group-À propos')));
        await t.pumpAndSettle();
      }

      final signature = find.text('By Anyxir');
      await t.scrollUntilVisible(
        signature,
        250,
        scrollable: desktop
            ? find.byType(Scrollable).last
            : find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();

      expect(
        t.getTopLeft(signature).dy,
        greaterThan(t.getBottomLeft(find.textContaining('AnyMusic : ')).dy),
      );
      expect(t.takeException(), isNull);
    });
  }
}
