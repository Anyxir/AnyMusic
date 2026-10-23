/// Configuration de synchronisation LAN (Phase F).
///
/// Persistance via `shared_preferences` :
/// - `device_id` (UUID v4, généré au premier lancement) ;
/// - `paired_device_ip` / `paired_device_id` (pair appris au handshake) ;
/// - `trusted_devices` (TOFU : liste des deviceId de confiance) ;
/// - `enabled` (sync activée/désactivée) ;
/// - `sync_on_shutdown` (tentative de sync quand l'app passe en arrière-plan) ;
/// - `baseline` (dernier état synchronisé, JSON) — sert à calculer les
///   **suppressions** à pousser au prochain passage ;
/// - `last_sync_at`.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:anymusic/sync/sync_types.dart';

/// Clés de préférences (préfixées pour ne pas entrer en collision).
class _SyncPrefsKeys {
  static const String deviceId = 'sync_device_id';
  static const String pairedDeviceIp = 'sync_paired_device_ip';
  static const String pairedDeviceId = 'sync_paired_device_id';
  static const String trustedDevices = 'sync_trusted_devices';
  static const String enabled = 'sync_enabled';
  static const String syncOnShutdown = 'sync_sync_on_shutdown';
  static const String deviceName = 'sync_device_name';
  static const String baseline = 'sync_baseline';
  static const String lastSyncAt = 'sync_last_sync_at';
}

/// Dernier état effectivement synchronisé, utilisé pour déduire les
/// suppressions (le protocole v0 n'a pas de pierres tombales).
class SyncBaseline {
  const SyncBaseline({
    required this.likedSongIds,
    required this.playlistSongIds,
    required this.librarySongIds,
  });

  /// Aucun état synchronisé (première synchronisation).
  const SyncBaseline.empty()
    : likedSongIds = const {},
      playlistSongIds = const {},
      librarySongIds = const {};

  /// Morceaux « Liked Songs » au dernier passage.
  final Set<String> likedSongIds;

  /// Nom de playlist → identifiants de morceaux, au dernier passage.
  final Map<String, Set<String>> playlistSongIds;

  /// Morceaux téléchargés au dernier passage.
  final Set<String> librarySongIds;

  Map<String, Object?> toJson() => {
    'liked': likedSongIds.toList(),
    'playlists': {
      for (final entry in playlistSongIds.entries)
        entry.key: entry.value.toList(),
    },
    'library': librarySongIds.toList(),
  };

  static SyncBaseline fromJson(Map<String, Object?> json) {
    final playlists = <String, Set<String>>{};
    final rawPlaylists = json['playlists'];
    if (rawPlaylists is Map) {
      for (final entry in rawPlaylists.entries) {
        final ids = entry.value;
        if (ids is List) {
          playlists['${entry.key}'] = ids.whereType<String>().toSet();
        }
      }
    }
    return SyncBaseline(
      likedSongIds: _stringSet(json['liked']),
      playlistSongIds: playlists,
      librarySongIds: _stringSet(json['library']),
    );
  }

  static Set<String> _stringSet(Object? raw) =>
      raw is List ? raw.whereType<String>().toSet() : <String>{};
}

