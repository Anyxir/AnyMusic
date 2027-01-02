// Affichage Discord : ce qui est envoyé, et quand.
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/discord_presence.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Rpc extends DiscordRpc {
  final List<String?> titles = [];

  @override
  Future<void> show(DiscordActivity? activity) async =>
      titles.add(activity?['details'] as String?);
}

class _Player extends PlayerNotifier {
  @override
  PlayerState build() => const PlayerState();

  void emit(PlayerState next) => state = next;
}

PlayerState _playing(String title, {int at = 0, String? cover}) => PlayerState(
  song: Song(
    id: title,
    title: title,
    artists: const ['A', 'B'],
    coverUrl: cover,
  ),
  status: PlayerStatus.playing,
  position: Duration(seconds: at),
  duration: const Duration(minutes: 3),
);

void main() {
  test('titre, artistes, avancement et pochette en ligne', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1000000);
    final a = discordActivityOf(
      _playing('X', at: 10, cover: 'https://img/c.jpg'),
      now,
    )!;
    expect(a['details'], 'X '); // Deux caractères au moins.
    expect(a['state'], 'A, B');
    expect(a['timestamps'], {'start': 990000, 'end': 1170000});
    expect(a['assets'], {'large_image': 'https://img/c.jpg'});

    final long = discordActivityOf(_playing('é' * 200, cover: 'local:1'), now)!;
    expect((long['details']! as String).length, 128);
    expect(long.containsKey('assets'), isFalse);
    expect(discordActivityOf(const PlayerState(), now), isNull);
  });

  testWidgets('envoie au changement, espace les envois, s’efface', (t) async {
    SharedPreferences.setMockInitialValues({});
    final rpc = _Rpc();
    final container = ProviderContainer(
      overrides: [
        discordRpcProvider.overrideWithValue(rpc),
        playerControllerProvider.overrideWith(_Player.new),
      ],
    );
    await t.pumpWidget(const SizedBox());
    container.listen(discordPresenceProvider, (_, _) {});
    final player = container.read(playerControllerProvider.notifier) as _Player;
    await t.pump();

    player.emit(_playing('un'));
    await t.pump(const Duration(milliseconds: 1));
    expect(rpc.titles, ['un']);

    // Rafale : seul le dernier titre part, une fois le délai passé.
    player.emit(_playing('deux'));
    player.emit(_playing('trois'));
    await t.pump(const Duration(milliseconds: 1));
    expect(rpc.titles, ['un']);
    await t.pump(const Duration(seconds: 4));
    expect(rpc.titles, ['un', 'trois']);

    await container.read(discordPresenceProvider.notifier).setEnabled(false);
    await t.pump(const Duration(seconds: 4));
    expect(rpc.titles, ['un', 'trois', null]);
    player.emit(_playing('quatre'));
    await t.pump(const Duration(seconds: 4));
    expect(rpc.titles, hasLength(3));
    container.dispose();
  });
}
