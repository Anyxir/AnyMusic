// Garde de la tâche 6 (plan Phase C), mise à jour par la tâche 1 de la
// phase D : les dépendances audio approuvées doivent être déclarées,
// cadrées exactement, dans `pubspec.yaml` — et rien d'autre hors
// allowlist. La preuve vivante doit être gate par `LIVE_TESTS` (skip
// déclaré avec sa raison, jamais « réussie » à vide — spec §10).
//
// Phase D, tâche 1 : `just_audio`/`just_audio_windows` ont été retirés du
// pubspec — `media_kit` est le moteur unique (preuve C4 unique réussie,
// docs/phase-c/PLAYBACK_PROOF.md). Le test nommé
// `just_audio is fully removed from the dependency list` échoue tant que
// ces deux clés subsistent dans le pubspec : c'est le filet de
// régression du retrait. Aucune requête réseau ici : cette garde
// s'exécute hors-ligne.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Seules les dépendances de runtime autorisées (Phase A + les deux
/// dépendances `media_kit` du moteur unique, approuvé par le
/// commanditaire, spec §8.1/§8.3, + Phase E : UI + sync + Tâche 1 de la
/// refonte Liquid Glass 2026-10-20 : `liquid_glass_widgets` et
/// `path_provider` + vague 2026-10-23 : pont média système
/// `flutter_media_session` et SF Symbols `flutter_sficon`, approuvés par le
/// commanditaire). Toute autre clé fait échouer la garde. Vague 3
/// (retours 2026-10-25, tâche 5) : `window_manager` (barre de titre
/// Windows personnalisée, MIT) approuvé par le commanditaire. Réveil
/// AirPods 2026-10-28 (spec approuvée `audio-service-wake`, D1) :
/// `audio_service` (service foreground Android + MediaSession + boutons
/// casque, MIT) — cadrage exact en [_approvedWakeDependencies].
const List<String> _allowlistedDependencies = [
  'audio_service',
  'audio_session',
  'cupertino_icons',
  'crypto',
  'dio',
  'drift',
  'drift_flutter',
  'flutter',
  'flutter_media_session',
  'flutter_mingcute',
  'flutter_riverpod',
  'flutter_sficon',
  'go_router',
  'http',
  'liquid_glass_widgets',
  'media_kit',
  'media_kit_libs_video',
  'media_kit_video',
  'path_provider',
  'shared_preferences',
  'solar_icons',
  'uuid',
  'window_manager',
  'youtube_explode_dart',
];

/// Seules les dépendances de développement autorisées (`integration_test` :
/// package du SDK Flutter, support d'exécution de la preuve sur appareil ;
/// `drift_dev` + `build_runner` : chaîne de codegen du socle Drift —
/// découverte en **dev_dependencies uniquement**, parce que la tâche 5 de la
/// phase D a choisi et justifié le chemin « codegen » du brief. Ce sont des
/// outils de génération, jamais des dépendances audio : la porte qu'est ce
/// test reste fermée à toute clé de runtime non approuvée. Réveil AirPods
/// 2026-10-28 (spec approuvée, D1/T5) : `shared_preferences_platform_interface`
/// — faux store qui COMPTE les écritures du checkpoint, **test-only**
/// (dépendance transitive de `shared_preferences`, promue en dev).
const List<String> _allowlistedDevDependencies = [
  'build_runner',
  'drift_dev',
  'flutter_lints',
  'flutter_test',
  'integration_test',
  'shared_preferences_platform_interface',
];

/// Dépendances audio approuvées par le commanditaire, au cadrage exact
/// imposé par le plan (aucune autre version n'est acceptée) — moteur
/// unique `media_kit` (spec §8.3), retenu après la défaillance des
/// preuves C4 sur `just_audio` (retrait Phase D, tâche 1).
const Map<String, String> _approvedAudioDependencies = {
  'media_kit': '1.2.6',
  // Boucles vidéo des morceaux (2026-12-25) : même moteur, avec le décodage
  // vidéo (`libs_video` remplace `libs_audio`, les deux livrent libmpv).
  'media_kit_libs_video': '1.0.7',
  'media_kit_video': '2.0.1',
};

