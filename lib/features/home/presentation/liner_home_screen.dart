/// Accueil Liner (rapport §7.1, E-16 ; §8 pattern 3 « anti-flash »).
///
/// Bloc d'accueil posé **au-dessus** du contenu de la branche de démarrage
/// (mode bureau) :
///
/// - **anti-flash** : pendant 400 ms, un squelette tient la place — jamais un
///   écran vide qui clignote, jamais une barre de progression ;
/// - **héros** : le morceau en cours (pochette, titre, artiste) — ou un état
///   vide honnête quand rien ne joue ;
/// - **sections horizontales** : titres aimés et téléchargés, issus des
///   dépôts (jamais de contenu inventé).
///
/// L'écran est **nu** : ni `Scaffold` ni `AppBar` (le chrome vit dans la
/// coquille Liner).
library;

import 'dart:async';

import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/library/library_controller.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/widgets/liner_skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Délai anti-flash : le squelette tient 400 ms avant le contenu (E-16).
const Duration linerAntiFlashDelay = Duration(milliseconds: 400);

/// Accueil Liner (mode bureau).
class LinerHomeScreen extends ConsumerStatefulWidget {
  const LinerHomeScreen({super.key});

  @override
  ConsumerState<LinerHomeScreen> createState() => _LinerHomeScreenState();
}

class _LinerHomeScreenState extends ConsumerState<LinerHomeScreen> {
  bool _ready = false;
  Timer? _antiFlash;

  @override
  void initState() {
    super.initState();
    // Anti-flash : 400 ms de squelette avant le contenu réel.
    _antiFlash = Timer(linerAntiFlashDelay, () {
      if (mounted) setState(() => _ready = true);
    });
    // La bibliothèque publie ses deux sections (aimés, téléchargés) — le
    // même chargement que l'écran Bibliothèque, jamais une liste inventée.
    Future<void>.microtask(() {
      if (mounted) {
        unawaited(ref.read(libraryControllerProvider.notifier).load());
      }
    });
  }

  @override
  void dispose() {
    // Le timer anti-flash est annulé au démontage : aucun timer ne survit
    // à l'écran (harnais de test : « !timersPending »).
    _antiFlash?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final player = ref.watch(playerControllerProvider);
    final library = ref.watch(libraryControllerProvider);

    if (!_ready) {
      return const Padding(
        key: Key('liner-home-skeleton'),
        padding: EdgeInsets.all(16),
        child: LinerSkeletonPage(lines: 2),
      );
    }

    return Padding(
      key: const Key('liner-home'),
      padding: EdgeInsets.fromLTRB(
        tokens.spaceMd,
        tokens.spaceMd,
        tokens.spaceMd,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _LinerHero(song: player.song),
          SizedBox(height: tokens.spaceMd),
          _LinerHomeSection(
            title: 'Titres aimés',
            icon: MingCuteIcons.heartLine,
            songs: library.liked,
            emptyLabel: 'Aucun titre aimé pour l’instant.',
          ),
          SizedBox(height: tokens.spaceMd),
          _LinerHomeSection(
            title: 'Téléchargés',
            icon: MingCuteIcons.downloadLine,
            songs: library.downloaded,
            emptyLabel: 'Aucun titre téléchargé.',
          ),
        ],
      ),
    );
  }
}

/// Héros : le morceau en cours, ou un état vide honnête.
class _LinerHero extends StatelessWidget {
  const _LinerHero({required this.song});

  final Song? song;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final current = song;

    if (current == null) {
      return Row(
        key: const Key('liner-home-hero-empty'),
        children: [
          Icon(MingCuteIcons.musicLine, color: tokens.textSecondary),
          const SizedBox(width: 8),
          Text(
            'Aucun morceau en lecture',
            style: TextStyle(
              fontSize: tokens.textSizeMd,
              color: tokens.textSecondary,
              fontFamily: tokens.fontDefault,
            ),
          ),
        ],
      );
    }

    return Row(
      key: const Key('liner-home-hero'),
      children: [
        _LinerCover(url: current.coverUrl, size: 56),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                current.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: tokens.textSizeXl,
                  fontWeight: tokens.weightSemiBold,
                  color: tokens.textPrimary,
                  fontFamily: tokens.fontHeading,
                ),
              ),
              Text(
                current.artists.isEmpty
                    ? 'Artiste inconnu'
                    : current.artists.join(', '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: tokens.textSizeSm,
                  color: tokens.textSecondary,
                  fontFamily: tokens.fontDefault,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Section horizontale (titre + icône) d'une liste de morceaux.
class _LinerHomeSection extends ConsumerWidget {
  const _LinerHomeSection({
    required this.title,
    required this.icon,
    required this.songs,
    required this.emptyLabel,
  });

  final String title;
  final IconData icon;
  final List<Song> songs;
  final String emptyLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.linerTokens;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: tokens.textSecondary),
            const SizedBox(width: 6),
            Text(
              title,
              style: TextStyle(
                fontSize: tokens.textSizeMd,
                fontWeight: tokens.weightSemiBold,
                color: tokens.textPrimary,
                fontFamily: tokens.fontDefault,
              ),
            ),
          ],
        ),
        SizedBox(height: tokens.spaceSm),
        if (songs.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(vertical: tokens.spaceSm),
            child: Text(
              emptyLabel,
              key: Key('liner-home-empty-$title'),
              style: TextStyle(
                fontSize: tokens.textSizeSm,
                color: tokens.textTertiary,
                fontFamily: tokens.fontDefault,
              ),
            ),
          )
        else
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: songs.length,
              separatorBuilder: (context, index) =>
                  SizedBox(width: tokens.spaceSm),
              itemBuilder: (context, index) => _LinerMediaCard(
                song: songs[index],
                onTap: () => unawaited(
                  ref
                      .read(playerControllerProvider.notifier)
                      .playSong(songs[index]),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Carte média d'une section horizontale : pochette (carrée), titre,
/// sous-titre. La carte est une cible de lecture d'écran nommée
/// (« action + morceau »).
class _LinerMediaCard extends StatelessWidget {
  const _LinerMediaCard({required this.song, required this.onTap});

  final Song song;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final subtitle = song.artists.isEmpty
        ? 'Artiste inconnu'
        : song.artists.join(', ');

    return Semantics(
      button: true,
      label: 'Lire ${song.title} par $subtitle',
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 140,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _LinerCover(url: song.coverUrl, size: 140),
              const SizedBox(height: 6),
              Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: tokens.textSizeSm,
                  color: tokens.textPrimary,
                  fontFamily: tokens.fontDefault,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: tokens.textSizeXs,
                  color: tokens.textSecondary,
                  fontFamily: tokens.fontDefault,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pochette carrée : image réseau si elle existe, sinon un aplat de jeton
/// (jamais une image cassée).
class _LinerCover extends StatelessWidget {
  const _LinerCover({required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.linerTokens;
    final cover = url;

    return ClipRRect(
      borderRadius: BorderRadius.circular(tokens.radiusMd),
      child: SizedBox(
        width: size,
        height: size,
        child: cover == null || cover.isEmpty
            ? ColoredBox(color: tokens.bgElevated)
            : Image.network(
                cover,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    ColoredBox(color: tokens.bgElevated),
              ),
      ),
    );
  }
}
