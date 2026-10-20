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
    expect(config.remoteBaseUrl, 'http://192.168.1.42:8899');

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

  test('la référence de synchronisation fait un aller-retour JSON', () async {
    final config = await SyncConfig.load();
    expect(config.baseline, isNull);

    await config.saveBaseline(
      const SyncBaseline(
        likedSongIds: {'s1', 's2'},
        playlistSongIds: {
          'Road trip': {'s1', 's3'},
          'Chill': <String>{},
        },
        librarySongIds: {'d1'},
      ),
    );

    final reloaded = await SyncConfig.load();
    final baseline = reloaded.baseline;
    expect(baseline, isNotNull);
    expect(baseline!.likedSongIds, {'s1', 's2'});
    expect(baseline.playlistSongIds['Road trip'], {'s1', 's3'});
    expect(baseline.playlistSongIds['Chill'], isEmpty);
    expect(baseline.librarySongIds, {'d1'});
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
}
