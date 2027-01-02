/// Adaptateur `media_kit` du contrat domaine [PlaybackEngine].
///
/// C'est le **seul** fichier de l'application qui importe `media_kit`, avec
/// la boucle vidéo muette (`canvas_video.dart`) :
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

import 'package:anymusic/data/audio/mpv_sound.dart';
import 'package:anymusic/data/audio/platform_reverb.dart';
import 'package:anymusic/domain/models/sound_settings.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:flutter/foundation.dart';
import 'package:anymusic/core/utils/fade.dart';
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

/// Détecte une coupure réseau transitoire dans un message d'erreur libmpv.
///
/// media_kit relaye sur `player.stream.error` les logs mpv de niveau
/// `error`, y compris les erreurs `tcp:` de la couche réseau — mpv les
/// rattrape seul (cache disque + `network-timeout=5` posés par media_kit ;
/// media-kit#39 : « it'll start playing back again... It's not an
/// error »). Les publier en échec causait le faux « La lecture a échoué »
/// sur mobile, où les coupures de connexion sont fréquentes.
///
/// Fonction pure : marqueurs réseau documentés, casse ignorée. Un échec
/// réel (codec, conteneur, fichier introuvable) ne contient aucun de ces
/// marqueurs et reste classé par [playbackFailureFromLibmpv].
bool isTransientLibmpvError(String message) {
  final lower = message.toLowerCase();
  // media_kit ne transmet du préfixe `ffmpeg` que les texts `tcp:`.
  if (lower.startsWith('tcp:')) return true;
  const networkMarkers = [
    'connection reset',
    'connection refused',
    'connection timed out',
    'connection aborted',
    'broken pipe',
    'network is unreachable',
    'host is unreachable',
    'temporary failure in name resolution',
    'no route to host',
  ];
  for (final marker in networkMarkers) {
    if (lower.contains(marker)) return true;
  }
  return false;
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
    final reverb = PlatformReverb();
    return MediaKitPlaybackEngine._(
      reverb,
      Player(configuration: const PlayerConfiguration(title: 'AnyMusic')),
    );
  }

  MediaKitPlaybackEngine._(this._reverb, this._player) {
    _positionSub = _player.stream.position.listen((value) {
      // mpv annonce la position à chaque bloc de son, et chaque annonce
      // redessine le lecteur. L'affichage avance seul entre deux annonces.
      if ((value - _told).abs() < positionStep) return;
      _told = value;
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
      // Journal de diagnostic : message brut + décision de classification,
      // pour traquer les faux « La lecture a échoué » restants sur mobile.
      final transient = isTransientLibmpvError(message);
      debugPrint(
        '[anymusic][mpv:error] brut="$message" transitoire=$transient',
      );
      // Coupure réseau transitoire : mpv reprend seul — publier un échec
      // latched ici causait le faux « La lecture a échoué » sur mobile.
      if (transient) return;
      final failure = playbackFailureFromLibmpv(message);
      debugPrint('[anymusic][mpv:error] publication échec: $failure');
      _failed = true;
      _processingState.add(PlaybackProcessingState.failed);
      _error.add(failure);
    });
    // Journal de diagnostic : tous les logs mpv (niveaux warn/error surtout)
    // — contexte autour d'un échec, pour voir ce que mpv raconte avant.
    _player.stream.log.listen((entry) {
      if (entry.level == 'error' || entry.level == 'warn') {
        debugPrint(
          '[anymusic][mpv:log] ${entry.level} ${entry.prefix}: '
          '${entry.text}',
        );
      }
    });
    // Le premier fondu entrant part du silence.
    unawaited(_player.setVolume(0));
  }

  final Player _player;

  final _position = StreamController<Duration>.broadcast();

  /// Écart minimal entre deux positions annoncées.
  static const positionStep = Duration(milliseconds: 200);
  Duration _told = -positionStep;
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

  /// Timer du fondu audio en cours (retour 2026-10-26).
  Timer? _fadeTimer;

  /// Durée du fondu audio (retour 2026-10-26, ajusté à 400 ms).
  static const _fadeDuration = Duration(milliseconds: 400);

  /// Nombre de pas du fondu : 40 pas × 10 ms = 400 ms, soit un pas de
  /// volume de 2,5 % — fini les grésillements (cliquetis causés par des
  /// sauts de volume trop brutaux + courbe quadratique t² pour la
  /// perception logarithmique de l'oreille).
  static const _fadeSteps = 40;

  double _volume = 100;
  bool _muted = false;

  /// Lecture demandée : en pause, le volume natif reste à zéro.
  bool _audible = false;

  /// Volume natif visé quand la musique joue.
  double get _level => _muted ? 0 : _volume * _headroom;

  /// Part du volume laissée par l'égaliseur, pour ne pas saturer.
  double _headroom = 1;

  /// Applique [_level], sauf pendant un fondu (qui le vise déjà) ou en pause
  /// (le prochain fondu entrant le visera).
  Future<void> _applyLevel() async {
    if (_audible && _fadeTimer == null) await _player.setVolume(_level);
  }

  /// Annule le fondu en cours (avant d'en lancer un nouveau).
  void _cancelFade() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
  }

  /// Fondu entrant : volume actuel → [_level] sur [_fadeDuration].
  ///
  /// On lit le volume actuel au lieu de forcer 0 : un saut brutal de
  /// volume produit un clic audible (grésillement) — retour 2026-10-26.
  void _fadeIn() {
    final from = _player.platform?.state.volume ?? 100.0;
    var step = 0;
    _fadeTimer = Timer.periodic(
      Duration(milliseconds: _fadeDuration.inMilliseconds ~/ _fadeSteps),
      (timer) {
        step++;
        _player.setVolume(
          fadeVolumeAt(from: from, to: _level, steps: _fadeSteps, step: step),
        );
        if (step >= _fadeSteps) {
          timer.cancel();
          _fadeTimer = null;
        }
      },
    );
  }

  /// Fondu sortant : volume actuel → 0 sur [_fadeDuration], puis
  /// [onComplete] (la pause réelle après le fondu).
  ///
  /// On lit le volume actuel au lieu de forcer 100 : un saut brutal de
  /// volume produit un clic audible (grésillement) — retour 2026-10-26.
  void _fadeOut(void Function() onComplete) {
    final from = _player.platform?.state.volume ?? 100.0;
    var step = 0;
    _fadeTimer = Timer.periodic(
      Duration(milliseconds: _fadeDuration.inMilliseconds ~/ _fadeSteps),
      (timer) {
        step++;
        _player.setVolume(
          fadeVolumeAt(from: from, to: 0, steps: _fadeSteps, step: step),
        );
        if (step >= _fadeSteps) {
          timer.cancel();
          _fadeTimer = null;
          onComplete();
        }
      },
    );
  }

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
    _told = -positionStep;
    await _player.open(Media(stream.url), play: false);
  }

  @override
  Future<void> play() async {
    _cancelFade();
    _audible = true;
    // Fondu entrant : volume de 0 → 100 avant de lancer la lecture
    // (retour 2026-10-26 : évite le clic de démarrage).
    _fadeIn();
    await _player.play();
  }

  @override
  Future<void> pause() async {
    _cancelFade();
    _audible = false;
    // Fondu sortant : volume de 100 → 0 puis pause réelle (retour
    // 2026-10-26 : évite la coupure brutale).
    _fadeOut(() => _player.pause());
  }

  @override
  Future<void> seek(Duration position) {
    // La position d'arrivée est toujours annoncée, même toute proche.
    _told = -positionStep;
    return _player.seek(position);
  }

  @override
  Future<void> setMuted(bool muted) {
    _muted = muted;
    return _applyLevel();
  }

  @override
  Future<void> setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0) * 100;
    return _applyLevel();
  }

  @override
  Future<void> setRate(double rate) {
    _sound = _sound.copyWith(rate: rate);
    return _applySound();
  }

  @override
  Future<bool> setSound(SoundSettings sound) async {
    _sound = sound;
    await _applySound();
    return _reverb.set(
      sound.reverbOn ? sound.reverbLevel : 0,
      _player.platform! as NativePlayer,
    );
  }

  SoundSettings _sound = const SoundSettings();
  final PlatformReverb _reverb;
  String _filters = '';
  bool _keepPitch = true;
  Future<void> _soundQueue = Future.value();

  /// Une application à la fois, toujours avec les derniers réglages.
  Future<void> _applySound() =>
      _soundQueue = _soundQueue.catchError((Object _) {}).then((_) async {
        if (_disposed) return;
        final native = _player.platform! as NativePlayer;
        final next = mpvSoundOf(_sound);
        if (next.keepPitch != _keepPitch) {
          _keepPitch = next.keepPitch;
          await native.setProperty(
            'audio-pitch-correction',
            next.keepPitch ? 'yes' : 'no',
          );
        }
        if (next.filters != _filters) {
          _filters = next.filters;
          await native.setProperty('af', next.filters);
        }
        await _player.setRate(next.speed);
        if (next.volume != _headroom) {
          _headroom = next.volume;
          await _applyLevel();
        }
      });

  @override
  Future<void> dispose() async {
    if (_disposed) return; // idempotent (contrat)
    _disposed = true;
    _cancelFade();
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
