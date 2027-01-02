import 'package:anymusic/features/settings/presentation/settings_screen.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/engine/sync_engine.dart';
import 'package:anymusic/sync/lifecycle/sync_scheduler.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:anymusic/sync/protocol/sync_protocol.dart';
import 'package:anymusic/sync/transport/peer_finder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/app.dart';

/// Contrôleur de statut à état figé : permet d'afficher un résumé de
/// synchronisation sans exécuter de cycle réel.
class _FixedStatus extends SyncStatusController {
  _FixedStatus(this.fixed);

  final SyncStatusState fixed;

  @override
  SyncStatusState build() => fixed;
}

void main() {
  late SyncConfig config;
  late List<FoundPeer> nearby;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    config = await SyncConfig.load();
    nearby = [];
  });

  Widget screen() => ProviderScope(
    overrides: [
      syncConfigProvider.overrideWith((ref) async => config),
      syncServerProvider.overrideWith((ref) async => null),
      ...idlePlayerOverrides(),
      syncSchedulerProvider.overrideWithValue(null),
      peerFinderProvider.overrideWithValue((_) async => nearby),
    ],
    child: app(const SettingsScreen()),
  );

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    // `scrollUntilVisible` exige une cible déjà montée ; une cible tout au
    // fond du ListView (panneau « À propos ») n'existe pas encore : on
    // défile d'abord au drag jusqu'à son montage.
    if (finder.evaluate().isEmpty) {
      for (var i = 0; i < 20 && finder.evaluate().isEmpty; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pumpAndSettle();
      }
    }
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

    // Section Téléchargements en tête (refonte T8).
    expect(find.text('Téléchargements'), findsOneWidget);
    expect(find.byKey(const Key('downloads-auto-switch')), findsOneWidget);

    await scrollTo(tester, find.text('Synchronisation locale'));
    expect(find.text('Synchronisation locale'), findsOneWidget);

    await scrollTo(tester, find.text('Activer la synchronisation'));
    expect(find.text('Activer la synchronisation'), findsOneWidget);

    await scrollTo(tester, find.text('Cet appareil'));
    expect(find.text('Cet appareil'), findsOneWidget);
    final id = tester.widget<SelectableText>(
      find.byKey(const Key('sync-device-id')),
    );
    expect(id.data, config.deviceId);
    expect(config.deviceId, isNotEmpty);

    await scrollTo(tester, find.text('Appareil associé'));
    expect(find.text('Appareil associé'), findsOneWidget);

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

  testWidgets('un appareil trouvé sur le Wi-Fi est proposé à l’association', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('sync-search-status')));
    expect(find.textContaining('Activez la synchronisation'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await config.setEnabled(true);
    nearby = [
      (
        ip: '192.168.1.42',
        info: const DeviceInfo(
          deviceId: 'dev-b',
          deviceName: 'Salon',
          platform: 'android',
          appVersion: '1.0.29',
          protocolVersion: kSyncProtocolVersion,
        ),
      ),
    ];
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const Key('sync-found-device')));
    expect(find.text('Salon'), findsOneWidget);
    expect(find.byKey(const Key('sync-search-status')), findsNothing);
    final pair = tester.widget<FilledButton>(
      find.byKey(const Key('sync-found-pair')),
    );
    expect(pair.onPressed, isNotNull);
    expect(config.hasPairedDevice, isFalse, reason: 'jamais sans accord');
  });

  testWidgets('une adresse invalide est refusée sans appel réseau', (
    tester,
  ) async {
    await tester.pumpWidget(screen());
    await tester.pumpAndSettle();

    await scrollTo(tester, find.byKey(const Key('sync-ip-field')));
    await tester.ensureVisible(find.byKey(const Key('sync-ip-field')));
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
    await scrollTo(tester, find.byKey(const Key('sync-enabled-switch')));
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

    await scrollTo(tester, find.byKey(const Key('sync-paired-ip')));
    expect(find.byKey(const Key('sync-paired-ip')), findsOneWidget);
    expect(find.text('Adresse : 192.168.1.42'), findsOneWidget);

    await scrollTo(tester, find.byKey(const Key('sync-now-button')));
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('sync-now-button')),
    );
    expect(button.onPressed, isNotNull);

    // Au-dessus du bouton précédent : on remonte.
    await tester.scrollUntilVisible(
      find.byKey(const Key('sync-unpair-button')),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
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

  group('téléchargements (refonte T8, étape E)', () {
    testWidgets('auto-download : désactivé par défaut, le tap le persiste', (
      tester,
    ) async {
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();

      final initial = tester.widget<Switch>(
        find.byKey(const Key('downloads-auto-switch')),
      );
      expect(
        initial.value,
        isFalse,
        reason: 'l auto-téléchargement n a jamais lieu par surprise',
      );

      await tester.ensureVisible(
        find.byKey(const Key('downloads-auto-switch')),
      );
      await tester.tap(find.byKey(const Key('downloads-auto-switch')));
      await tester.pumpAndSettle();

      // La préférence persiste sur le disque (prefs mockées du harnais).
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('downloads.autoDownloadLikes'), isTrue);

      final flipped = tester.widget<Switch>(
        find.byKey(const Key('downloads-auto-switch')),
      );
      expect(
        flipped.value,
        isTrue,
        reason: 'l état affiché est celui persisté',
      );
    });

    testWidgets('note de stockage privé affichée telle quelle', (tester) async {
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(find.byKey(const Key('downloads-private-note')))
            .data,
        'Les fichiers restent dans l’espace privé de l’application.',
        reason: 'un seul texte, jamais une reformulation',
      );
      expect(find.text('Téléchargements'), findsWidgets);
    });
  });

  group('à propos (refonte T8, étape E)', () {
    testWidgets('logo de l app affiché, jamais une icône factice', (
      tester,
    ) async {
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();

      // « Téléchargements » ouvre l'écran (verrouillé par le premier test) ;
      // « À propos » est tout au fond du ListView, construit paresseusement
      // : on défile au drag jusqu'à son montage.
      expect(find.text('Téléchargements'), findsOneWidget);
      await scrollTo(tester, find.text('À propos'));
      expect(find.text('À propos'), findsOneWidget);
      expect(find.byType(AppLogo), findsOneWidget);
    });
  });

  group('préférences corrompues (bug réglages mobile)', () {
    // Symptôme reproduit : prefs au type incohérent sur le téléphone →
    // `SyncConfig.load()` levait un _TypeError → syncConfigProvider en
    // erreur → « Réglages indisponibles » au lieu du corps de l'écran.
    // Ici le vrai syncConfigProvider (jamais surchargé par le harnais de
    // production `buildSyncOverrides`) lit ces prefs : le corps doit s'afficher.
    Widget realConfigScreen() => ProviderScope(
      overrides: [
        syncServerProvider.overrideWith((ref) async => null),
        ...idlePlayerOverrides(),
        syncSchedulerProvider.overrideWithValue(null),
      ],
      child: app(const SettingsScreen()),
    );

    testWidgets(
      'le corps des réglages s affiche malgré les types incohérents',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'sync_device_id': 42,
          'sync_enabled': 'true',
          'sync_trusted_devices': '["a"]',
          'sync_baseline': 7,
        });

        await tester.pumpWidget(realConfigScreen());
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('settings-config-error')),
          findsNothing,
          reason: 'une valeur illisible ne doit pas rendre tout l écran indisponible',
        );
        expect(find.text('Téléchargements'), findsOneWidget);
        expect(find.byKey(const Key('downloads-auto-switch')), findsOneWidget);
      },
    );
  });

  group('contrats sync v2 (T10)', () {
    testWidgets('la note dit que chaque appareil garde sa bibliothèque', (
      tester,
    ) async {
      await tester.pumpWidget(screen());
      await tester.pumpAndSettle();

      await scrollTo(tester, find.byKey(const Key('sync-library-note')));
      final note = tester
          .widget<Text>(find.byKey(const Key('sync-library-note')))
          .data!;
      expect(note, contains('chaque appareil garde sa propre bibliothèque'));
      expect(
        note,
        isNot(contains('Une suppression de téléchargement se propage')),
        reason: 'le domaine bibliothèque ne traverse plus le fil (v2)',
      );
    });

    testWidgets('le résumé affiche les compteurs v2 d un état poussé', (
      tester,
    ) async {
      Widget fixedScreen(SyncStatusState status) => ProviderScope(
        overrides: [
          syncConfigProvider.overrideWith((ref) async => config),
          syncServerProvider.overrideWith((ref) async => null),
          ...idlePlayerOverrides(),
          syncSchedulerProvider.overrideWithValue(null),
          syncStatusProvider.overrideWith(() => _FixedStatus(status)),
        ],
        child: app(const SettingsScreen()),
      );

      await tester.pumpWidget(
        fixedScreen(
          const SyncStatusState(
            last: SyncSummary(
              statesPushed: 2,
              applied: SyncMergeSummary(
                statesWritten: 3,
                playlistsCreated: 1,
                songsAdded: 5,
                tombstonesApplied: 1,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await scrollTo(tester, find.byKey(const Key('sync-summary')));
      final summary = tester
          .widget<Text>(find.byKey(const Key('sync-summary')))
          .data!;
      expect(summary, contains('2 playlist(s) envoyée(s) au pair'));
      expect(summary, contains('1 playlist(s), 5 morceau(x)'));
      expect(summary, contains('1 suppression(s) reçus'));
    });

    testWidgets('l erreur de version de protocole est lisible', (tester) async {
      Widget errorScreen(String code) => ProviderScope(
        overrides: [
          syncConfigProvider.overrideWith((ref) async => config),
          syncServerProvider.overrideWith((ref) async => null),
          ...idlePlayerOverrides(),
          syncSchedulerProvider.overrideWithValue(null),
          syncStatusProvider.overrideWith(
            () => _FixedStatus(SyncStatusState(errorCode: code)),
          ),
        ],
        child: app(const SettingsScreen()),
      );

      await tester.pumpWidget(errorScreen('sync_protocol_version'));
      await tester.pumpAndSettle();

      await scrollTo(tester, find.byKey(const Key('sync-error')));
      final message = tester
          .widget<Text>(find.byKey(const Key('sync-error')))
          .data!;
      expect(message, contains('version'));
    });

    test('les codes de version de protocole ont un message lisible', () {
      expect(syncErrorMessage('sync_protocol_version'), contains('version'));
      expect(
        syncErrorMessage('sync_transport_protocol_version'),
        contains('version'),
      );
    });
  });
}
