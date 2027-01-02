// Matrice de balayage T10 (fixes 18/19 du rapport de revue) !
//
// - fix 19 — chaque écran adressable par son chemin (les cinq branches de la
//   coquille, le lecteur plein écran, le détail de playlist et la fiche
//   d'artiste) rend SANS débordement aux trois largeurs de la refonte
//   (360 / 800 / 1440 px) ;
// - la tuile commune (SongTile + DownloadButton de la feature) tient à 360 px
//   dans son état « downloading » (barre + annulation) ;
// - fix 18 — tout contrôle à icône seule rendu à l'écran porte un libellé
//   accessible : tooltip de l'[IconButton] OU Semantics enveloppante
//   (balayage automatisé à 360 px, aucun libellé inventé).
//
// Montage = production (harnais `app()` / `appAt()`) ; taille de vue posée
// par le harnais du test responsive pour que les largeurs soient exactes.
// IMPORTANT : les écrans de chargement tournent un scheduler infini
// (spinner), jamais `pumpAndSettle` ici — des pumps bornés seulement.
import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/app.dart';
import '../shared/widgets/song_tile_test.dart' show NoPlaylists;
import 'responsive_test.dart' show setLogicalSize;

/// Dépôt factice : le transfert démarre puis RESTE en attente (compléteur
/// jamais résolu) — l'état `downloading` reste au rendu, sans progression ni
/// fin ; aucun fichier, aucun réseau.
class _PendingDownloadRepository implements DownloadRepository {
  @override
  Future<Result<DownloadedTrack, Failure>> download(
    Song song, {
    DownloadQuality quality = DownloadQuality.best,
    DownloadCancelToken? cancelToken,
    void Function(DownloadProgress)? onProgress,
  }) => Completer<Result<DownloadedTrack, Failure>>().future;

  @override
  Future<Result<DownloadedTrack?, Failure>> find(String id) async =>
      const Ok<DownloadedTrack?, Failure>(null);

  @override
  Future<Result<List<DownloadedTrack>, Failure>> list() async =>
      const Ok<List<DownloadedTrack>, Failure>([]);

  @override
  Future<Result<bool, Failure>> remove(String id) async =>
      const Ok<bool, Failure>(true);

  @override
  Future<Result<int, Failure>> bytesUsed() async => const Ok<int, Failure>(0);
}

const Song kTileSong = Song(
  id: 'tile-1',
  title: 'Skyfall',
  artists: ['Adele'],
  durationSeconds: 286,
  coverUrl: 'https://cdn.test/skyfall.jpg',
);

/// Les écrans adressables par leur chemin, tous montés par le harnais
/// complet (routeur, coquille ou chrome de haut niveau, dépôts réels).
const List<String> kScreens = <String>[
  '/search',
  '/library',
  '/playlists',
  '/downloads',
  '/settings',
  '/player',
  '/playlist/detail',
  '/artist/adele-1',
];

/// Pumps BORNÉS : les écrans montrent leurs loaders du dépôt réel — un
/// spinner est animé en continu, `pumpAndSettle` ne terminerait jamais.
Future<void> pumpBounded(WidgetTester t, {int frames = 40}) async {
  for (var frame = 0; frame < frames; frame++) {
    await t.pump(const Duration(milliseconds: 16));
  }
}

/// Libellé accessible d'un contrôle à icône seule : tooltip présent, ou
/// un ancêtre [Semantics] (en remontant l'arbre) porte un libellé non vide.
String? accessibleLabel(Element node) {
  final Widget self = node.widget;
  if (self is IconButton && self.tooltip != null) return self.tooltip;
  String? found;
  node.visitAncestorElements((Element ancestor) {
    final Widget widget = ancestor.widget;
    if (widget is IconButton && widget.tooltip != null) {
      found = widget.tooltip;
      return false;
    }
    if (widget is Semantics && (widget.properties.label?.isNotEmpty ?? false)) {
      found = widget.properties.label;
      return false;
    }
    return true;
  });
  return found;
}

