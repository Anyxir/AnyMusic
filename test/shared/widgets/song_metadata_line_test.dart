// Tests de SongMetadataLine (tâche 5, refonte Liquid Glass 2026-10-20).
// TDD : écrits AVANT lib/shared/widgets/song_metadata_line.dart.
//
// Couverture : segments artistes (via ArtistLinks) / album / année / durée,
// chaque segment omis si la source ne le fournit (jamais de contenu inventé),
// séparateur « · », maxLines configurable, aucun TextOverflow.ellipsis, aucun
// débordement à 360 px, formateur de durée m:ss (et h:mm:ss au-delà de l'heure).
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/widgets/artist_links.dart';
import 'package:anymusic/shared/widgets/song_metadata_line.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app.dart';

const Song kFull = Song(
  id: 'WQhKX4KX',
  title: 'Skyfall',
  artists: ['Adele'],
  artistIds: ['a1'],
  albumName: '21',
  year: '2011',
  durationSeconds: 286,
);

void main() {
  group('segments', () {
    testWidgets('tout fourni : artistes sur leur ligne, album · année · durée '
        'sur la suivante, deux séparateurs', (t) async {
      await pumpGlass(t, const SongMetadataLine(song: kFull));

      expect(find.byType(ArtistLinks), findsOneWidget);
      expect(find.text('21'), findsOneWidget);
      expect(find.text('2011'), findsOneWidget);
      expect(find.text('4:46'), findsOneWidget);
      expect(
        find.text('·'),
        findsNWidgets(2),
        reason: 'séparateurs uniquement sur la ligne album · année · durée',
      );
      // Deux lignes distinctes : album SUR sa propre ligne, sous les artistes.
      final artists = find.byType(ArtistLinks);
      final album = t.getTopLeft(find.text('21')).dy;
      expect(
        album,
        greaterThanOrEqualTo(t.getBottomLeft(artists).dy),
        reason: 'ligne artistes puis ligne album',
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('durée seule : aucun séparateur, aucun segment inventé', (
      t,
    ) async {
      const song = Song(
        id: 'x',
        title: 'Hello',
        artists: [],
        durationSeconds: 286,
      );
      await pumpGlass(t, SongMetadataLine(song: song));

      expect(find.text('·'), findsNothing);
      expect(find.text('21'), findsNothing);
      expect(find.text('2011'), findsNothing);
      expect(find.text('4:46'), findsOneWidget);
    });

    testWidgets('sans artistes : la ligne album monte seule, aucun repli', (
      t,
    ) async {
      const song = Song(
        id: 'x',
        title: 'Hello',
        artists: [],
        albumName: '25',
        year: '2015',
      );
      await pumpGlass(t, SongMetadataLine(song: song));

      expect(find.byType(ArtistLinks), findsNothing);
      expect(find.text('25'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('aucune donnée : le composant se replie silencieusement', (
      t,
    ) async {
      const song = Song(id: 'x', title: 'Hello', artists: []);
      await pumpGlass(t, SongMetadataLine(song: song));

      expect(find.byType(Text), findsNothing);
      expect(find.byType(ArtistLinks), findsNothing);
    });

    testWidgets('showDuration: false — la durée est retirée de la ligne', (
      t,
    ) async {
      await pumpGlass(
        t,
        const SongMetadataLine(song: kFull, showDuration: false),
      );

      expect(find.text('4:46'), findsNothing);
      expect(find.text('21'), findsOneWidget);
    });

    testWidgets('album : la donnée s’appelle albumName, jamais inventée', (
      t,
    ) async {
      const song = Song(
        id: 'x',
        title: 'Hello',
        artists: ['Adele'],
        albumName: '25',
      );
      await pumpGlass(t, SongMetadataLine(song: song));

      expect(find.text('25'), findsOneWidget);
      expect(find.text('2011'), findsNothing, reason: 'année absente → omise');
    });
  });

  group('format de durée', () {
    test('m:ss local ; h:mm:ss au-delà d’une heure', () {
      expect(formatSongDuration(0), '0:00');
      expect(formatSongDuration(59), '0:59');
      expect(formatSongDuration(60), '1:00');
      expect(formatSongDuration(61), '1:01');
      expect(formatSongDuration(286), '4:46');
      expect(formatSongDuration(3661), '1:01:01');
      expect(formatSongDuration(3723), '1:02:03');
    });
  });

  group('limites de rendu', () {
    testWidgets('maxLines configurable (incluse dans les Texts)', (t) async {
      const song = Song(
        id: 'x',
        title: 'Hello',
        artists: ['Adele'],
        albumName: 'Un très long nom d’album au détail',
      );
      await pumpGlass(t, const SongMetadataLine(song: song, maxLines: 2));

      final album = t.widget<Text>(
        find.text('Un très long nom d’album au détail'),
      );
      expect(album.maxLines, 2);
    });

    testWidgets('aucun débordement à 360 px avec des libellés longs', (
      t,
    ) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);

      const song = Song(
        id: 'x',
        title: 'Hello',
        artists: ['Adele Adkins Laurie Blue'],
        artistIds: ['a1'],
        albumName: 'Un très long nom d’album au détail',
        year: '2011',
        durationSeconds: 286,
      );
      await pumpGlass(t, SongMetadataLine(song: song));

      // ellipsis interdit sur le bloc métadonnées (Wrap sous le titre) :
      expect(
        t.widgetList<Text>(find.byType(Text)).map((w) => w.overflow),
        everyElement(isNot(TextOverflow.ellipsis)),
        reason: 'jamais d’ellipsis sur le bloc métadonnées',
      );
      expect(t.takeException(), isNull, reason: 'aucun débordement');
    });
  });
}
