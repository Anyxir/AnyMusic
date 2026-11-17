// Tests du contrôleur artistes aimés (design refonte 2026-11-16) :
// Notifier + watch du dépôt, toggle idempotent, isLied.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/repositories/liked_artists_repository.dart';
import 'package:anymusic/features/artist/liked_artists_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LikedArtistsNotifier', () {
    late ProviderContainer container;

    setUp(() {
      container = ProviderContainer(
        overrides: [
          likedArtistsRepositoryProvider.overrideWithValue(
            _FakeLikedArtistsRepository(),
          ),
        ],
      );
    });

    tearDown(() => container.dispose());

    test('build publie la liste du depot', () async {
      expect(container.read(likedArtistsControllerProvider), isEmpty);
      // Le watch du faux dépôt émet au prochain tick
      await Future<void>.delayed(Duration.zero);
      expect(container.read(likedArtistsControllerProvider), isEmpty);
    });

    test('toggle ajoute puis retire l artiste (etat suivi)', () async {
      final notifier = container.read(likedArtistsControllerProvider.notifier);
      const artist = LikedArtist(id: 'a1', name: 'Artist 1');

      // Ajoute
      final addResult = await notifier.toggle(artist);
      expect(addResult, isA<Ok<void, Failure>>());
      expect(container.read(likedArtistsControllerProvider), hasLength(1));
      expect(notifier.isLiked('a1'), isTrue);

      // Retire
      final removeResult = await notifier.toggle(artist);
      expect(removeResult, isA<Ok<void, Failure>>());
      expect(container.read(likedArtistsControllerProvider), isEmpty);
      expect(notifier.isLiked('a1'), isFalse);
    });

    test('isLiked reflete la liste courante', () async {
      final notifier = container.read(likedArtistsControllerProvider.notifier);
      const artist = LikedArtist(id: 'a1', name: 'Artist 1');
      expect(notifier.isLiked('a1'), isFalse);
      await notifier.toggle(artist);
      expect(notifier.isLiked('a1'), isTrue);
      await notifier.toggle(artist);
      expect(notifier.isLiked('a1'), isFalse);
    });
  });
}

class _FakeLikedArtistsRepository implements LikedArtistsRepository {
  _FakeLikedArtistsRepository() {
    _controller.add(_list);
  }

  final List<LikedArtist> _list = [];
  final _controller = StreamController<List<LikedArtist>>.broadcast();

  @override
  Future<Result<List<LikedArtist>, Failure>> list() async => Ok(_list);

  @override
  Stream<List<LikedArtist>> watch() => _controller.stream;

  @override
  Future<Result<LikedArtist, Failure>> add(LikedArtist artist) async {
    final idx = _list.indexWhere((a) => a.id == artist.id);
    if (idx >= 0) {
      _list[idx] = artist;
    } else {
      _list.add(artist);
    }
    _controller.add(List.from(_list));
    return Ok(artist);
  }

  @override
  Future<Result<void, Failure>> remove(String id) async {
    _list.removeWhere((a) => a.id == id);
    _controller.add(List.from(_list));
    return const Ok(null);
  }
}