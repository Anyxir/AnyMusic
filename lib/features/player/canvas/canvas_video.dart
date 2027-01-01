/// Lecture en boucle, sans aucun son, de la petite vidéo d'un morceau.
///
/// Un `Player` séparé de celui de la musique : il n'ouvre jamais de piste
/// audio et s'arrête avec le widget.
library;

import 'dart:async';

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/data/audio/media_kit_playback_engine.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

/// Construit la surface vidéo (remplacée dans les tests, sans libmpv).
final canvasSurfaceProvider = Provider<Widget Function(String url)>(
  (ref) =>
      (url) => CanvasVideo(key: ValueKey(url), url: url),
);

/// Transparent jusqu'à la première image, puis fondu : ce qui est dessous
/// (la pochette) reste visible si la vidéo ne démarre pas.
class CanvasVideo extends ConsumerStatefulWidget {
  const CanvasVideo({required this.url, super.key});

  final String url;

  @override
  ConsumerState<CanvasVideo> createState() => _CanvasVideoState();
}

class _CanvasVideoState extends ConsumerState<CanvasVideo> {
  late final Player _player;
  late final VideoController _controller;
  bool _shown = false;
  bool _visible = true;

  /// Fenêtre réduite ou écran éteint : personne ne regarde la vidéo.
  bool _hidden = false;
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(
    onHide: () => _setHidden(true),
    onShow: () => _setHidden(false),
  );

  void _setHidden(bool hidden) {
    _hidden = hidden;
    _follow();
  }

  @override
  void initState() {
    super.initState();
    ensureMediaKitInitialized();
    _player = Player(
      configuration: const PlayerConfiguration(
        title: 'AnyMusic',
        muted: true,
        bufferSize: 16 * 1024 * 1024,
      ),
    );
    _controller = VideoController(_player);
    _lifecycle;
    unawaited(_open());
  }

  Future<void> _open() async {
    try {
      // Aucune piste audio : la vidéo ne touche pas à la sortie son.
      if (_player.platform case final NativePlayer native) {
        await native.setProperty('aid', 'no');
      }
      await _player.setPlaylistMode(PlaylistMode.single);
      await _player.open(Media(widget.url), play: _wanted);
      await _controller.waitUntilFirstFrameRendered;
      if (mounted) setState(() => _shown = true);
    } catch (error) {
      debugPrint('[anymusic][canvas] vidéo illisible : $error');
    }
  }

  /// En marche avec la musique, et seulement si l'écran est au premier plan.
  bool get _wanted =>
      _visible &&
      !_hidden &&
      ref.read(playerControllerProvider).status == PlayerStatus.playing;

  void _follow() => unawaited(_wanted ? _player.play() : _player.pause());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Écran recouvert par un autre : la vidéo ne tourne pas pour rien.
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible == _visible) return;
    _visible = visible;
    _follow();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      playerControllerProvider.select((s) => s.status == PlayerStatus.playing),
      (_, _) => _follow(),
    );
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedOpacity(
          opacity: _shown ? 1 : 0,
          duration: AppMotion.of(context, AppMotion.slow),
          child: Video(
            controller: _controller,
            fit: BoxFit.cover,
            fill: Colors.transparent,
            controls: NoVideoControls,
            wakelock: false,
            resumeUponEnteringForegroundMode: true,
          ),
        ),
      ),
    );
  }
}
