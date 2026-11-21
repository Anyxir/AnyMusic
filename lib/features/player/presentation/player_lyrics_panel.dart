/// Panneau paroles synchronisées (Liner §6.9 / E-36).
///
/// Montserrat 32/600/44.8 (padding 20/8), ratios .75/.8 pour tailles secondaires,
/// brouillard haut/bas piloté par --lyrics-fog-*, keyframe lyric-dot,
/// préchargement fontes via FontLoader.
library;

import 'dart:async';

import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Panneau paroles — affichage synchronisé avec défilement automatique.
class PlayerLyricsPanel extends StatefulWidget {
  const PlayerLyricsPanel({
    super.key,
    required this.lyrics,
    required this.currentLine,
    this.showTimeIndicator = false,
  });

  /// Paroles complètes (séparées par \n).
  final String lyrics;

  /// Index de la ligne courante (0-based).
  final int currentLine;

  /// Afficher l'indicateur de temps (lyric-dot animé).
  final bool showTimeIndicator;

  @override
  State<PlayerLyricsPanel> createState() => _PlayerLyricsPanelState();
}

class _PlayerLyricsPanelState extends State<PlayerLyricsPanel> with SingleTickerProviderStateMixin {
  late final AnimationController _dotController;
  late final List<String> _lines;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _lines = widget.lyrics.split('\n');
    _dotController = AnimationController(
      duration: const Duration(milliseconds: 1000),
      vsync: this,
    )..repeat();
    _preloadFonts();
  }

  @override
  void didUpdateWidget(covariant PlayerLyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentLine != widget.currentLine) {
      _scrollToCurrentLine();
    }
  }

  Future<void> _preloadFonts() async {
    try {
      final futures = <Future<void>>[
        _loadFont('assets/fonts/Montserrat-Regular.ttf'),
        _loadFont('assets/fonts/Montserrat-SemiBold.ttf'),
        _loadFont('assets/fonts/Montserrat-Bold.ttf'),
      ];
      await Future.wait(futures);
    } catch (_) {
      // Fontes non disponibles : fallback système
    }
  }

  Future<void> _loadFont(String assetPath) async {
    try {
      final data = await rootBundle.load(assetPath);
      final loader = FontLoader('Montserrat');
      loader.addFont(Future.value(data));
      await loader.load();
    } catch (_) {
      // Ignore missing font assets
    }
  }

  void _scrollToCurrentLine() {
    if (!_scrollController.hasClients) return;
    const lineHeight = 44.8;
    final targetOffset = widget.currentLine * lineHeight - (MediaQuery.of(context).size.height / 2) + (lineHeight / 2);
    _scrollController.animateTo(
      targetOffset.clamp(0.0, _scrollController.position.maxScrollExtent),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _dotController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;

    return ShaderMask(
      shaderCallback: (bounds) {
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            tokens.bgCanvas,
            tokens.bgCanvas,
            Colors.transparent,
          ],
          stops: const [0.0, 0.15, 0.85, 1.0],
        ).createShader(bounds);
      },
      blendMode: BlendMode.dstIn,
      child: ListView.builder(
        controller: _scrollController,
        itemCount: _lines.length,
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
        itemBuilder: (context, index) => _LyricsLine(
          text: _lines[index],
          isCurrent: index == widget.currentLine,
          currentLine: widget.currentLine,
          index: index,
          showDot: widget.showTimeIndicator && index == widget.currentLine,
          dotController: _dotController,
        ),
      ),
    );
  }
}

/// Ligne de paroles individuelle — Montserrat avec tailles selon distance au courant.
class _LyricsLine extends StatelessWidget {
  const _LyricsLine({
    required this.text,
    required this.isCurrent,
    required this.currentLine,
    required this.index,
    required this.showDot,
    required this.dotController,
  });

  final String text;
  final bool isCurrent;
  final int currentLine;
  final int index;
  final bool showDot;
  final AnimationController dotController;

  static const double _baseSize = 32;
  static const double _baseHeight = 44.8;
  static const double _ratioAdjacent = 0.8;
  static const double _ratioOther = 0.75;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final distance = (currentLine - index).abs();
    final isAdjacent = distance == 1;

    final fontSize = isCurrent
        ? _baseSize
        : isAdjacent
            ? _baseSize * _ratioAdjacent
            : _baseSize * _ratioOther;

    final fontWeight = isCurrent ? FontWeight.w600 : FontWeight.w400;
    final color = isCurrent
        ? tokens.textPrimary
        : tokens.textSecondary;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (showDot) ...[
          AnimatedBuilder(
            animation: dotController,
            builder: (context, child) => Transform.scale(
              scale: 0.8 + 0.4 * dotController.value,
              child: Opacity(
                opacity: 1.0 - dotController.value,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: tokens.accentPrimary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: fontSize,
            height: _baseHeight / fontSize,
            fontWeight: fontWeight,
            color: color,
            fontFamily: 'Montserrat',
          ),
        ),
      ],
    );
  }
}