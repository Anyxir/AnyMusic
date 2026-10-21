// Tests de SongTile (tâche 5, refonte Liquid Glass 2026-10-20).
// TDD : écrits AVANT lib/shared/widgets/song_tile.dart.
//
// Couverture : ligne opaque (jamais de verre dans le kit), pochette 56 jeton,
// titre sur une ligne (ellipsis AUTORISÉ uniquement sur le titre), métadonnées,
// durée à droite, tap → onPlay (InkWell, cible ≥ 44 px, sous Windows aussi),
// sémantique « Lire X de Y », showDownload → un DownloadButton, clé
// passthrough, trailing optionnel. Aucun débordement à 360 / 800 / 1440 px.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/download_button.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_metadata_line.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';
import '../../features/downloads/downloads_controller_test.dart'
    show FakeDownloadRepository;

const Song kSong = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  albumName: '21',
  year: '2011',
  durationSeconds: 286,
);

Widget harness(Widget child, {FakeDownloadRepository? repository}) =>
    ProviderScope(
      overrides: [
        if (repository != null)
          downloadsRepositoryProvider.overrideWithValue(repository),
      ],
      child: app(child),
    );

AnymusicTokens tokensOfStandardTheme() =>
    buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;

void main() {
  group('lecture', () {
    testWidgets('tap → onPlay invoqué une seule fois', (t) async {
      var plays = 0;
      await t.pumpWidget(harness(SongTile(song: kSong, onPlay: () => plays++)));

      // Cible du lecteur : le tap passe sur le titre — le lien artiste,
      // cible propre, capture ses propres appuis seulement.
      await t.tap(find.text('Skyfall'));
      expect(plays, 1);
      expect(t.takeException(), isNull);
    });

    testWidgets('sémantique « Lire X de Y » et rôle button', (t) async {
      await t.pumpWidget(harness(SongTile(song: kSong)));

      final semantics = t.getSemantics(
        find.byKey(const Key('song-tile-semantics')),
      );
      expect(semantics.flagsCollection.isButton, isTrue);
      expect(semantics.label, 'Lire Skyfall de Adele');
    });

    testWidgets('cible ≥ 44 px (et sous Windows, densité compacte)', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await t.pumpWidget(harness(SongTile(song: kSong)));

        expect(
          t.getSize(find.byKey(const Key('song-tile'))).height,
          greaterThanOrEqualTo(44),
          reason: 'cible de lecture ≥ 44 px sous Windows',
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('composition', () {
    testWidgets('pochette 56 jeton, titre 1 ligne ellipsis autorisé', (
      t,
    ) async {
      await t.pumpWidget(harness(SongTile(song: kSong)));

      expect(find.byType(SongCover), findsOneWidget);
      expect(
        t.getSize(find.byType(SongCover)).shortestSide,
        tokensOfStandardTheme().size56,
      );
      final title = t.widget<Text>(find.text('Skyfall'));
      expect(title.maxLines, 1);
      // ellipsis AUTORISÉ uniquement sur le titre :
      expect(title.overflow, TextOverflow.ellipsis);
      // métadonnées : la ligne commune (gérée par son propre test) :
      expect(find.byType(SongMetadataLine), findsOneWidget);
    });

    testWidgets('durée affichée à droite, une seule fois', (t) async {
      await t.pumpWidget(harness(SongTile(song: kSong)));

      expect(find.text('4:46'), findsOneWidget);
    });

    testWidgets('durée inconnue : rien à droite, jamais inventée', (t) async {
      const song = Song(id: 'x', title: 'Hello', artists: ['Adele']);
      await t.pumpWidget(harness(SongTile(song: song)));

      expect(find.textContaining(':'), findsNothing);
    });

    testWidgets('clé passthrough préservée', (t) async {
      await t.pumpWidget(
        harness(SongTile(key: const Key('song-tile-x'), song: kSong)),
      );

      expect(find.byKey(const Key('song-tile-x')), findsOneWidget);
    });

    testWidgets('trailing optionnel rendu tel quel', (t) async {
      await t.pumpWidget(
        harness(
          SongTile(song: kSong, trailing: const Icon(Icons.favorite_border)),
        ),
      );

      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
    });
  });

  group('téléchargement intégré', () {
    testWidgets('showDownload : un DownloadButton, et un seul', (t) async {
      await t.pumpWidget(
        harness(
          SongTile(song: kSong, showDownload: true),
          repository: FakeDownloadRepository(),
        ),
      );

      expect(find.byType(DownloadButton), findsOneWidget);
    });

    testWidgets('sans showDownload : aucun bouton', (t) async {
      await t.pumpWidget(
        harness(SongTile(song: kSong), repository: FakeDownloadRepository()),
      );

      expect(find.byType(DownloadButton), findsNothing);
    });
  });

  group('limites de rendu', () {
    testWidgets('aucun débordement à 360, 800, 1440 (avec bouton)', (t) async {
      for (final size in const [(360, 640), (800, 900), (1440, 900)]) {
        t.view.physicalSize = Size(size.$1.toDouble(), size.$2.toDouble());
        t.view.devicePixelRatio = 1.0;
        addTearDown(t.view.reset);

        await t.pumpWidget(
          harness(
            SongTile(song: kSong, showDownload: true),
            repository: FakeDownloadRepository(),
          ),
        );

        expect(t.takeException(), isNull, reason: 'largeur ${size.$1}');
      }
    });
  });
}
