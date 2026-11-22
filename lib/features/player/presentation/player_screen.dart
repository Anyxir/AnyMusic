/// Écran de lecture complet (spec §9 — tâche 9 : lecteur enrichi).
///
/// Consomme le [playerControllerProvider] : pochette réelle
/// ([SongCover] du kit, décodée à la taille affichée), titre et
/// métadonnées ([SongMetadataLine] : artistes cliquables, album et année
/// — segments omis si la source ne les fournit), barre de progression
/// réelle (glisser → [PlayerNotifier.seekTo]), positions, lecture/pause,
/// précédent/suivant, répétition, aléatoire, like (cœur), téléchargement
/// du morceau courant ([DownloadButton], avec retrait), et les états
/// chargement / échec avec message lisible ([playerErrorMessage]).
///
/// **Chrome** : [GlassScaffold] sur le fond AnyMusic
/// ([AnymusicBackground], le même que la coquille) avec un en-tête de
/// verre réduit au seul retour (clé `player-back`) — plus de barre
/// `AppBar` « Lecture » : le lecteur est un écran de haut niveau, son
/// contenu est la vedette.
///
/// Sémantique et cibles : chaque commande est un rôle `button` explicite
/// avec libellé non réduit à une couleur (le statut est aussi un texte,
/// l'icône est aussi une forme) ; cibles ≥ 44 px garanties par
/// `minimumSize` / `SizedBox` — mesurées par les tests widget à 360, 800 et
/// 1440 px. Aucune animation ajoutée : sous `disableAnimations` (reduced
/// motion) l'écran se comporte exactement pareil, le chargement passant par
/// [StateView] qui réduit déjà sa motion à zéro.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/liner_tokens.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/downloads/presentation/download_button.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/features/player/presentation/player_lyrics_section.dart';
import 'package:anymusic/features/player/presentation/player_queue_panel.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/formats/clock_format.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/shared/icons/control_icons.dart';
import 'package:anymusic/app/liner_background_source.dart';

import 'package:anymusic/shared/widgets/liner_page_background.dart';
import 'package:anymusic/shared/widgets/icon_control_button.dart';
import 'package:anymusic/shared/widgets/liner_press_scale.dart';
import 'package:anymusic/shared/widgets/song_cover.dart';
import 'package:anymusic/shared/widgets/song_metadata_line.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Plancher de cible ≥ 44 px du retour : sous Windows la densité compacte
/// (−8 px) réduit une icône nue à 40 px mesurés (rouge du round T6) —
/// `minimumSize` + densité standard, pattern des écrans T7.
final ButtonStyle _iconButtonTargetStyle = IconButton.styleFrom(
  minimumSize: const Size(44, 44),
  visualDensity: VisualDensity.standard,
);

/// Écran de lecture — route `/player`.
class PlayerScreen extends ConsumerWidget {
  const PlayerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.linerTokens;
    final state = ref.watch(playerControllerProvider);
    final song = state.song;

