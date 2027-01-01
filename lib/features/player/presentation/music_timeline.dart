/// Timeline du lecteur : une onde lumineuse aux couleurs de la pochette.
///
/// La partie jouée suit le son : chaque coup de basse naît à la tête de
/// lecture et court vers la gauche, voix et cymbales y ajoutent un grain fin.
/// Tant que le morceau n'est pas mesuré ([SoundAnalyzer]), l'onde ondule
/// doucement ; en pause elle se couche. Les
/// couleurs glissent le long de l'onde et se fondent vers celles du morceau
/// suivant. Toute l'animation passe par le peintre : aucun widget n'est
/// reconstruit. Animations réduites : une barre colorée immobile.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/domain/models/sound_levels.dart';
import 'package:anymusic/domain/repositories/sound_analyzer.dart';
import 'package:anymusic/features/lyrics/lyrics_glow.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/formats/clock_format.dart';
import 'package:anymusic/shared/widgets/am_pulse.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Mesure du son, branchée dans `main.dart` ; absente, l'onde reste douce.
final soundAnalyzerProvider = Provider<SoundAnalyzer?>((ref) => null);

/// Niveaux du morceau, mesurés tant qu'une timeline l'affiche.
final soundLevelsProvider = Provider.autoDispose.family<SoundLevels?, Song>((
  ref,
  song,
) {
  final analysis = ref.watch(soundAnalyzerProvider)?.start(song);
  if (analysis == null) return null;
  ref.onDispose(analysis.stop);
  return analysis.levels;
});

/// Couleurs sans pochette lisible : l'or de l'app.
const List<Color> _fallbackColors = [
  AppPalette.gold,
  AppPalette.goldBright,
  AppPalette.goldDeep,
];

/// Dessin de la timeline ; les gestes restent au widget qui la porte.
class MusicTimeline extends ConsumerStatefulWidget {
  const MusicTimeline({
    super.key,
    required this.fraction,
    this.enabled = true,
    this.dragging = false,
    this.hovered = false,
    this.compact = false,
    this.dragLabel,
  });

  /// Part jouée, de 0 à 1 (celle du doigt pendant un geste).
  final double fraction;
  final bool enabled;
  final bool dragging;
  final bool hovered;

  /// Barre du bas : onde plus basse, sans étincelles.
  final bool compact;

  /// Temps visé, affiché dans une bulle pendant le geste.
  final String? dragLabel;

  @override
  ConsumerState<MusicTimeline> createState() => _MusicTimelineState();
}

