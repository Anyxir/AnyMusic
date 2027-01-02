// Faux moteur de lecture pour les tests : un simple `implements` du contrat
// domaine [PlaybackEngine], aucun framework de mock. Chaque appel enregistré
// est une donnée lisible par le test, et chaque `emit*` rejoue manuellement
// l'événement que le vrai moteur (media_kit) publierait — les transitions
// d'état se pilotent donc goutte à goutte, sans horloge ni dépendance native.
import 'dart:async';

import 'package:anymusic/domain/models/sound_settings.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/repositories/playback_engine.dart';
import 'package:anymusic/domain/repositories/stream_resolver.dart';

/// Moteur factice : enregistre les commandes, expose les flux, et laisse le
/// test publier les événements (`emit*`) au moment de son choix.
class FakePlaybackEngine implements PlaybackEngine {
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  final _processingState =
      StreamController<PlaybackProcessingState>.broadcast();
  final _error = StreamController<Failure>.broadcast();

  /// Flux réellement ouverts, dans l'ordre d'appel.
  final opened = <MediaStream>[];

  /// Nombre d'appels à [play] / [pause] / [dispose].
  int playCalls = 0;
  int pauseCalls = 0;
  int disposeCalls = 0;

  /// Positions réellement demandées par [seek].
  final seeks = <Duration>[];

  /// Valeurs réellement reçues par [setMuted], dans l'ordre d'appel.
  final mutedCalls = <bool>[];

  /// Exceptions à lever à l'appel correspondant, pour simuler un moteur
  /// défaillant (course de démontage, démontage natif) : la commande rejette
  /// au lieu de s'exécuter.
  Object? throwOnPlay;
  Object? throwOnPause;
  Object? throwOnSeek;

  /// Vrai quand le média du faux est effectivement audible : [play] ouvre
  /// l'audio, [pause] le ferme. Permet d'affirmer qu'aucune piste supplantée
  /// ne continue de sonner sous un nouveau titre.
  bool isAudible = false;

  /// Dernière valeur publiée sur chaque flux (relecture par le test).
  Duration? lastPosition;
  Duration? lastDuration;
  bool? lastPlaying;
  PlaybackProcessingState? lastProcessingState;
  Failure? lastError;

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
    opened.add(stream);
  }

  @override
  Future<void> play() async {
    playCalls += 1;
    final error = throwOnPlay;
    if (error != null) throw error;
    isAudible = true;
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
    final error = throwOnPause;
    if (error != null) throw error;
    isAudible = false;
  }

  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    final error = throwOnSeek;
    if (error != null) throw error;
    emitPosition(position);
  }

  @override
  Future<void> setMuted(bool muted) async {
    mutedCalls.add(muted);
  }

  /// Valeurs reçues par [setVolume] et [setRate], dans l'ordre d'appel.
  final volumes = <double>[];
  final rates = <double>[];

  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);

  @override
  Future<void> setRate(double rate) async => rates.add(rate);

  /// Réglages reçus par [setSound], dans l'ordre d'appel.
  final sounds = <SoundSettings>[];

  @override
  Future<bool> setSound(SoundSettings sound) async {
    sounds.add(sound);
    return true;
  }

  @override
  Future<void> dispose() async {
    disposeCalls += 1;
  }

  // ------------------------------------------------------------------ émissions

  /// Publie une position (comme le ferait le flux `position` du moteur).
  void emitPosition(Duration value) {
    lastPosition = value;
    _position.add(value);
  }

  /// Publie une durée (durée réelle du média ouverte).
  void emitDuration(Duration value) {
    lastDuration = value;
    _duration.add(value);
  }

  /// Publie l'état lecture/pause.
  void emitPlaying(bool value) {
    lastPlaying = value;
    _playing.add(value);
  }

  /// Publie l'état de traitement (loading/ready/completed…).
  void emitProcessingState(PlaybackProcessingState value) {
    lastProcessingState = value;
    _processingState.add(value);
  }

  /// Publie une erreur de moteur typée.
  void emitError(Failure failure) {
    lastError = failure;
    _error.add(failure);
  }

  /// Ferme les contrôleurs (fin de test).
  Future<void> close() async {
    await _position.close();
    await _duration.close();
    await _playing.close();
    await _processingState.close();
    await _error.close();
  }
}

/// Résolveur factice : répond avec [handler] et enregistre les morceaux
/// demandés — aucun réseau, aucune invention.
class FakeStreamResolver implements StreamResolver {
  FakeStreamResolver(this.handler);

  /// Construit la réponse à donner pour un morceau (par défaut : succès).
  factory FakeStreamResolver.resolving(MediaStream stream) =>
      FakeStreamResolver((_) => Ok<MediaStream, Failure>(stream));

  final Result<MediaStream, Failure> Function(Song song) handler;

  /// Morceaux réellement soumis à la résolution, dans l'ordre.
  final resolved = <Song>[];

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) {
    resolved.add(song);
    return Future<Result<MediaStream, Failure>>.value(handler(song));
  }
}

/// Faux résolveur « en vol » : la réponse est tenue par le test.
class PendingStreamResolver implements StreamResolver {
  final _completer = Completer<Result<MediaStream, Failure>>();

  @override
  Future<Result<MediaStream, Failure>> resolve(Song song) => _completer.future;

  /// Libère la résolution en cours avec un succès.
  void completeOk(MediaStream stream) =>
      _completer.complete(Ok<MediaStream, Failure>(stream));
}

/// Flux de test standard : URL mp4 signée factice, 320 kbps.
const MediaStream kFakeStream = MediaStream(
  url: 'https://example.invalid/track.mp4',
  qualityLabel: '320kbps',
  bitrateKbps: 320,
  container: 'mp4',
);
