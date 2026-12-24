// Coquille de bureau Lucid : rail, pages playlist dans la coquille, retour,
// panneau « À l'écoute », lecteur, réglages d'apparence — sans débordement.
import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/lucid_player_bar.dart';
import 'package:anymusic/features/player/presentation/mini_player.dart';
import 'package:anymusic/features/player/presentation/now_playing_panel.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:anymusic/shared/widgets/lucid_song_table.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

Song _song(int i) => Song(
  id: 's$i',
  title: 'Un titre plutôt long numéro $i',
  artists: const ['Artiste un', 'Artiste deux'],
  artistIds: const ['a1', 'a2'],
  albumName: 'Album $i',
  durationSeconds: 200 + i,
  coverUrl: 'https://cdn.test/$i.jpg',
);

void main() {
  Future<ProviderContainer> open(
    WidgetTester t, {
    Size size = const Size(1100, 705),
    String location = '/playlists',
  }) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(appAtWithOverrides(location, amDesktopOverrides()));
    await t.pumpAndSettle();
    return ProviderScope.containerOf(
      t.element(find.byKey(const Key('nav-rail'))),
    );
  }

  /// Playlist « Route » de [count] morceaux ; renvoie son identifiant.
  Future<String> seed(WidgetTester t, ProviderContainer c, int count) async {
    final playlists = c.read(playlistsControllerProvider.notifier);
    await playlists.create('Route');
    await t.pumpAndSettle();
    final id = c
        .read(playlistsControllerProvider)
        .playlists
        .firstWhere((p) => p.name == 'Route')
        .id;
    for (var i = 0; i < count; i++) {
      await playlists.addSong(id, _song(i));
    }
    await t.pumpAndSettle();
    return id;
  }

  shellTest('le rail change de page et la recherche s ouvre en haut', (
    t,
  ) async {
    await open(t);
    expect(find.byKey(const Key('playlists-screen')), findsOneWidget);
    await t.tap(find.byKey(const Key('nav-settings')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('am-settings-aside')), findsOneWidget);
    await t.tap(find.byKey(const Key('lucid-search')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('am-settings-aside')), findsNothing);
    expect(t.takeException(), isNull);
  });

  // Gel du 2026-12-24 : la souris qui quitte puis retrouve une icône avant la
  // fin du fondu créait deux enfants de même clé ; l'écran ne suivait plus.
  shellTest('survols rapides du rail : l écran suit toujours la route', (
    t,
  ) async {
    // Mode souris : sans lui, le harnais (Android) ignore le survol.
    final strategy = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = strategy);
    await open(t);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    const away = Offset(600, 300);
    await mouse.addPointer(location: away);
    for (final tab in ['library', 'downloads', 'playlists', 'settings']) {
      final at = t.getCenter(find.byKey(Key('nav-$tab')));
      for (final spot in [at, away, at, away, at]) {
        await mouse.moveTo(spot);
        await t.pump();
        await t.pump(const Duration(milliseconds: 40));
        expect(t.takeException(), isNull, reason: 'survol $tab');
      }
      await mouse.down(at);
      await mouse.up();
      await t.pump(const Duration(milliseconds: 40));
    }
    await t.pumpAndSettle();
    expect(find.byKey(const Key('am-settings-aside')), findsOneWidget);
  });

  shellTest('panneau à l écoute basculé vite', (t) async {
    final c = await open(t);
    final id = await seed(t, c, 3);
    await t.tap(find.byKey(Key('playlist-card-$id')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('playlist-play')));
    await t.pumpAndSettle();
    for (var i = 0; i < 6; i++) {
      await t.tap(find.byKey(const Key('lucid-bar-panel')));
      await t.pump(const Duration(milliseconds: 60));
      expect(t.takeException(), isNull, reason: 'bascule $i');
    }
    await t.pumpAndSettle();
    expect(find.byType(NowPlayingPanel), findsOneWidget);
  });

  shellTest('plein écran : bouton, F11 et Échap', (t) async {
    final c = await open(t);
    final ops = c.read(windowOpsProvider) as FakeWindowOps;
    final id = await seed(t, c, 3);
    await t.tap(find.byKey(Key('playlist-card-$id')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('playlist-play')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('am-window-close')), findsOneWidget);

    await t.tap(find.byKey(const Key('window-fullscreen')));
    await t.pumpAndSettle();
    expect(ops.fullscreen, isTrue);
    expect(find.byKey(const Key('am-window-close')), findsNothing);

    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(ops.fullscreen, isFalse);
    expect(find.byKey(const Key('am-window-close')), findsOneWidget);

    await t.sendKeyEvent(LogicalKeyboardKey.f11);
    await t.pumpAndSettle();
    expect(ops.fullscreen, isTrue);

    // Échap ferme d'abord la fenêtre de dialogue ouverte.
    final dialog = showDialog<void>(
      context: t.element(find.byKey(const Key('nav-rail'))),
      builder: (_) => const AlertDialog(key: Key('dialogue')),
    );
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    await dialog;
    expect(find.byKey(const Key('dialogue')), findsNothing);
    expect(ops.fullscreen, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(ops.fullscreen, isFalse);

    // Les temps ne touchent plus la barre.
    final bar = t.getRect(find.byKey(const Key('mini-player-seek-zone')));
    final before = t.getRect(find.byKey(const Key('mini-player-position')));
    final after = t.getRect(find.byKey(const Key('mini-player-duration')));
    expect(bar.left - before.right, 12);
    expect(after.left - bar.right, 12);
    expect(t.takeException(), isNull);
  });

  for (final size in const [Size(1100, 705), Size(1600, 900)]) {
    shellTest('playlist dans la coquille puis retour (${size.width})', (
      t,
    ) async {
      final c = await open(t, size: size);
      final id = await seed(t, c, 5);
      await t.tap(find.byKey(Key('playlist-card-$id')));
      await t.pumpAndSettle();

      expect(find.byKey(const Key('playlist-detail-screen')), findsOneWidget);
      expect(find.byKey(const Key('nav-rail')), findsOneWidget);
      expect(find.byType(LucidSongRow), findsWidgets);
      expect(find.byType(MiniPlayer), findsNothing);

      await t.tap(find.byKey(const Key('playlist-play')));
      await t.pumpAndSettle();
      expect(c.read(playerControllerProvider).queue, hasLength(5));
      expect(find.byType(NowPlayingPanel), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(LucidPlayerBar),
          matching: find.byKey(const Key('mini-player-title')),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);

      await t.tap(find.byKey(const Key('lucid-bar-panel')));
      await t.pumpAndSettle();
      expect(find.byType(NowPlayingPanel), findsNothing);

      await t.tap(find.byKey(const Key('lucid-back')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('playlist-detail-screen')), findsNothing);
      expect(find.byKey(const Key('playlists-screen')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  shellTest('supprimer la playlist ouverte ramène à la liste', (t) async {
    final c = await open(t);
    final id = await seed(t, c, 1);
    await t.tap(find.byKey(Key('playlist-card-$id')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('playlist-detail-delete')));
    await t.pumpAndSettle();
    await t.tap(find.text('Supprimer').last);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('playlists-screen')), findsOneWidget);
    expect(find.byKey(Key('playlist-card-$id')), findsNothing);
  });

  shellTest('le lecteur plein écran couvre la coquille, artiste compris', (
    t,
  ) async {
    final c = await open(t);
    await c.read(playerControllerProvider.notifier).setQueue([_song(1)]);
    await t.pumpAndSettle();
    // Le lecteur et la fiche ont des indicateurs de chargement sans fin :
    // attentes bornées.
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.tap(find.byKey(const Key('mini-player-open')));
    await settle();
    expect(find.byKey(const Key('nav-rail')), findsNothing);
    expect(t.takeException(), isNull);

    // Artiste ouvert depuis le lecteur : il se referme, la fiche s'ouvre
    // dans la coquille.
    await t.tap(find.byKey(const Key('artist-link-Artiste un')).first);
    await settle();
    expect(find.byKey(const Key('artist-screen')), findsOneWidget);
    expect(find.byKey(const Key('nav-rail')), findsOneWidget);
    await t.tap(find.byKey(const Key('lucid-back')));
    await settle();
    expect(find.byKey(const Key('artist-screen')), findsNothing);
    expect(t.takeException(), isNull);
  });

  shellTest('titre et artistes du morceau en cours cliquables', (t) async {
    final c = await open(t);
    await c.read(playerControllerProvider.notifier).setQueue([_song(1)]);
    await t.pumpAndSettle();
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    final artist = find.byKey(const Key('artist-screen'));
    final lines = {
      'panneau': find.byKey(const Key('now-playing-artists')),
      'barre': find.descendant(
        of: find.byType(LucidPlayerBar),
        matching: find.byType(ArtistLine),
      ),
    };
    for (final MapEntry(key: place, value: line) in lines.entries) {
      // Deux clics : la fiche ne s'empile pas sur elle-même.
      for (var i = 0; i < 2; i++) {
        await t.tapAt(t.getTopLeft(line) + const Offset(10, 8));
        await settle();
        expect(artist, findsOneWidget, reason: place);
      }
      await t.tap(find.byKey(const Key('lucid-back')));
      await settle();
      expect(artist, findsNothing, reason: place);
    }

    await t.tap(find.byKey(const Key('now-playing-title')));
    await settle();
    expect(find.byKey(const Key('player-back')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('réglages : l apparence s applique et se rétablit', (t) async {
    await open(t, location: '/settings', size: const Size(1100, 1600));
    await t.tap(find.byKey(const Key('am-settings-group-Apparence')));
    await t.pumpAndSettle();
    await t.tap(find.text('Noir uni'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('lucid-backdrop')), findsNothing);
    await t.tap(find.byKey(const Key('appearance-reset')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('lucid-backdrop')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
