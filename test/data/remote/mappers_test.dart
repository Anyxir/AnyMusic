// Tests du mapping DTO -> domaine sur les formes de réponse réelles
// documentées dans docs/LISTENFREE_AUDIT.md (§3.1 exemples de recherche,
// §4 downloadUrl 12/48/96/160/320 kbps en .mp4).
//
// Aucun réseau ici : uniquement des fixtures JSON littérales.
import 'dart:convert';

import 'package:anymusic/data/remote/mappers.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DTO -> domaine (audit réel)', () {
    test('search songs happy path maps the real example', () {
      final body = jsonDecode(_searchResponseJson) as Map<String, dynamic>;
      final page = mapSearchSongsPage(body);

      expect(page.total, 87);
      expect(page.page, 0);
      final song = page.songs.single;
      expect(song, isA<Song>());
      expect(song.id, 'WQhKX4KX');
      expect(song.title, 'Skyfall');
      expect(song.artists, ['Adele']);
      expect(song.albumName, 'Skyfall');
      expect(song.durationSeconds, 286);
      expect(song.coverUrl, 'https://c.saavncdn.com/2c55/500x500.jpg');
      // Résolution différée (contrat Phase A) : le mapping de catalogue
      // n'attache jamais de flux, même avec un downloadUrl valide — la
      // résolution est l'opération séparée StreamResolver.resolve (spec §5.1).
      expect(song.resolvedStream, isNull);
      expect(song.hasPlayableStream, isFalse);
    });

    test(
      'downloadUrl maps to MediaStream with container mp4 and parsed quality',
      () {
        final body = jsonDecode(_searchResponseJson) as Map<String, dynamic>;
        final data = body['data'] as Map<String, dynamic>;
        final entry = (data['results'] as List).first as Map<String, dynamic>;

        final streams = mapMediaStreams(entry['downloadUrl']);
        expect(streams, hasLength(5));
        expect(streams.first.qualityLabel, '12kbps');
        expect(streams.first.bitrateKbps, 12);
        final best = streams.last;
        expect(best.qualityLabel, '320kbps');
        expect(best.bitrateKbps, 320);
        expect(best.container, 'mp4');
        expect(best.url, endsWith('_320.mp4'));
        // Le meilleur flux reste porté par `mapMediaStreams` (consommé par le
        // résolveur) ; le mapping de catalogue n'attache rien.
        expect(mapSong(entry).resolvedStream, isNull);
        expect(mapSong(entry).hasPlayableStream, isFalse);
      },
    );

    test('start -1 observed for artists maps to page 0', () {
      final body = <String, dynamic>{
        'success': true,
        'data': {
          'total': 2439,
          'start': -1,
          'results': <dynamic>[
            <String, dynamic>{'id': 'a1', 'name': 'Adele'},
          ],
        },
      };
      expect(mapSearchSongsPage(body).page, 0);
      // La forme sans enveloppe (data seul) est acceptée.
      expect(mapSearchSongsPage(body['data'] as Map<String, dynamic>).page, 0);
    });

    test('start advances by the shared page size', () {
      final body = <String, dynamic>{
        'success': true,
        'data': {
          'total': 87,
          'start': 40,
          'results': <dynamic>[
            <String, dynamic>{'id': 'b1', 'name': 'Bodyguard'},
          ],
        },
      };
      expect(kSearchPageSize, 40);
      expect(mapSearchSongsPage(body).page, 1);
    });

    test('le plus écouté d’abord, sans doublon ni hors-sujet en tête', () {
      Map<String, dynamic> song(
        String id,
        String name,
        String artist, {
        int? plays,
        int duration = 165,
      }) => {
        'id': id,
        'name': name,
        'duration': duration,
        'playCount': plays,
        'artists': {
          'primary': [
            {'id': artist, 'name': artist},
          ],
        },
      };
      final page = mapSearchSongsPage({
        'success': true,
        'data': {
          'total': 7,
          'start': 0,
          'results': [
            song('lofi', 'Snowman', 'Wys', plays: 23483),
            song('inconnu', 'Snowman', 'Olyen'),
            song('hors-sujet', 'Autre chose', 'Star', plays: 90000000),
            song('sia-2', 'snowman', 'Sia', plays: 5309612, duration: 166),
            song('sia', 'Snowman', 'Sia', plays: 5309613),
            song('sia-lent', 'Snowman', 'Sia', plays: 210111, duration: 180),
          ],
        },
      }, query: 'Snowman');

      expect(
        [for (final s in page.songs) s.id],
        ['sia', 'sia-lent', 'lofi', 'inconnu', 'hors-sujet'],
      );
    });

    test('missing optional fields map to null without throwing', () {
      final song = mapSong(<String, dynamic>{'id': 'only', 'name': 'frills'});

      expect(song.id, 'only');
      expect(song.title, 'frills');
      expect(song.albumName, isNull);
      expect(song.durationSeconds, isNull);
      expect(song.coverUrl, isNull);
      expect(song.artists, isEmpty);
      expect(song.resolvedStream, isNull);
      expect(song.hasPlayableStream, isFalse);
    });

    test('duration accepts string and int values', () {
      expect(
        mapSong(<String, dynamic>{'id': 'a', 'name': 'A', 'duration': '286'})
            .durationSeconds,
        286,
      );
      expect(
        mapSong(<String, dynamic>{'id': 'a', 'name': 'A', 'duration': 286})
            .durationSeconds,
        286,
      );
      expect(
        mapSong(<String, dynamic>{'id': 'a', 'name': 'A', 'duration': null})
            .durationSeconds,
        isNull,
      );
    });

    test('unknown fields are ignored', () {
      final song = mapSong(<String, dynamic>{
        'id': 'a',
        'name': 'A',
        'extraField': 'ignored',
        'newThing': <String, dynamic>{'nested': 1},
      });
      expect(song.id, 'a');
      expect(song.title, 'A');
    });

    test('song without id or name throws FormatException', () {
      expect(() => mapSong(<String, dynamic>{}), throwsFormatException);
      expect(
        () => mapSong(<String, dynamic>{'id': 'x'}),
        throwsFormatException,
        reason: 'name absent -> FormatException',
      );
      expect(
        () => mapSong(<String, dynamic>{'name': 't'}),
        throwsFormatException,
        reason: 'id absent -> FormatException',
      );

      final body = <String, dynamic>{
        'success': true,
        'data': {
          'total': 1,
          'start': 0,
          'results': <dynamic>[<String, dynamic>{}],
        },
      };
      expect(() => mapSearchSongsPage(body), throwsFormatException);

      expect(
        () => mapArtist(<String, dynamic>{
          'data': {'name': 'X'},
        }, const []),
        throwsFormatException,
        reason: 'artiste sans id -> FormatException',
      );
      expect(
        () => mapAlbum(<String, dynamic>{
          'data': {'id': '1'},
        }),
        throwsFormatException,
        reason: 'album sans name -> FormatException',
      );
    });

    test('entry without downloadUrl url maps to no playable stream', () {
      expect(mapMediaStreams(<dynamic>[<String, dynamic>{}]), isEmpty);
      expect(mapMediaStreams(null), isEmpty);

      final song = mapSong(<String, dynamic>{
        'id': 'x',
        'name': 'y',
        'downloadUrl': <dynamic>[<String, dynamic>{}],
      });
      expect(song.resolvedStream, isNull);
      expect(song.hasPlayableStream, isFalse);
    });

    test('degraded downloadUrl entries are dropped without crashing', () {
      // Review focus 3 : sans url, sans libellé ou URL non .mp4 -> aucune
      // offre de lecture active.
      final streams = mapMediaStreams(<dynamic>[
        <String, dynamic>{'quality': '320kbps'},
        <String, dynamic>{
          'quality': '320kbps',
          'url': 'https://aac.saavncdn.com/x_320',
        },
        <String, dynamic>{'url': 'https://aac.saavncdn.com/x_96.m3a'},
        <String, dynamic>{
          'quality': '96kbps',
          'url': 'https://aac.saavncdn.com/x_96.m3a',
        },
        <String, dynamic>{
          'quality': '96kbps',
          'url': 'https://aac.saavncdn.com/x_96.mp4',
        },
      ]);
      expect(streams, hasLength(1));
      expect(streams.single.bitrateKbps, 96);
      expect(streams.single.container, 'mp4');

      final song = mapSong(<String, dynamic>{
        'id': 'd',
        'name': 'degraded',
        'downloadUrl': <dynamic>[
          <String, dynamic>{'url': 'https://aac.saavncdn.com/x.m3a'},
        ],
      });
      expect(song.resolvedStream, isNull);
      expect(song.hasPlayableStream, isFalse);
    });

    test('artist happy path maps bio and top songs', () {
      final body = jsonDecode(_artistJson) as Map<String, dynamic>;
      final data = body['data'] as Map<String, dynamic>;
      final topSongs = mapSongList(data['topSongs']);
      final artist = mapArtist(body, topSongs);

      expect(artist.id, '610905');
      expect(artist.name, 'Adele');
      expect(artist.bio, 'British singer and songwriter.');
      expect(artist.imageUrl, 'https://c.saavncdn.com/2c55/artist_500x500.jpg');
      expect(artist.topSongs, hasLength(1));
      expect(artist.topSongs.single.id, 'WQhKX4KX');
      expect(artist.topSongs.single.title, 'Skyfall');
    });

    test('artist bio given as paragraph array is normalized', () {
      final artist = mapArtist(<String, dynamic>{
        'data': {
          'id': '1',
          'name': 'X',
          'bio': <dynamic>[
            <String, dynamic>{
              'text': 'Premier paragraphe.',
              'title': 'Biography',
              'sequence': 1,
            },
          ],
        },
      }, const []);
      expect(artist.bio, 'Premier paragraphe.');
    });

    test('mapArtist maps topSongs from the body when none are provided', () {
      final body = jsonDecode(_artistJson) as Map<String, dynamic>;
      final artist = mapArtist(body, const []);
      expect(artist.topSongs.single.title, 'Skyfall');
    });

    test('album happy path maps songs list', () {
      final body = jsonDecode(_albumJson) as Map<String, dynamic>;
      final album = mapAlbum(body);

      expect(album.id, '17551313');
      expect(album.title, 'Skyfall');
      expect(album.artistName, 'Adele');
      // L'image 500x500 est préférée à la première (150x150).
      expect(album.coverUrl, 'https://c.saavncdn.com/2c55/album_500x500.jpg');
      expect(album.songs, hasLength(2));
      expect(album.songs.first.id, 'WQhKX4KX');
      expect(album.songs.first.durationSeconds, 286);
      expect(album.songs.last.title, 'Hold On');
    });

    test(
      'song detail array maps the first entry without a resolved stream',
      () {
        final body = jsonDecode(_songDetailJson) as Map<String, dynamic>;
        final song = mapSongDetail(body);

        expect(song.id, 'WQhKX4KX');
        expect(song.title, 'Skyfall');
        // Le détail est une entrée de catalogue : sans résolution, pas
        // d'offre de lecture active (les flux restent accessibles via
        // mapMediaStreams pour StreamResolver.resolve).
        expect(song.resolvedStream, isNull);
        expect(song.hasPlayableStream, isFalse);
        expect(
          mapMediaStreams(
            (jsonDecode(_songDetailJson)['data'] as List).first['downloadUrl'],
          ),
          hasLength(2),
          reason: 'les flux bruts restent exposés au résolveur',
        );
      },
    );

    test(
      'mapSongList accepts list, songs key, results key and body wrapper',
      () {
        final list = jsonDecode(
          '[{"id":"a","name":"A"},{"id":"b","name":"B"}]',
        ) as List<dynamic>;

        expect(mapSongList(list), hasLength(2));
        expect(mapSongList(<String, dynamic>{'songs': list}), hasLength(2));
        expect(mapSongList(<String, dynamic>{'results': list}), hasLength(2));
        expect(
          mapSongList(<String, dynamic>{'success': true, 'data': list}),
          hasLength(2),
        );
        // songs: null est une forme documentée (type array|null) -> vide.
        expect(mapSongList(<String, dynamic>{'songs': null}), isEmpty);

        expect(() => mapSongList(null), throwsFormatException);
        expect(() => mapSongList('nonsense'), throwsFormatException);
        expect(
          () => mapSongList(<dynamic>[<String, dynamic>{}]),
          throwsFormatException,
          reason: 'élément sans id/name -> FormatException',
        );
      },
    );

    // T3 — métadonnées : année + identifiants d'artistes portés depuis la
    // forme réelle de l'audit §3.1 (`year` en chaîne, artists.primary[].id).
    test('year et artistIds sont portés depuis la forme réelle', () {
      final body = jsonDecode(_searchResponseJson) as Map<String, dynamic>;
      final song = mapSearchSongsPage(body).songs.single;

      expect(song.year, '2012');
      expect(song.artistIds, [
        '610905',
      ], reason: 'les ids de artists.primary[] suivent les artistes');
      expect(song.artistIdAt(0), '610905');
    });

    test(
      'entrée primary sans id → aucun identifiant inventé, ordre conservé',
      () {
        final song = mapSong(<String, dynamic>{
          'id': 'a',
          'name': 'A',
          'artists': <String, dynamic>{
            'primary': <dynamic>[
              <String, dynamic>{'name': 'X'},
              <String, dynamic>{'id': 5, 'name': 'Y'},
              <String, dynamic>{'name': 'Z', 'id': <int>[]},
            ],
          },
        });

        expect(song.artists, ['X', 'Y', 'Z']);
        expect(
          song.artistIds,
          ['', '5', ''],
          reason:
              'emplacement vide pour l’artiste sans id exploitable (absent '
              'ou d’un type inutilisable), jamais d’id inventé ; un num '
              'convertible suit la politique dtoString (`5` → `5`)',
        );
        expect(song.artistIdAt(0), isNull);
        expect(song.artistIdAt(1), '5');
        expect(song.artistIdAt(2), isNull);
      },
    );

    test('artistes en chaîne (primaryArtists / singers) → artistIds vide', () {
      final primary = mapSong(<String, dynamic>{
        'id': 'a',
        'name': 'A',
        'primaryArtists': 'X, Y',
      });
      expect(primary.artists, ['X', 'Y'], reason: 'les noms restent décodés');
      expect(
        primary.artistIds,
        isEmpty,
        reason: 'un nom sans identifiant n’est jamais cliquable ni inventé',
      );

      final singers = mapSong(<String, dynamic>{
        'id': 'a',
        'name': 'A',
        'singers': 'X',
      });
      expect(singers.artists, ['X']);
      expect(singers.artistIds, isEmpty);
    });
  });
}

