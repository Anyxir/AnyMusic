/// Réglages — téléchargements (refonte 2026-10-20, tâche 8) + synchronisation
/// LAN (Phase F).
///
/// Trois sections honnêtes, sans bouton factice :
/// 1. **Téléchargements** : auto-téléchargement des favoris (désactivé par
///    défaut — jamais par surprise, décision 2026-10-20) et note de stockage
///    privé de l'application en toutes lettres ;
/// 2. **Synchronisation locale** : activation (port 28899), nom et
///    identifiant local, appairage par IP et désappairage, envoi manuel,
///    synchronisation en arrière-plan, état du serveur, dernier compte rendu
///    et erreurs par code stable ;
/// 3. **À propos** : logo et un horizon lisible de l'app — aucun télémètre,
///    aucune promesse fantôme.
///
/// Ce qui n'est **pas** promis : les fichiers audio ne traversent pas le
/// réseau (payloads ≤ 256 Ko). La bibliothèque ne propage que les
/// suppressions ; les ajouts de fichiers restent locaux. Le texte de l'écran
/// le dit explicitement plutôt que de laisser croire à un transfert.
library;

import 'dart:async';

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/features/downloads/download_preferences.dart';
import 'package:anymusic/features/downloads/presentation/download_messages.dart';
import 'package:anymusic/features/player/discord_presence.dart';
import 'package:anymusic/features/player/player_shortcuts.dart';
import 'package:anymusic/features/settings/presentation/lucid_appearance_panel.dart';
import 'package:anymusic/shared/widgets/app_logo.dart';
import 'package:anymusic/shared/widgets/glass_surface.dart';
import 'package:anymusic/shared/widgets/state_view.dart';
import 'package:anymusic/sync/config/sync_config.dart';
import 'package:anymusic/sync/lifecycle/sync_scheduler.dart';
import 'package:anymusic/sync/sync_feature.dart';
import 'package:anymusic/sync/sync_types.dart';
import 'package:anymusic/sync/transport/sync_server.dart';
import 'package:anymusic/shared/icons/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mingcute/flutter_mingcute.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Adresses locales affichées pour faciliter la saisie sur le pair.
final _localAddressesProvider = FutureProvider<List<String>>(
  (ref) => localIpv4Addresses(),
);

/// Écran Réglages — route `/settings`.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(syncConfigProvider);
    // Chrome T6 : le Scaffold/AppBar ont disparu (ils vivent sur la
    // coquille) — l'écran est un contenu nu (états + panneaux en verre).
    // Bureau : le panneau AnyMusic (aside 240 px + groupes) remplace la liste
    // unique ; le mobile garde la liste défilante.
    final desktop = ref.watch(amDesktopModeProvider);
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: config.when(
          loading: () =>
              const StateView.loading(label: 'Chargement des réglages…'),
          error: (error, _) => StateView.error(
            key: const Key('settings-config-error'),
            message:
                'Réglages indisponibles : impossible de lire les préférences.',
            onRetry: () => ref.invalidate(syncConfigProvider),
          ),
          data: (config) => desktop
              ? _AmSettingsBody(config: config)
              : _SettingsBody(config: config),
        ),
      ),
    );
  }
}

/// Largeur de l'aside de groupes (rapport §7.4 : 240 px).
const double amSettingsAsideWidth = 240;

/// Réglages AnyMusic (mode bureau) : un aside de 240 px liste les groupes,
/// le panneau de droite affiche le groupe choisi.
///
/// Les groupes sont **réels** : chacun correspond à un panneau existant de
/// l'écran — aucun onglet vide, aucun contrôle factice.
class _AmSettingsBody extends ConsumerStatefulWidget {
  const _AmSettingsBody({required this.config});

  final SyncConfig config;

  @override
  ConsumerState<_AmSettingsBody> createState() => _AmSettingsBodyState();
}

class _AmSettingsBodyState extends ConsumerState<_AmSettingsBody> {
  int _selected = 0;

