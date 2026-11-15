// Réglages Liner (rapport §7.4, E-30) : aside de 240 px listant les
// groupes, panneau de droite affichant le groupe choisi.
//
// Bureau : la disposition Liner remplace la liste unique. Mobile : la liste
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
      syncSchedulerProvider.overrideWithValue(null),
      if (desktop) ...linerDesktopOverrides(),
    ],
    child: app(const SettingsScreen()),
  );

  shellTest('bureau : un aside de 240 px liste les groupes', (t) async {
    await t.pumpWidget(screen());
    await t.pumpAndSettle();

    expect(find.byKey(const Key('liner-settings-aside')), findsOneWidget);
    expect(
      t.getSize(find.byKey(const Key('liner-settings-aside'))).width,
      240,
      reason: 'aside Liner = 240 px',
    );
    for (final title in const [
      'Téléchargements',
      'Activation',
      'Cet appareil',
      'Appairage',
      'Synchronisation',
      'À propos',
    ]) {
      expect(
        find.byKey(Key('liner-settings-group-$title')),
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

    // Premier groupe : les téléchargements.
    expect(find.byKey(const Key('downloads-auto-switch')), findsOneWidget);

    await t.tap(find.byKey(const Key('liner-settings-group-Appairage')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('downloads-auto-switch')), findsNothing);
    expect(find.text('Appareil associé'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('le groupe actif est annoncé comme sélectionné', (t) async {
    await t.pumpWidget(screen());
    await t.pumpAndSettle();

    final selected = t.getSemantics(
      find.byKey(const Key('liner-settings-group-Téléchargements')),
    );
    expect(selected.flagsCollection.isSelected, Tristate.isTrue);
    expect(
      t
          .getSemantics(
            find.byKey(const Key('liner-settings-group-Activation')),
          )
          .flagsCollection
          .isSelected,
      Tristate.isFalse,
    );
    expect(t.takeException(), isNull);
  });

  shellTest('mobile : la liste existante reste, aucun aside', (t) async {
    await t.pumpWidget(screen(desktop: false));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('liner-settings-aside')), findsNothing);
    expect(find.text('Téléchargements'), findsOneWidget);
    expect(find.byKey(const Key('downloads-auto-switch')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
