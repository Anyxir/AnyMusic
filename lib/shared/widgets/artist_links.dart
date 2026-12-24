/// Liens artistes d'un morceau (spec refonte §5, tâche 5).
///
/// Chaque artiste **avec identifiant source** est une cible `button` de
/// 44 px minimum (« Voir les morceaux de X ») qui pousse `/artist/:id` via
/// `context.pushNamed('artist', pathParameters: {'id': id})`. Un artiste
/// sans identifiant est un simple [Text] : jamais cliquable, jamais un
/// identifiant inventé (un nom sans id ne donne pas de lien, spec §5).
///
/// Un [Wrap] d'un élément par artiste : plusieurs artistes s'étalent sans
/// jamais être ellipsisés — un ellipsis masquerait la cible cliquable au
/// lieu d'annoncer le nom. `.artistIdAt(i)` porte le repli (hors bornes,
/// emplacement vide `''` → `null`).
///
/// L'appelant fournit le [Material] environnant (MaterialApp production /
/// `Material(type: transparency)` en harnais) : l'InkWell y trace l'encre.
library;

import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Hiérarchie de rendu des liens : `secondary` dans les listes (corps),
/// `title` dans le lecteur (hiérarchie de titre). Texte secondaire /
/// principal : l'accent est réservé aux actions, jamais au texte courant
/// (AnyMusic E-02).
enum ArtistLinkStyle { title, secondary }

/// Ouvre la fiche de l'artiste [id].
///
/// En bureau, la fiche vit dans la coquille : une page posée par-dessus
/// (lecteur plein écran, paroles) se referme d'abord. Empiler une seconde
/// coquille dupliquerait ses clés de navigation.
void openArtistPage(BuildContext context, String id) {
  final router = GoRouter.of(context);
  List<RouteMatchBase> matches() =>
      router.routerDelegate.currentConfiguration.matches;
  final hasShell = matches().any(
    (m) => m is ShellRouteMatch && m.route is ShellRoute,
  );
  if (hasShell) {
    while (matches().last is! ShellRouteMatch && router.canPop()) {
      router.pop();
    }
  }
  // Fiche déjà affichée : ne pas l'empiler sur elle-même.
  final open = router.routerDelegate.currentConfiguration.lastOrNull;
  if (open?.matchedLocation == '/artist/${Uri.encodeComponent(id)}') return;
  router.pushNamed('artist', pathParameters: {'id': id});
}

/// Le lien à cible de chaque artiste crédité sur [song].
class ArtistLinks extends StatelessWidget {
  const ArtistLinks({
    super.key,
    required this.song,
    this.style = ArtistLinkStyle.secondary,
  });

  /// Le morceau dont les artistes sont rendus.
  final Song song;

  /// Style de rendu (hiérarchie titre / corps, jeton du design system).
  final ArtistLinkStyle style;

  @override
  Widget build(BuildContext context) {
    if (song.artists.isEmpty) return const SizedBox.shrink();

    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;
    final linkStyle = switch (style) {
      ArtistLinkStyle.title => textTheme.titleMedium?.copyWith(
        color: tokens.textPrimary,
      ),
      ArtistLinkStyle.secondary => textTheme.bodyMedium?.copyWith(
        color: tokens.textSecondary,
      ),
    };

    final children = <Widget>[];
    for (var i = 0; i < song.artists.length; i++) {
      final name = song.artists[i];
      final id = song.artistIdAt(i);

      children.add(
        (id == null)
            // Pas de nom sans identifiant : jamais un lien inventé.
            ? Text(name, style: linkStyle)
            : _ArtistLinkTarget(
                key: Key('artist-link-$name'),
                name: name,
                artistId: id,
                style: linkStyle,
              ),
      );
    }

    return Wrap(
      spacing: tokens.spaceXs,
      runSpacing: tokens.spaceXs,
      runAlignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: children,
    );
  }
}

/// Cible d'un lien artiste : plancher de cible 44 px (jeton
/// [AnymusicTokens.size44], spec §10), rôle `button` explicite, encre tracée.
class _ArtistLinkTarget extends StatelessWidget {
  const _ArtistLinkTarget({
    super.key,
    required this.name,
    required this.artistId,
    required this.style,
  });

  final String name;
  final String artistId;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    return Semantics(
      button: true,
      label: 'Voir les morceaux de $name',
      child: Material(
        // Surface d'encre autonome : le composant se pose aussi hors tuile
        // (lecteur, bibliothèque). `transparency` : à peine une couleur,
        // jamais un verre imbriqué.
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.size44),
          child: InkWell(
            onTap: () => openArtistPage(context, artistId),
            // Survoll E-16 : `hover:bg-border-alpha-14` (jeton AnyMusic).
            hoverColor: context.amTokens.borderWhiteAlpha14,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: tokens.spaceXs),
                child: Text(name, style: style),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Artistes sur une seule ligne, chacun cliquable s'il a une fiche. La
/// version commune ([ArtistLinks]) garde des cibles de 44 px pour le doigt :
/// trop hautes pour ces rangées, réservées à la souris.
class ArtistLine extends StatefulWidget {
  const ArtistLine({required this.song, super.key});

  final Song song;

  @override
  State<ArtistLine> createState() => _ArtistLineState();
}

class _ArtistLineState extends State<ArtistLine> {
  final List<TapGestureRecognizer> _taps = [];
  int? _hovered;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  @override
  void didUpdateWidget(ArtistLine old) {
    super.didUpdateWidget(old);
    if (old.song != widget.song) _bind();
  }

  void _bind() {
    _release();
    for (var i = 0; i < widget.song.artists.length; i++) {
      _taps.add(TapGestureRecognizer()..onTap = () => _open(i));
    }
  }

  void _open(int i) {
    final id = widget.song.artistIdAt(i);
    if (id != null) openArtistPage(context, id);
  }

  void _release() {
    for (final tap in _taps) {
      tap.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final artists = widget.song.artists;
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < artists.length; i++) ...[
            if (i > 0) const TextSpan(text: ', '),
            if (widget.song.artistIdAt(i) == null)
              TextSpan(text: artists[i])
            else
              TextSpan(
                text: artists[i],
                recognizer: _taps[i],
                mouseCursor: SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hovered = i),
                onExit: (_) => setState(() => _hovered = null),
                style: _hovered == i
                    ? const TextStyle(
                        color: AppPalette.textPrimary,
                        decoration: TextDecoration.underline,
                      )
                    : null,
              ),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppText.secondary,
    );
  }
}
