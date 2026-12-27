// Petite vidéo d'un morceau : format des pages relevé le 2026-12-25.
import 'dart:convert';

import 'package:anymusic/data/remote/motion_artwork_client.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _host = 'https://music.apple.com/fr';
const _master = 'https://mvod.itunes.apple.com/v4/tall/P1_default.m3u8';

String _page(List<Object?> items) =>
    '<html><script type="application/json" id="serialized-server-data">'
    '${jsonEncode({
      'data': [
        {
          'data': {
            'sections': [
              {'itemKind': 'autre'},
              {'items': items},
            ],
          },
        },
      ],
    })}</script></html>';

Map<String, Object?> _track(String title, List<String> artists, String path) =>
    {
      'title': title,
      'subtitleLinks': [
        for (final a in artists) {'title': a},
      ],
      'contentDescriptor': {'kind': 'song', 'url': '$_host/album/$path?i=9'},
    };

const _motion = {
  'tallVideoArtwork': {
    'dictionary': {
      'motionDetailTall': {'video': _master},
    },
  },
};

const _playlist = '''
#EXTM3U
#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1,BANDWIDTH=1200000,CODECS="avc1.64001f",RESOLUTION=486x648
m486.m3u8
#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1,BANDWIDTH=1688664,CODECS="hvc1.2",RESOLUTION=664x886
hevc.m3u8
#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1,BANDWIDTH=2242534,CODECS="avc1.64001f",RESOLUTION=664x886
m664.m3u8
#EXT-X-STREAM-INF:AVERAGE-BANDWIDTH=1,BANDWIDTH=4105269,CODECS="avc1.640028",RESOLUTION=1078x1438
m1078.m3u8
''';

void main() {
  const song = Song(
    id: '1',
    title: 'Parle-moi (feat. SDM)',
    artists: ['Favé', 'SDM'],
  );
  final asked = <String>[];

  MotionArtworkClient client(Map<String, String> pages, {int maxWidth = 700}) {
    asked.clear();
    return MotionArtworkClient(
      maxWidth: maxWidth,
      client: MockClient((request) async {
        asked.add(request.url.path);
        final body = pages[request.url.pathSegments.last];
        return body == null
            ? http.Response('', 404)
            : http.Response.bytes(utf8.encode(body), 200);
      }),
    );
  }

  final search = _page([
    _track('Parle-moi', ['Dadju', 'PLK'], 'autre/1'),
    _track('Mode Avion', ['Favé'], 'avion/2'),
    _track('Parle moi', ['Favé', 'SDM'], 'parle-moi/3'),
  ]);

  test('trouve la vidéo du bon album, dans une taille raisonnable', () async {
    final pages = {
      'search': search,
      '3': _page([_motion]),
      'P1_default.m3u8': _playlist,
    };
    expect(
      await client(pages)(song),
      'https://mvod.itunes.apple.com/v4/tall/m664.m3u8',
    );
    expect(asked, [
      '/fr/search',
      '/fr/album/parle-moi/3',
      '/v4/tall/P1_default.m3u8',
    ]);
    expect(await client(pages, maxWidth: 500)(song), endsWith('m486.m3u8'));
  });

  test('album sans vidéo : null, sans rechercher deux fois', () async {
    final find = client({
      'search': search,
      '3': _page([
        {'title': 'Parle moi'},
      ]),
    });
    expect(await find(song), isNull);
    expect(await find(song), isNull);
    expect(asked, hasLength(2));
  });

  test('panne : null, et nouvel essai la fois suivante', () async {
    final find = client({});
    expect(await find(song), isNull);
    expect(await find(song), isNull);
    expect(asked, hasLength(2));
  });

  test('page changée ou vidéo hors d Apple : null, sans exception', () async {
    expect(await client({'search': '<html></html>'})(song), isNull);
    expect(
      motionPlaylist(
        pageData(
          _page([
            {
              'tallVideoArtwork': {
                'dictionary': {
                  'motionDetailTall': {'video': 'https://exemple.test/a.m3u8'},
                },
              },
            },
          ]),
        ),
      ),
      isNull,
    );
  });
}