/// Dépendances de la refonte Liquid Glass approuvées par le commanditaire,
/// au cadrage exact imposé par le plan (tâche 1, refonte 2026-10-20) —
/// `pubspec.yaml` doit déclarer **ces chaînes exactes** ; la version
/// réellement résolue est tenue par `pubspec.lock` committé : aujourd'hui
/// `liquid_glass_widgets` se résout en 1.31.0 (alignée sur AnyAnime) et `path_provider` en 2.1.5.
const Map<String, String> _approvedGlassDependencies = {
  'liquid_glass_widgets': '^1.31.0',
  'path_provider': '^2.1.5',
};

/// Dépendances de la vague 2026-10-23 approuvées par le commanditaire, au
/// gamut exact — `flutter_media_session` (pont SMTC / MediaSession Windows +
/// Android, MIT) et `flutter_sficon` (SF Symbols 7.1, Apache-2.0). La
/// version réellement résolue est tenue par `pubspec.lock` committé :
/// aujourd'hui `flutter_media_session` se résout en 3.0.9 et
/// `flutter_sficon` en 1.3.0.
const Map<String, String> _approvedWave2Dependencies = {
  'flutter_media_session': '^3.0.9',
  'flutter_sficon': '^1.3.0',
};

/// Dépendances de la vague des retours 2026-10-25 approuvées par le
/// commanditaire : `window_manager` (barre de titre Windows personnalisée,
/// P6 — arbre `[flutter path screen_retriever]`, sans `win32`, sans réseau
/// ni télémétrie, licence MIT, audit ACCEPT au ledger de la tâche 5). La
/// version réellement résolue est tenue par `pubspec.lock` committé :
/// aujourd'hui `window_manager` se résout en 0.5.2.
const Map<String, String> _approvedRetoursWaveDependencies = {
  'window_manager': '^0.5.2',
};

/// Dépendances du réveil AirPods / lecture hors-application approuvées par
/// le commanditaire (spec approuvée `audio-service-wake-design`, D1, 2026-
/// 10-28) : `audio_service` au gamut exact — service foreground
/// `mediaPlayback`, MediaSession Android, réveil par bouton casque. D8
/// (focus audio minimal, même spec) : `audio_session` — interruptions ->
/// pause, becomingNoisy -> pause.
const Map<String, String> _approvedWakeDependencies = {
  'audio_service': '^0.18.19',
  'audio_session': '^0.2.4',
};

/// Dépendances de la vague import icônes 2026-11-12 approuvées :
/// `flutter_mingcute` (MingCute icons, Apache-2.0) et `solar_icons`
/// (Solar icons, BSD-3). Résolues aujourd'hui en 2.9.72 / 0.2.0.
const Map<String, String> _approvedIconWaveDependencies = {
  'flutter_mingcute': '^2.9.72',
  'solar_icons': '^0.2.0',
};

/// Dépendances de la vague import playlist 2026-11-12 approuvées :
/// `youtube_explode_dart` (YouTube metadata, BSD-3) et `crypto`
/// (HMAC-SHA1 pour Spotify TOTP, ISC). Résolues aujourd'hui en 3.1.0 / 3.0.7.
const Map<String, String> _approvedImportWaveDependencies = {
  'youtube_explode_dart': '^3.1.0',
  'crypto': '^3.0.7',
};

/// Dépendances audio retirées du pubspec par le commanditaire (Phase D,
/// tâche 1) : `media_kit` est le moteur unique. Aucune de ces clés ne doit
/// jamais réapparaître, en runtime comme en développement.
const List<String> _withdrawnAudioDependencies = [
  'just_audio',
  'just_audio_windows',
];

/// Porte partagée avec `integration_test/playback_proof_test.dart`, qui
/// déclare la même constante : sans `--dart-define=LIVE_TESTS=true`, la
/// preuve est `skip` (cette constante vaut donc `false` ici, hors-ligne).
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Fichier de preuve vivante du moteur approuvé — devenu **registre
/// historique** de la preuve échouée (just_audio retiré Phase D, tâche 1) :
/// le fichier est conservé comme evidence et déclaré `skip` de façon
/// permanente, sans import du moteur retiré.
const String _proofFilePath = 'integration_test/playback_proof_test.dart';

