/// File FIFO sérialisant les opérations de synchronisation (Phase F).
///
/// Garantit qu'une seule synchronisation s'exécute à la fois.
/// Les erreurs ne bloquent pas la file définitivement.
/// Aucune E/S réseau ou disque imposée : le callback fourni par l'appelant
/// est responsable de ses propres E/S, la porte ne fait que sérialiser.
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';

/// Porte de synchronisation : file FIFO pour sérialiser les opérations.
///
/// Utilisation :
/// ```dart
/// final gate = SyncGate();
/// final result = await gate.run(() async => await doSync());
/// ```
///
/// - les opérations s'exécutent **une par une**, dans l'ordre de soumission ;
/// - une exception du callback est capturée et devient un `Err` typé (la file
///   continue) ;
/// - aucun deadlock : une entrée attend seulement la fin de la précédente ;
/// - après [close], toute soumission est refusée par un `Err` explicite.
class SyncGate {
  final _queue = <Future<void> Function()>[];
  bool _processing = false;
  bool _closed = false;

  /// Exécute [operation] dans la file FIFO.
  ///
  /// Retourne le résultat de l'opération, ou un `Err` si l'opération échoue
  /// ou si la porte est fermée.
  Future<Result<T, Failure>> run<T>(
    Future<Result<T, Failure>> Function() operation,
  ) {
    if (_closed) {
      return Future.value(Err(const SyncTransportFailure('gate_closed')));
    }

    final completer = Completer<Result<T, Failure>>();
    _queue.add(() async {
      try {
        completer.complete(await operation());
      } catch (e) {
        // Erreur inattendue dans le callback → capturée, la file continue.
        completer.complete(
          Err<T, Failure>(SyncTransportFailure('callback_error: $e')),
        );
      }
    });
    _processNext();
    return completer.future;
  }

  void _processNext() {
    if (_processing || _queue.isEmpty) return;
    _processing = true;
    final job = _queue.removeAt(0);
    unawaited(_execute(job));
  }

  Future<void> _execute(Future<void> Function() job) async {
    try {
      await job();
    } finally {
      _processing = false;
      _processNext();
    }
  }

  /// Ferme la porte : rejette les futures soumissions, attend la fin
  /// de l'opération en cours.
  Future<void> close() async {
    _closed = true;
    while (_processing) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  @override
  String toString() =>
      'SyncGate(pending: ${_queue.length}, processing: $_processing)';
}
