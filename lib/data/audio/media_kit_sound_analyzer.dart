/// Mesure l'intensité d'un morceau en le décodant à part, sans le jouer.
///
/// Un second moteur écrit le son brut dans un fichier temporaire, bien plus
/// vite que la lecture ; il est lu au fur et à mesure puis effacé. Fichier
/// téléchargé si possible, sinon la qualité la plus légère du flux.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/data/audio/media_kit_playback_engine.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/models/sound_levels.dart';
import 'package:anymusic/domain/repositories/download_repository.dart';
import 'package:anymusic/domain/repositories/sound_analyzer.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';

class MediaKitSoundAnalyzer implements SoundAnalyzer {
  MediaKitSoundAnalyzer({
    required this.downloads,
    required this.streams,
    this.startDelay = const Duration(milliseconds: 1200),
  });

  final DownloadRepository downloads;
  final QualityStreamSource streams;

  /// Laisse la musique démarrer d'abord ; un titre vite passé n'est pas lu.
  final Duration startDelay;

  static const _kept = 40;
  static int _files = 0;

  /// Morceaux déjà mesurés en entier, le plus ancien d'abord.
  final _done = <String, SoundLevels>{};

  @override
  SoundAnalysis start(Song song) {
    final known = _done[song.id];
    if (known != null) return (levels: known, stop: () {});
    final levels = SoundLevels();
    final stopped = Completer<void>();
    unawaited(_run(song, levels, stopped));
    return (
      levels: levels,
      stop: () {
        if (!stopped.isCompleted) stopped.complete();
      },
    );
  }

  Future<void> _run(
    Song song,
    SoundLevels levels,
    Completer<void> stopped,
  ) async {
    try {
      await Future.any([Future<void>.delayed(startDelay), stopped.future]);
      // Écran éteint ou fenêtre réduite : personne ne regarde l'onde.
      while (!stopped.isCompleted && !_watched) {
        await Future.any([
          Future<void>.delayed(const Duration(seconds: 1)),
          stopped.future,
        ]);
      }
      if (stopped.isCompleted) return;
      final source = await _source(song);
      if (source == null || stopped.isCompleted) return;
      if (!await _decode(source, levels, stopped)) return;
      _done[song.id] = levels;
      if (_done.length > _kept) _done.remove(_done.keys.first);
    } catch (error) {
      debugPrint('[anymusic][niveaux] mesure impossible : $error');
    }
  }

  bool get _watched => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => false,
    _ => true,
  };

  Future<String?> _source(Song song) async {
    if (await downloads.find(song.id) case Ok(:final value?)) {
      return value.localPath;
    }
    final Result<List<MediaStream>, Failure> found = await streams.streams(
      song,
    );
    if (found case Ok(:final value) when value.isNotEmpty) {
      return value
          .lastWhere((s) => s.bitrateKbps != null, orElse: () => value.last)
          .url;
    }
    return null;
  }

  /// Vrai si le morceau a été lu jusqu'au bout.
  Future<bool> _decode(
    String source,
    SoundLevels levels,
    Completer<void> stopped,
  ) async {
    ensureMediaKitInitialized();
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'anymusic-niveaux-$pid-${_files++}.pcm',
    );
    final player = Player(
      configuration: const PlayerConfiguration(
        title: 'AnyMusic',
        bufferSize: 8 * 1024 * 1024,
      ),
    );
    RandomAccessFile? reader;
    var closed = false;
    try {
      final native = player.platform! as NativePlayer;
      for (final (name, value) in [
        ('ao', 'pcm'),
        ('ao-pcm-file', file.path),
        ('ao-pcm-waveheader', 'no'),
        ('audio-samplerate', '${SoundLevels.sampleRate}'),
        ('audio-channels', 'mono'),
        ('audio-format', 's16'),
        ('cache-on-disk', 'no'),
      ]) {
        await native.setProperty(name, value);
      }
      // Sortie refusée : le morceau s'entendrait deux fois.
      if (!(await native.getProperty('ao')).contains('pcm')) {
        throw StateError('sortie fichier indisponible');
      }
      var finished = false;
      final ending = player.stream.completed.listen((v) => finished |= v);
      await player.open(Media(source));

      // Sans nouveau son pendant ce délai, la source est perdue.
      var idle = 0;
      while (!stopped.isCompleted && idle < 100) {
        await Future.any([
          Future<void>.delayed(const Duration(milliseconds: 200)),
          stopped.future,
        ]);
        final last = finished;
        if (last && !closed) {
          // La fermeture vide ce que le moteur gardait encore en mémoire.
          await ending.cancel();
          await player.dispose();
          closed = true;
        }
        if (reader == null && file.existsSync()) reader = await file.open();
        final read = reader == null ? 0 : await _drain(reader, levels, stopped);
        if (last) return !stopped.isCompleted && levels.seconds > 0;
        idle = read == 0 ? idle + 1 : 0;
      }
      return false;
    } finally {
      if (!closed) await player.dispose();
      await reader?.close();
      if (file.existsSync()) await file.delete();
    }
  }

  /// Lit tout le son disponible, par petits blocs pour ne pas figer l'écran.
  Future<int> _drain(
    RandomAccessFile reader,
    SoundLevels levels,
    Completer<void> stopped,
  ) async {
    var total = 0;
    while (!stopped.isCompleted) {
      final available = await reader.length() - await reader.position();
      final size = (available < 65536 ? available : 65536) & ~1;
      if (size <= 0) break;
      final bytes = await reader.read(size);
      levels.add(Int16List.sublistView(bytes));
      total += bytes.length;
    }
    return total;
  }
}