    // Écran de HAUT niveau : son propre chrome en verre sur le fond
    // AnyMusic (le même que la coquille). `Material(transparency)` :
    // ancêtre d'encrage des contrôles standards, sans jamais peindre de
    // fond (pattern des écrans T7).
    return Material(
      key: const Key('player-screen'),
      type: MaterialType.transparency,
      child: GlassScaffold(
        background: LinerPageBackground(
          coverUrl: ref.watch(
            linerRouteCoverUrlProvider(
              GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration.uri
                      .toString() ??
                  '',
            ),
          ),
        ),
        // En-tête de verre réduit au seul retour — le titre est dans le
        // corps, plus grand et centré (le titre de barre disparaît).
        appBar: GlassAppBar(
          leading: Material(
            type: MaterialType.transparency,
            child: IconButton(
              key: const Key('player-back'),
              tooltip: 'Retour',
              style: _iconButtonTargetStyle,
              onPressed: () => _back(context),
              icon: const AppIcon(MingCuteIcons.arrowLeftLine),
            ),
          ),
        ),
        // Le corps commence SOUS l'en-tête (`extendBody: false`, pattern des
        // écrans T7) : l'encart `padding.top` de MediaQuery est retiré pour
        // que la `SafeArea` du corps n'ajoute jamais le décalage une seconde
        // fois.
        extendBody: false,
        body: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: SafeArea(
            child: song == null
                // Aucun morceau : invite honnête, aucun contrôle fantôme.
                ? const StateView.empty(
                    key: Key('player-idle'),
                    title: 'Aucun morceau en lecture',
                    message: 'Choisissez un morceau depuis la Recherche.',
                  )
                : _PlayerBody(state: state, song: song, tokens: tokens),
          ),
        ),
      ),
    );
  }

  /// Retour vers la branche d'origine : pop quand une page est au-dessus
  /// (recherche, fiche artiste…) ; deep link direct → retour honnête à la
  /// liste des playlists, jamais un cul-de-sac (pattern des écrans T7).
  void _back(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      if (router.canPop()) {
        router.pop();
        return;
      }
      router.goNamed('playlists');
      return;
    }
    // Montage sans routeur (harnais de composant) : l'écran a été poussé
    // localement ou rien à dépiler — `maybePop` ne ment jamais.
    Navigator.maybePop(context);
  }
}

/// Corps du lecteur : couverture, métadonnées, état, progression, contrôles.
class _PlayerBody extends ConsumerWidget {
  const _PlayerBody({
    required this.state,
    required this.song,
    required this.tokens,
  });

  final PlayerState state;
  final Song song;
  final LinerTokens tokens;

  bool get _controlsEnabled =>
      state.status == PlayerStatus.playing ||
      state.status == PlayerStatus.paused ||
      state.status == PlayerStatus.completed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final playerNotifier = ref.read(playerControllerProvider.notifier);
    final playlistsNotifier = ref.read(playlistsControllerProvider.notifier);
    final isLiked = playlistsNotifier.isLiked(song);

