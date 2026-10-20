// Probe d'environnement (hors cycle TDD) : `NativeDatabase.memory()` doit
// réellement s'ouvrir sur cette machine (bibliothèque sqlite3 native) avant
// d'engager la couche Drift de la tâche 5.
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Utilisateur d'ouverture minimal : schema 1, aucune migration.
class _ProbeUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

void main() {
  test('NativeDatabase.memory() s\'ouvre, écrit et relit', () async {
    final db = NativeDatabase.memory();
    await db.ensureOpen(_ProbeUser());
    await db.runCustom(
      'CREATE TABLE probe (id INTEGER PRIMARY KEY, label TEXT NOT NULL)',
    );
    await db.runCustom('INSERT INTO probe (label) VALUES (?)', ['ok']);
    final rows = await db.runSelect('SELECT label FROM probe', const []);
    expect(rows.single['label'], 'ok');
    // La clé étrangère doit être active avant tout test de cascade.
    await db.runCustom('PRAGMA foreign_keys = ON');
    await db.runCustom(
      'CREATE TABLE child (id INTEGER PRIMARY KEY, probe_id INTEGER '
      'NOT NULL REFERENCES probe(id) ON DELETE CASCADE)',
    );
    await db.runCustom('INSERT INTO child (probe_id) VALUES (1)');
    await db.runCustom('DELETE FROM probe WHERE id = 1');
    final orphans = await db.runSelect(
      'SELECT COUNT(*) AS n FROM child',
      const [],
    );
    expect(orphans.single['n'], 0, reason: 'ON DELETE CASCADE actif');
    await db.close();
  });
}