/// Configuration de synchronisation (état mutable, persistant).
class SyncConfig {
  /// Crée une config en chargeant depuis `shared_preferences`.
  static Future<SyncConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    var deviceId = _read(() => prefs.getString(_SyncPrefsKeys.deviceId));
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = const Uuid().v4();
      await prefs.setString(_SyncPrefsKeys.deviceId, deviceId);
    }
    return SyncConfig._(
      prefs: prefs,
      deviceId: deviceId,
      pairedDeviceIp: _nonEmpty(
        _read(() => prefs.getString(_SyncPrefsKeys.pairedDeviceIp)),
      ),
      pairedDeviceId: _nonEmpty(
        _read(() => prefs.getString(_SyncPrefsKeys.pairedDeviceId)),
      ),
      trustedDevices:
          _read(() => prefs.getStringList(_SyncPrefsKeys.trustedDevices))
              ?.toSet() ??
          {},
      enabled: _read(() => prefs.getBool(_SyncPrefsKeys.enabled)) ?? false,
      syncOnShutdown:
          _read(() => prefs.getBool(_SyncPrefsKeys.syncOnShutdown)) ?? true,
      deviceName:
          _nonEmpty(_read(() => prefs.getString(_SyncPrefsKeys.deviceName))) ??
          _defaultDeviceName(),
      baseline: _loadBaseline(prefs),
      lastSyncAt: _read(() => prefs.getInt(_SyncPrefsKeys.lastSyncAt)),
    );
  }

  /// Lit une préférence en tolérant un type incohérent sur le disque (valeur
  /// venue d'une autre build, restauration, fichier corrompu) : le cast
  /// `as T?` lève un [TypeError] — ici la valeur illisible vaut **absente**
  /// et la clé retombe sur son défaut documenté. Une clé corrompue ne casse
  /// jamais le chargement de toute la config (bug « Réglages indisponibles »
  /// sur mobile).
  static T? _read<T>(T? Function() read) {
    try {
      return read();
    } on TypeError {
      return null;
    }
  }

  SyncConfig._({
    required this.prefs,
    required this.deviceId,
    this.pairedDeviceIp,
    this.pairedDeviceId,
    required this.trustedDevices,
    required this.enabled,
    required this.syncOnShutdown,
    required this.deviceName,
    required this.baseline,
    required this.lastSyncAt,
  });

  final SharedPreferences prefs;
  final DeviceId deviceId;
  String? pairedDeviceIp;
  DeviceId? pairedDeviceId;
  final Set<DeviceId> trustedDevices;
  bool enabled;
  bool syncOnShutdown;
  String deviceName;
  SyncBaseline? baseline;
  int? lastSyncAt;

  /// `true` si un appareil pair est configuré.
  bool get hasPairedDevice => pairedDeviceIp != null && pairedDeviceId != null;

  /// URL de base du pair, `null` tant qu'aucun appareil n'est appairé.
  String? get remoteBaseUrl =>
      pairedDeviceIp == null ? null : 'http://$pairedDeviceIp:8899';

  /// Enregistre l'appareil pair après un handshake réussi (TOFU).
  Future<void> pairWithDevice(String ip, DeviceId deviceId) async {
    pairedDeviceIp = ip.trim();
    pairedDeviceId = deviceId;
    trustedDevices.add(deviceId);
    await prefs.setString(_SyncPrefsKeys.pairedDeviceIp, pairedDeviceIp!);
    await prefs.setString(_SyncPrefsKeys.pairedDeviceId, deviceId);
    await prefs.setStringList(
      _SyncPrefsKeys.trustedDevices,
      trustedDevices.toList(),
    );
  }

  /// Supprime le pairing (l'appareil reste dans la liste de confiance).
  Future<void> unpair() async {
    pairedDeviceIp = null;
    pairedDeviceId = null;
    await prefs.remove(_SyncPrefsKeys.pairedDeviceIp);
    await prefs.remove(_SyncPrefsKeys.pairedDeviceId);
  }

  /// Ajoute un appareil à la liste de confiance (TOFU).
  Future<void> trustDevice(DeviceId deviceId) async {
    trustedDevices.add(deviceId);
    await prefs.setStringList(
      _SyncPrefsKeys.trustedDevices,
      trustedDevices.toList(),
    );
  }

  /// Retire un appareil de la liste de confiance.
  Future<void> untrustDevice(DeviceId deviceId) async {
    trustedDevices.remove(deviceId);
    await prefs.setStringList(
      _SyncPrefsKeys.trustedDevices,
      trustedDevices.toList(),
    );
  }

  /// Active/désactive la synchronisation.
  Future<void> setEnabled(bool value) async {
    enabled = value;
    await prefs.setBool(_SyncPrefsKeys.enabled, value);
  }

  /// Active/désactive la sync au passage en arrière-plan.
  Future<void> setSyncOnShutdown(bool value) async {
    syncOnShutdown = value;
    await prefs.setBool(_SyncPrefsKeys.syncOnShutdown, value);
  }

  /// Change le nom d'affichage de l'appareil.
  Future<void> setDeviceName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    deviceName = trimmed;
    await prefs.setString(_SyncPrefsKeys.deviceName, deviceName);
  }

  /// Mémorise le dernier état synchronisé.
  Future<void> saveBaseline(SyncBaseline value) async {
    baseline = value;
    await prefs.setString(_SyncPrefsKeys.baseline, jsonEncode(value.toJson()));
  }

  /// Mémorise l'horodatage du dernier passage réussi.
  Future<void> setLastSyncAt(int timestampMs) async {
    lastSyncAt = timestampMs;
    await prefs.setInt(_SyncPrefsKeys.lastSyncAt, timestampMs);
  }

  static SyncBaseline? _loadBaseline(SharedPreferences prefs) {
    final raw = _read(() => prefs.getString(_SyncPrefsKeys.baseline));
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return SyncBaseline.fromJson(decoded.cast<String, Object?>());
    } catch (_) {
      return null;
    }
  }

  static String? _nonEmpty(String? value) =>
      value == null || value.isEmpty ? null : value;

  static String _defaultDeviceName() =>
      'AnyMusic ${defaultTargetPlatform.name}';
}
