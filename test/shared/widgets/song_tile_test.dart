// Tests de SongTile (tâche 5, refonte Liquid Glass 2026-10-20).
// TDD : écrits AVANT lib/shared/widgets/song_tile.dart.
//
// Couverture : ligne opaque (jamais de verre dans le kit), pochette 56 jeton,
// titre sur une ligne (ellipsis AUTORISÉ uniquement sur le titre), métadonnées,
// durée à droite, tap → onPlay (InkWell, cible ≥ 44 px, sous Windows aussi),
// sémantique « Lire X de Y », showDownload → téléchargement et cœur, clé
// passthrough, trailing optionnel. Aucun débordement à 360 / 800 / 1440 px.
import 'package:anymusic/core/theme/anymusic_theme.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playlist_repository.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/downloads/presentation/song_download_action.dart';
import 'package:anymusic/features/player/presentation/song_like_button.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_tile.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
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

/// Le cœur de la tuile lit les playlists.
class NoPlaylists extends Fake implements PlaylistRepository {
  @override
  Stream<List<Playlist>> watchAll() => Stream.value(const []);
}

Widget harness(Widget child, {FakeDownloadRepository? repository}) =>
    ProviderScope(
      overrides: [
        if (repository != null) ...[
          downloadsRepositoryProvider.overrideWithValue(repository),
          playlistRepositoryProvider.overrideWithValue(NoPlaylists()),
        ],
      ],
      child: app(child),
    );

AnymusicTokens tokensOfStandardTheme() =>
    buildAnymusicTheme(AnymusicAppearance.standard)
        .extension<AnymusicTokens>()!;