class _MusicTimelineState extends ConsumerState<MusicTimeline>
    with SingleTickerProviderStateMixin {
  /// Sur téléphone, la barre du bas est posée sur un flou : 30 images par
  /// seconde suffisent et ménagent la batterie.
  static const double _compactPace = 0.03;

  late final _Flow _flow = _Flow(widget.fraction);
  late final Ticker _ticker = createTicker(_tick);
  Duration? _last;

  /// Temps en attente entre deux images sur téléphone.
  double _owed = 0;
  bool _visible = true;
  bool _playing = false;
  double _rate = 1;
  bool _reduced = false;

  /// Position lâchée, tenue jusqu'à ce que le moteur l'ait rejointe : sans
  /// elle la tête repartirait un instant en arrière.
  double? _held;
  double _heldFor = 0;

  /// Dernière position annoncée par le moteur, et le temps passé depuis.
  double _heard = 0;
  double _since = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = AppMotion.reduced(context);
    _visible = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didUpdateWidget(MusicTimeline old) {
    super.didUpdateWidget(old);
    if (old.dragging && !widget.dragging) {
      _held = old.fraction;
      _heldFor = 0;
      _flow.ripple = 0;
    } else if (!widget.dragging &&
        (widget.fraction - old.fraction).abs() > 0.02) {
      _flow.ripple = 0;
    }
  }

  @override
  void dispose() {
    AmPulse.instance.remove(_onPulse);
    _ticker.dispose();
    _flow.dispose();
    super.dispose();
  }

  double get _target {
    final held = _held;
    if (widget.dragging || held == null) return widget.fraction;
    if ((widget.fraction - held).abs() < 0.02 || _heldFor > 0.8) {
      _held = null;
      return widget.fraction;
    }
    return held;
  }

  double get _grip => widget.dragging || widget.hovered ? 1 : 0;

  /// Lecture installée, rien en transition : l'onde ondule doucement, à la
  /// cadence commune des décors. Redessiner toute la fenêtre à 240 Hz pour
  /// elle occupait un cœur du processeur. Tout le reste suit l'écran.
  bool get _calm =>
      _playing && !widget.dragging && _held == null && _flow.steady(_grip);

  void _wake() {
    if (_reduced) {
      AmPulse.instance.remove(_onPulse);
      _ticker.stop();
      _held = null;
      _flow.snap(fraction: widget.fraction, grip: _grip);
      return;
    }
    if (_calm) {
      _ticker.stop();
      _visible
          ? AmPulse.instance.add(_onPulse)
          : AmPulse.instance.remove(_onPulse);
      return;
    }
    AmPulse.instance.remove(_onPulse);
    if (_ticker.isActive) return;
    _last = null;
    _ticker.start();
  }

  void _onPulse(double dt) {
    _owed += dt;
    if (widget.compact &&
        defaultTargetPlatform == TargetPlatform.android &&
        _owed < _compactPace) {
      return;
    }
    _advance(_owed);
    _owed = 0;
  }

  void _tick(Duration _) {
    final now = SchedulerBinding.instance.currentFrameTimeStamp;
    final last = _last;
    _last = now;
    // Plafonné : pas de saut au retour de l'app au premier plan.
    final dt = last == null
        ? 0.0
        : math.min((now - last).inMicroseconds / 1e6, 0.1);
    final settled = _advance(dt);
    if (last == null) return;
    if (_calm) {
      _wake();
    } else if (settled && !_playing && _held == null) {
      _ticker.stop();
    }
  }

  bool _advance(double dt) {
    if (_held != null) _heldFor += dt;
    if (_playing) _since += dt * _rate;
    _flow.hear(dt, _heard + _since);
    return _flow.advance(
      dt,
      fraction: _target,
      follow: widget.dragging ? 34 : 9,
      energy: _playing ? 1 : 0,
      grip: _grip,
    );
  }

  @override
  Widget build(BuildContext context) {
    _playing = ref.watch(
      playerControllerProvider.select((s) => s.status == PlayerStatus.playing),
    );
    _rate = ref.watch(playerControllerProvider.select((s) => s.rate));
    final song = ref.watch(playerControllerProvider.select((s) => s.song));
    final position = ref.watch(
      playerControllerProvider.select((s) => s.position),
    );
    final heard = position.inMicroseconds / 1e6;
    if (heard != _heard) {
      _heard = heard;
      _since = 0;
    }
    _flow.sound = song == null || _reduced
        ? null
        : ref.watch(soundLevelsProvider(song));
    final cover = song?.coverUrl;
    if (cover == null || cover.isEmpty) {
      _flow.wanted = _fallbackColors;
    } else {
      final colors = ref.watch(timelineColorsProvider(cover));
      // Pochette encore en chargement : les couleurs d'avant restent.
      if (!colors.isLoading) {
        final found = colors.value ?? const <Color>[];
        _flow.wanted = found.isEmpty ? _fallbackColors : found;
      }
    }
    _wake();
    return ExcludeSemantics(
      child: IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _TimelinePainter(
              flow: _flow,
              compact: widget.compact,
              enabled: widget.enabled,
              label: widget.dragging ? widget.dragLabel : null,
            ),
          ),
        ),
      ),
    );
  }
}

/// Valeurs animées, lues par le peintre.
class _Flow extends ChangeNotifier {
  _Flow(this.fraction);

  double fraction;

  /// Force de l'onde : 1 en lecture, 0 en pause.
  double energy = 0;

  /// Prise en main (survol ou geste).
  double grip = 0;

  /// Anneau d'arrivée après un saut, de 0 à 1 (1 = éteint).
  double ripple = 1;

  /// Temps écoulé de l'onde ; ralentit avec [energy].
  double time = 0;
  List<Color> colors = _fallbackColors;
  List<Color> wanted = _fallbackColors;

  /// Son du morceau, et l'instant (en secondes) qu'on entend.
  SoundLevels? sound;
  double clock = 0;

  /// 1 quand l'onde suit le son, 0 quand elle ondule seule.
  double live = 0;
  double bass = 0;
  double treble = 0;

