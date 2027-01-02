/// Son du lecteur : réglages en cours, gardés pour tous les titres ou pour
/// un seul, et préréglages d'égaliseur de l'utilisateur.
library;

import 'dart:async';
import 'dart:convert';

import 'package:anymusic/domain/models/sound_settings.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef EqPreset = ({String name, List<double> gains});

@immutable
class SoundState {
  const SoundState({
    this.current = const SoundSettings(),
    this.keep = true,
    this.savedForSong = false,
    this.presets = const [],
    this.reverbAvailable = true,
  });

  final SoundSettings current;

  /// Vitesse, tonalité et réverbération passent au titre suivant.
  final bool keep;

  /// Le titre en cours a ses propres réglages.
  final bool savedForSong;
  final List<EqPreset> presets;
  final bool reverbAvailable;

  SoundState copyWith({
    SoundSettings? current,
    bool? keep,
    bool? savedForSong,
    List<EqPreset>? presets,
    bool? reverbAvailable,
  }) => SoundState(
    current: current ?? this.current,
    keep: keep ?? this.keep,
    savedForSong: savedForSong ?? this.savedForSong,
    presets: presets ?? this.presets,
    reverbAvailable: reverbAvailable ?? this.reverbAvailable,
  );
}

final soundProvider = NotifierProvider<SoundController, SoundState>(
  SoundController.new,
);

class SoundController extends Notifier<SoundState> {
  static const _key = 'player_sound';
  static const _oldRateKey = 'player_rate';
  static const maxPresets = 12;
  static const _maxSongs = 1000;

  SharedPreferences? _prefs;
  Timer? _save;
  Timer? _send;

  /// Réglages des titres qui n'ont pas les leurs.
  SoundSettings _common = const SoundSettings();

  /// Par identifiant, le plus récemment réglé à la fin.
  final _songs = <String, SoundSettings>{};
  String? _song;

  @override
  SoundState build() {
    ref
      ..onDispose(() {
        _save?.cancel();
        _send?.cancel();
      })
      ..listen(
        playerControllerProvider.select(
          // En télécommande, titre et vitesse sont ceux de l'autre appareil.
          (s) => s.remote != null ? null : (s.song?.id, s.rate),
        ),
        (_, next) {
          if (next == null) return;
          final (song, rate) = next;
          if (song != _song) {
            _openSong(song);
          } else if (rate != state.current.rate) {
            set(state.current.copyWith(rate: rate));
          }
        },
      );
    final player = ref.read(playerControllerProvider);
    _song = player.song?.id;
    if (player.remote == null) _common = SoundSettings(rate: player.rate);
    return SoundState(current: _common);
  }

  /// Relit les réglages enregistrés, puis enregistre chaque changement.
  void restore(SharedPreferences prefs) {
    _prefs = prefs;
    Object? json;
    try {
      json = jsonDecode(prefs.getString(_key) ?? 'null');
    } on FormatException {
      json = null;
    }
    if (json is Map) {
      _common = SoundSettings.fromJson(json['common']);
      if (json['songs'] case final Map<String, Object?> songs) {
        _songs.addAll(
          songs.map((k, v) => MapEntry(k, SoundSettings.fromJson(v))),
        );
      }
      state = state.copyWith(
        keep: json['keep'] != false,
        presets: [
          if (json['presets'] case final List<Object?> list)
            for (final preset in list)
              if (preset case {'name': final String name})
                (name: name, gains: gainsFromJson(preset['gains'])),
        ],
      );
    } else if (prefs.getDouble(_oldRateKey) case final rate?) {
      _common = SoundSettings.fromJson({'rate': rate});
    }
    _use(_songs[_song] ?? _common);
  }

  void set(SoundSettings next) {
    if (next == state.current) return;
    if (_song case final song? when _songs.containsKey(song)) {
      _songs
        ..remove(song)
        ..[song] = next;
    } else {
      _common = next;
    }
    _use(next);
    _persist();
  }

  /// Change la tonalité ; liée, c'est la vitesse qui suit.
  void setPitch(double pitch) {
    final target = pitch.clamp(-maxPitch, maxPitch).toDouble();
    final now = state.current;
    set(
      now.linked
          ? now.copyWith(rate: rateOfPitch(target))
          : now.copyWith(pitch: target),
    );
  }

  /// Lier ou délier garde la tonalité entendue quand c'est possible.
  void setLinked(bool linked) => set(
    state.current.copyWith(
      linked: linked,
      pitch: linked ? null : state.current.heardPitch,
    ),
  );

  void setBand(int band, double gain) => set(
    state.current.copyWith(
      eqOn: true,
      gains: [...state.current.gains]
        ..[band] = ((gain * 2).round() / 2).clamp(-eqMaxDb, eqMaxDb),
    ),
  );

  void setKeep(bool keep) {
    state = state.copyWith(keep: keep);
    _persist();
  }

  void setSavedForSong(bool saved) {
    final song = _song;
    if (song == null) return;
    if (saved) {
      _songs[song] = state.current;
      if (_songs.length > _maxSongs) _songs.remove(_songs.keys.first);
    } else {
      _songs.remove(song);
      // Ce qu'on entend ne change pas en décochant.
      _common = state.current;
    }
    state = state.copyWith(savedForSong: saved);
    _persist();
  }

  /// Enregistre l'égaliseur en cours ; un même nom est remplacé.
  void savePreset(String name) {
    final trimmed = name.trim();
    final others = [
      for (final p in state.presets)
        if (p.name.toLowerCase() != trimmed.toLowerCase()) p,
    ];
    if (trimmed.isEmpty || others.length >= maxPresets) return;
    state = state.copyWith(
      presets: [...others, (name: trimmed, gains: state.current.gains)],
    );
    _persist();
  }

  void deletePreset(String name) {
    state = state.copyWith(
      presets: [
        for (final p in state.presets)
          if (p.name != name) p,
      ],
    );
    _persist();
  }

  void _openSong(String? song) {
    final first = _song == null;
    _song = song;
    // L'ouverture de l'app rend les derniers réglages ; ensuite seulement,
    // chaque nouveau titre repart à la normale si on ne garde rien.
    if (!first && !state.keep) {
      _common = _common.copyWith(rate: 1, pitch: 0, reverbOn: false);
      _persist();
    }
    _use(_songs[song] ?? _common);
  }

  void _use(SoundSettings next) {
    final before = state.current;
    state = state.copyWith(
      current: next,
      savedForSong: _songs.containsKey(_song),
    );
    final player = ref.read(playerControllerProvider);
    if (player.remote == null && player.rate != next.rate) {
      unawaited(ref.read(playerControllerProvider.notifier).setRate(next.rate));
    }
    if (before == next) return;
    // Un curseur glissé refait la chaîne de filtres au plus huit fois par
    // seconde : au-delà, le son hacherait.
    _send ??= Timer(const Duration(milliseconds: 120), () async {
      _send = null;
      final done = await ref
          .read(playbackEngineProvider)
          .setSound(state.current);
      if (ref.mounted && done != state.reverbAvailable) {
        state = state.copyWith(reverbAvailable: done);
      }
    });
  }

  void _persist() {
    final prefs = _prefs;
    if (prefs == null) return;
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 400), () {
      unawaited(
        prefs.setString(
          _key,
          jsonEncode({
            'common': _common.toJson(),
            'keep': state.keep,
            'songs': {for (final e in _songs.entries) e.key: e.value.toJson()},
            'presets': [
              for (final p in state.presets) {'name': p.name, 'gains': p.gains},
            ],
          }),
        ),
      );
    });
  }
}
