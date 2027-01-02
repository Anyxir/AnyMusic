/// Mini-lecteur flottant (Windows) : réglages et passage d'une forme à
/// l'autre.
///
/// C'est la fenêtre de l'app elle-même qui devient une pastille toujours
/// visible, et non une seconde fenêtre : rien de plus en mémoire. Windows la
/// réduit d'abord, avec son animation, puis la pastille apparaît.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:anymusic/app/window/window_ops.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Taille de la pastille, et hauteur ajoutée par les paroles.
const Size miniPlayerSize = Size(320, 52);
const double miniLyricsHeight = 32;

const double _margin = 20;

/// Place de la pastille, en haut de l'écran.
enum MiniAnchor { left, center, right }

@immutable
class MiniPlayerState {
  const MiniPlayerState({
    this.open = false,
    this.auto = true,
    this.lyrics = true,
    this.anchor = MiniAnchor.right,
  });

  final bool open;

  /// S'ouvre quand on réduit la fenêtre, si un morceau est chargé.
  final bool auto;
  final bool lyrics;
  final MiniAnchor anchor;

  MiniPlayerState copyWith({
    bool? open,
    bool? auto,
    bool? lyrics,
    MiniAnchor? anchor,
  }) => MiniPlayerState(
    open: open ?? this.open,
    auto: auto ?? this.auto,
    lyrics: lyrics ?? this.lyrics,
    anchor: anchor ?? this.anchor,
  );
}

final miniPlayerProvider = NotifierProvider<MiniPlayer, MiniPlayerState>(
  MiniPlayer.new,
);

class MiniPlayer extends Notifier<MiniPlayerState> {
  static const channel = MethodChannel('anymusic/mini');
  static const _window = MethodChannel('anymusic/window');
  static const _autoKey = 'mini_player.auto';
  static const _lyricsKey = 'mini_player.lyrics';
  static const _anchorKey = 'mini_player.anchor';
  static const _positionKey = 'mini_player.position';

  /// Durée de l'animation de réduction de Windows, à laisser finir.
  static const _minimizeAnimation = Duration(milliseconds: 230);

  bool _asked = false;
  double _extra = 0;

  /// Coin où la pastille a été déposée à la main, en pixels de l'écran.
  (int, int)? _dropped;
  (int, int)? _shown;
  late Future<void> _ready;

  @override
  MiniPlayerState build() {
    channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'minimized':
          await _onMinimized();
        case 'activated':
          await restore();
      }
    });
    _ready = _load();
    return const MiniPlayerState();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    if (prefs.getStringList(_positionKey) case [final x, final y]) {
      final (left, top) = (int.tryParse(x), int.tryParse(y));
      if (left != null && top != null) _dropped = (left, top);
    }
    state = state.copyWith(
      auto: prefs.getBool(_autoKey),
      lyrics: prefs.getBool(_lyricsKey),
      anchor: MiniAnchor.values.asNameMap()[prefs.getString(_anchorKey)],
    );
  }

  Future<void> setAuto(bool value) async {
    await _ready;
    state = state.copyWith(auto: value);
    await (await SharedPreferences.getInstance()).setBool(_autoKey, value);
  }

  Future<void> setLyrics(bool value) async {
    await _ready;
    state = state.copyWith(lyrics: value);
    await (await SharedPreferences.getInstance()).setBool(_lyricsKey, value);
  }

  /// Choisir une place oublie celle où la pastille avait été déposée.
  Future<void> setAnchor(MiniAnchor value) async {
    await _ready;
    _dropped = null;
    state = state.copyWith(anchor: value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_positionKey);
    await prefs.setString(_anchorKey, value.name);
  }

  /// Ouvre le mini-lecteur, même si l'ouverture automatique est coupée.
  Future<void> open() async {
    if (state.open || ref.read(playerControllerProvider).song == null) return;
    _asked = true;
    await ref.read(windowOpsProvider).minimize();
  }

  Future<void> _onMinimized() async {
    final asked = _asked;
    _asked = false;
    await _ready;
    if (state.open || !(asked || state.auto)) return;
    if (ref.read(playerControllerProvider).song == null) return;
    await Future<void>.delayed(_minimizeAnimation);
    if (!ref.mounted) return;
    _extra = 0;
    _shown = null;
    state = state.copyWith(open: true);
    if (!await _place()) state = state.copyWith(open: false);
  }

  /// Hauteur ajoutée sous la pastille par les paroles.
  Future<void> setExtraHeight(double extra) async {
    if (!state.open || extra == _extra) return;
    _extra = extra;
    await _place();
  }

  Future<bool> _place() async {
    final ratio =
        WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
    final width = (miniPlayerSize.width * ratio).round();
    final (x, y) = _shown ??= _dropped ?? await _anchored(width, ratio);
    final done = await channel.invokeMethod<bool>('show', [
      x,
      y,
      width,
      ((miniPlayerSize.height + _extra) * ratio).round(),
    ]);
    return done ?? false;
  }

  Future<(int, int)> _anchored(int width, double ratio) async {
    final area = await _window.invokeMapMethod<String, int>('getWorkArea');
    final left = area?['left'] ?? 0, right = area?['right'] ?? width;
    final margin = (_margin * ratio).round();
    return (
      switch (state.anchor) {
        MiniAnchor.left => left + margin,
        MiniAnchor.center => (left + right - width) ~/ 2,
        MiniAnchor.right => right - width - margin,
      },
      (area?['top'] ?? 0) + margin,
    );
  }

  Future<void> startDrag() => channel.invokeMethod<Object>('drag', true);

  Future<void> drag() async {
    final corner = await channel.invokeListMethod<int>('drag', false);
    if (corner case [final x, final y]) _shown = _dropped = (x, y);
  }

  Future<void> endDrag() async {
    final dropped = _dropped;
    if (dropped == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_positionKey, ['${dropped.$1}', '${dropped.$2}']);
  }

  /// Rend la grande fenêtre.
  Future<void> restore() => _close(minimized: false);

  /// Range la pastille : l'app reste réduite dans la barre des tâches.
  Future<void> dismiss() => _close(minimized: true);

  Future<void> _close({required bool minimized}) async {
    if (!state.open) return;
    // Cachée avant de changer d'interface : jamais un morceau de la grande
    // dans la petite fenêtre.
    await channel.invokeMethod<void>('hide');
    state = state.copyWith(open: false);
    await channel.invokeMethod<void>('close', minimized);
  }
}
