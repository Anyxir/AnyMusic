import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Err expose le failure et when est exhaustif', () {
    const Result<int, Failure> r = Err<int, Failure>(HttpFailure(404));
    expect(r.when(ok: (v) => 'ok', err: (f) => f.code), 'http_404');
  });
  test('Ok transporte la valeur', () {
    const Result<int, Failure> r = Ok<int, Failure>(7);
    expect(r.when(ok: (v) => v, err: (_) => -1), 7);
  });
  test('les codes sont stables', () {
    expect(const NoConnectionFailure().code, 'no_connection');
    expect(const RateLimitedFailure(Duration(minutes: 5)).code, 'rate_limited');
    expect(
      const StreamFailure(StreamFailureReason.expired).code,
      'stream_expired',
    );
    expect(
      const PlaybackFailure(PlaybackFailureReason.decode).code,
      'playback_decode',
    );
  });
}
