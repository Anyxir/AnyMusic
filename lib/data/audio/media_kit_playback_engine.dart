/// Adaptateur `media_kit` du contrat domaine [PlaybackEngine].
///
/// C'est le **seul** fichier de l'application qui importe `media_kit` :
/// le domaine et les features ne connaissent que le contrat (garde
/// `test/architecture/domain_is_pure_test.dart`), et les tests surchargent ce
/// contrat par un faux — media_kit n'est jamais instancié en test.
///
/// Initialisation : [ensureMediaKitInitialized] charge les bibliothèques
/// natives (libmpv) **une seule fois** avant toute création de `Player` —
/// drapeau local + garde interne de media_kit rendent l'appel idempotent.
/// Le point d'entrée (`main.dart`) l'appelle à la composition ; l'adaptateur
/// s'y réfère aussi par défense en profondeur.
///
/// Traductions opaques → domaine :
/// - `player.stream.buffering` / durée inconnue → `loading` ;
/// - durée connue, pas de tampon → `ready` ;
/// - `player.stream.completed` → `completed` ;
/// - `player.stream.error` (message libmpv) → `failed` +
///   [PlaybackFailure] via [playbackFailureFromLibmpv].
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playback_engine.dart';
import 'package:media_kit/media_kit.dart';

/// Charge une seule fois les dépendances natives de media_kit.
///
/// Idempotent : le drapeau local coupe tout second appel (media_kit porte
/// aussi sa propre garde interne) — « exactement une fois avant tout
/// `Player` » est donc tenu même si plusieurs zones compositionnelles
/// appellent.
void ensureMediaKitInitialized() {
  if (_mediaKitInitialized) return;
  MediaKit.ensureInitialized();
  _mediaKitInitialized = true;
}

bool _mediaKitInitialized = false;

/// Traduit un message d'erreur libmpv en échec de lecture typé.
///
/// Fonction pure (testable sans Player) : les marqueurs de décodage /
/// conteneur / démultiplexage connus donnent [PlaybackFailureReason] ,
/// tout le reste reste non classé — jamais de classification inventée.
Failure playbackFailureFromLibmpv(String message) {
  final lower = message.toLowerCase();
  const decodeMarkers = ['codec', 'format', 'demux', 'decode', 'unrecognized'];
  for (final marker in decodeMarkers) {
    if (lower.contains(marker)) {
      return const PlaybackFailure(PlaybackFailureReason.decode);
    }
  }
  return const PlaybackFailure(PlaybackFailureReason.unknown);
}

/// Implémentation `media_kit` du contrat [PlaybackEngine].
class MediaKitPlaybackEngine implements PlaybackEngine {
  /// Moteur prêt : media_kit initialisé, `Player` natif créé.
  ///
  /// Le titre de configuration n'est pas cosmétique : c'est lui que Windows
  /// expose au mélangeur / à la barre des tâches (SMTC) et que le pont
  /// média republie — sans lui l'app y figure sous « anymusic.exe » ou
  /// reste sans nom.
  factory MediaKitPlaybackEngine() {
    ensureMediaKitInitialized();
    return MediaKitPlaybackEngine._(
      Player(configuration: const PlayerConfiguration(title: 'AnyMusic')),
    );
  }

  MediaKitPlaybackEngine._(this._player) {
    _positionSub = _player.stream.position.listen((value) {
      _position.add(value);
    });
    _durationSub = _player.stream.duration.listen((value) {
      if (value > Duration.zero) _durationKnown = true;
      _duration.add(value);
      _publishProcessing();
    });
    _playingSub = _player.stream.playing.listen((value) {
      _playing.add(value);
    });
    _bufferingSub = _player.stream.buffering.listen((value) {
      _buffering = value;
      _publishProcessing();
    });
    _completedSub = _player.stream.completed.listen((value) {
      _completed = value;
      _publishProcessing();
    });
    _errorSub = _player.stream.error.listen((message) {
      if (message.isEmpty) return;
      _failed = true;
      _processingState.add(PlaybackProcessingState.failed);
      _error.add(playbackFailureFromLibmpv(message));
    });
  }

  final Player _player;

  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _processingState =
      StreamController<PlaybackProcessingState>.broadcast();
  final _error = StreamController<Failure>.broadcast();

  late final StreamSubscription<Duration> _positionSub;
  late final StreamSubscription<Duration> _durationSub;
  late final StreamSubscription<bool> _playingSub;
  late final StreamSubscription<bool> _bufferingSub;
  late final StreamSubscription<bool> _completedSub;
  late final StreamSubscription<String> _errorSub;

  /// État de traitement courant, dérivé des événements natifs (publié à tout
  /// changement, jamais en double).
  PlaybackProcessingState _derived = PlaybackProcessingState.idle;

  bool _buffering = false;
  bool _completed = false;
  bool _failed = false;
  bool _durationKnown = false;
  bool _disposed = false;

  @override
  Stream<Duration> get position => _position.stream;

  @override
  Stream<Duration> get duration => _duration.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<PlaybackProcessingState> get processingState =>
      _processingState.stream;

  @override
  Stream<Failure> get error => _error.stream;

  @override
  Future<void> open(MediaStream stream) async {
    // Cycle d'ouverture : les marqueurs repartent à zéro, `loading` est
    // publié d'emblée puis `ready` une fois le média décodable.
    _failed = false;
    _completed = false;
    _buffering = true;
    _durationKnown = false;
    _publishProcessing(PlaybackProcessingState.loading);
    // `play: false` : la lecture est l'appel explicite `play()` du contrat —
    // une seule politique de séquence, portée par le contrôleur.
    await _player.open(Media(stream.url), play: false);
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setMuted(bool muted) => _player.setVolume(muted ? 0 : 100);

  @override
  Future<void> dispose() async {
    if (_disposed) return; // idempotent (contrat)
    _disposed = true;
    await _positionSub.cancel();
    await _durationSub.cancel();
    await _playingSub.cancel();
    await _bufferingSub.cancel();
    await _completedSub.cancel();
    await _errorSub.cancel();
    await _player.dispose();
    await _position.close();
    await _duration.close();
    await _playing.close();
    await _processingState.close();
    await _error.close();
  }

  /// Traduit l'état natif (tampon / durée / fin / échec) en état du contrat,
  /// publié uniquement au changement.
  void _publishProcessing([PlaybackProcessingState? forced]) {
    final next = forced ?? _derive();
    if (next == _derived) return;
    _derived = next;
    if (!_processingState.isClosed) _processingState.add(next);
  }

  PlaybackProcessingState _derive() {
    if (_failed) return PlaybackProcessingState.failed;
    if (_completed) return PlaybackProcessingState.completed;
    if (_buffering || !_durationKnown) return PlaybackProcessingState.loading;
    return PlaybackProcessingState.ready;
  }
}
