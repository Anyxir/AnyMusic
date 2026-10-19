/// Dialogue de nom de playlist (Phase D, tâche 5) : création **et**
/// renommage partagent la même boîte, la même validation affichée et la même
/// table de messages.
///
/// Le nom est soumis au dépôt **tel quel** : c'est lui qui normalise (bords
/// retirés) et qui refuse (vide, > 100 caractères). Le dialogue reste ouvert
/// tant que le dépôt refuse, et affiche le message lisible — jamais de troncature
/// silencieuse, jamais de nom inventé.
library;

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/app_tokens.dart';
import 'package:anymusic/features/playlists/presentation/playlist_messages.dart';
import 'package:flutter/material.dart';

/// Ouvre le dialogue et renvoie `true` si l'opération a réussi.
///
/// [onConfirm] reçoit le texte saisi et retourne le [Result] de l'opération
/// (dépôt réel ou faux, selon le montage). Sur un échec, le dialogue **reste
/// ouvert** et affiche le message ; sur un succès il se ferme.
Future<bool> showPlaylistNameDialog<T>(
  BuildContext context, {
  required String title,
  required String initialName,
  required Future<Result<T, Failure>> Function(String name) onConfirm,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => _NameDialog<T>(
      title: title,
      initialName: initialName,
      onConfirm: onConfirm,
    ),
  );
  return confirmed ?? false;
}

/// Boîte de saisie d'un nom : champ, annulation, confirmation, erreur lue.
class _NameDialog<T> extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initialName,
    required this.onConfirm,
  });

  final String title;
  final String initialName;
  final Future<Result<T, Failure>> Function(String name) onConfirm;

  @override
  State<_NameDialog<T>> createState() => _NameDialogState<T>();
}

class _NameDialogState<T> extends State<_NameDialog<T>> {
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

  /// Soumet le nom au dépôt : échec → message + dialogue ouvert ; succès →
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

    return AlertDialog(
      title: Text(widget.title, style: textTheme.titleLarge),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            key: const Key('playlist-name-field'),
            controller: _controller,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _confirm(),
            decoration: const InputDecoration(labelText: 'Nom de la playlist'),
          ),
          if (_error != null) ...[
            SizedBox(height: tokens.spaceSm),
            Text(
              _error!,
              key: const Key('playlist-name-error'),
              style: textTheme.bodyMedium?.copyWith(color: tokens.errorColor),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          key: const Key('playlist-name-cancel'),
          style: buttonStyle,
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Annuler'),
        ),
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
    );
  }
}
