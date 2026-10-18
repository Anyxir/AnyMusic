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
/// approuvées de la tâche 6 + le repli `media_kit` approuvé par le
/// commanditaire, spec §8.1/§8.3). Toute autre clé fait échouer la garde.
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
  'media_kit',
  'media_kit_libs_audio',
];

/// Seules les dépendances de développement autorisées (`integration_test` :
/// package du SDK Flutter, support d'exécution de la preuve sur appareil).
const List<String> _allowlistedDevDependencies = [
  'flutter_lints',
  'flutter_test',
  'integration_test',
];

/// Dépendances audio approuvées par le commanditaire, au cadrage exact
/// imposé par le plan (aucune autre version n'est acceptée) — moteur
/// approuvé (`just_audio` + `just_audio_windows`) **et** repli documenté
/// `media_kit` (spec §8.3, explicitement autorisé après la défaillance
/// de la preuve C4 sur le moteur approuvé).
const Map<String, String> _approvedAudioDependencies = {
  'just_audio': '0.10.6',
  'just_audio_windows': '0.2.3',
  'media_kit': '1.2.6',
  'media_kit_libs_audio': '1.0.7',
};

/// Porte partagée avec `integration_test/playback_proof_test.dart`, qui
/// déclare la même constante : sans `--dart-define=LIVE_TESTS=true`, la
/// preuve est `skip` (cette constante vaut donc `false` ici, hors-ligne).
const bool kLiveTestsEnabled = bool.fromEnvironment('LIVE_TESTS');

/// Fichier de preuve vivante, vérifié dans son état commité.
const String _proofFilePath = 'integration_test/playback_proof_test.dart';

/// Fichier de preuve vivante du repli `media_kit` (C4, même discipline de
/// gate que la preuve du moteur approuvé).
const String _mediaKitProofFilePath =
    'integration_test/playback_proof_media_kit_test.dart';

/// Contrôle discriminant fichier local (C4) : même discipline de gate que
/// les deux preuves ci-dessus — sa suppression ou son renommage ne doit
/// jamais affaiblir la gate en silence.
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
      // Les fichiers de preuve vivante sont écrits à l'étape 5 de la même
      // tâche : la garde se renforce dès qu'ils existent (elle échoue alors
      // sur tout fichier qui n'exprimerait pas le gate LIVE_TESTS + son
      // skip). La preuve du moteur approuvé (`just_audio`) garde ses
      // assertions ; la preuve du repli `media_kit` et le contrôle
      // discriminant fichier local sont soumis à la même discipline.
      for (final path in [
        _proofFilePath,
        _mediaKitProofFilePath,
        _localControlFilePath,
      ]) {
        // La liste parcourue est celle déclarée PAR CE HARNAIS (constantes
        // ci-dessus) : un fichier de preuve manquant (supprimé, renommé) ne
        // doit jamais affaibrir la gate en silence — c'est une défaillance
        // explicite, plus jamais un `continue` silencieux.
        final proofFile = File(path);
        expect(
          proofFile.existsSync(),
          isTrue,
          reason: 'fichier de preuve attendu ($path) absent : la gate '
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