  /// Cale l'horloge sur [heard]. Le moteur ne donne la position que quelques
  /// fois par seconde : un petit écart se rattrape sans à-coup.
  void hear(double dt, double heard) {
    final gap = heard - clock;
    clock = gap.abs() > 0.3 ? heard : clock + gap * (1 - math.exp(-dt * 20));
    final ready = (sound?.seconds ?? 0) > clock + 0.1;
    live += ((ready ? 1 : 0) - live) * (1 - math.exp(-dt * 4));
    bass = live * (sound?.bassAt(clock) ?? 0);
    treble = live * (sound?.trebleAt(clock) ?? 0);
  }

  /// Avance de [dt] secondes ; vrai quand tout a atteint sa cible.
  bool advance(
    double dt, {
    required double fraction,
    required double follow,
    required double energy,
    required double grip,
  }) {
    double ease(double from, double to, double rate) {
      final next = from + (to - from) * (1 - math.exp(-dt * rate));
      return (to - next).abs() < 0.0008 ? to : next;
    }

    this.fraction = ease(this.fraction, fraction, follow);
    this.energy = ease(this.energy, energy, 4);
    this.grip = ease(this.grip, grip, 14);
    ripple = math.min(1, ripple + dt / 0.75);
    time += dt * this.energy;
    final mix = 1 - math.exp(-dt * 3.2);
    var sameColors = true;
    colors = [
      for (var i = 0; i < 3; i++)
        () {
          final next = Color.lerp(colors[i], wanted[i], mix)!;
          final gap =
              (next.r - wanted[i].r).abs() +
              (next.g - wanted[i].g).abs() +
              (next.b - wanted[i].b).abs();
          if (gap < 0.01) return wanted[i];
          sameColors = false;
          return next;
        }(),
    ];
    notifyListeners();
    return sameColors &&
        this.fraction == fraction &&
        this.energy == energy &&
        this.grip == grip &&
        ripple == 1;
  }

  /// Vrai en pleine lecture, toutes les transitions finies.
  bool steady(double grip) =>
      energy == 1 &&
      this.grip == grip &&
      ripple == 1 &&
      listEquals(colors, wanted);

  /// Tout à sa place, sans mouvement (animations réduites).
  void snap({required double fraction, required double grip}) {
    this.fraction = fraction;
    this.grip = grip;
    energy = 0;
    ripple = 1;
    colors = wanted;
    notifyListeners();
  }
}

class _TimelinePainter extends CustomPainter {
  _TimelinePainter({
    required this.flow,
    required this.compact,
    required this.enabled,
    required this.label,
  }) : super(repaint: flow);

  final _Flow flow;
  final bool compact;
  final bool enabled;
  final String? label;

