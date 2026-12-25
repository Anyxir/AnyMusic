/// Feuille de nom de playlist (tâche 7, refonte Liquid Glass 2026-10-20) :
/// création **et** renommage partagent la même feuille, la même validation
/// affichée et la même table de messages.
///
/// Overlay en verre imposé par la spec (§4) : la feuille est une
/// [GlassModalSheet.show] — **mais le champ et les boutons à l'intérieur
/// restent des contrôles standard et opaques** (pas de `GlassTextField`
/// dans une surface de verre, jamais de verre dans verre). Un `Material(
/// transparency)` environne le contenu : encrage du `TextField`/`TextButton`
/// là où une route de dialogue du package n'offre pas de `Material`.
///
/// Le nom est soumis au dépôt **tel quel** : c'est lui qui normalise (bords
/// retirés) et qui refuse (vide, > 100 caractères). La feuille reste ouverte
/// tant que le dépôt refuse, et affiche le message lisible — jamais de
/// troncature silencieuse, jamais de nom inventé.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';
import 'package:anymusic/shared/widgets/lucid_scope.dart';
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Ouvre la feuille en verre et renvoie `true` si l'opération a réussi.
///
/// [onConfirm] reçoit le texte saisi et retourne le [Result] de l'opération
/// (dépôt réel ou faux, selon le montage). Sur un échec, la feuille **reste
/// ouverte** et affiche le message ; sur un succès elle se ferme.
Future<bool> showPlaylistNameSheet<T>(
  BuildContext context, {
  required String title,
  required String initialName,
  required Future<Result<T, Failure>> Function(String name) onConfirm,
}) async {
  final confirmed = await GlassModalSheet.show<bool>(
    context: context,
    // Mobile : par-dessus toute l'app, sinon la feuille est coupée par la
    // zone de contenu quand le clavier s'ouvre. Hauteur calée sur le contenu.
    useRootNavigator: !LucidShellScope.isActive(context),
    detents: const {GlassSheetDetent.fitted},
    builder: (_) => _NameSheet<T>(
      title: title,
      initialName: initialName,
      onConfirm: onConfirm,
    ),
  );
  return confirmed ?? false;
}

/// Feuille de saisie d'un nom : champ opaque standard, annulation,
/// confirmation, erreur lue.
class _NameSheet<T> extends StatefulWidget {
  const _NameSheet({
    required this.title,
    required this.initialName,
    required this.onConfirm,
  });

  final String title;
  final String initialName;
  final Future<Result<T, Failure>> Function(String name) onConfirm;

  @override
  State<_NameSheet<T>> createState() => _NameSheetState<T>();
}

class _NameSheetState<T> extends State<_NameSheet<T>> {
  late final TextEditingController _controller;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Soumet le nom au dépôt : échec → message + feuille ouverte ; succès →
  /// fermeture. Jamais d'exception au-delà du dépôt, donc jamais de crash ici.
  Future<void> _confirm() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await widget.onConfirm(_controller.text);
    if (!mounted) return;
    switch (result) {
      case Ok():
        Navigator.of(context).pop(true);
      case Err(:final failure):
        setState(() {
          _busy = false;
          _error = playlistErrorMessage(failure);
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AnymusicTokens.of(context);
    final textTheme = Theme.of(context).textTheme;

    // Plancher de cible 44 px : même discipline que le bouton de
    // téléchargement (accessibilité, pas un jeton de design). La densité
    // standard accompagne le `minimumSize` : sous Windows, la densité
    // compacte (−8 px) le rabaisserait à 36 px mesurés (rouge du round T6).
    final buttonStyle = TextButton.styleFrom(
      minimumSize: const Size(44, 44),
      visualDensity: VisualDensity.standard,
      foregroundColor: tokens.goldAccent,
    );

    // Le champ et les actions restent des contrôles standard, posés SUR la
    // matière de verre du package — jamais un `GlassTextField` (spec §4).
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Padding(
          // Le contenu reste au-dessus du clavier.
          padding:
              EdgeInsets.all(tokens.spaceMd) + MediaQuery.viewInsetsOf(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.title,
                style: textTheme.titleLarge?.copyWith(
                  color: tokens.textPrimary,
                ),
              ),
              SizedBox(height: tokens.spaceMd),
              TextField(
                key: const Key('playlist-name-field'),
                controller: _controller,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _confirm(),
                decoration: const InputDecoration(
                  labelText: 'Nom de la playlist',
                ),
              ),
              if (_error != null) ...[
                SizedBox(height: tokens.spaceSm),
                Text(
                  _error!,
                  key: const Key('playlist-name-error'),
                  style: textTheme.bodyMedium?.copyWith(
                    color: tokens.errorColor,
                  ),
                ),
              ],
              SizedBox(height: tokens.spaceSm),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const Key('playlist-name-cancel'),
                    style: buttonStyle,
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('Annuler'),
                  ),
                  SizedBox(width: tokens.spaceSm),
                  Semantics(
                    key: const Key('playlist-name-confirm-semantics'),
                    button: true,
                    label: 'Valider ${widget.title.toLowerCase()}',
                    child: TextButton(
                      key: const Key('playlist-name-confirm'),
                      style: buttonStyle,
                      onPressed: _busy ? null : _confirm,
                      child: const Text('Valider'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
