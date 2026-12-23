// Wiring import : buildImportOverrides(registre réel sur http.Client).
// Utilisé par main.dart ET test/helpers/app.dart (pattern buildDownloadWiring).
library;

import 'package:anymusic/data/import/apple_music_source_loader.dart';
import 'package:anymusic/data/import/deezer_source_loader.dart';
import 'package:anymusic/data/import/soundcloud_source_loader.dart';
import 'package:anymusic/data/import/spotify_source_loader.dart';
import 'package:anymusic/data/import/youtube_source_loader.dart';
import 'package:anymusic/domain/import/import_source.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart';

final importHttpClientProvider = Provider<Client>((ref) {
  throw UnimplementedError('importHttpClientProvider must be overridden');
});

/// Registre des lecteurs d'import, un par plateforme.
final importSourceRegistryProvider = Provider<ImportSourceRegistry>((ref) {
  final client = ref.watch(importHttpClientProvider);
  return ImportSourceRegistry.create({
    ImportSource.deezer: DeezerSourceLoader(client),
    ImportSource.youtube: YoutubeSourceLoader(client),
    ImportSource.spotify: SpotifySourceLoader(client),
    ImportSource.appleMusic: AppleMusicSourceLoader(client),
    ImportSource.soundCloud: SoundCloudSourceLoader(client),
  });
});

List<dynamic> buildImportOverrides({required Client httpClient}) {
  return [importHttpClientProvider.overrideWithValue(httpClient)];
}

List<dynamic> buildImportTestOverrides({required Client mockClient}) {
  return [importHttpClientProvider.overrideWithValue(mockClient)];
}
