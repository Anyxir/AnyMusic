// Contrat domaine des playlists (Phase D, tâche 5) — cycle TDD 1.
//
// Le contrat est un objet du domaine : il décrit les opérations en valeurs
// pures et ne peut rien importer de Drift, de `dart:io` ou de Flutter (garde
// `test/architecture/domain_is_pure_test.dart`, étendue au même moment).
// Ce test verrouille la **surface** du contrat (8 opérations, retours
// `Result` typés) : c'est elle que la couche `data/` devra implémenter et
// que les features consommeront.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final file = File('lib/domain/repositories/playlist_repository.dart');
  final guard = 'lib/domain/repositories/playlist_repository.dart absent';

  test('le contrat PlaylistRepository existe et expose les 8 opérations', () {
    expect(file.existsSync(), isTrue, reason: guard);
    final src = file.readAsStringSync();
    final members = <String, String>{
      'create': 'Result<Playlist, Failure>> create(',
      'rename': 'Result<Playlist, Failure>> rename(',
      'remove': 'Result<bool, Failure>> remove(',
      'addSong': 'Result<Playlist, Failure>> addSong(',
      'removeSong': 'Result<Playlist, Failure>> removeSong(',
      'reorder': 'Result<Playlist, Failure>> reorder(',
      'watchAll': 'Stream<List<Playlist>> watchAll(',
      'songs': 'Stream<List<Song>> songs(',
    };
    for (final entry in members.entries) {
      expect(
        src.contains(entry.value),
        isTrue,
        reason:
            'PlaylistRepository.${entry.key} : signature attendue '
            '`${entry.value}` absente',
      );
    }
    expect(
      src.contains('abstract interface class PlaylistRepository'),
      isTrue,
      reason: 'le contrat doit être une interface, pas une classe concrète',
    );
  });

  test(
    'le contrat des playlists n\'importe ni drift, ni dart:io, ni Flutter',
    () {
      expect(file.existsSync(), isTrue, reason: guard);
      final src = file.readAsStringSync();
      expect(src.contains('package:drift/'), isFalse, reason: guard);
      expect(src.contains("import 'dart:io'"), isFalse, reason: guard);
      expect(src.contains('package:flutter/'), isFalse, reason: guard);
    },
  );
}