/// Fichier de preuve vivante du repli `media_kit` (C4, même discipline de
/// gate que la preuve du moteur approuvé).
const String _mediaKitProofFilePath =
    'integration_test/playback_proof_media_kit_test.dart';

/// Contrôle discriminant fichier local (C4) : même discipline de gate que
/// les deux preuves ci-dessus — devenu **registre historique** du contrôle
/// échoué (just_audio retiré Phase D, tâche 1), conservé comme evidence et
/// `skip` permanent, sans import du moteur retiré.
const String _localControlFilePath =
    'integration_test/playback_local_control_test.dart';

/// Clés de la section [sectionName] de `pubspec.yaml`, avec leur valeur
/// brute. Analyse textuelle par indentation : aucune dépendance de parsing
/// n'est ajoutée pour une garde (les sections du pubspec sont stables).
/// Les fins de ligne CRLF sont normalisées (`trimRight`) avant le test.
Map<String, String> _sectionEntries(String pubspec, String sectionName) {
  final entries = <String, String>{};
  String? section;
  for (final rawLine in pubspec.split('\n')) {
    final line = rawLine.trimRight();
    final colZero = RegExp(r'^([A-Za-z_]\w*):').firstMatch(line);
    if (colZero != null) {
      final name = colZero.group(1)!;
      section = name == sectionName ? name : null;
      continue;
    }
    if (section == null) continue;
    final entry = RegExp(r'^  ([A-Za-z_]\w*):\s*(.*)$').firstMatch(line);
    if (entry != null) {
      entries[entry.group(1)!] = entry.group(2)!.trim();
    }
  }
  return entries;
}