  static final List<({String title, String description, Widget panel})>
  _groups = [
    (
      title: 'Téléchargements',
      description:
          'Vos fichiers hors-ligne restent dans l’app : lecture sans réseau.',
      panel: const _DownloadsPanel(),
    ),
    (
      title: 'Apparence',
      description: 'Fond animé, couleurs et panneaux, d’après le thème Lucid.',
      panel: const LucidAppearancePanel(),
    ),
    if (discordAvailable)
      (
        title: 'Discord',
        description: 'Montrez à vos amis ce que vous écoutez.',
        panel: const _DiscordPanel(),
      ),
    (
      title: 'Raccourcis clavier',
      description: 'Actifs partout dans l’app, sauf pendant une saisie.',
      panel: const _ShortcutsPanel(),
    ),
    (
      title: 'Activation',
      description:
          'La synchronisation locale separe vos favoris et vos playlists.',
      panel: const _EnablePanel(),
    ),
    (
      title: 'Cet appareil',
      description: 'Nom et identifiant local de cet appareil.',
      panel: const _DevicePanel(),
    ),
    (
      title: 'Appairage',
      description: 'Associez un autre appareil de votre réseau local.',
      panel: const _PairPanel(),
    ),
    (
      title: 'Synchronisation',
      description:
          'Envoyez maintenant ou en arrière-plan ; aucun serveur externe.',
      panel: const _SyncPanel(),
    ),
    (
      title: 'À propos',
      description: 'Aucun télémètre, aucune promesse fantôme.',
      panel: const _AboutPanel(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final group = _groups[_selected];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: amSettingsAsideWidth,
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Groupes de réglages',
            child: ListView.builder(
              key: const Key('am-settings-aside'),
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spaceSm,
                vertical: tokens.spaceSm,
              ),
              itemCount: _groups.length,
              itemBuilder: (context, index) {
                final entry = _groups[index];
                final selected = index == _selected;
                return Semantics(
                  button: true,
                  selected: selected,
                  label: entry.title,
                  child: InkWell(
                    key: Key('am-settings-group-${entry.title}'),
                    onTap: () => setState(() => _selected = index),
                    // Survoll E-16 : `hover:bg-border-alpha-14`.
                    hoverColor: tokens.borderWhiteAlpha14,
                    borderRadius: BorderRadius.circular(tokens.radiusSm),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: tokens.spaceSm,
                        vertical: tokens.spaceSm,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(tokens.radiusSm),
                        color: selected ? tokens.borderWhiteAlpha14 : null,
                      ),
                      child: Text(
                        entry.title,
                        style: TextStyle(
                          fontSize: tokens.textSizeMd,
                          fontWeight: tokens.weightMedium,
                          color: selected
                              ? tokens.textPrimary
                              : tokens.textSecondary,
                          fontFamily: tokens.fontDefault,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        SizedBox(width: tokens.spaceSm),
        Expanded(
          child: ListView(
            key: const Key('am-settings-panel'),
            padding: EdgeInsets.all(tokens.spaceMd),
            children: [
              Text(
                group.title,
                style: TextStyle(
                  fontSize: tokens.textSize2xl,
                  fontWeight: tokens.weightSemiBold,
                  color: tokens.textPrimary,
                  fontFamily: tokens.fontHeading,
                ),
              ),
              SizedBox(height: tokens.spaceXs),
              Text(
                group.description,
                style: TextStyle(
                  fontSize: tokens.textSizeSm,
                  color: tokens.textSecondary,
                  fontFamily: tokens.fontDefault,
                ),
              ),
              SizedBox(height: tokens.spaceMd),
              group.panel,
              SizedBox(height: tokens.spaceLg),
              const _Signature(),
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsBody extends ConsumerWidget {
  const _SettingsBody({required this.config});

  final SyncConfig config;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: EdgeInsets.all(tokens.spaceMd),
          children: [
            Text(
              'Téléchargements',
              style: textTheme.headlineSmall?.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            SizedBox(height: tokens.spaceXs),
            Text(
              'Vos fichiers hors-ligne restent dans l’app : lecture sans '
              'réseau, aucune fuite de stockage partagé.',
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            SizedBox(height: tokens.spaceMd),
            const _DownloadsPanel(),
            SizedBox(height: tokens.spaceLg),
            Text(
              'Synchronisation locale',
              style: textTheme.headlineSmall?.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            SizedBox(height: tokens.spaceXs),
            Text(
              'Vos favoris et playlists restent chez vous : aucun serveur '
              'externe, tout passe par votre réseau local.',
              style: textTheme.bodyMedium?.copyWith(
                color: tokens.textSecondary,
              ),
            ),
            SizedBox(height: tokens.spaceMd),
            const _EnablePanel(),
            SizedBox(height: tokens.spaceMd),
            const _DevicePanel(),
            SizedBox(height: tokens.spaceMd),
            const _PairPanel(),
            SizedBox(height: tokens.spaceMd),
            const _SyncPanel(),
            SizedBox(height: tokens.spaceLg),
            Text(
              'À propos',
              style: textTheme.headlineSmall?.copyWith(
                color: tokens.textPrimary,
              ),
            ),
            SizedBox(height: tokens.spaceMd),
            const _AboutPanel(),
            SizedBox(height: tokens.spaceLg),
            const _Signature(),
            SizedBox(height: tokens.spaceLg),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Téléchargements (refonte T8, étape E)
// ---------------------------------------------------------------------------

/// Interrupteur d'auto-téléchargement des favoris : la valeur affichée est
/// celle **persistée** (jamais un état local divergent), et le défaut est
/// désactivé — nul téléchargement par surprise. Désactiver ne supprime
/// jamais les fichiers déjà téléchargés (le disque reste intouché).
class _DownloadsPanel extends ConsumerWidget {
  const _DownloadsPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;
    final prefs = ref.watch(downloadPreferencesProvider);
    final value = prefs.value?.autoDownloadLikes ?? false;

    return _Panel(
      title: 'Auto-téléchargement',
      children: [
        _ToggleRow(
          switchKey: const Key('downloads-auto-switch'),
          value: value,
          onChanged: (next) => unawaited(
            ref
                .read(downloadPreferencesProvider.notifier)
                .setAutoDownloadLikes(next),
          ),
          title: 'Télécharger automatiquement les titres aimés',
          subtitle:
              'Désactiver ne supprime rien : les fichiers déjà '
              'téléchargés restent en place.',
        ),
        SizedBox(height: tokens.spaceSm),
        Text(
          downloadPrivateStorageNote,
          key: const Key('downloads-private-note'),
          style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
        ),
      ],
    );
  }
}

class _DiscordPanel extends ConsumerWidget {
  const _DiscordPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _Panel(
    title: 'Discord',
    children: [
      _ToggleRow(
        switchKey: const Key('discord-presence-switch'),
        value: ref.watch(discordPresenceProvider),
        onChanged: (value) => unawaited(
          ref.read(discordPresenceProvider.notifier).setEnabled(value),
        ),
        title: 'Afficher la musique en cours sur Discord',
        subtitle:
            'Titre, artiste et pochette apparaissent sur votre profil tant '
            'que la musique joue.',
      ),
    ],
  );
}

class _ShortcutsPanel extends StatelessWidget {
  const _ShortcutsPanel();

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final text = Theme.of(context).textTheme.bodyMedium;
    return _Panel(
      title: 'Lecteur',
      children: [
        for (final (keys, action) in playerShortcutHelp)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(child: Text(action, style: text)),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: tokens.borderWhiteAlpha14,
                    borderRadius: BorderRadius.circular(tokens.radiusSm),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Text(keys, style: text),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Activation
// ---------------------------------------------------------------------------

class _EnablePanel extends ConsumerWidget {
  const _EnablePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(syncConfigProvider).value;
    if (config == null) return const SizedBox.shrink();
    final notifier = ref.read(syncStatusProvider.notifier);
    return _Panel(
      title: 'Activation',
      children: [
        _ToggleRow(
          switchKey: const Key('sync-enabled-switch'),
          value: config.enabled,
          onChanged: (value) => unawaited(notifier.setEnabled(value)),
          title: 'Activer la synchronisation',
          subtitle:
              'Ouvre le port $kDefaultSyncPort sur le réseau local et autorise les échanges '
              'avec l’appareil associé.',
        ),
        const SizedBox(height: 4),
        const _ServerStatus(),
      ],
    );
  }
}

class _ServerStatus extends ConsumerWidget {
  const _ServerStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = context.amTokens;
    final config = ref.watch(syncConfigProvider).value;
    final server = ref.watch(syncServerProvider);
    final textTheme = Theme.of(context).textTheme;

    if (config == null || !config.enabled) {
      return Text(
        'Serveur arrêté (synchronisation désactivée).',
        key: const Key('sync-server-status'),
        style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
      );
    }

    final addresses = ref.watch(_localAddressesProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        server.when(
          loading: () => Text(
            'Démarrage du serveur…',
            key: const Key('sync-server-status'),
            style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
          ),
          error: (error, _) => Text(
            'Serveur indisponible : le port $kDefaultSyncPort est peut-être déjà utilisé.',
            key: const Key('sync-server-status'),
            style: textTheme.bodySmall?.copyWith(color: tokens.accentWarning),
          ),
          data: (server) => Text(
            server == null
                ? 'Serveur arrêté.'
                : 'Serveur actif sur le port $kDefaultSyncPort.',
            key: const Key('sync-server-status'),
            style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
          ),
        ),
        addresses.maybeWhen(
          data: (values) => values.isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Adresse à saisir sur l’autre appareil : '
                    '${values.join(' ou ')}',
                    key: const Key('sync-local-addresses'),
                    style: textTheme.bodySmall?.copyWith(
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
          orElse: () => const SizedBox.shrink(),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Appareil local
// ---------------------------------------------------------------------------

class _DevicePanel extends ConsumerWidget {
  const _DevicePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(syncConfigProvider).value;
    if (config == null) return const SizedBox.shrink();
    return _Panel(
      title: 'Cet appareil',
      children: [
        _DeviceNameForm(config: config),
        const SizedBox(height: 12),
        Text(
          'Identifiant',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.amTokens.textSecondary),
        ),
        const SizedBox(height: 4),
        SelectableText(
          config.deviceId,
          key: const Key('sync-device-id'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            fontFamily: 'monospace',
            color: context.amTokens.textPrimary,
          ),
        ),
      ],
    );
  }
}

class _DeviceNameForm extends ConsumerStatefulWidget {
  const _DeviceNameForm({required this.config});

  final SyncConfig config;

  @override
  ConsumerState<_DeviceNameForm> createState() => _DeviceNameFormState();
}

class _DeviceNameFormState extends ConsumerState<_DeviceNameForm> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.config.deviceName,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: TextField(
            key: const Key('sync-device-name-field'),
            controller: _controller,
            decoration: const InputDecoration(
              labelText: 'Nom de l’appareil',
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.done,
            onSubmitted: (value) => unawaited(
              ref.read(syncStatusProvider.notifier).setDeviceName(value),
            ),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          key: const Key('sync-device-name-save'),
          onPressed: () => unawaited(
            ref
                .read(syncStatusProvider.notifier)
                .setDeviceName(_controller.text),
          ),
          child: const Text('Enregistrer'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Appairage
// ---------------------------------------------------------------------------

class _PairPanel extends ConsumerWidget {
  const _PairPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(syncConfigProvider).value;
    if (config == null) return const SizedBox.shrink();
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;

    if (!config.hasPairedDevice) {
      return _Panel(
        title: 'Appareil associé',
        children: [
          Text(
            'Saisissez l’adresse IPv4 de l’autre appareil (visible dans ses '
            'Réglages) puis associez-le. Aucun compte, aucune découverte '
            'automatique : l’appairage est explicite.',
            style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: 12),
          _PairForm(),
        ],
      );
    }

    return _Panel(
      title: 'Appareil associé',
      children: [
        Text(
          'Adresse : ${config.pairedDeviceIp}',
          key: const Key('sync-paired-ip'),
          style: textTheme.bodyMedium?.copyWith(color: tokens.textPrimary),
        ),
        const SizedBox(height: 4),
        SelectableText(
          'Identifiant : ${config.pairedDeviceId}',
          style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('sync-unpair-button'),
          onPressed: () =>
              unawaited(ref.read(syncStatusProvider.notifier).unpair()),
          icon: const AppIcon(MingCuteIcons.scissorsLine),
          label: const Text('Dissocier'),
        ),
      ],
    );
  }
}

class _PairForm extends ConsumerStatefulWidget {
  const _PairForm();

  @override
  ConsumerState<_PairForm> createState() => _PairFormState();
}

class _PairFormState extends ConsumerState<_PairForm> {
  final TextEditingController _controller = TextEditingController();
  String? _errorCode;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    final error = await ref
        .read(syncStatusProvider.notifier)
        .pair(_controller.text);
    if (!mounted) return;
    setState(() => _errorCode = error);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final status = ref.watch(syncStatusProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('sync-ip-field'),
                controller: _controller,
                enabled: !status.busy,
                decoration: const InputDecoration(
                  labelText: 'Adresse IPv4 du pair',
                  hintText: '192.168.1.42',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_pair()),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              key: const Key('sync-pair-button'),
              onPressed: status.busy ? null : () => unawaited(_pair()),
              icon: const AppIcon(MingCuteIcons.linkLine),
              label: const Text('Associer'),
            ),
          ],
        ),
        if (_errorCode != null) ...[
          const SizedBox(height: 8),
          Text(
            syncErrorMessage(_errorCode!),
            key: const Key('sync-pair-error'),
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: tokens.accentWarning),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Synchronisation
// ---------------------------------------------------------------------------

class _SyncPanel extends ConsumerWidget {
  const _SyncPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(syncConfigProvider).value;
    final status = ref.watch(syncStatusProvider);
    if (config == null) return const SizedBox.shrink();
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;

    return _Panel(
      title: 'Synchronisation',
      children: [
        _ToggleRow(
          switchKey: const Key('sync-on-background-switch'),
          value: config.syncOnShutdown,
          onChanged: (value) => unawaited(
            ref.read(syncStatusProvider.notifier).setSyncOnShutdown(value),
          ),
          title: 'Synchroniser en arrière-plan',
          subtitle:
              'Tente un passage quand l’application perd le premier plan.',
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.icon(
              key: const Key('sync-now-button'),
              onPressed:
                  status.busy || !config.enabled || !config.hasPairedDevice
                  ? null
                  : () => unawaited(
                      ref.read(syncStatusProvider.notifier).syncNow(),
                    ),
              icon: status.busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : AppIcon(MingCuteIcons.refresh1Line),
              label: Text(
                status.busy ? 'Synchronisation…' : 'Synchroniser maintenant',
              ),
            ),
            if (config.lastSyncAt != null)
              Text(
                'Dernier passage : ${_formatTimestamp(config.lastSyncAt!)}',
                key: const Key('sync-last-run'),
                style: textTheme.bodySmall?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
          ],
        ),
        if (!config.enabled) ...[
          const SizedBox(height: 8),
          Text(
            'Activez la synchronisation dans le panneau « Activation ».',
            key: const Key('sync-disabled-hint'),
            style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
          ),
        ] else if (!config.hasPairedDevice) ...[
          const SizedBox(height: 8),
          Text(
            'Associez d’abord un appareil pour synchroniser.',
            style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
          ),
        ],
        if (status.errorCode != null) ...[
          const SizedBox(height: 12),
          Text(
            syncErrorMessage(status.errorCode!),
            key: const Key('sync-error'),
            style: textTheme.bodyMedium?.copyWith(color: tokens.accentWarning),
          ),
        ],
        if (status.last != null) ...[
          const SizedBox(height: 12),
          _SummaryView(summary: status.last!),
        ],
        const SizedBox(height: 12),
        Text(
          'Les fichiers audio ne sont jamais copiés entre appareils (échange '
          'limité à 256 Ko) et chaque appareil garde sa propre bibliothèque '
          'de téléchargements.',
          key: const Key('sync-library-note'),
          style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
        ),
      ],
    );
  }
}

class _SummaryView extends StatelessWidget {
  const _SummaryView({required this.summary});

  final SyncSummary summary;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;
    if (summary.skipped) {
      return Text(
        'Passage ignoré : une synchronisation vient déjà d’avoir lieu.',
        key: const Key('sync-summary'),
        style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
      );
    }

    final applied = summary.applied;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${summary.statesPushed} playlist(s) envoyée(s) au pair ; '
          '${applied.playlistsCreated} playlist(s), '
          '${applied.songsAdded} morceau(x) et '
          '${applied.tombstonesApplied} suppression(s) reçus.',
          key: const Key('sync-summary'),
          style: textTheme.bodyMedium?.copyWith(color: tokens.textPrimary),
        ),
        if (summary.errors.isNotEmpty) ...[
          const SizedBox(height: 4),
          for (final error in summary.errors.take(4))
            Text(
              '• ${error.entityType}/${error.entityId} : '
              '${syncErrorMessage(error.code)}',
              style: textTheme.bodySmall?.copyWith(color: tokens.accentWarning),
            ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// À propos (refonte T8, étape E)
// ---------------------------------------------------------------------------

/// Panneau « À propos » : logo et un horizon lisible de ce que l'application
/// promet réellement — jamais une icône factice, jamais un réglage
/// fantôme. Aucun titre dans la surface (le titre de section « À propos »
/// est affiché au-dessus par [_SettingsBody]) ; le logo et la phrase du
/// panel constituent l'identité visuelle légale de l'app.
class _AboutPanel extends StatelessWidget {
  const _AboutPanel();

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;
    return GlassSurface(
      blur: true,
      padding: EdgeInsets.all(tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppLogo(size: AppLogo.sizeTile),
          SizedBox(height: tokens.spaceSm),
          Text(
            'AnyMusic : bibliothèque et lecteur hors-ligne. Vos fichiers, vos '
            'playlists, votre stockage privé.',
            style: textTheme.bodyMedium?.copyWith(color: tokens.textPrimary),
          ),
        ],
      ),
    );
  }
}

/// Signature en bas des réglages.
class _Signature extends StatelessWidget {
  const _Signature();

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    return Text(
      'By Anyxir',
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: tokens.textSizeSm,
        color: tokens.textSecondary,
        fontFamily: tokens.fontDefault,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Matière et messages
// ---------------------------------------------------------------------------

/// Interrupteur avec titre et sous-titre.
///
/// Pas de `SwitchListTile` : son encre se peint sur le `Material` ancêtre,
/// alors que les panneaux sont des `DecoratedBox` (verre) — Flutter lève une
/// assertion de debug dans ce cas. Une ligne explicite garde la même
/// sémantique (le `Switch` porte son rôle et son état) sans cette dépendance.
class _ToggleRow extends StatelessWidget {
  const _ToggleRow({
    required this.switchKey,
    required this.value,
    required this.onChanged,
    required this.title,
    required this.subtitle,
  });

  final Key switchKey;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final textTheme = Theme.of(context).textTheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.bodyLarge?.copyWith(color: tokens.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: tokens.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Switch(key: switchKey, value: value, onChanged: onChanged),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    return GlassSurface(
      blur: true,
      padding: EdgeInsets.all(tokens.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: tokens.accentPrimary),
          ),
          SizedBox(height: tokens.spaceSm),
          ...children,
        ],
      ),
    );
  }
}

/// Traduit un code d'échec stable en message utilisateur.
String syncErrorMessage(String code) => switch (code) {
  'sync_not_paired' => 'Aucun appareil associé : saisissez son adresse IP.',
  'sync_disabled' => 'La synchronisation est désactivée : activez-la d’abord.',
  'sync_invalid_address' => 'Adresse invalide : entrez une IPv4, sans http://.',
  'sync_same_device' => 'Cette adresse est celle de cet appareil.',
  'sync_transport_connection_error' =>
    'Appareil injoignable : vérifiez qu’il est allumé, sur le même réseau, '
        'et que sa synchronisation est activée.',
  'sync_transport_timeout' => 'L’appareil n’a pas répondu à temps.',
  'sync_transport_device_not_trusted' =>
    'Appareil non autorisé : associez-le depuis cet écran.',
  'sync_port_busy' =>
    'Le port $kDefaultSyncPort est déjà utilisé par une autre application.',
  'sync_protocol_version' =>
    'L’autre appareil utilise une version plus ancienne du protocole : '
        'mettez à jour son application.',
  'sync_transport_protocol_version' =>
    'Le pair signale une version inattendue du protocole : mettez à jour les '
        'deux applications.',
  'sync_device_unreachable' => 'Appareil injoignable.',
  'sync_transport_http_404' =>
    'Le pair ne répond pas sur le port $kDefaultSyncPort (route absente).',
  'sync_transaction_failed' => 'Écriture locale impossible.',
  _ => 'Échec : ${code.replaceFirst('sync_', '')}',
};

String _formatTimestamp(int milliseconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(date.day)}/${two(date.month)}/${date.year} '
      '${two(date.hour)}:${two(date.minute)}';
}
