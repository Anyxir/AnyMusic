/// Bouton « Depuis le téléphone » (ou « Depuis le PC ») d'une playlist.
library;

import 'dart:async';

import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/errors/result.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/toast/am_toast.dart';
import 'package:anymusic/data/downloads/local_audio_importer.dart';
import 'package:anymusic/data/lyrics/lyrics_repository.dart';
import 'package:anymusic/domain/models/song.dart';
import 'package:anymusic/features/devices/device_link.dart';
import 'package:anymusic/features/downloads/downloads_controller.dart';
import 'package:anymusic/features/playlists/playlists_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class AddLocalSongsButton extends ConsumerStatefulWidget {
  const AddLocalSongsButton({super.key, required this.playlistId});

  final String playlistId;

  @override
  ConsumerState<AddLocalSongsButton> createState() =>
      _AddLocalSongsButtonState();
}

class _AddLocalSongsButtonState extends ConsumerState<AddLocalSongsButton> {
  bool _busy = false;

  Future<void> _add(LocalAudioImporter importer) async {
    // Lus avant l'attente : quitter la page n'interrompt pas l'ajout.
    final playlists = ref.read(playlistsControllerProvider.notifier);
    final downloads = ref.read(downloadsControllerProvider.notifier);
    final lyrics = ref.read(lyricsRepositoryProvider);
    final bus = ref.read(amToastBusProvider);
    final link = ref.read(deviceLinkProvider);
    setState(() => _busy = true);
    try {
      final picked = await importer.pick();
      if (picked == null) return;
      var added = 0;
      for (final song in picked.songs) {
        final result = await playlists.addSong(widget.playlistId, song);
        if (result is Ok<Playlist, Failure>) added++;
        if (song.artists.isNotEmpty) unawaited(lyrics.saveForDownload(song));
      }
      if (picked.songs.isNotEmpty) {
        await downloads.load();
        // L'autre appareil vient chercher ces fichiers.
        link.syncFiles(notify: true).ignore();
      }
      final failed = picked.failed + picked.songs.length - added;
      bus.emit(
        AmToastEvent(
          id: 'local-songs',
          message: switch (added) {
            0 => 'Aucun titre ajouté.',
            1 => '1 titre ajouté.',
            _ => '$added titres ajoutés.',
          },
          description: failed == 0
              ? null
              : failed == 1
              ? '1 fichier n’a pas pu être ajouté.'
              : '$failed fichiers n’ont pas pu être ajoutés.',
          variant: failed == 0 ? AmToastVariant.success : AmToastVariant.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final importer = ref.watch(localAudioImporterProvider);
    if (importer == null) return const SizedBox.shrink();
    final tokens = context.amTokens;
    final onPc = defaultTargetPlatform == TargetPlatform.windows;
    return Semantics(
      key: const Key('playlist-add-local'),
      button: true,
      enabled: !_busy,
      label: onPc
          ? 'Ajouter des musiques du PC'
          : 'Ajouter des musiques du téléphone',
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          visualDensity: VisualDensity.standard,
          foregroundColor: tokens.textSecondary,
          side: BorderSide(color: tokens.borderPrimary),
        ),
        onPressed: _busy ? null : () => _add(importer),
        icon: const AppIcon(MingCuteIcons.folderLine),
        label: Text(
          _busy
              ? 'Ajout en cours…'
              : onPc
              ? 'Depuis le PC'
              : 'Depuis le téléphone',
        ),
      ),
    );
  }
}
