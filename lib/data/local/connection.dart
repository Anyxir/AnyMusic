/// Connexions du socle Drift (Phase D, tâche 5).
///
/// Deux portes d'entrée, mêmes pragmas : [memoryConnection] pour les tests
/// (base **mémoire réelle**, règle projet : jamais un DAO mocké) et
/// [fileConnection] pour le stockage fichier (persistance de bout en bout,
/// testée par fermer/rouvrir).
library;

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// Pragmas ré-affirmés à chaque ouverture.
///
/// `foreign_keys` et `synchronous` sont **par connexion** et non persistés
/// dans le fichier : les poser ici est ce qui rend le `ON DELETE CASCADE`
/// fiable (sans eux, SQLite les désactive et le cascade devient un no-op
/// silencieux). `journal_mode = WAL` est persisté dans l'en-tête du fichier,
/// mais il est ré-affirmé pour qu'une base fraîche ou restaurée l'adopte.
/// `busy_timeout` borne l'attente en cas d'accès concurrent.
DatabaseSetup localSetup() => (raw) {
      raw.execute('PRAGMA journal_mode = WAL;');
      raw.execute('PRAGMA synchronous = FULL;');
      raw.execute('PRAGMA foreign_keys = ON;');
      raw.execute('PRAGMA busy_timeout = 5000;');
    };

/// Base **mémoire réelle** : la base des tests de persistance.
QueryExecutor memoryConnection() =>
    NativeDatabase.memory(setup: localSetup());

/// Base **fichier** : connexion native différée, mêmes pragmas.
LazyDatabase fileConnection(File file) =>
    LazyDatabase(() async => NativeDatabase(file, setup: localSetup()));