    return Padding(
      padding: EdgeInsets.all(tokens.spaceLg),
      child: SingleChildScrollView(
        child: Column(
          children: [
          // Pochette : le composant du kit ([SongCover]) — l'URL du morceau
          // est chargée à la taille réellement affichée (`cacheWidth`
          // interne) ; sans URL (ou en erreur), repli honnête « note
          // dorée ». Hauteur max bornée pour laisser place au panneau queue
          // sur petit écran (360×640).
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320, maxHeight: 320),
            child: Center(
              child: AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (context, constraints) => SongCover(
                    key: const Key('player-cover'),
                    url: song.coverUrl,
                    title: song.title,
                    size: constraints.maxWidth,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: tokens.spaceLg),
          Text(
            song.title,
            key: const Key('player-title'),
            textAlign: TextAlign.center,
            style: textTheme.titleLarge?.copyWith(color: tokens.textPrimary),
          ),
          SizedBox(height: tokens.spaceXs),
          // Métadonnées du kit : artistes cliquables + album + année — chaque
          // segment absent est OMIS (jamais inventé, spec §5) ; la durée
          // reste dans `_TimesRow` (pas de doublon).
          Center(
            child: KeyedSubtree(
              key: const Key('player-artist'),
              child: SongMetadataLine(song: song, showDuration: false),
            ),
          ),
          SizedBox(height: tokens.spaceMd),
          // Statut : texte + icône, jamais la couleur seule. En chargement,
          // omis : le statut « Chargement… » doublerait le libellé du bloc
          // [StateView.loading] ci-dessous et ferait déborder la colonne sur
          // une fenêtre resserrée (800×600 — couverture flexible à 0).
          if (state.status != PlayerStatus.loading)
            _StatusLine(status: state.status, tokens: tokens),
          if (state.status == PlayerStatus.loading) ...[
            SizedBox(height: tokens.spaceMd),
            const StateView.loading(label: 'Chargement du morceau…'),
          ],
          if (state.status == PlayerStatus.failed && state.failure != null) ...[
            SizedBox(height: tokens.spaceMd),
            // En échec, le panneau d'erreur remplace la progression : sans
            // flux lisible il n'y a ni position ni durée à piloter — et la
            // colonne reste tenue sur une fenêtre compacte (360×640).
            StateView.error(
              key: const Key('player-error'),
              message: playerErrorMessage(state.failure!),
              // Le retry reprend à la position connue et conserve la file
              // (playSong relancerait le morceau depuis zéro).
              onRetry: () => playerNotifier.retry(),
            ),
          ],
          if (state.status != PlayerStatus.failed) ...[
            _SeekSliderWithLike(
              position: state.position,
              duration: state.duration,
              enabled: _controlsEnabled,
              onSeek: playerNotifier.seekTo,
              isLiked: isLiked,
              onLikeToggle: () => playlistsNotifier.toggleLike(song),
              tokens: tokens,
            ),
            SizedBox(height: tokens.spaceSm),
            _TimesRow(
              position: state.position,
              duration: state.duration,
              tokens: tokens,
            ),
          ],
          SizedBox(height: tokens.spaceMd),
          // Téléchargement du morceau courant (tâche 9) : le composant du
          // kit — progression, échec typé et retrait sont portés par le
          // contrôleur downloads, jamais par un état local.
          Center(child: DownloadButton(song: song, showRemove: true)),
          SizedBox(height: tokens.spaceLg),
          // Rangée contrôles Spotify : Repeat gauche, Prev/Play-Pause/Next centrés, Shuffle droite.
          _ControlRow(
            state: state,
            enabled: _controlsEnabled,
            onPrevious: playerNotifier.previous,
            onPlayPause: playerNotifier.togglePlayPause,
            onNext: playerNotifier.next,
            onRepeatToggle: playerNotifier.cycleRepeatMode,
            onShuffleToggle: () => playerNotifier.setShuffle(!state.shuffle),
            tokens: tokens,
          ),
          SizedBox(height: tokens.spaceMd),
          // Paroles (Lot J / E-36) : bascule + panneau synchronise LRCLIB.
          const PlayerLyricsSection(),
          SizedBox(height: tokens.spaceMd),
          // Panneau file d'attente (E-29) : lignes 68px, réordonnancement, retrait.
          // Contraint maxHeight pour éviter débordement sur petit écran (360px).
          if (state.queue.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 200),
              child: PlayerQueuePanel(
                key: const Key('player-queue-panel'),
                queue: state.queue,
                currentIndex: state.currentIndex ?? 0,
                onRemove: (index) => playerNotifier.removeFromQueue(index),
                onReorder: (oldIndex, newIndex) => playerNotifier.reorderQueue(oldIndex, newIndex),
                onPlayAt: (index) => playerNotifier.playAt(index),
              ),
            ),
          SizedBox(height: tokens.spaceMd),
        ],
      ),
    ),
    );
  }
}

