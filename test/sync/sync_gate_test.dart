import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/sync/transport/sync_gate.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('les opérations sont sérialisées dans l ordre FIFO', () async {
    final gate = SyncGate();
    final log = <String>[];
    var active = 0;
    var maxActive = 0;

    Future<Result<int, Failure>> job(int index, int delayMs) async {
      active++;
      maxActive = active > maxActive ? active : maxActive;
      log.add('start-$index');
      await Future<void>.delayed(Duration(milliseconds: delayMs));
      log.add('end-$index');
      active--;
      return Ok(index);
    }

    final results = await Future.wait([
      gate.run(() => job(0, 30)),
      gate.run(() => job(1, 5)),
      gate.run(() => job(2, 1)),
    ]);

    expect(results.every((r) => r is Ok<int, Failure>), isTrue);
    expect(log, ['start-0', 'end-0', 'start-1', 'end-1', 'start-2', 'end-2']);
    expect(maxActive, 1, reason: 'jamais deux opérations en parallèle');
    await gate.close();
  });

  test(
    'une exception du callback devient un Err et la file continue',
    () async {
      final gate = SyncGate();

      final failed = await gate.run<int>(() => throw StateError('boom'));
      expect(failed, isA<Err<int, Failure>>());
      expect(
        (failed as Err<int, Failure>).failure.code,
        contains('callback_error'),
      );

      final next = await gate.run(() async => const Ok(7));
      expect(next, isA<Ok<int, Failure>>());
      expect((next as Ok<int, Failure>).value, 7);

      await gate.close();
    },
  );

  test('une porte fermée refuse les nouvelles soumissions', () async {
    final gate = SyncGate();
    await gate.close();

    final result = await gate.run(() async => const Ok(1));
    expect(result, isA<Err<int, Failure>>());
    expect(
      (result as Err<int, Failure>).failure.code,
      'sync_transport_gate_closed',
    );
  });
}