// Exemple réel expurgé de l'audit §3.1 (GET /api/search/songs?query=adele),
// complété par les downloadUrl réels de l'audit §4.
const String _searchResponseJson = r'''
{"success":true,"data":{"total":87,"start":0,"results":[{
  "id":"WQhKX4KX","name":"Skyfall","type":"song","year":"2012",
  "duration":286,"language":"english",
  "url":"https://www.jiosaavn.com/song/skyfall/abc",
  "album":{"id":"17551313","name":"Skyfall","url":"https://www.jiosaavn.com/album/skyfall/xyz"},
  "artists":{"primary":[{"id":"610905","name":"Adele","role":"primary_artist"}]},
  "image":[{"quality":"500x500","url":"https://c.saavncdn.com/2c55/500x500.jpg"}],
  "downloadUrl":[
    {"quality":"12kbps","url":"https://aac.saavncdn.com/632/2c55_a_12.mp4"},
    {"quality":"48kbps","url":"https://aac.saavncdn.com/632/2c55_a_48.mp4"},
    {"quality":"96kbps","url":"https://aac.saavncdn.com/632/2c55_a_96.mp4"},
    {"quality":"160kbps","url":"https://aac.saavncdn.com/632/2c55_a_160.mp4"},
    {"quality":"320kbps","url":"https://aac.saavncdn.com/632/2c55_a_320.mp4"}
  ]
}]}}
''';

