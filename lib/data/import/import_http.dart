/// Outils HTTP communs aux lecteurs d'import (Spotify, Deezer, YouTube,
/// Apple Music, SoundCloud) : en-têtes de navigateur, délai, résolution des
/// liens courts (spotify.link, link.deezer.com, on.soundcloud.com…).
library;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart';

/// En-têtes d'un navigateur de bureau : les pages publiques des plateformes
/// servent leur contenu complet (données JSON embarquées) à ce profil.
const Map<String, String> kBrowserHeaders = {
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
  'Accept-Language': 'fr-FR,fr;q=0.9,en;q=0.8',
};

/// Délai par requête d'import.
const Duration kImportRequestTimeout = Duration(seconds: 20);

/// GET avec en-têtes de navigateur et délai.
Future<Response> importGet(
  Client client,
  Uri uri, {
  Map<String, String> headers = const {},
}) {
  return client
      .get(uri, headers: {...kBrowserHeaders, ...headers})
      .timeout(kImportRequestTimeout);
}

/// POST JSON avec en-têtes de navigateur et délai.
Future<Response> importPostJson(
  Client client,
  Uri uri,
  Object body, {
  Map<String, String> headers = const {},
}) {
  return client
      .post(
        uri,
        headers: {
          ...kBrowserHeaders,
          'Content-Type': 'application/json',
          ...headers,
        },
        body: jsonEncode(body),
      )
      .timeout(kImportRequestTimeout);
}

/// Suit les redirections d'un lien court jusqu'à l'adresse finale (5 sauts
/// au plus). Renvoie [uri] tel quel si rien ne redirige ou en cas d'erreur.
Future<Uri> resolveShortLink(Client client, Uri uri) async {
  var current = uri;
  for (var hop = 0; hop < 5; hop++) {
    try {
      final request = Request('GET', current)
        ..followRedirects = false
        ..headers.addAll(kBrowserHeaders);
      final response = await client
          .send(request)
          .timeout(kImportRequestTimeout);
      // Corps ignoré : seul l'en-tête Location compte.
      unawaited(response.stream.drain<void>().catchError((_) {}));
      final location = response.headers['location'];
      if (response.statusCode < 300 ||
          response.statusCode >= 400 ||
          location == null) {
        return current;
      }
      current = current.resolve(location);
    } on Object {
      return current;
    }
  }
  return current;
}

/// Normalise une saisie (ajoute https:// si absent).
Uri? parseImportUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return null;
  final normalized =
      trimmed.startsWith('http://') || trimmed.startsWith('https://')
      ? trimmed
      : 'https://$trimmed';
  return Uri.tryParse(normalized);
}

/// Retire d'un titre les mentions de clip (« (Official Video) »,
/// « [Lyrics] », « (Audio) »…) qui gênent la recherche dans le catalogue.
String cleanTrackTitle(String title) {
  final noise = RegExp(
    r'\s*[\(\[][^\)\]]*\b(official|officiel|video|vidéo|clip|lyrics?|'
    r'paroles|audio|visuali[sz]er|hd|4k|hq|mv|music video)\b[^\)\]]*[\)\]]',
    caseSensitive: false,
  );
  return title.replaceAll(noise, '').replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// « Artiste - Titre » → (artiste, titre) ; null si le motif est absent.
(String, String)? splitArtistTitle(String title) {
  final m = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(title);
  if (m == null) return null;
  final artist = m.group(1)!.trim();
  final rest = m.group(2)!.trim();
  if (artist.isEmpty || rest.isEmpty) return null;
  return (artist, rest);
}

/// Corps décodé en UTF-8 (certaines pages ne déclarent pas leur jeu de
/// caractères : `Response.body` retomberait sur latin-1).
String utf8Body(Response response) =>
    utf8.decode(response.bodyBytes, allowMalformed: true);
