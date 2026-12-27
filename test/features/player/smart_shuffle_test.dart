// Lecture aléatoire intelligente : ordre espacé, suggestions mêlées à la
// file, et retrait propre quand on l'arrête.
import 'dart:async';
import 'dart:math';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/music_catalog_repository.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/smart_shuffle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_playback_engine.dart';

Song song(String id, String artist, {List<String> ids = const []}) =>
    Song(id: id, title: 'Titre $id', artists: [artist], artistIds: ids);

void main() {
  group('spreadOrder', () {
    final queue = [
      for (var i = 0; i < 6; i++) song('a$i', 'A'),
      for (var i = 0; i < 6; i++) song('b$i', 'B'),
      for (var i = 0; i < 3; i++) song('c$i', 'C'),
    ];

    test('permutation complète qui commence par le morceau en cours', () {
      final order = spreadOrder(queue, first: 4, random: Random(1));
      expect(order.first, 4);
      expect([...order]..sort(), [for (var i = 0; i < 15; i++) i]);
    });

    test('jamais deux fois le même artiste de suite quand c est évitable', () {
      for (var seed = 0; seed < 200; seed++) {
        final order = spreadOrder(queue, random: Random(seed));
        var run = 1;
        for (var i = 1; i < 10; i++) {
          run =
              queue[order[i]].artists.first == queue[order[i - 1]].artists.first
              ? run + 1
              : 1;
          expect(run, 1, reason: 'graine $seed, rang $i');
        }
      }
    });

    test('un seul artiste : ordre complet, sans boucle', () {
      final solo = [for (var i = 0; i < 5; i++) song('$i', 'A')];
      expect(spreadOrder(solo, random: Random(3)).toSet(), hasLength(5));
    });
  });

  test('weave : une suggestion tous les trois titres, le reste à la fin', () {
    expect(weave([1, 2, 3, 4, 5, 6, 7], [10, 11, 12]), [
      1, 2, 3, 10, 4, 5, 6, 11, 7, 12, //
    ]);
  });

  group('contrôleur', () {
    late ProviderContainer container;
    late SuggestionSource source;
    final playlist = [for (var i = 0; i < 6; i++) song('p$i', 'P$i')];
    final extra = [song('s1', 'S1'), song('s2', 'S2'), song('p3', 'P3')];

    setUp(() {
      source = (seeds, {required limit}) async => extra;
      container = ProviderContainer(
        overrides: [
          playbackEngineProvider.overrideWithValue(FakePlaybackEngine()),
          streamResolverProvider.overrideWithValue(
            FakeStreamResolver.resolving(kFakeStream),
          ),
          shuffleRandomProvider.overrideWithValue(Random(7)),
          suggestionSourceProvider.overrideWithValue(
            (seeds, {required limit}) => source(seeds, limit: limit),
          ),
        ],
      );
      addTearDown(container.dispose);
    });

    PlayerNotifier notifier() =>
        container.read(playerControllerProvider.notifier);
    List<String> heard() {
      final s = container.read(playerControllerProvider);
      return [for (final i in s.upcoming) s.queue[i].id];
    }

    test('ajoute les suggestions, sans doublon, dans l ordre réel', () async {
      await notifier().setQueue(playlist);
      notifier().setSmartShuffle(true);
      await pumpEventQueue();
      final state = container.read(playerControllerProvider);
      expect(state.shuffle, isTrue);
      expect(state.suggestedIds, {'s1', 's2'});
      expect(heard(), hasLength(7));
      expect(heard()[3], 's1', reason: 'après trois titres de la file');

      final expected = heard();
      for (final id in expected) {
        await notifier().next();
        expect(container.read(playerControllerProvider).song!.id, id);
      }
    });

    test('arrêté : la file redevient celle de l utilisateur', () async {
      await notifier().setQueue(playlist, startIndex: 2);
      notifier().setSmartShuffle(true);
      await pumpEventQueue();
      notifier().setShuffle(false);
      final state = container.read(playerControllerProvider);
      expect(state.queue, playlist);
      expect(state.currentIndex, 2);
      expect(state.smartShuffle, isFalse);
      expect(state.playOrder, isNull);
      expect(heard(), ['p3', 'p4', 'p5']);
    });

    test(
      'suggestion en cours quand on arrête : elle reste, à sa place',
      () async {
        await notifier().setQueue(playlist);
        notifier().setSmartShuffle(true);
        await pumpEventQueue();
        final s = container.read(playerControllerProvider);
        await notifier().playAt(s.queue.indexWhere((x) => x.id == 's2'));
        notifier().setShuffle(false);
        final after = container.read(playerControllerProvider);
        expect(after.song!.id, 's2');
        expect(after.queue[after.currentIndex!].id, 's2');
        expect(after.queue.map((x) => x.id), isNot(contains('s1')));
      },
    );

    test('réponse arrivée après l arrêt : ignorée', () async {
      final late = Completer<List<Song>>();
      source = (seeds, {required limit}) => late.future;
      await notifier().setQueue(playlist);
      notifier().setSmartShuffle(true);
      notifier().setShuffle(false);
      late.complete(extra);
      await pumpEventQueue();
      expect(container.read(playerControllerProvider).queue, playlist);
    });

    test('catalogue en panne : aléatoire sans suggestion', () async {
      source = (seeds, {required limit}) => throw StateError('panne');
      await notifier().setQueue(playlist);
      notifier().setSmartShuffle(true);
      await pumpEventQueue();
      expect(container.read(playerControllerProvider).queue, playlist);
      expect(heard(), hasLength(5));
    });

    test('moveUpcoming : seul l ordre d écoute change', () async {
      await notifier().setQueue(playlist);
      notifier().setShuffle(true);
      final before = heard();
      await notifier().moveUpcoming(0, 2);
      expect(heard(), [before[1], before[2], before[0], ...before.skip(3)]);
      expect(container.read(playerControllerProvider).queue, playlist);
    });

    test('moveUpcoming hors aléatoire : la file suit', () async {
      await notifier().setQueue(playlist, startIndex: 1);
      await notifier().moveUpcoming(3, 0);
      expect(heard(), ['p5', 'p2', 'p3', 'p4']);
      expect(container.read(playerControllerProvider).song!.id, 'p1');
    });

    test('réordonner la file en aléatoire garde l ordre d écoute', () async {
      await notifier().setQueue(playlist);
      notifier().setShuffle(true);
      final before = heard();
      await notifier().reorderQueue(1, 4);
      expect(heard(), before);
      await notifier().reorderQueue(5, 0);
      expect(heard(), before);
    });

    test('la sourdine survit au changement de morceau', () async {
      await notifier().setQueue(playlist);
      await notifier().toggleMute();
      await notifier().next();
      expect(container.read(playerControllerProvider).muted, isTrue);
    });
  });

  test('CatalogSuggestions : artistes de la file puis leurs invités', () async {
    final catalog = _Catalog({
      'x': [
        song('x1', 'X', ids: ['x']),
        song('x2', 'X', ids: ['x', 'y']),
        song('deja', 'X', ids: ['x']),
      ],
      'y': [
        song('y1', 'Y', ids: ['y']),
      ],
    });
    final found = await CatalogSuggestions(catalog, random: Random(1))([
      song('deja', 'X', ids: ['x']),
      const Song(id: 'local', title: 'Local', artists: ['Z'], artistIds: ['']),
    ], limit: 10);
    expect(found.map((s) => s.id).toSet(), {'x1', 'x2', 'y1'});
    expect(catalog.asked, ['x', 'y']);
  });
}

class _Catalog implements MusicCatalogRepository {
  _Catalog(this.songs);

  final Map<String, List<Song>> songs;
  final List<String> asked = [];

  @override
  Future<Result<List<Song>, Failure>> artistSongs(
    String id, {
    int page = 0,
  }) async {
    asked.add(id);
    return Ok(songs[id]!);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