/// Ligne de statut : icône + texte, lisibles sans couleur.
class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.status, required this.tokens});

  final PlayerStatus status;
  final LinerTokens tokens;

  @override
  Widget build(BuildContext context) {
    final (icon, label) = switch (status) {
      PlayerStatus.idle => (MingCuteIcons.musicLine, 'Aucun morceau'),
      PlayerStatus.loading => (MingCuteIcons.sandglassLine, 'Chargement…'),
      PlayerStatus.playing => (MingCuteIcons.waveLine, 'En lecture'),
      PlayerStatus.paused => (MingCuteIcons.pauseCircleLine, 'En pause'),
      PlayerStatus.completed => (MingCuteIcons.checkCircleLine, 'Terminé'),
      PlayerStatus.failed => (MingCuteIcons.alertLine, 'Échec de lecture'),
    };
    final textTheme = Theme.of(context).textTheme;
    return Semantics(
      key: const Key('player-status'),
      liveRegion: true,
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AppIcon(icon, fontSize: 18, color: tokens.textSecondary),
          SizedBox(width: tokens.spaceXs),
          Text(
            label,
            style: textTheme.bodyMedium?.copyWith(color: tokens.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Barre de progression avec bouton Like (cœur) à droite.
class _SeekSliderWithLike extends StatefulWidget {
  const _SeekSliderWithLike({
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
    required this.isLiked,
    required this.onLikeToggle,
    required this.tokens,
  });

  final Duration position;
  final Duration? duration;
  final bool enabled;
  final ValueChanged<Duration> onSeek;
  final bool isLiked;
  final VoidCallback onLikeToggle;
  final LinerTokens tokens;

  @override
  State<_SeekSliderWithLike> createState() => _SeekSliderWithLikeState();
}

class _SeekSliderWithLikeState extends State<_SeekSliderWithLike> {
  Duration? _dragPosition;

  @override
  Widget build(BuildContext context) {
    final tokens = widget.tokens;
    final duration = widget.duration;
    final max = duration?.inMilliseconds.toDouble() ?? 0;
    final shown = _dragPosition ?? widget.position;
    final value = shown.inMilliseconds
        .toDouble()
        .clamp(0.0, max <= 0 ? 1 : max)
        .toDouble();
    final enabled =
        widget.enabled && duration != null && duration > Duration.zero;

    return Semantics(
      container: true,
      label: 'Progression de la lecture',
      child: SizedBox(
        height: 48,
        child: Stack(
          children: [
            Slider(
              key: const Key('player-seek-bar'),
              value: value,
              min: 0,
              max: max <= 0 ? 1 : max,
              activeColor: tokens.accentPrimary,
              inactiveColor: tokens.bgPanel,
              onChanged: enabled
                  ? (milliseconds) => setState(
                      () => _dragPosition = Duration(
                        milliseconds: milliseconds.round(),
                      ),
                    )
                  : null,
              onChangeEnd: enabled
                  ? (milliseconds) {
                      setState(() => _dragPosition = null);
                      widget.onSeek(
                        Duration(milliseconds: milliseconds.round()),
                      );
                    }
                  : null,
            ),
            // Bouton Like (cœur) à droite de la barre
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              child: _LikeButton(
                isLiked: widget.isLiked,
                onPressed: widget.onLikeToggle,
                enabled: widget.enabled,
                tokens: tokens,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bouton Like (cœur) : toggle, état visuel immédiat, cible ≥ 44 px.
class _LikeButton extends StatelessWidget {
  const _LikeButton({
    required this.isLiked,
    required this.onPressed,
    required this.enabled,
    required this.tokens,
  });

  final bool isLiked;
  final VoidCallback onPressed;
  final bool enabled;
  final LinerTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('player-like-button'),
      button: true,
      label: isLiked ? 'Retirer des favoris' : 'Ajouter aux favoris',
      child: LinerPressScale(
        tokens: tokens,
        enabled: enabled,
        child: IconButton(
          key: const Key('player-like-toggle'),
          onPressed: enabled ? onPressed : null,
          iconSize: 24,
          color: isLiked ? tokens.accentPrimary : tokens.textSecondary,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
          icon: AppIcon(
            isLiked ? MingCuteIcons.heartFill : MingCuteIcons.heartLine,
          ),
        ),
      ),
    );
  }
}

/// Positions `1:23 / 4:46` sous la barre ; durée inconnue affichée `--:--`
/// (jamais une durée fabriquée).
class _TimesRow extends StatelessWidget {
  const _TimesRow({
    required this.position,
    required this.duration,
    required this.tokens,
  });

  final Duration position;
  final Duration? duration;
  final LinerTokens tokens;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final style = textTheme.bodySmall?.copyWith(color: tokens.textSecondary);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          formatPlayerDuration(position),
          key: const Key('player-position'),
          style: style,
        ),
        Text(
          duration == null ? '--:--' : formatPlayerDuration(duration!),
          key: const Key('player-duration'),
          style: style,
        ),
      ],
    );
  }
}

/// Rangée de contrôles style Spotify :
/// [Repeat] [Prev] [Play/Pause] [Next] [Shuffle]
class _ControlRow extends StatelessWidget {
  const _ControlRow({
    required this.state,
    required this.enabled,
    required this.onPrevious,
    required this.onPlayPause,
    required this.onNext,
    required this.onRepeatToggle,
    required this.onShuffleToggle,
    required this.tokens,
  });

  final PlayerState state;
  final bool enabled;
  final VoidCallback onPrevious;
  final VoidCallback onPlayPause;
  final VoidCallback onNext;
  final VoidCallback onRepeatToggle;
  final VoidCallback onShuffleToggle;
  final LinerTokens tokens;

  @override
  Widget build(BuildContext context) {
    final isRepeating = state.repeatMode != RepeatMode.off;
    final isShuffling = state.shuffle;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Repeat (gauche)
        IconControlButton(
          key: const Key('player-repeat'),
          icon: ControlIcons.repeatAll,
          active: isRepeating,
          toggle: true,
          activeColor: tokens.accentPrimary,
          inactiveColor: tokens.textSecondary,
          onPressed: enabled ? onRepeatToggle : null,
          semanticsLabel: isRepeating
              ? 'Désactiver la répétition'
              : 'Activer la répétition',
          tokens: tokens,
        ),
        // Groupe central : Prev / Play-Pause / Next
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Previous
            IconControlButton(
              key: const Key('player-previous'),
              icon: ControlIcons.previous,
              active: true,
              activeColor: tokens.textPrimary,
              inactiveColor: tokens.textSecondary,
              onPressed: enabled ? onPrevious : null,
              semanticsLabel: 'Piste précédente',
              tokens: tokens,
              iconSize: 28,
            ),
            SizedBox(width: tokens.spaceMd),
            // Play / Pause
            _PlayPauseButton(
              playing: state.status == PlayerStatus.playing,
              enabled: enabled,
              onPressed: onPlayPause,
              tokens: tokens,
            ),
            SizedBox(width: tokens.spaceMd),
            // Next
            IconControlButton(
              key: const Key('player-next'),
              icon: ControlIcons.next,
              active: true,
              activeColor: tokens.textPrimary,
              inactiveColor: tokens.textSecondary,
              onPressed: enabled ? onNext : null,
              semanticsLabel: 'Piste suivante',
              tokens: tokens,
              iconSize: 28,
            ),
          ],
        ),
        // Shuffle (droite)
        IconControlButton(
          key: const Key('player-shuffle'),
          icon: ControlIcons.shuffle,
          active: isShuffling,
          toggle: true,
          activeColor: tokens.accentPrimary,
          inactiveColor: tokens.textSecondary,
          onPressed: enabled ? onShuffleToggle : null,
          semanticsLabel: isShuffling
              ? 'Désactiver le mode aléatoire'
              : 'Activer le mode aléatoire',
          tokens: tokens,
        ),
      ],
    );
  }
}

/// Bouton lecture/pause unique : rôle `button` + libellé explicite (« Lire »
/// / « Mettre en pause »), icône redondante (forme), cible 48 px.
///
/// La couleur d'icône est posée EXPLICITEMENT en `onPrimary` (charbon) —
/// jamais héritée. Le corps de la route /player est un `CupertinoPageScaffold`
/// (package verre, glass_scaffold.dart:709) sous un `CupertinoTheme` qui
/// implique `IconTheme(color: primaryColor)` (SDK cupertino/theme.dart:126),
/// ce `primaryColor` valant `colorScheme.primary` or (theme_data.dart:3000).
/// Cet IconTheme ambiant **écrase** le défaut M3 `onPrimary` du
/// `IconButton.filled` (icon_button.dart:1031-1043) et peignait l'icône or
/// sur la pastille or (invisible, contraste 1.0). La propriété du widget est
/// la plus haute priorité de la cascade Material — elle bat l'héritage.
/// Mesuré par le test de contraste (couleur peinte, pas déclarée).
class _PlayPauseButton extends StatelessWidget {
  const _PlayPauseButton({
    required this.playing,
    required this.enabled,
    required this.onPressed,
    required this.tokens,
  });

  final bool playing;
  final bool enabled;
  final VoidCallback onPressed;
  final LinerTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const Key('player-play-semantics'),
      button: true,
      label: playing ? 'Mettre en pause' : 'Lire',
      child: LinerPressScale(
        tokens: tokens,
        enabled: enabled,
        child: IconButton.filled(
          key: const Key('player-play-toggle'),
          onPressed: enabled ? onPressed : null,
          iconSize: 32,
          // onPrimary (charbon) sur pastille primary (accentPrimary) : contraste ~9:1.
          color: tokens.btnPrimaryText,
          style: IconButton.styleFrom(minimumSize: const Size(48, 48)).copyWith(
            // Désactivé = secondaire lisible (spec retours P4), idem partagé —
            // résolution complète pour ne jamais écraser le charbon déclaré.
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? tokens.textSecondary
                  : tokens.btnPrimaryText,
            ),
          ),
          icon: AppIcon(playing ? ControlIcons.pause : ControlIcons.play),
        ),
      ),
    );
  }
}