  double _smooth(double t) {
    final c = t.clamp(0.0, 1.0);
    return c * c * (3 - 2 * c);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final mid = size.height / 2;
    final head = size.width * flow.fraction.clamp(0.0, 1.0);
    final time = flow.time;
    final strength = enabled ? 1.0 : 0.45;
    // La tête bat avec les basses ; sans mesure, elle respire lentement.
    final breath = flow.live > 0.5
        ? flow.bass
        : 0.5 + 0.5 * math.sin(time * 3.1);
    final colors = flow.colors;
    final headColor = _colorAt(head, size.width, time);

    // Reste à jouer : trait fin, éclairé près de la tête.
    if (head < size.width) {
      canvas.drawLine(
        Offset(head, mid),
        Offset(size.width, mid),
        Paint()
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(
            Offset(head, mid),
            Offset(head + 70, mid),
            [
              headColor.withValues(alpha: 0.5 * strength),
              const Color(0x33F5F2EC),
            ],
          ),
      );
    }

    // Partie jouée : lueur, écho translucide, puis l'onde nette.
    if (head > 0.5) {
      final height =
          (compact ? 8.0 : 15.0) * flow.energy * (1 - 0.55 * flow.grip);
      final shift = time * (compact ? 18 : 30);
      final span = math.max(size.width * 0.75, 180.0);
      final shader = ui.Gradient.linear(
        Offset(shift, 0),
        Offset(shift + span, 0),
        [
          for (final c in [...colors, colors.first])
            c.withValues(alpha: strength),
        ],
        const [0, 0.33, 0.66, 1],
        TileMode.repeated,
      );
      final width = (compact ? 3.5 : 4.5) + flow.grip * 1.5;
      final wave = _wave(head, mid, height, 0);
      Paint stroke(double w, double alpha) => Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Color.fromRGBO(0, 0, 0, alpha)
        ..shader = shader;
      canvas.drawPath(
        wave,
        stroke(
          width * 2.2,
          math.min(
            1,
            0.35 +
                0.2 * flow.energy +
                0.2 * flow.grip +
                0.4 * flow.bass * flow.energy,
          ),
        )..maskFilter = MaskFilter.blur(BlurStyle.normal, compact ? 5 : 8),
      );
      if (height > 0.1) {
        canvas.drawPath(
          _wave(head, mid, height * 0.9, 2.1),
          stroke(width * 0.6, 0.4 * flow.energy),
        );
      }
      canvas.drawPath(wave, stroke(width, 1));
    }

    // Étincelles laissées derrière la tête.
    if (!compact && flow.energy > 0.01 && head > 24) {
      for (var i = 0; i < 7; i++) {
        final life = (time * (0.32 + 0.05 * (i % 3)) + i / 7) % 1;
        final x = head - 6 - life * math.min(head - 12, 78);
        final side = i.isEven ? 1 : -1;
        final y =
            mid +
            side * (4 + life * (9 + 2.0 * (i % 4))) +
            math.sin(time * 2 + i * 1.7) * 2;
        canvas.drawCircle(
          Offset(x, y),
          1.7 * (1 - life) + 0.4,
          Paint()
            ..color = Color.lerp(colors[i % 3], const Color(0xFFFFFFFF), 0.35)!
                .withValues(
                  alpha:
                      math.sin(life * math.pi) *
                      (0.85 - 0.55 * flow.live + 0.7 * flow.treble).clamp(
                        0,
                        1,
                      ) *
                      flow.energy *
                      strength,
                ),
        );
      }
    }

    _paintHead(canvas, Offset(head, mid), headColor, breath, strength);
    if (label != null) _paintLabel(canvas, size, head, mid, headColor);
  }

  void _paintHead(
    Canvas canvas,
    Offset at,
    Color color,
    double breath,
    double strength,
  ) {
    final radius =
        (compact ? 3.6 : 5.5) +
        flow.grip * (compact ? 2.4 : 3) +
        flow.bass * flow.energy * (compact ? 1.6 : 3);
    final halo = radius * (2.4 + 1.1 * breath * flow.energy + 0.9 * flow.grip);
    canvas.drawCircle(
      at,
      halo,
      Paint()
        ..shader = ui.Gradient.radial(
          at,
          halo,
          [
            color.withValues(alpha: 0.6 * strength),
            color.withValues(alpha: 0.18 * strength),
            color.withValues(alpha: 0),
          ],
          const [0, 0.5, 1],
        ),
    );
    if (flow.ripple < 1) {
      final out = Curves.easeOutCubic.transform(flow.ripple);
      canvas.drawCircle(
        at,
        radius + out * (compact ? 13 : 24),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2 * (1 - out) + 0.3
          ..color = color.withValues(alpha: (1 - out) * 0.9 * strength),
      );
    }
    canvas.drawCircle(
      at,
      radius,
      Paint()
        ..color = Color.lerp(
          color,
          const Color(0xFFFFFFFF),
          0.82,
        )!.withValues(alpha: enabled ? 1 : 0.6),
    );
  }

