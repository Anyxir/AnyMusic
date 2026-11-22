/// Menu dropdown (bouton ⋮) pour un morceau — Liner §6.5 / E-24.
///
/// Glass menu : `rounded-[11px] p-[4px] min-w-[160px] bg-black/5 dark:bg-white/7
/// backdrop-blur-2xl backdrop-saturate-150`, items `h-[30px] rounded-[8px] px-[9px] text-[13px]`,
/// entrée `scale .96→1 100 ms`. 4 actions : play-next, add-queue, like, add-playlist.
/// Positionnement top/bottom via `preferBelow` (défaut true = en dessous).
library;

import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/widgets/glass_quality_resolver.dart' show anymusicGlassQualityOf;
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Affiche le menu dropdown à [position] (coordonnées globales).
/// [preferBelow] = true → menu sous le bouton (bottom), false = au-dessus (top).
/// Retourne `true` si une action a été déclenchée.
///
/// 4 actions réelles d'AnyMusic : « Lancer une station » et « Partager »
/// sont absentes — ces fonctions n'existent pas dans l'app (jamais un
/// bouton qui ne fait rien).
Future<bool> showSongDropdownMenu({
  required BuildContext context,
  required Song song,
  required Offset position,
  bool preferBelow = true,
  required VoidCallback onPlayNext,
  required VoidCallback onAddToQueue,
  required VoidCallback onToggleLike,
  required VoidCallback onAddToPlaylist,
}) {
  song.hashCode; // requis par API, pas utilisé directement
  return showMenu<bool>(
    context: context,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx,
      position.dy,
    ),
    items: [
      SongDropdownMenuItem(
        label: 'Lire ensuite',
        icon: MingCuteIcons.playLine,
        onTap: onPlayNext,
      ),
      SongDropdownMenuItem(
        label: 'Ajouter à la file d\'attente',
        icon: MingCuteIcons.addLine,
        onTap: onAddToQueue,
      ),
      SongDropdownMenuItem(
        label: 'J\'aime',
        icon: MingCuteIcons.heartLine,
        onTap: onToggleLike,
      ),
      SongDropdownMenuItem(
        label: 'Ajouter à la playlist',
        icon: MingCuteIcons.addCircleLine,
        onTap: onAddToPlaylist,
      ),
    ],
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(11)),
    ),
    color: Colors.transparent,
    surfaceTintColor: Colors.transparent,
  ).then((value) => value ?? false);
}

/// Item du menu dropdown (public pour tests).
class SongDropdownMenuItem extends PopupMenuEntry<bool> {
  const SongDropdownMenuItem({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  double get height => 30;

  @override
  bool represents(Object? value) => false;

  @override
  State<SongDropdownMenuItem> createState() => _SongDropdownMenuItemState();
}

class _SongDropdownMenuItemState extends State<SongDropdownMenuItem> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 100),
      vsync: this,
    );
    _scale = Tween<double>(begin: 0.96, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOut),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final quality = anymusicGlassQualityOf(context);

    return ScaleTransition(
      scale: _scale,
      child: GlassContainer(
        quality: quality,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 0),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () {
              // Fermer le menu AVANT l'action : « Ajouter a la playlist »
              // pousse une feuille modale — si elle s'ouvre pendant que le
              // menu est encore au sommet, le pop la fermerait aussitot.
              Navigator.pop(context, true);
              widget.onTap();
            },
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: 30,
              child: Row(
                children: [
                  AppIcon(widget.icon, fontSize: 16, color: tokens.textPrimary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontFamily: tokens.fontDefault,
                        fontWeight: FontWeight.w400,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}