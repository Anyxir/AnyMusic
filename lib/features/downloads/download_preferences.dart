/// Préférence « télécharger automatiquement les favoris » (refonte
/// 2026-10-20, §6).
///
/// Un seul [AsyncNotifier] (Riverpod 3.x, discipline du projet), une seule
/// valeur immuable [DownloadPreferences], persistée via `SharedPreferences`
/// (pattern de `lib/sync/config/sync_config.dart`) sous une clé **stable**
/// [`kAutoDownloadLikesPrefKey`]. Défaut **désactivé** (décision
/// commanditaire 2026-10-20) : l'auto-téléchargement n'a jamais lieu par
/// surprise.
///
/// Le réglage (UI) est exposé à la tâche 8 (Réglages → Téléchargements) ;
/// ce module ne porte que l'état et la persistance — aucun widget.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Clé de préférences stable (jamais renommée : les installations existantes
/// relisent leur réglage). Préfixée pour ne pas entrer en collision.
const String kAutoDownloadLikesPrefKey = 'downloads.autoDownloadLikes';

/// Valeur immuable des préférences de téléchargement.
class DownloadPreferences {
  /// Préférences de téléchargement.
  const DownloadPreferences({this.autoDownloadLikes = false});

  /// Télécharger automatiquement les nouveaux favoris — **défaut `false`**.
  ///
  /// Désactiver la préférence ajuste le comportement : elle ne supprime
  /// JAMAIS les fichiers déjà téléchargés (le disque reste intouché).
  final bool autoDownloadLikes;

  @override
  bool operator ==(Object other) =>
      other is DownloadPreferences &&
      other.autoDownloadLikes == autoDownloadLikes;

  @override
  int get hashCode => autoDownloadLikes.hashCode;
}

/// Contrôleur de la préférence : lecture persistée + écriture.
class DownloadPreferencesNotifier extends AsyncNotifier<DownloadPreferences> {
  @override
  Future<DownloadPreferences> build() async {
    final prefs = await SharedPreferences.getInstance();
    return DownloadPreferences(
      autoDownloadLikes: prefs.getBool(kAutoDownloadLikesPrefKey) ?? false,
    );
  }

  /// Change la préférence, la persiste, puis publie la nouvelle valeur (un
  /// seul chemin d'écriture source de vérité unique).
  Future<void> setAutoDownloadLikes(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kAutoDownloadLikesPrefKey, value);
    state = AsyncData(DownloadPreferences(autoDownloadLikes: value));
  }
}

/// Provider de la préférence — non autoDispose : le réglage survit aux
/// changements d'onglet (l'écouteur d'auto-téléchargement le relit en
/// continu).
final downloadPreferencesProvider =
    AsyncNotifierProvider<DownloadPreferencesNotifier, DownloadPreferences>(
      DownloadPreferencesNotifier.new,
    );
