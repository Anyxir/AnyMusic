/// Lecture ou pause, dessinée plutôt que prise dans la police d'icônes : ses
/// barres y sont trop fines et son triangle décentré sur une pastille pleine.
/// La même partout : barre, lecteur, paroles, playlists.
library;

import 'package:flutter/material.dart';

class PlayGlyph extends StatelessWidget {
  const PlayGlyph({super.key, required this.playing, this.size, this.color});

  final bool playing;

  /// Côté et couleur ; par défaut, ceux du bouton qui la porte.
  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(size ?? theme.size ?? 24),
      painter: PlayGlyphPainter(
        playing: playing,
        color: color ?? theme.color ?? const Color(0xFFFFFFFF),
      ),
    );
  }
}

@visibleForTesting
class PlayGlyphPainter extends CustomPainter {
  const PlayGlyphPainter({required this.playing, required this.color});

  final bool playing;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final paint = Paint()..color = color;
    if (playing) {
      const radius = Radius.circular(1.8);
      for (final left in const [4.4, 14.0]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(left, 3.8, 5.6, 16.4), radius),
          paint,
        );
      }
      return;
    }
    // Pointes arrondies. Triangle décalé à droite : c'est son centre de
    // gravité qui est au milieu.
    canvas.drawPath(_triangle, paint);
  }

  /// Un seul contour : une couleur translucide ne se superpose pas.
  static final Path _triangle = Path()
    ..moveTo(6.6, 5.2)
    ..arcToPoint(const Offset(8.872, 3.915), radius: const Radius.circular(1.5))
    ..lineTo(20.172, 10.715)
    ..arcToPoint(
      const Offset(20.172, 13.285),
      radius: const Radius.circular(1.5),
    )
    ..lineTo(8.872, 20.085)
    ..arcToPoint(const Offset(6.6, 18.8), radius: const Radius.circular(1.5))
    ..close();

  @override
  bool shouldRepaint(PlayGlyphPainter old) =>
      old.playing != playing || old.color != color;
}
