// Garde d'architecture : la couche domaine reste pure.
//
// Tout fichier de lib/domain/ doit être du Dart pur : aucun package:http,
// aucun package:drift, aucun package:flutter, aucun media_kit (le contrat
// PlaybackEngine n'importe que du domaine — l'adaptateur vit dans
// lib/data/audio/). La violation est signalée avec le chemin du fichier
// fautif en `reason`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('aucun fichier de lib/domain/ n\'importe http, drift, flutter ou media_kit', () {
    final files = Directory('lib/domain')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    // Le contrat du moteur de lecture fait partie du domaine : sa présence
    // (et celle de ses modèles) est la preuve que le périmètre est couvert.
    expect(
      files.any((f) => f.path.endsWith('playback_engine.dart')),
      isTrue,
      reason: 'contrat PlaybackEngine absent de lib/domain/',
    );
    expect(
      files.any((f) => f.path.endsWith('player_state.dart')),
      isTrue,
      reason: 'modèle PlayerState absent de lib/domain/',
    );
    // Phase D, tâche 4 : le contrat de téléchargement fait partie du domaine
    // — sa présence prouve que le périmètre téléchargement est couvert, et
    // que ses opérations n'ont pas été rétrécies en cours de route (`find`
    // est le regard ciblé, fix round : la résolution « local d'abord » ne
    // doit pas relire la liste complète à chaque lecture).
    final downloads = files.where(
      (f) => f.path.endsWith('download_repository.dart'),
    );
    expect(downloads, isNotEmpty, reason: 'contrat DownloadRepository absent de lib/domain/');
    final contract = downloads.single.readAsStringSync();
    for (final member in ['download(', 'list(', 'remove(', 'bytesUsed(', 'find(']) {
      expect(contract.contains(member), isTrue, reason: 'DownloadRepository.$member manquant');
    }
    expect(
      contract.contains('DownloadQuality quality'),
      isTrue,
      reason: 'paramètre quality absent du contrat DownloadRepository.download',
    );
    for (final f in files) {
      final src = f.readAsStringSync();
      expect(src.contains("package:http/"), isFalse, reason: f.path);
      expect(src.contains('package:drift/'), isFalse, reason: f.path);
      expect(src.contains('package:flutter/'), isFalse, reason: f.path);
      expect(src.contains('package:media_kit/'), isFalse, reason: f.path);
      // Le domaine ne connaît ni fichiers ni sockets : pas de dart:io non
      // plus (brief tâche 4, « domain/ reste pur »).
      expect(
        src.contains("import 'dart:io'"),
        isFalse,
        reason: '${f.path} importe dart:io',
      );
    }
  });
}