  void _paintLabel(
    Canvas canvas,
    Size size,
    double head,
    double mid,
    Color color,
  ) {
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: AppText.label.copyWith(
          color: AppPalette.textPrimary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = text.width + 20;
    final height = text.height + 10;
    final double left = (head - width / 2).clamp(
      0.0,
      math.max(0.0, size.width - width),
    );
    // Monte en place avec la prise en main.
    final top = mid - 20 - height + (1 - flow.grip) * 8;
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, width, height),
      Radius.circular(height / 2),
    );
    canvas
      ..drawRRect(box, Paint()..color = AppPalette.surfaceHigh)
      ..drawRRect(
        box,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = color,
      );
    text
      ..paint(canvas, Offset(left + 10, top + 5))
      ..dispose();
  }

  /// Niveau arrondi sur un dixième de seconde : une attaque brute casserait
  /// la courbe en angles.
  double _soft(double Function(double) level, double t) =>
      (level(t - 0.06) +
          level(t - 0.03) * 2 +
          level(t) * 3 +
          level(t + 0.03) * 2 +
          level(t + 0.06)) /
      9;

  /// Onde de 0 à [head] : à la distance `d` de la tête, elle montre le son
  /// joué il y a `d / speed` secondes. Couchée aux deux bouts.
  Path _wave(double head, double mid, double height, double phase) {
    final path = Path()..moveTo(0, mid);
    if (height < 0.05) return path..lineTo(head, mid);
    final speed = compact ? 80.0 : 120.0;
    final k = 2 * math.pi / (compact ? 19 : 25);
    final sound = flow.sound;
    final live = flow.live;
    for (var x = 2.0; x < head; x += 2) {
      final d = head - x;
      final travel = d - flow.time * speed;
      final heard = flow.clock - d / speed;
      final bass = sound == null ? 0.0 : _soft(sound.bassAt, heard);
      final treble = sound == null ? 0.0 : _soft(sound.trebleAt, heard);
      final calm =
          math.sin(travel * k * 0.45 + phase) * 0.27 +
          math.sin(travel * k * 0.21 + phase * 1.7) * 0.15;
      final beat =
          math.sin(travel * k + phase) * (0.08 + 1.15 * bass) +
          math.sin(travel * k * 1.7 + phase * 1.7) * 0.22 * treble;
      final envelope = _smooth(x / 30) * _smooth(d / 14);
      path.lineTo(x, mid + (calm + (beat - calm) * live) * height * envelope);
    }
    return path..lineTo(head, mid);
  }

  /// Couleur du dégradé en [x], pour accorder la tête à l'onde.
  Color _colorAt(double x, double width, double time) {
    final span = math.max(width * 0.75, 180.0);
    final at = ((x - time * (compact ? 18 : 30)) / span % 1) * 3;
    final i = at.floor() % 3;
    return Color.lerp(
      flow.colors[i],
      flow.colors[(i + 1) % 3],
      at - at.floor(),
    )!;
  }

  @override
  bool shouldRepaint(_TimelinePainter old) =>
      old.compact != compact || old.enabled != enabled || old.label != label;
}

/// Barre de recherche du lecteur et des paroles : la [MusicTimeline] sous un
/// [Slider] invisible, qui garde gestes, clavier et lecteur d'écran.
class PlayerSeekBar extends StatefulWidget {
  const PlayerSeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
    required this.sliderKey,
    this.height = 48,
  });

  final Duration position;
  final Duration? duration;
  final bool enabled;
  final ValueChanged<Duration> onSeek;
  final Key sliderKey;
  final double height;

  @override
  State<PlayerSeekBar> createState() => _PlayerSeekBarState();
}

class _PlayerSeekBarState extends State<PlayerSeekBar> {
  Duration? _dragPosition;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final duration = widget.duration;
    final enabled =
        widget.enabled && duration != null && duration > Duration.zero;
    final total = duration?.inMilliseconds ?? 0;
    final max = total <= 0 ? 1.0 : total.toDouble();
    final shown = _dragPosition ?? widget.position;
    final value = shown.inMilliseconds.toDouble().clamp(0.0, max).toDouble();
    String spoken(double v) =>
        formatClockDuration(Duration(milliseconds: v.round()));

    return Semantics(
      container: true,
      label: 'Progression de la lecture',
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: SizedBox(
          height: widget.height,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              MusicTimeline(
                fraction: total <= 0 ? 0 : value / max,
                enabled: enabled,
                dragging: _dragPosition != null,
                hovered: enabled && _hovered,
                dragLabel: spoken(value),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 4,
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  disabledActiveTrackColor: Colors.transparent,
                  disabledInactiveTrackColor: Colors.transparent,
                  thumbShape: SliderComponentShape.noThumb,
                  // Seul repère visible du focus clavier.
                  overlayColor: const Color(0x1FF5F2EC),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 16,
                  ),
                ),
                child: Slider(
                  key: widget.sliderKey,
                  value: value,
                  max: max,
                  padding: EdgeInsets.zero,
                  semanticFormatterCallback: (v) =>
                      '${spoken(v)} sur ${spoken(max)}',
                  onChanged: enabled
                      ? (v) => setState(
                          () =>
                              _dragPosition = Duration(milliseconds: v.round()),
                        )
                      : null,
                  onChangeEnd: enabled
                      ? (v) {
                          setState(() => _dragPosition = null);
                          widget.onSeek(Duration(milliseconds: v.round()));
                        }
                      : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
