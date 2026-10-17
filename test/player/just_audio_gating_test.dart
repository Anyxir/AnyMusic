// Garde de la tâche 6 (plan Phase C) : les dépendances audio approuvées
// doivent être déclarées, cadrées exactement, dans `pubspec.yaml` — et rien
// d'autre hors allowlist. La preuve vivante doit être gate par `LIVE_TESTS`
// (skip déclaré avec sa raison, jamais « réussie » à vide — spec §10).
//
// Le premier test échoue tant que `just_audio`/`just_audio_windows` ne sont
// pas dans le pubspec : rouge réel avant l'ajout, vert après. Aucune requête
// réseau ici : cette garde s'exécute hors-ligne.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Seules les dépendances de runtime autorisées (Phase A + les deux audio
/// approuvées de la tâche 6). Toute autre clé fait échouer la garde.
const List<String> _allowlistedDependencies = [
  'cupertino_icons',
  'drift',
  'drift_flutter',
  'flutter',
  'flutter_riverpod',
  'go_router',
  'http',
  'just_audio',
  'just_audio_windows',
];

/// Seules les dépendances de développement autorisées (`integration_test` :
/// package du SDK Flutter, support d'exécution de la preuve sur appareil).
const List<String> _allowlistedDevDependencies = [
  'flutter_lints',
  'flutter_test',
  'integration_test',
];

/// Dépendances audio approuvées par le commanditaire, au cadrage exact
/// imposé par le plan (aucune autre version n'est acceptée).
const Map<String, String> _approvedAudioDependencies = {
  'just_audio': '0.10.6',
  'just_audio_windows': '0.2.3',
};

/// Porte partagée avec `integration_test/playback_proof_test.dart`, qui
/// déclare la même constante : sans `--dart-define=LIVE_TESTS=true`, la
/// preuve est `skip` (cette constante vaut donc `false` ici, hors-ligne).
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Fichier de preuve vivante, vérifié dans son état commité.
const String _proofFilePath = 'integration_test/playback_proof_test.dart';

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

      // Cadrage exact : les deux dépendances approuvées, au dixième près.
      for (final entry in _approvedAudioDependencies.entries) {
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
      // Le fichier de preuve est écrit à l'étape 5 de la même tâche : la
      // garde se renforce dès qu'il existe (elle échoue alors sur tout
      // fichier qui n'exprimerait pas le gate LIVE_TESTS + son skip).
      final proofFile = File(_proofFilePath);
      if (!proofFile.existsSync()) return;

      final source = proofFile.readAsStringSync();
      expect(
        source,
        contains("bool.fromEnvironment('LIVE_TESTS')"),
        reason: 'la preuve vivante doit lire la porte LIVE_TESTS',
      );
      expect(
        source,
        contains('skip:'),
        reason:
            "la preuve vivante doit se déclarer skip sans le drapeau "
            "(avec sa raison explicite)",
      );
    });
  });
}
