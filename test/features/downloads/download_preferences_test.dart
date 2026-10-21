// Tests de la préférence « télécharger automatiquement les favoris »
// (refonte 2026-10-20, §6) : une seule valeur immuable, persistée via
// `SharedPreferences`, désactivée par défaut (décision commanditaire).
import 'package:anymusic/features/downloads/download_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'défaut : le téléchargement automatique des favoris est désactivé',
    () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final prefs = await container.read(downloadPreferencesProvider.future);

      expect(
        prefs.autoDownloadLikes,
        isFalse,
        reason: 'défaut commanditaire : OFF, jamais actif par surprise',
      );
    },
  );

  test('la valeur persistée est lue au démarrage', () async {
    SharedPreferences.setMockInitialValues({kAutoDownloadLikesPrefKey: true});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final prefs = await container.read(downloadPreferencesProvider.future);

    expect(prefs.autoDownloadLikes, isTrue);
  });

  test('setAutoDownloadLikes(true) publie l’état et persiste', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container
        .read(downloadPreferencesProvider.notifier)
        .setAutoDownloadLikes(true);

    final prefs = await container.read(downloadPreferencesProvider.future);
    expect(prefs.autoDownloadLikes, isTrue);
    final stored = await SharedPreferences.getInstance();
    expect(
      stored.getBool(kAutoDownloadLikesPrefKey),
      isTrue,
      reason: 'la préférence survit au démonra de l’app',
    );
  });

  test('setAutoDownloadLikes(false) remet à faux et persiste', () async {
    SharedPreferences.setMockInitialValues({kAutoDownloadLikesPrefKey: true});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await container
        .read(downloadPreferencesProvider.notifier)
        .setAutoDownloadLikes(false);

    final prefs = await container.read(downloadPreferencesProvider.future);
    expect(prefs.autoDownloadLikes, isFalse);
    final stored = await SharedPreferences.getInstance();
    expect(stored.getBool(kAutoDownloadLikesPrefKey), isFalse);
  });

  test('la clé est stable (contrat de persistance)', () {
    expect(kAutoDownloadLikesPrefKey, 'downloads.autoDownloadLikes');
  });
}
