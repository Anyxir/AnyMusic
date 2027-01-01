/// Bouton « Écouter sur un autre appareil » et la liste qu'il ouvre.
library;

import 'dart:async';

import 'package:anymusic/core/dialog/am_dialog.dart';
import 'package:anymusic/core/errors/failures.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/toast/am_toast.dart';
import 'package:anymusic/domain/models/player_state.dart';
import 'package:anymusic/features/devices/device_link.dart';
import 'package:anymusic/features/player/player_controller.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Message lisible d'un échec de passage de lecture.
String deviceErrorMessage(String code) => switch (code.replaceFirst(
  RegExp('^sync_(transport_)?'),
  '',
)) {
  'disabled' => 'Liaison Wi-Fi désactivée. Touche ici pour l’activer.',
  'not_paired' => 'Aucun appareil associé.',
  'device_not_trusted' =>
    'L’autre appareil ne te reconnaît pas. Associe-les à nouveau dans '
        'Réglages, Synchronisation.',
  'peer_outdated' => 'Mets à jour AnyMusic sur l’autre appareil.',
  'nothing_playing' => 'Rien à écouter pour le moment.',
  'player_loading' => 'Le morceau se charge encore, réessaie.',
  'peer_cannot_play' => 'L’autre appareil n’arrive pas à lire ce morceau.',
  'cannot_play' => 'Ce morceau ne peut pas être lu ici.',
  _ => 'Introuvable. Ouvre AnyMusic sur l’autre appareil, sur le même Wi-Fi.',
};

class DeviceButton extends StatelessWidget {
  const DeviceButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    key: const Key('device-button'),
    tooltip: 'Écouter sur un autre appareil',
    onPressed: () => unawaited(
      showAmDialog<void>(
        context: context,
        title: 'Écouter sur',
        content: const DeviceList(),
        actions: [
          GlassDialogAction(
            label: 'Fermer',
            onPressed: () => unawaited(
              Navigator.of(context, rootNavigator: true).maybePop(),
            ),
          ),
        ],
      ),
    ),
    icon: const AppIcon(
      MingCuteIcons.deviceLine,
      fontSize: 20,
      color: AppPalette.textSecondary,
    ),
  );
}

/// Cet appareil et l'appareil associé, chacun avec ce qu'il joue.
class DeviceList extends ConsumerStatefulWidget {
  const DeviceList({super.key});

  @override
  ConsumerState<DeviceList> createState() => _DeviceListState();
}

class _DeviceListState extends ConsumerState<DeviceList> {
  bool _busy = false;

  /// [close] : ferme la liste une fois l'action réussie.
  Future<void> _move(
    Future<String?> Function() action,
    String done, {
    bool close = true,
  }) async {
    final bus = ref.read(amToastBusProvider);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final code = await action();
    bus.emit(
      AmToastEvent(
        id: 'device',
        message: code == null ? done : deviceErrorMessage(code),
        variant: code == null ? AmToastVariant.success : AmToastVariant.error,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (code == null && close) unawaited(navigator.maybePop());
  }

  @override
  Widget build(BuildContext context) {
    final link = ref.read(deviceLinkProvider);
    final (song, playing) = ref.watch(
      playerControllerProvider.select(
        (s) => (s.song, s.status == PlayerStatus.playing),
      ),
    );
    final peer = ref.watch(peerDeviceProvider);
    // Une réponse passée ne vaut plus rien si l'appareil ne répond plus.
    final device = peer.hasError ? null : peer.value;
    final peerSong = device != null && device.playing ? device.song : null;
    final phone = defaultTargetPlatform == TargetPlatform.android;
    final error = peer.error;
    final errorCode = error is Failure ? error.code : '';
    final sync = ref.read(syncStatusProvider.notifier);
    final pairIp = device?.pairIp;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _DeviceRow(
          key: const Key('device-here'),
          icon: phone ? MingCuteIcons.cellphoneLine : MingCuteIcons.computerLine,
          name: phone ? 'Ce téléphone' : 'Ce PC',
          detail: peerSong != null
              ? 'Reprendre ici « ${peerSong.title} »'
              : song == null
              ? 'Rien en cours'
              : '${playing ? 'En lecture' : 'En pause'} : ${song.title}',
          active: playing,
          onTap: _busy || peerSong == null
              ? null
              : () => _move(link.takeFromPeer, 'Lecture reprise ici.'),
        ),
        const SizedBox(height: AppSpacing.sm),
        _DeviceRow(
          key: const Key('device-peer'),
          icon: device?.isPhone ?? !phone
              ? MingCuteIcons.cellphoneLine
              : MingCuteIcons.computerLine,
          name: device?.name ?? (phone ? 'PC' : 'Téléphone'),
          detail: _busy
              ? 'Un instant…'
              : pairIp != null
              ? 'Trouvé sur le Wi-Fi. Touche ici pour l’associer.'
              : device != null
              ? song != null && (playing || peerSong == null)
                    ? 'Écouter là-bas « ${song.title} »'
                    : peerSong != null
                    ? 'En lecture : ${peerSong.title}'
                    : 'Disponible'
              : error != null
              ? deviceErrorMessage(errorCode)
              : 'Recherche…',
          active: peerSong != null,
          onTap: _busy
              ? null
              : errorCode == 'sync_disabled'
              ? () => unawaited(sync.setEnabled(true))
              : pairIp != null
              ? () => _move(
                  () => sync.pair(pairIp),
                  '${device!.name} associé.',
                  close: false,
                )
              : device == null || song == null
              ? null
              : () => _move(
                  link.sendToPeer,
                  'Lecture en cours sur ${device.name}.',
                ),
        ),
      ],
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({
    super.key,
    required this.icon,
    required this.name,
    required this.detail,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String name;
  final String detail;

  /// De la musique joue sur cet appareil.
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: active ? accent : AppPalette.textSecondary.withAlpha(60),
          ),
        ),
        leading: AppIcon(
          icon,
          fontSize: 24,
          color: active ? accent : AppPalette.textPrimary,
        ),
        title: Text(
          name,
          style: const TextStyle(
            color: AppPalette.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          detail,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppPalette.textSecondary),
        ),
      ),
    );
  }
}
