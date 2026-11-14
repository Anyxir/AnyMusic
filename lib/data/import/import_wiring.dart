// Wiring import : buildImportOverrides(registre réel sur http.Client).
// Utilisé par main.dart ET test/helpers/app.dart (pattern buildDownloadWiring).
library;

import 'package:http/http.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import 'package:anymusic/domain/import/playlist_source_loader.dart';
import 'package:anymusic/domain/import/import_source.dart';
import 'package:anymusic/data/import/deezer_source_loader.dart';
import 'package:anymusic/data/import/youtube_source_loader.dart';
import 'package:anymusic/data/import/spotify_source_loader.dart';
import 'package:anymusic/data/import/apple_music_source_loader.dart';
import 'package:anymusic/data/import/soundcloud_source_loader.dart';

/// Provider pour le client HTTP partagé (même instance que les autres features).
final importHttpClientProvider = Provider<Client>((ref) {
  // Le client est fourni par l'override dans main.dart / test helpers
  throw UnimplementedError('importHttpClientProvider must be overridden');
});

/// Provider pour YoutubeExplode (nécessaire pour YoutubeSourceLoader).
final youtubeExplodeProvider = Provider<YoutubeExplode>((ref) {
  throw UnimplementedError('youtubeExplodeProvider must be overridden');
});

/// Registre des loaders par source (construit à partir du client HTTP).
final importSourceRegistryProvider = Provider<ImportSourceRegistry>((ref) {
  final client = ref.watch(importHttpClientProvider);
  final yt = ref.watch(youtubeExplodeProvider);

  return ImportSourceRegistry.create({
    ImportSource.deezer: DeezerSourceLoader(client),
    ImportSource.youtube: YoutubeSourceLoader(yt),
    ImportSource.spotify: SpotifySourceLoader(client),
    ImportSource.appleMusic: AppleMusicSourceLoader(client),
    ImportSource.soundCloud: SoundCloudSourceLoader(client),
  });
});

/// Overrides pour l'application (main.dart).
List<dynamic> buildImportOverrides({required Client httpClient}) {
  return [
    importHttpClientProvider.overrideWithValue(httpClient),
    youtubeExplodeProvider.overrideWithValue(YoutubeExplode()),
  ];
}

/// Overrides pour les tests (MockClient 500, même discipline que buildDownloadWiring).
List<dynamic> buildImportTestOverrides({required Client mockClient}) {
  return [
    importHttpClientProvider.overrideWithValue(mockClient),
    youtubeExplodeProvider.overrideWithValue(YoutubeExplode()),
  ];
}
