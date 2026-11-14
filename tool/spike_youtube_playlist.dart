// Spike YouTube Explode — vérification que le package charge une playlist
// publique sans erreur de challenge JS (spec 1f).
//
// Exécution : dart run tool/spike_youtube_playlist.dart "<URL playlist publique>"
// Exemple : dart run tool/spike_youtube_playlist.dart "https://www.youtube.com/playlist?list=PL4fGSI1pDJn6jX5O8Pm5Bm8HsK6JN4jSs"
//
// Script de vérification jetable : la sortie console EST le produit, `print`
// est volontaire ici (jamais de code production dans tool/).
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:youtube_explode_dart/youtube_explode_dart.dart';

void main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage: dart run tool/spike_youtube_playlist.dart "<playlist_url>"',
    );
    exitCode = 1;
    return;
  }

  final url = args[0];
  print('Chargement : $url');

  final yt = YoutubeExplode();
  try {
    // Test 1: vidéo simple
    if (url.contains('watch?v=') || url.contains('youtu.be/')) {
      final video = await yt.videos.get(url);
      print(
        'Video: ${video.title} | ${video.author} | ${video.duration?.inSeconds ?? "?"}s',
      );
      return;
    }

    // Test 2: playlist
    final playlist = await yt.playlists.get(url);
    print(
      'Playlist: ${playlist.id.value} | ${playlist.title} | ${playlist.author} | videos: ${playlist.videoCount}',
    );
    print('---');

    int count = 0;
    await for (final video in yt.playlists.getVideos(playlist.id.value)) {
      count++;
      print(
        '$count. ${video.title} | ${video.author} | ${video.duration?.inSeconds ?? "?"}s',
      );
      if (count >= 5) break;
    }
    print('---');
    print('Total affiché : $count');
  } on Exception catch (e, st) {
    stderr.writeln('ERREUR : $e');
    stderr.writeln('Stack: $st');
    exitCode = 1;
  } finally {
    yt.close();
  }
}