/// Jeton AnyMusic `borderWhiteAlpha14` lu dans le thème du harnais (§6.5
/// `bg-border-alpha-14` : état de survol des rangées, jamais une couleur
/// libre hors jeton).
Color contextAmAlpha14(WidgetTester t) =>
    Theme.of(t.element(find.byType(SongTile)))
        .extension<AmTokens>()!
        .borderWhiteAlpha14;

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

    testWidgets('avec onPlay : sémantique « Lire X de Y » et rôle button', (
      t,
    ) async {
      await t.pumpWidget(harness(SongTile(song: kSong, onPlay: () {})));

      final properties = t
          .widget<Semantics>(find.byKey(const Key('song-tile-semantics')))
          .properties;
      expect(properties.button, isTrue);
      expect(properties.label, 'Lire Skyfall de Adele');
    });

    testWidgets(
      'sans onPlay : aucun rôle button ni libellé « Lire » (la cible est inerte)',
      (t) async {
        // Revue T5 (correction T7) : quand la ligne n'est pas jouable, la
        // sémantique ne promet rien — pas de rôle appuyable, pas de libellé
        // « Lire », sinon le lecteur d'écran ment.
        await t.pumpWidget(harness(SongTile(song: kSong)));

        final properties = t
            .widget<Semantics>(find.byKey(const Key('song-tile-semantics')))
            .properties;
        expect(
          properties.button,
          isFalse,
          reason: 'InkWell inerte → pas de rôle appuyable',
        );
        expect(
          properties.label,
          isNull,
          reason: 'pas de libellé « Lire » sans action réelle',
        );
      },
    );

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
    testWidgets(
      'pochette 40 jeton (densité AnyMusic), titre 1 ligne ellipsis',
      (t) async {
        await t.pumpWidget(harness(SongTile(song: kSong)));

        expect(find.byType(SongCover), findsOneWidget);
        expect(
          t.getSize(find.byType(SongCover)).shortestSide,
          tokensOfStandardTheme().size40,
          reason: 'rangée dense AnyMusic : vignette 40 px (E-16)',
        );
        final title = t.widget<Text>(find.text('Skyfall'));
        expect(title.maxLines, 1);
        // ellipsis AUTORISÉ uniquement sur le titre :
        expect(title.overflow, TextOverflow.ellipsis);
        // métadonnées : une seule ligne d'artistes (rangée AnyMusic) :
        expect(t.widget<Text>(find.text('Adele')).maxLines, 1);
      },
    );

    testWidgets('deux lignes ordonnées : titre, artiste — pas de ligne album', (
      t,
    ) async {
      await t.pumpWidget(harness(SongTile(song: kSong)));

      final title = t.getTopLeft(find.text('Skyfall')).dy;
      final artists = find.text('Adele');
      expect(
        title,
        lessThan(t.getTopLeft(artists).dy),
        reason: 'titre d’abord',
      );
      // Rangée AnyMusic : une seule ligne de métadonnées sous le titre,
      // l’album n’apparaît plus dans les listes.
      expect(
        find.text('21'),
        findsNothing,
        reason: 'aucune ligne album dans la rangée (look AnyMusic)',
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('artiste en texte secondaire, jamais l’accent', (t) async {
      await t.pumpWidget(harness(SongTile(song: kSong)));

      final artist = t.widget<Text>(find.text('Adele'));
      expect(
        artist.style?.color,
        tokensOfStandardTheme().textSecondary,
        reason:
            'artiste = texte secondaire (AnyMusic), accent = actions seules',
      );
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

  group('survol (refonte noir et or : ligne teintée d or, coins arrondis)', () {
    testWidgets('la ligne porte hoverColor = or translucide du jeton', (
      t,
    ) async {
      await t.pumpWidget(harness(SongTile(song: kSong, onPlay: () {})));

      final ink = t.widget<InkWell>(find.byKey(const Key('song-tile')));
      expect(
        ink.hoverColor,
        AppPalette.goldFaint,
        reason: 'survol = or translucide du jeton, jamais une couleur libre',
      );
      expect(ink.borderRadius, AppRadius.brMd);
    });
  });

  group('téléchargement intégré', () {
    testWidgets('showDownload : un téléchargement et cœur', (t) async {
      await t.pumpWidget(
        harness(
          SongTile(song: kSong, showDownload: true),
          repository: FakeDownloadRepository(),
        ),
      );

      expect(find.byType(SongDownloadAction), findsOneWidget);
      expect(find.byType(SongLikeButton), findsOneWidget);
    });

    testWidgets('sans showDownload : aucun bouton', (t) async {
      await t.pumpWidget(
        harness(SongTile(song: kSong), repository: FakeDownloadRepository()),
      );

      expect(find.byType(SongDownloadAction), findsNothing);
    });
  });

  group('menu de rangée (E-24 : clic droit + bouton ⋮)', () {
    testWidgets('sans onOpenMenu : aucun bouton ⋮, la rangée reste nue', (
      t,
    ) async {
      await t.pumpWidget(harness(SongTile(song: kSong, onPlay: () {})));

      expect(find.byKey(const Key('song-tile-menu')), findsNothing);
    });

    testWidgets('avec onOpenMenu : bouton ⋮ en trailing qui ouvre le menu', (
      t,
    ) async {
      Rect? opened;
      await t.pumpWidget(
        harness(
          SongTile(
            song: kSong,
            onPlay: () {},
            onOpenMenu: (anchor) => opened = anchor,
          ),
        ),
      );

      final button = find.byKey(const Key('song-tile-menu'));
      expect(button, findsOneWidget);
      await t.tap(button);
      expect(opened, t.getRect(button), reason: 'menu ancré au bouton ⋮');
    });

    testWidgets('clic droit sur la ligne ouvre le menu au pointeur', (t) async {
      var opens = 0;
      Rect? opened;
      await t.pumpWidget(
        harness(
          SongTile(
            song: kSong,
            onPlay: () {},
            onOpenMenu: (anchor) {
              opens++;
              opened = anchor;
            },
          ),
        ),
      );

      await t.tap(
        find.byKey(const Key('song-tile')),
        buttons: kSecondaryMouseButton,
      );
      expect(opens, 1, reason: 'un seul clic droit → une ouverture');
      expect(
        opened,
        t.getCenter(find.byKey(const Key('song-tile'))) & Size.zero,
        reason: 'menu au pointeur',
      );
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
