// Lecteurs d'import (Spotify, YouTube, Apple Music, SoundCloud) et détection
// de la source : fixtures minimales au format réel des pages publiques
// (relevé 2026-12), MockClient, aucun réseau.
import 'dart:convert';

import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/import/apple_music_source_loader.dart';
import 'package:anymusic/data/import/import_http.dart';
import 'package:anymusic/data/import/soundcloud_source_loader.dart';
import 'package:anymusic/data/import/spotify_source_loader.dart';
import 'package:anymusic/data/import/youtube_source_loader.dart';
import 'package:anymusic/domain/import/import_source.dart';
import 'package:anymusic/domain/import/imported_track.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart';
import 'package:http/testing.dart';

ImportedPlaylist okOf(Result<ImportedPlaylist, Object> r) =>
    r.when(ok: (p) => p, err: (f) => fail('attendu Ok, reçu $f'));

Response html(String body) => Response.bytes(utf8.encode(body), 200);

void main() {
  group('detectImportSource', () {
    for (final (url, source) in [
      ('https://open.spotify.com/intl-fr/playlist/abc', ImportSource.spotify),
      ('https://spotify.link/xyz', ImportSource.spotify),
      ('spotify:playlist:abc', ImportSource.spotify),
      ('https://www.deezer.com/fr/playlist/1', ImportSource.deezer),
      ('https://link.deezer.com/s/abc', ImportSource.deezer),
      ('https://www.youtube.com/playlist?list=PL1', ImportSource.youtube),
      ('https://music.youtube.com/playlist?list=OLAK', ImportSource.youtube),
      ('https://music.apple.com/fr/playlist/x/pl.1', ImportSource.appleMusic),
      ('https://on.soundcloud.com/abc', ImportSource.soundCloud),
      ('soundcloud.com/a/sets/b', ImportSource.soundCloud),
    ]) {
      test(url, () => expect(detectImportSource(url), source));
    }
    test('hôte inconnu', () {
      expect(detectImportSource('https://example.com/p'), isNull);
    });
  });

  test('cleanTrackTitle / splitArtistTitle', () {
    expect(cleanTrackTitle('Song (Official Video) [Lyrics]'), 'Song');
    expect(cleanTrackTitle('Song (feat. X)'), 'Song (feat. X)');
    expect(splitArtistTitle('Artist - Song'), ('Artist', 'Song'));
    expect(splitArtistTitle('Song'), isNull);
  });

  test('Spotify : page d\'intégration, lien intl, artistes multiples', () async {
    final next = jsonEncode({
      'props': {
        'pageProps': {
          'state': {
            'data': {
              'entity': {
                'name': 'Ma playlist',
                'coverArt': {
                  'sources': [
                    {'url': 'small', 'width': 64},
                    {'url': 'big', 'width': 640},
                  ],
                },
                'trackList': [
                  {'title': 'Titre', 'subtitle': 'A,\u00a0B', 'duration': 1000},
                ],
              },
            },
          },
        },
      },
    });
    late Uri asked;
    final loader = SpotifySourceLoader(
      MockClient((req) async {
        asked = req.url;
        return html(
          '<script id="__NEXT_DATA__" type="application/json">$next</script>',
        );
      }),
    );
    final p = okOf(
      await loader.load(
        'https://open.spotify.com/intl-fr/playlist/3cEYpjA9oz9GiPac4AsH4n?si=1',
      ),
    );
    expect(asked.path, '/embed/playlist/3cEYpjA9oz9GiPac4AsH4n');
    expect(p.title, 'Ma playlist');
    expect(p.tracks.single.artists, ['A', 'B']);
    expect(p.tracks.single.coverUrl, 'big');
    expect(p.isPartial, isFalse);
  });

  test('YouTube : lockupViewModel, chaîne « - Topic », durée', () async {
    Map<String, dynamic> lockup(String id, String title, String channel) => {
      'lockupViewModel': {
        'contentId': id,
        'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
        'contentImage': {
          'thumbnailBadgeViewModel': {'text': '3:52'},
        },
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': title},
            'metadata': {
              'contentMetadataViewModel': {
                'metadataRows': [
                  {
                    'metadataParts': [
                      {
                        'text': {'content': channel},
                      },
                    ],
                  },
                ],
              },
            },
          },
        },
      },
    };
    final data = jsonEncode({
      'microformat': {
        'microformatDataRenderer': {'title': 'Album - Discovery'},
      },
      'items': [
        lockup('a', 'One More Time', 'Daft Punk - Topic'),
        lockup('b', 'Daft Punk - Aerodynamic (Official Audio)', 'Label'),
      ],
    });
    final loader = YoutubeSourceLoader(
      MockClient(
        (req) async => html('<script>var ytInitialData = $data;</script>'),
      ),
    );
    final p = okOf(
      await loader.load('https://music.youtube.com/playlist?list=OLAK5uy_x'),
    );
    expect(p.title, 'Discovery');
    expect(p.tracks.map((t) => (t.artists.single, t.title)), [
      ('Daft Punk', 'One More Time'),
      ('Daft Punk', 'Aerodynamic'),
    ]);
    expect(p.tracks.first.durationMs, 232000);
  });

  test('Apple Music : données serveur sérialisées, UTF-8', () async {
    final data = jsonEncode({
      'data': [
        {
          'data': {
            'sections': [
              {
                'itemKind': 'containerDetailHeaderLockup',
                'items': [
                  {'title': 'Today’s Hits', 'trackCount': 50},
                ],
              },
              {
                'itemKind': 'trackLockup',
                'items': [
                  {
                    'title': 'Housewife',
                    'duration': 208810,
                    'subtitleLinks': [
                      {'title': 'Tate McRae'},
                    ],
                    'artwork': {
                      'dictionary': {'url': 'https://x/{w}x{h}bb.{f}'},
                    },
                  },
                ],
              },
            ],
          },
        },
      ],
    });
    final loader = AppleMusicSourceLoader(
      MockClient(
        (req) async => html(
          '<script type="application/json" id="serialized-server-data">'
          '$data</script>',
        ),
      ),
    );
    final p = okOf(
      await loader.load('https://music.apple.com/us/playlist/t/pl.1'),
    );
    expect(p.title, 'Today’s Hits');
    expect(p.tracks.single.coverUrl, 'https://x/600x600bb.jpg');
    expect(p.isPartial, isTrue, reason: '1 titre lu sur 50');
  });

  test('SoundCloud : clé client, resolve, titres complétés par lots', () async {
    final loader = SoundCloudSourceLoader(
      MockClient((req) async {
        final u = req.url;
        if (u.host == 'soundcloud.com') {
          return html(
            '<script crossorigin src="https://a-v2.sndcdn.com/assets/1.js">',
          );
        }
        if (u.host == 'a-v2.sndcdn.com') {
          return html('x={client_id:"${'a' * 32}"}');
        }
        if (u.path == '/resolve') {
          expect(u.queryParameters['url'], 'https://soundcloud.com/u/sets/s');
          return html(
            jsonEncode({
              'kind': 'playlist',
              'title': 'Set',
              'track_count': 2,
              'tracks': [
                {
                  'id': 1,
                  'title': 'Mi Amor',
                  'duration': 1,
                  'user': {'username': 'Hamza'},
                },
                {'id': 2},
              ],
            }),
          );
        }
        expect(u.queryParameters['ids'], '2');
        return html(
          jsonEncode([
            {
              'id': 2,
              'title': 'Negrito - Purge 5',
              'duration': 2,
              'user': {'username': 'label'},
              'artwork_url': 'https://i/art-large.jpg',
            },
          ]),
        );
      }),
    );
    final p = okOf(
      await loader.load('https://soundcloud.com/u/sets/s?si=partage'),
    );
    expect(p.tracks.map((t) => (t.artists.single, t.title)), [
      ('Hamza', 'Mi Amor'),
      ('Negrito', 'Purge 5'),
    ]);
    expect(p.tracks.last.coverUrl, 'https://i/art-t500x500.jpg');
  });
}
