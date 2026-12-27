// TDD du port de production vers la barre des tâches (correction
// 2026-10-26) : le port reçoit les commandes natives (`onTaskbarCommand`)
// **dès sa création**, pas seulement après la première publication sortante.
//
// Pourquoi c'est un contrat : les boutons ThumbBar sont posés dès le
// premier frame (mini-lecteur toujours présent) — le tout premier clic de
// l'utilisateur (play au repos) arrive AVANT toute `setNowPlaying`. Si
// l'abonnement au canal n'était monté qu'au premier appel sortant, ce clic
// serait avalé par le canal sans handler.
//
// Hôte de test : `TestWidgetsFlutterBinding` + messages plateforme simulés
// sur le canal réel `anymusic/window` (aucun runner Windows, aucune
// ITaskbarList3).
import 'package:anymusic/data/window/taskbar_thumb_port.dart';
import 'package:anymusic/features/player/taskbar_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('anymusic/window');
  const StandardMethodCodec codec = StandardMethodCodec();

  /// Simule la plateforme qui invoque [method] sur le canal de la fenêtre.
  Future<void> invokeFromPlatform(
    WidgetTester tester,
    String method,
    Object? arguments,
  ) {
    return tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(MethodCall(method, arguments)),
      (_) {},
    );
  }

  testWidgets(
    'une commande native reçue AVANT toute publication est émise sur le '
    'flux (premier clic au repos)',
    (tester) async {
      final port = TaskbarThumbPort();
      final received = <TaskbarCommand>[];
      final subscription = port.commands.listen(received.add);
      addTearDown(subscription.cancel);

      await invokeFromPlatform(tester, 'onTaskbarCommand', 'playPause');
      await tester.pump();

      expect(received, hasLength(1));
      expect(received.single.type, TaskbarCommandType.playPause);
    },
  );

  testWidgets('les quatre actions natives sont traduites, dans l\'ordre', (
    tester,
  ) async {
    final port = TaskbarThumbPort();
    final received = <TaskbarCommand>[];
    final subscription = port.commands.listen(received.add);
    addTearDown(subscription.cancel);

    await invokeFromPlatform(tester, 'onTaskbarCommand', 'previous');
    await invokeFromPlatform(tester, 'onTaskbarCommand', 'playPause');
    await invokeFromPlatform(tester, 'onTaskbarCommand', 'next');
    await invokeFromPlatform(tester, 'onTaskbarCommand', 'toggleLike');
    await tester.pump();

    expect(received.map((command) => command.type), [
      TaskbarCommandType.previous,
      TaskbarCommandType.playPause,
      TaskbarCommandType.next,
      TaskbarCommandType.toggleLike,
    ]);
  });

  testWidgets('une valeur hors contrat est filtrée (jamais inventée)', (
    tester,
  ) async {
    final port = TaskbarThumbPort();
    final received = <TaskbarCommand>[];
    final subscription = port.commands.listen(received.add);
    addTearDown(subscription.cancel);

    await invokeFromPlatform(tester, 'onTaskbarCommand', 'stop');
    await invokeFromPlatform(tester, 'onTaskbarCommand', null);
    await tester.pump();

    expect(received, isEmpty);
  });

  testWidgets('une publication sortante utilise bien le même canal', (
    tester,
  ) async {
    final port = TaskbarThumbPort();
    final log = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      log.add(call);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      ),
    );

    await port.setNowPlaying(title: 'T', artist: 'A', playing: true);
    await port.setLiked(true);
    await port.setLiked(null);
    await port.clearNowPlaying();

    expect(log[1].arguments, isTrue);
    expect(log[2].arguments, isNull);
    expect(log.map((call) => call.method), [
      'setTaskbarNowPlaying',
      'setTaskbarLiked',
      'setTaskbarLiked',
      'clearTaskbarNowPlaying',
    ]);
  });
}