void main() {
  group('gating tâche 6 — dépendances audio approuvées', () {
    test('audio dependencies are declared as approved', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final dependencies = _sectionEntries(pubspec, 'dependencies');
      final devDependencies = _sectionEntries(pubspec, 'dev_dependencies');

      // Cadrage exact : les deux dépendances du moteur unique, au dixième
      // près, puis les deux dépendances Liquid Glass (tâche 1, refonte
      // 2026-10-20) au gamut exact approuvé.
      for (final entry in _approvedAudioDependencies.entries) {
        expect(
          dependencies[entry.key],
          entry.value,
          reason:
              "pubspec.yaml doit déclarer ${entry.key}: ${entry.value} "
              "(cadrage exact approuvé, aucune autre version)",
        );
      }
      for (final entry in _approvedGlassDependencies.entries) {
        expect(
          dependencies[entry.key],
          entry.value,
          reason:
              "pubspec.yaml doit déclarer ${entry.key}: ${entry.value} "
              "(cadrage exact approuvé, aucune autre version)",
        );
      }
      for (final entry in _approvedWave2Dependencies.entries) {
        expect(
          dependencies[entry.key],
          entry.value,
          reason:
              "pubspec.yaml doit déclarer ${entry.key}: ${entry.value} "
              "(cadrage exact approuvé, aucune autre version)",
        );
      }
      for (final entry in _approvedRetoursWaveDependencies.entries) {
        expect(
          dependencies[entry.key],
          entry.value,
          reason:
              "pubspec.yaml doit déclarer ${entry.key}: ${entry.value} "
              "(cadrage exact approuvé, aucune autre version)",
        );
      }
      for (final entry in _approvedWakeDependencies.entries) {
        expect(
          dependencies[entry.key],
          entry.value,
          reason:
              "pubspec.yaml doit déclarer ${entry.key}: ${entry.value} "
              "(cadrage exact approuvé, aucune autre version)",
        );
      }
      for (final entry in _approvedIconWaveDependencies.entries) {
        expect(
          dependencies[entry.key],
          entry.value,
          reason:
              "pubspec.yaml doit déclarer ${entry.key}: ${entry.value} "
              "(cadrage exact approuvé, aucune autre version)",
        );
      }
      for (final entry in _approvedImportWaveDependencies.entries) {
        expect(
          dependencies[entry.key],
          entry.value,
          reason:
              "pubspec.yaml doit déclarer ${entry.key}: ${entry.value} "
              "(cadrage exact approuvé, aucune autre version)",
        );
      }

      // Rien d'autre hors allowlist, en runtime comme en développement.
      expect(
        dependencies.keys,
        everyElement(isIn(_allowlistedDependencies)),
        reason: 'dépendance de runtime non approuvée dans pubspec.yaml',
      );
      expect(
        devDependencies.keys,
        everyElement(isIn(_allowlistedDevDependencies)),
        reason: 'dépendance de développement non approuvée dans pubspec.yaml',
      );
    });

    test('just_audio is fully removed from the dependency list', () {
      // Filet de régression du retrait (Phase D, tâche 1) : ni `just_audio`
      // ni `just_audio_windows` n'apparaissent plus, ni en runtime ni en
      // développement — `media_kit` est le moteur unique.
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final dependencies = _sectionEntries(pubspec, 'dependencies');
      final devDependencies = _sectionEntries(pubspec, 'dev_dependencies');

      for (final withdrawn in _withdrawnAudioDependencies) {
        expect(
          dependencies.containsKey(withdrawn),
          isFalse,
          reason:
              'just_audio doit être retiré de pubspec.yaml : '
              '$withdrawn ne doit plus figurer dans `dependencies` '
              '(media_kit est le moteur unique, Phase D tâche 1)',
        );
        expect(
          devDependencies.containsKey(withdrawn),
          isFalse,
          reason:
              'just_audio doit être retiré de pubspec.yaml : '
              '$withdrawn ne doit plus figurer dans `dev_dependencies` '
              '(media_kit est le moteur unique, Phase D tâche 1)',
        );
      }
    });

    test('live proof test is skipped without LIVE_TESTS', () {
      // Exécuté sans `--dart-define` : la constante partagée vaut `false`,
      // la preuve se déclare donc `skip` — jamais réussie à vide.
      expect(
        kLiveTestsEnabled,
        isFalse,
        reason:
            "hors --dart-define=LIVE_TESTS=true, la porte LIVE_TESTS doit "
            "être fermée (la preuve est déclarée skip, spec §10)",
      );
    });

    test('live proof file declares its LIVE_TESTS gate', () {
      // Les fichiers de preuve vivante sont écrits à l'étape 5 de la même
      // tâche : la garde se renforce dès qu'ils existent (elle échoue alors
      // sur tout fichier qui n'exprimerait pas le gate LIVE_TESTS + son
      // skip). La preuve du moteur approuvé (`just_audio`) et le contrôle
      // discriminant fichier local sont désormais des registres historiques
      // `skip` permanent ; la preuve du repli `media_kit` reste la preuve
      // vivante — même discipline pour les trois.
      for (final path in [
        _proofFilePath,
        _mediaKitProofFilePath,
        _localControlFilePath,
      ]) {
        // La liste parcourue est celle déclarée PAR CE HARNAIS (constantes
        // ci-dessus) : un fichier de preuve manquant (supprimé, renommé) ne
        // doit jamais affaiblir la gate en silence — c'est une défaillance
        // explicite, plus jamais un `continue` silencieux.
        final proofFile = File(path);
        expect(
          proofFile.existsSync(),
          isTrue,
          reason:
              'fichier de preuve attendu ($path) absent : la gate '
              'LIVE_TESTS ne doit jamais être affaiblie par une suppression '
              'ou un renommage',
        );

        final source = proofFile.readAsStringSync();
        expect(
          source,
          contains("bool.fromEnvironment('LIVE_TESTS')"),
          reason: 'la preuve vivante ($path) doit lire la porte LIVE_TESTS',
        );
        expect(
          source,
          contains('skip:'),
          reason:
              "la preuve vivante ($path) doit se déclarer skip sans le "
              'drapeau (avec sa raison explicite)',
        );
      }
    });
  });
}