/// Montage d'une tuile unique : le bouton de téléchargement est branché sur
/// le contrôleur réel (chemin de production), le dépôt reste factice pour
/// tenir l'état en attente.
Widget _tileHarness(DownloadRepository repository) => ProviderScope(
  overrides: [
    downloadsRepositoryProvider.overrideWithValue(repository),
    playlistRepositoryProvider.overrideWithValue(NoPlaylists()),
  ],
  child: app(
    const SongTile(song: kTileSong, onPlay: _noop, showDownload: true),
  ),
);

void _noop() {}

Widget appAtSize(String initialLocation, Size logicalSize) {
  setLogicalSize(logicalSize);
  return appAt(initialLocation);
}

/// Balayage d'un écran : chaque [IconButton] ACTIF porte un libellé
/// accessible (tooltip ou Semantics enveloppante). Un bouton neutralisé
/// (`onPressed: null`) n'est pas une cible : il n'est pas balayé.
void expectEveryIconButtonLabeled(WidgetTester t, String screen) {
  for (final button
      in t.widgetList(find.byType(IconButton)).cast<IconButton>()) {
    if (button.onPressed == null) continue;
    final label = accessibleLabel(t.element(find.byWidget(button)));
    expect(
      label,
      isNotNull,
      reason:
          '$screen : un contrôle à icône seule doit être étiqueté '
          '(tooltip ou Semantics), icône=${button.icon}',
    );
    expect(label, isNotEmpty, reason: '$screen : libellé vide');
  }
}

void main() {
  group('responsive : 360, 800, 1440 px sur chaque écran (fix 19)', () {
    for (final route in kScreens) {
      for (final (width, height) in const [
        (360.0, 740.0),
        (800.0, 900.0),
        (1440.0, 900.0),
      ]) {
        shellTest('écran $route à ${width.round()} px : aucun débordement', (
          t,
        ) async {
          await t.pumpWidget(appAtSize(route, Size(width, height)));
          await pumpBounded(t);
          expect(t.takeException(), isNull, reason: '$route à $width px');
        });
      }
    }
  });

  group('tuile en téléchargement (fix 19, SongTile downloading à 360)', () {
    shellTest('progression et annulation tiennent à 360 px, cible ≥ 44 px', (
      t,
    ) async {
      setLogicalSize(const Size(360, 740));
      final repository = _PendingDownloadRepository();
      await t.pumpWidget(_tileHarness(repository));
      await t.pump();

      final container = ProviderScope.containerOf(
        t.element(find.byType(SongTile)),
      );
      // État idle : la tuile commence par « Télécharger ».
      expect(find.byTooltip('Télécharger ${kTileSong.title}'), findsOneWidget);

      // Transfert en cours : le même bouton montre la progression et annule.
      unawaited(
        container
            .read(downloadsControllerProvider.notifier)
            .downloadSong(kTileSong),
      );
      await t.pump();
      await t.pump();

      final cancel = find.byTooltip(
        'Annuler le téléchargement de ${kTileSong.title}',
      );
      expect(cancel, findsOneWidget);
      expect(
        t
            .getSize(
              find.ancestor(of: cancel, matching: find.byType(IconButton)),
            )
            .shortestSide,
        greaterThanOrEqualTo(44),
        reason: 'annulation pendant un transfert : cible ≥ 44 px',
      );
      expect(
        t.getSize(find.byKey(const Key('song-tile'))).height,
        greaterThanOrEqualTo(44),
        reason: 'la ligne reste une cible ≥ 44 px',
      );
      expect(t.takeException(), isNull, reason: 'aucun débordement à 360 px');
    });
  });

  group('balayage accessible : contrôles à icône seule étiquetés (fix 18)', () {
    shellTest('réglages : chaque IconButton actif porte un libellé', (t) async {
      await t.pumpWidget(appAtSize('/settings', const Size(360, 740)));
      await pumpBounded(t);
      expectEveryIconButtonLabeled(t, '/settings');
      expect(t.takeException(), isNull);
    });

    shellTest(
      'lecteur plein écran : chaque IconButton actif porte un libellé',
      (t) async {
        await t.pumpWidget(appAtSize('/player', const Size(360, 740)));
        await pumpBounded(t);
        expectEveryIconButtonLabeled(t, '/player');
        expect(t.takeException(), isNull);
      },
    );
  });
}
