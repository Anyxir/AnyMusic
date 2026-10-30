// Garde-source du montage checkpoint (plan T9) : `main()` doit, dans les
// DEUX rôles de l'isolat (app au premier plan ET réveil casque en tâche de
// fond, spec D6) —
//
//  - monter le `CheckpointWriter` (spec D4 : sans lui, rien n'est persisté
//    et le prochain réveil n'a rien à reconstruire) ;
//  - restaurer au montage via le gate mono-instance `restoreFromCheckpointIfIdle`
//    (spec D5-2 en pause, D10 : le gate interdit le double reconstruction
//    avec le réveil casque concurrent) ;
//  - injecter le loader du checkpoint au handler Android (spec D5-1 : le
//    service qui naît d'un processus mort reconstruit sa file).
//
// Le montage réel n'est pas exécutable en test (plugins plateforme) : on
// lit le source, comme `media_session_wiring_test`.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _mainPath = 'lib/main.dart';

void main() {
  final mainDart = File(_mainPath).readAsStringSync();

  test('main() monte le CheckpointWriter et restaure au montage (D4/D5-2)', () {
    expect(
      mainDart,
      contains('CheckpointWriter('),
      reason: 'sans l\'écrivain, aucune transition n\'est persistée',
    );
    expect(mainDart, contains('.start()'));
    expect(
      mainDart,
      contains('restoreFromCheckpointIfIdle('),
      reason: 'la restauration passe par le gate mono-instance (D10)',
    );
    expect(mainDart, contains('PlaybackCheckpoint.load('));
  });

  test('main() injecte le loader du checkpoint au handler Android (D5-1)', () {
    expect(
      mainDart,
      contains('loadCheckpoint:'),
      reason: 'le réveil casque reconstruit sa file depuis ce loader',
    );
  });
}