/// Durée `286 s` → `'4:46'` (affichage seul) — alias de test de
/// [formatClockDuration], la source unique du format `m:ss` partagé par la
/// Recherche, le lecteur complet et le mini-lecteur.
@visibleForTesting
String formatPlayerDuration(Duration duration) => formatClockDuration(duration);

/// Message d'erreur lisible pour un échec de lecture ou de résolution — la
/// table dédiée du lecteur (comme `searchErrorMessage` pour la Recherche) :
/// chaque code de [Failure] a son message, le repli ne cache jamais le code.
@visibleForTesting
String playerErrorMessage(Object error) => switch (error) {
  PlaybackFailure(:final reason) => switch (reason) {
    PlaybackFailureReason.decode => 'La piste ne peut pas être décodée par le lecteur. Réessayez ou choisissez un autre morceau.',
    PlaybackFailureReason.interruption =>
      'La lecture a été interrompue. Réessayez.',
    PlaybackFailureReason.unknown => 'La lecture a échoué. Réessayez.',
  },
  StreamFailure(:final reason) => switch (reason) {
    StreamFailureReason.expired =>
      'Le lien de lecture a expiré. Réessayez pour en obtenir un nouveau.',
    StreamFailureReason.missing => 'Aucun flux lisible pour ce morceau.',
    StreamFailureReason.unsupportedCodec =>
      'Format audio non pris en charge par le lecteur.',
    StreamFailureReason.network =>
      'Panne réseau pendant la résolution du flux. Réessayez.',
  },
  NoConnectionFailure() =>
    'Aucune connexion réseau. Vérifiez votre accès internet puis réessayez.',
  TimeoutFailure() => 'Le serveur ne répond pas. Réessayez dans un instant.',
  RateLimitedFailure() =>
    'Trop de requêtes. Patientez un instant avant de réessayer.',
  HttpFailure(:final status) =>
    'Erreur du serveur (HTTP $status). Réessayez plus tard.',
  InvalidJsonFailure() => 'Réponse illisible du serveur. Réessayez plus tard.',
  IncompleteDataFailure() =>
    'Réponse incomplète du serveur. Réessayez plus tard.',
  NotFoundFailure() => 'Ce morceau est introuvable.',
  SearchCancelledFailure() => 'Opération annulée.',
  _ => 'Une erreur est survenue. Réessayez.',
};
