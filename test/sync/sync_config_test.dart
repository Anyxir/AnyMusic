import 'package:anymusic/sync/config/sync_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('crée un identifiant UUID stable et un nom par défaut', () async {
    final first = await SyncConfig.load();
    expect(
      first.deviceId,
      matches(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ),
      ),
      reason: 'UUID v4 : sert d’identité réseau',
    );
    expect(first.deviceName, isNotEmpty);
    expect(first.enabled, isFalse);
    expect(first.hasPairedDevice, isFalse);
    expect(first.trustedDevices, isEmpty);

    final reloaded = await SyncConfig.load();
    expect(reloaded.deviceId, first.deviceId, reason: 'identifiant durable');
  });

  test('appairer persiste l adresse, l identifiant et la confiance', () async {
    final config = await SyncConfig.load();
    await config.pairWithDevice('192.168.1.42', 'dev-b');

    expect(config.hasPairedDevice, isTrue);
    expect(config.pairedDeviceIp, '192.168.1.42');
    expect(config.pairedDeviceId, 'dev-b');
    expect(config.trustedDevices, contains('dev-b'));
    expect(config.remoteBaseUrl, 'http://192.168.1.42:28899');

    final reloaded = await SyncConfig.load();
    expect(reloaded.pairedDeviceIp, '192.168.1.42');
    expect(reloaded.pairedDeviceId, 'dev-b');
    expect(reloaded.trustedDevices, contains('dev-b'));
  });

  test('dissocier efface le pair mais conserve la confiance', () async {
    final config = await SyncConfig.load();
    await config.pairWithDevice('192.168.1.42', 'dev-b');
    await config.unpair();

    expect(config.hasPairedDevice, isFalse);
    expect(config.pairedDeviceIp, isNull);
    expect(config.remoteBaseUrl, isNull);
    expect(config.trustedDevices, contains('dev-b'));
    expect((await SyncConfig.load()).hasPairedDevice, isFalse);
  });

  test('les réglages persistent et se relisent', () async {
    final config = await SyncConfig.load();
    await config.setEnabled(true);
    await config.setSyncOnShutdown(false);
    await config.setDeviceName('Salon');

    final reloaded = await SyncConfig.load();
    expect(reloaded.enabled, isTrue);
    expect(reloaded.syncOnShutdown, isFalse);
    expect(reloaded.deviceName, 'Salon');
  });

  test('un nom d appareil vide retombe sur le défaut', () async {
    final config = await SyncConfig.load();
    final original = config.deviceName;
    await config.setDeviceName('   ');

    final reloaded = await SyncConfig.load();
    expect(reloaded.deviceName, original);
  });

  test(
    'la référence de synchronisation fait un aller-retour JSON v2',
    () async {
      final config = await SyncConfig.load();
      expect(config.baseline, isNull);

      await config.saveBaseline(
        const SyncBaseline(
          playlistSongIds: {
            'Road trip': {'s1', 's3'},
            'Chill': <String>{},
          },
        ),
      );

      final reloaded = await SyncConfig.load();
      final baseline = reloaded.baseline;
      expect(baseline, isNotNull);
      expect(baseline!.playlistSongIds['Road trip'], {'s1', 's3'});
      expect(baseline.playlistSongIds['Chill'], isEmpty);
    },
  );

  test('json_v2 porte la version et aucune clé v1 (liked/library)', () async {
    const baseline = SyncBaseline(
      playlistSongIds: {
        'Rock': {'a'},
      },
    );

    final json = baseline.toJson();

    expect(json['version'], SyncBaseline.kBaselineVersion);
    expect(json.containsKey('liked'), isFalse, reason: 'v1 retiré du fil');
    expect(json.containsKey('library'), isFalse, reason: 'v1 retiré du fil');
  });

  test('ancienne_baseline_sans_version_rechargee_comme_vide', () async {
    // Une baseline v1 (sans 'version') persistée par une ancienne build doit
    // être **vidée** au chargement : sinon le premier cycle v2 comparerait
    // contre une forme périmée et ré-appliquerait le bug 44→29.
    SharedPreferences.setMockInitialValues({
      'sync_baseline':
          '{"liked":["s1"],"playlists":{"Rock":["a","b"]},"library":[]}',
    });

    final config = await SyncConfig.load();

    expect(config.baseline, isNull, reason: 'ancienne forme vidée, jamais lue');
  });

  test('un dernier passage est horodaté', () async {
    final config = await SyncConfig.load();
    expect(config.lastSyncAt, isNull);
    await config.setLastSyncAt(1700000000000);

    expect((await SyncConfig.load()).lastSyncAt, 1700000000000);
  });

  test('la confiance peut être ajoutée puis retirée', () async {
    final config = await SyncConfig.load();
    await config.trustDevice('dev-c');
    expect(config.trustedDevices, contains('dev-c'));

    await config.untrustDevice('dev-c');
    expect(config.trustedDevices, isNot(contains('dev-c')));
  });

  test(
    'préférences au type incohérent : défauts, jamais une exception',
    () async {
      // Repro du bug réglages mobile : un cast `as String?` lève un _TypeError
      // quand la valeur stockée n'a pas le type attendu → tout le futur
      // syncConfigProvider part en erreur → « Réglages indisponibles ».
      // Chaque clé doit retomber sur son défaut documenté, indépendamment des
      // autres — la clé corrompue ne casse pas le chargement.
      SharedPreferences.setMockInitialValues({
        'sync_device_id': 42, // int au lieu de String
        'sync_device_name': 7, // int au lieu de String
        'sync_paired_device_ip': true, // bool au lieu de String
        'sync_paired_device_id': 1.5, // double au lieu de String
        'sync_trusted_devices': '["a","b"]', // String au lieu de List<String>
        'sync_enabled': 'true', // String au lieu de bool
        'sync_sync_on_shutdown': 0, // int au lieu de bool
        'sync_baseline': 42, // int au lieu de JSON String
        'sync_last_sync_at': 'pas-un-int', // String au lieu de int
      });

      final config = await SyncConfig.load();

      expect(
        config.deviceId,
        matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
        reason: 'identifiant illisible → régénéré (et réécrit en String)',
      );
      expect(
        config.deviceName,
        isNotEmpty,
        reason: 'défaut AnyMusic <plateforme>',
      );
      expect(
        config.hasPairedDevice,
        isFalse,
        reason: 'pairing illisible → absent',
      );
      expect(config.trustedDevices, isEmpty);
      expect(config.enabled, isFalse, reason: 'défaut documenté : synchro off');
      expect(config.syncOnShutdown, isTrue, reason: 'défaut documenté : on');
      expect(config.baseline, isNull);
      expect(config.lastSyncAt, isNull);

      // L'identifiant régénéré a réellement réécrit la clé corrompue :
      // la prochaine lecture est stable.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('sync_device_id'), config.deviceId);
      expect((await SyncConfig.load()).deviceId, config.deviceId);
    },
  );

  test('une clé saine reste lue à côté d une clé corrompue', () async {
    SharedPreferences.setMockInitialValues({
      'sync_enabled': true, // bool sain
      'sync_device_name': 'Salon', // String sain
      'sync_last_sync_at': 'zzz', // corrompue
    });

    final config = await SyncConfig.load();

    expect(config.enabled, isTrue, reason: 'la clé saine n est pas affectée');
    expect(config.deviceName, 'Salon');
    expect(config.lastSyncAt, isNull);
  });
}
