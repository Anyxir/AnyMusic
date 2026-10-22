// Tests du routeur T6 (refonte Liquid Glass) : cinq branches, démarrage sur
// Playlists, `/` redirigé, 404 ramenant aux playlists, branche conservée,
// route de haut niveau `/playlist/:id` passée par le routeur (plus de
// `Navigator.push` local) avec retour par la barre de navigation.
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/features/downloads/presentation/downloads_screen.dart';
import 'package:anymusic/features/library/presentation/library_screen.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/features/playlists/presentation/playlist_detail_screen.dart';
import 'package:anymusic/features/playlists/presentation/playlists_screen.dart';
import 'package:anymusic/features/search/presentation/search_screen.dart';
import 'package:anymusic/features/settings/presentation/settings_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';

void main() {
  shellTest('démarre sur Playlists, cinq destinations, plus d Accueil', (
    t,
  ) async {
    await t.pumpWidget(app());
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(find.byKey(const Key('nav-home')), findsNothing);
    for (final key in const [
      'nav-search',
      'nav-library',
      'nav-playlists',
      'nav-downloads',
      'nav-settings',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget, reason: key);
    }
  });

  shellTest('navigation entre les 5 branches conserve la branche', (t) async {
    await t.pumpWidget(app());
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('nav-library')));
    await t.pumpAndSettle();
    expect(find.byType(LibraryScreen), findsOneWidget);
    await t.tap(find.byKey(const Key('nav-playlists')));
    await t.pumpAndSettle();
    // Retour possible, branche conservée.
    expect(find.byType(PlaylistsScreen), findsOneWidget);
  });

  shellTest('`/` redirige vers `/playlists`', (t) async {
    await t.pumpWidget(appAt('/'));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistsScreen), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  shellTest('route inconnue -> 404 lisible + retour playlists', (t) async {
    await t.pumpWidget(appAt('/route-inconnue'));
    expect(find.text('Page introuvable'), findsOneWidget);
    await t.tap(find.byKey(const Key('back-home')));
    await t.pumpAndSettle();
    expect(find.byType(PlaylistsScreen), findsOneWidget);
  });

  shellTest(
    'sous Windows : le retour du 404 « Retour aux playlists » >= 44 px',
    (t) async {
      // Fix-round T6 : `tapTargetSize: padded` seul mesure 40 px sous Windows
      // (densité compacte −8), sous le plancher de 44 — même défaut que le
      // bouton « Réessayer » du StateView (rouge : t6fix-cycle1-red.txt).
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await t.pumpWidget(appAt('/route-inconnue'));
        expect(
          t.getSize(find.byKey(const Key('back-home'))).shortestSide,
          greaterThanOrEqualTo(44),
          reason: 'retour aux playlists ≥ 44 px sous Windows',
        );
        expect(t.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  shellTest('les 5 cibles du rail font >= 44 px et portent une Semantics', (
    t,
  ) async {
    await t.pumpWidget(app());
    for (final k in const [
      'nav-search',
      'nav-library',
      'nav-playlists',
      'nav-downloads',
      'nav-settings',
    ]) {
      final f = find.byKey(Key(k));
      expect(t.getSize(f).height, greaterThanOrEqualTo(44), reason: k);
      expect(t.getSemantics(f), isNotNull, reason: k);
    }
  });

  shellTest('les 5 branches sont atteignables, sans débordement', (t) async {
    await t.pumpWidget(app());
    final targets = <String, Type>{
      'nav-search': SearchScreen,
      'nav-library': LibraryScreen,
      'nav-playlists': PlaylistsScreen,
      'nav-downloads': DownloadsScreen,
      'nav-settings': SettingsScreen,
    };
    for (final target in targets.entries) {
      await t.tap(find.byKey(Key(target.key)));
      await t.pumpAndSettle();
      expect(find.byType(target.value), findsOneWidget, reason: target.key);
      expect(
        t.takeException(),
        isNull,
        reason: 'débordement sur ${target.key}',
      );
    }
  });

  shellTest(
    'les 5 libellés de navigation sont annoncés en entier (rail >= 600 px)',
    (t) async {
      // Le rail est un widget non réfractif : le libellé complet — jamais
      // d'ellipsis sur un nom de destination (spec §10).
      await t.pumpWidget(app());
      for (final label in const [
        'Recherche',
        'Bibliothèque',
        'Playlists',
        'Téléchargements',
        'Réglages',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
    },
  );

  shellTest('deep link: chaque chemin (et `/`) ouvre directement son écran', (
    t,
  ) async {
    final routes = <String, Type>{
      '/': PlaylistsScreen, // `/` redirigé vers /playlists
      '/search': SearchScreen,
      '/library': LibraryScreen,
      '/playlists': PlaylistsScreen,
      '/downloads': DownloadsScreen,
      '/settings': SettingsScreen,
    };
    for (final route in routes.entries) {
      await t.pumpWidget(appAt(route.key));
      await t.pumpAndSettle();
      expect(find.byType(route.value), findsOneWidget, reason: route.key);
      expect(t.takeException(), isNull, reason: route.key);
    }
  });

  group('route /playlist/:id (haut niveau, hors coquille)', () {
    Future<void> seedPlaylist(WidgetTester t) async {
      await t.pumpWidget(appAt('/playlists'));
      await t.pumpAndSettle();
      final container = ProviderScope.containerOf(
        t.element(find.byKey(const Key('playlists-screen'))),
      );
      final result = await container
          .read(playlistsControllerProvider.notifier)
          .create('Fruits');
      expect(result, isA<Ok>());
      await t.pumpAndSettle();
    }

    shellTest('la carte pousse la route nommée, la barre fait retour', (
      t,
    ) async {
      await seedPlaylist(t);
      await t.tap(find.text('Fruits'));
      await t.pumpAndSettle();

      expect(find.byType(PlaylistDetailScreen), findsOneWidget);

      // Retour par la barre (mécanique GlassAppBar, clé dédiée).
      await t.tap(find.byKey(const Key('playlist-detail-back')));
      await t.pumpAndSettle();
      expect(find.byType(PlaylistDetailScreen), findsNothing);
      expect(find.byType(PlaylistsScreen), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    shellTest('deep link du détail : écran de haut niveau rendu', (t) async {
      await t.pumpWidget(appAt('/playlist/inconnue'));
      await t.pumpAndSettle();
      expect(find.byType(PlaylistDetailScreen), findsOneWidget);
      // La playlist n'existe pas dans la base : état d'erreur explicite,
      // jamais un écran blanc.
      expect(t.takeException(), isNull);
    });
  });
}