// Forme observée pour GET /api/artists/{id} (audit §3.1 ligne 8).
const String _artistJson = r'''
{"success":true,"data":{
  "id":"610905","name":"Adele",
  "bio":"British singer and songwriter.",
  "dob":"1988-05-05","followerCount":"123",
  "image":[{"quality":"500x500","url":"https://c.saavncdn.com/2c55/artist_500x500.jpg"}],
  "topSongs":[{
    "id":"WQhKX4KX","name":"Skyfall","type":"song","year":"2012",
    "duration":286,"language":"english",
    "album":{"id":"17551313","name":"Skyfall"},
    "artists":{"primary":[{"id":"610905","name":"Adele"}]},
    "image":[{"quality":"500x500","url":"https://c.saavncdn.com/2c55/500x500.jpg"}]
  }],
  "topAlbums":[],"similarArtists":[]
}}
''';

// Forme observée pour GET /api/albums (audit §3.1 ligne 7).
const String _albumJson = r'''
{"success":true,"data":{
  "id":"17551313","name":"Skyfall","year":2012,"type":"album",
  "artists":{"primary":[{"id":"610905","name":"Adele","role":"primary_artist"}]},
  "image":[
    {"quality":"150x150","url":"https://c.saavncdn.com/2c55/album_150x150.jpg"},
    {"quality":"500x500","url":"https://c.saavncdn.com/2c55/album_500x500.jpg"}
  ],
  "songs":[
    {"id":"WQhKX4KX","name":"Skyfall","duration":286,
     "album":{"id":"17551313","name":"Skyfall"},
     "artists":{"primary":[{"id":"610905","name":"Adele"}]},
     "image":[{"quality":"500x500","url":"https://c.saavncdn.com/2c55/500x500.jpg"}],
     "downloadUrl":[
       {"quality":"320kbps","url":"https://aac.saavncdn.com/632/2c55_a_320.mp4"}
     ]},
    {"id":"ZmntXYZ","name":"Hold On","duration":215,
     "album":{"id":"17551313","name":"Skyfall"},
     "artists":{"primary":[{"id":"610905","name":"Adele"}]}}
  ]
}}
''';

// Forme observée pour GET /api/songs/{id} : data est un TABLEAU (audit §3.1
// ligne 5 + §4).
const String _songDetailJson = r'''
{"success":true,"data":[{
  "id":"WQhKX4KX","name":"Skyfall","type":"song","year":"2012",
  "duration":286,"language":"english",
  "album":{"id":"17551313","name":"Skyfall"},
  "artists":{"primary":[{"id":"610905","name":"Adele"}]},
  "image":[{"quality":"500x500","url":"https://c.saavncdn.com/2c55/500x500.jpg"}],
  "downloadUrl":[
    {"quality":"12kbps","url":"https://aac.saavncdn.com/632/2c55_a_12.mp4"},
    {"quality":"320kbps","url":"https://aac.saavncdn.com/632/2c55_a_320.mp4"}
  ]
}]}
''';
