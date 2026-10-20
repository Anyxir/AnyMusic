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

  Widget screen() => ProviderScope(
    overrides: [
      syncConfigProvider.overrideWith((ref) async => config),
      syncServerProvider.overrideWith((ref) async => null),
      syncSchedulerProvider.overrideWithValue(null),
    ],
    child: app(const SettingsScreen()),
  );

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('affiche les trois panneaux et l identifiant local', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    expect(find.text('Synchronisation locale'), findsOneWidget);
    expect(find.text('Activer la synchronisation'), findsOneWidget);
    expect(find.text('Cet appareil'), findsOneWidget);
    expect(find.text('Appareil associé'), findsOneWidget);

    final id = tester.widget<SelectableText>(
      find.byKey(const Key('sync-device-id')),
    );
    expect(id.data, config.deviceId);
    expect(config.deviceId, isNotEmpty);

    await scrollTo(tester, find.byKey(const Key('sync-library-note')));
    expect(find.text('Synchronisation'), findsOneWidget);
  });

  testWidgets('synchroniser maintenant est désactivé sans appareil associé', (
    tester,
  ) async {
    await config.setEnabled(true);
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('sync-now-button')));
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('sync-now-button')),
    );
    expect(button.onPressed, isNull);
    expect(
      find.text('Associez d’abord un appareil pour synchroniser.'),
      findsOneWidget,
    );
  });

  testWidgets('désactivée : le bouton reste inactif et l écran le dit', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('sync-disabled-hint')));
    expect(find.byKey(const Key('sync-disabled-hint')), findsOneWidget);

    final button = tester.widget<FilledButton>(
      find.byKey(const Key('sync-now-button')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('une adresse invalide est refusée sans appel réseau', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('sync-ip-field')),
      'http://192.168.1.42',
    );
    await scrollTo(tester, find.byKey(const Key('sync-pair-button')));
    await tester.ensureVisible(find.byKey(const Key('sync-pair-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sync-pair-button')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sync-pair-error')), findsOneWidget);
    expect(
      find.text('Adresse invalide : entrez une IPv4, sans http://.'),
      findsOneWidget,
    );
    expect(config.hasPairedDevice, isFalse);
  });

  testWidgets('activer la synchronisation persiste le réglage', (tester) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    expect(config.enabled, isFalse);
    await tester.tap(find.byKey(const Key('sync-enabled-switch')));
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('sync_enabled'), isTrue);
    expect(config.enabled, isTrue);
  });

  testWidgets('un appareil associé affiche son adresse et peut être dissocié', (
    tester,
  ) async {
    await config.setEnabled(true);
    await config.pairWithDevice('192.168.1.42', 'dev-b');
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sync-paired-ip')), findsOneWidget);
    expect(find.text('Adresse : 192.168.1.42'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('sync-now-button')));
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('sync-now-button')),
    );
    expect(button.onPressed, isNotNull);

    await scrollTo(tester, find.byKey(const Key('sync-unpair-button')));
    await tester.ensureVisible(find.byKey(const Key('sync-unpair-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sync-unpair-button')));
    await tester.pumpAndSettle();

    expect(config.hasPairedDevice, isFalse);
    expect(find.byKey(const Key('sync-ip-field')), findsOneWidget);
  });

  for (final size in const [(360.0, 640.0), (800.0, 900.0), (1440.0, 900.0)]) {
    testWidgets('largeur ${size.$1.toInt()} px : aucun débordement', (
      tester,
    ) async {
      tester.view.physicalSize = Size(size.$1, size.$2);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await config.setEnabled(true);
      await config.pairWithDevice('192.168.1.42', 'dev-b');
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Synchronisation locale'), findsOneWidget);
    });
  }
}
