/// Réglages — route `/settings`.
///
/// Ordinateur : navigation groupée avec recherche à gauche, page choisie à
/// droite. Téléphone : une seule liste. Les pages de l'app sont dans
/// `app_panels.dart` ; celles de la synchronisation locale, ici.
library;

import 'dart:async';

import 'package:anymusic/app/shell/desktop/am_desktop_mode.dart';
import 'package:anymusic/core/theme/am_tokens.dart';
import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:anymusic/core/utils/search_text.dart';
import 'package:anymusic/features/devices/device_link.dart';
import 'package:anymusic/features/player/discord_presence.dart';
import 'package:anymusic/features/settings/presentation/app_panels.dart';
import 'package:anymusic/features/settings/presentation/lucid_appearance_panel.dart';
import 'package:anymusic/features/settings/presentation/setting_widgets.dart';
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
          data: (_) =>
              desktop ? const _AmSettingsBody() : const _SettingsBody(),
        ),
      ),
    );
  }
}

/// Largeur de la navigation.
const double amSettingsAsideWidth = 240;

typedef _Page = ({
  String title,
  String description,
  IconData icon,

  /// Mots cherchés en plus du titre.
  String keywords,
  List<Widget> panels,
});

final List<(String, List<_Page>)> _sections = [
  (
    'Lecteur',
    [
      (
        title: 'Lecture',
        description: 'Minuteur de veille et affichage du morceau.',
        icon: MingCuteIcons.playCircleLine,
        keywords: 'minuteur veille sommeil vidéo recherches historique',
        panels: const [PlaybackPanel()],
      ),
      (
        title: 'Son',
        description: 'Vitesse, tonalité, réverbération et égaliseur.',
        icon: MingCuteIcons.settings6Line,
        keywords:
            'pitch voix aigu grave basses écho reverb effet équaliseur '
            'préréglage ralenti accéléré vinyle',
        panels: const [SoundPanel()],
      ),
      (
        title: 'Mini-lecteur',
        description: 'Une pastille toujours visible, avec les paroles.',
        icon: MingCuteIcons.miniplayerLine,
        keywords: 'flottant réduire fenêtre pastille paroles position',
        panels: const [MiniPlayerPanel()],
      ),
      (
        title: 'Raccourcis clavier',
        description: 'Actifs partout dans l’app, sauf pendant une saisie.',
        icon: MingCuteIcons.keyboardLine,
        keywords: 'touches pause volume muet plein écran',
        panels: const [ShortcutsPanel()],
      ),
    ],
  ),
  (
    'Interface',
    [
      (
        title: 'Apparence',
        description: 'Fond, couleurs et panneaux.',
        icon: MingCuteIcons.paletteLine,
        keywords:
            'thème animé flou luminosité saturation contraste opacité arrondi '
            'contour écart bannière lueur',
        panels: const [LucidAppearancePanel()],
      ),
    ],
  ),
  (
    'Connexions',
    [
      (
        title: 'Synchronisation',
        description:
            'Playlists et musiques ajoutées, entre vos appareils, sans '
            'serveur externe.',
        icon: MingCuteIcons.wifiLine,
        keywords:
            'wifi appareil appairage associer téléphone adresse ip activation '
            'nom identifiant',
        panels: const [
          _EnablePanel(),
          _DevicePanel(),
          _PairPanel(),
          _SyncPanel(),
        ],
      ),
      if (discordAvailable)
        (
          title: 'Discord',
          description: 'Montrez à vos amis ce que vous écoutez.',
          icon: MingCuteIcons.discordLine,
          keywords: 'statut profil présence',
          panels: const [DiscordPanel()],
        ),
    ],
  ),
  (
    'Application',
    [
      (
        title: 'Téléchargements',
        description: 'Musique hors ligne et place occupée.',
        icon: MingCuteIcons.storageLine,
        keywords: 'stockage espace disque hors ligne cache auto favoris aimés',
        panels: const [DownloadsPanel()],
      ),
      (
        title: 'À propos',
        description: 'Version installée.',
        icon: MingCuteIcons.informationLine,
        keywords: 'version anyxir logo',
        panels: const [AboutPanel()],
      ),
    ],
  ),
];

class _AmSettingsBody extends StatefulWidget {
  const _AmSettingsBody();

  @override
  State<_AmSettingsBody> createState() => _AmSettingsBodyState();
}

class _AmSettingsBodyState extends State<_AmSettingsBody> {
  static const double _headerHeight = 34;
  static const double _itemHeight = 40;

  String _query = '';
  String _selected = _sections.first.$2.first.title;

  List<(String, List<_Page>)> get _visible => [
    for (final (name, pages) in _sections)
      if ([
            for (final p in pages)
              if (matchesSearch(_query, [p.title, p.keywords])) p,
          ]
          case final found when found.isNotEmpty)
        (name, found),
  ];

  void _search(String query) => setState(() {
    _query = query;
    final found = [for (final (_, pages) in _visible) ...pages];
    if (found.isNotEmpty && !found.any((p) => p.title == _selected)) {
      _selected = found.first.title;
    }
  });

  @override
  Widget build(BuildContext context) {
    final page = [for (final (_, pages) in _sections) ...pages]
        .firstWhere((p) => p.title == _selected);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          key: const Key('am-settings-aside'),
          width: amSettingsAsideWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: TextField(
                  key: const Key('am-settings-search'),
                  onChanged: _search,
                  style: AppText.label,
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Rechercher un réglage',
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                    prefixIcon: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Center(
                        widthFactor: 1,
                        heightFactor: 1,
                        child: AppIcon(
                          MingCuteIcons.searchLine,
                          fontSize: 16,
                          color: AppPalette.textMuted,
                        ),
                      ),
                    ),
                    prefixIconConstraints: BoxConstraints(minHeight: 36),
                  ),
                ),
              ),
              Expanded(child: _navigation(context)),
            ],
          ),
        ),
        const VerticalDivider(width: 1, color: AppPalette.divider),
        Expanded(
          child: AnimatedSwitcher(
            duration: AppMotion.of(context, const Duration(milliseconds: 180)),
            reverseDuration: Duration.zero,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, child) => Transform.translate(
                  offset: Offset(0, 6 * (1 - animation.value)),
                  child: child,
                ),
                child: child,
              ),
            ),
            child: _PageView(key: ValueKey(page.title), page: page),
          ),
        ),
      ],
    );
  }

  Widget _navigation(BuildContext context) {
    final visible = _visible;
    if (visible.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Text('Aucun réglage trouvé.', style: AppText.secondary),
      );
    }
    // Hauteurs fixes : la surbrillance glisse jusqu'à la page choisie.
    final children = <Widget>[];
    double? mark;
    var top = 0.0;
    for (final (name, pages) in visible) {
      children.add(
        Container(
          height: _headerHeight,
          alignment: Alignment.bottomLeft,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Text(
            name,
            style: AppText.label.copyWith(
              fontSize: 12,
              color: AppPalette.textMuted,
            ),
          ),
        ),
      );
      top += _headerHeight;
      for (final page in pages) {
        if (page.title == _selected) mark = top;
        children.add(
          SizedBox(
            height: _itemHeight,
            child: _NavItem(
              page: page,
              selected: page.title == _selected,
              onTap: () => setState(() => _selected = page.title),
            ),
          ),
        );
        top += _itemHeight;
      }
    }
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Pages de réglages',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Stack(
          children: [
            if (mark case final top?)
              AnimatedPositioned(
                duration: AppMotion.of(context, AppMotion.normal),
                curve: AppMotion.emphasized,
                top: top + 2,
                left: 0,
                right: 0,
                height: _itemHeight - 4,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppPalette.goldSubtle,
                    borderRadius: AppRadius.brSm,
                  ),
                ),
              ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.page,
    required this.selected,
    required this.onTap,
  });

  final _Page page;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? AppPalette.textPrimary : AppPalette.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: InkWell(
          key: Key('am-settings-group-${page.title}'),
          onTap: onTap,
          hoverColor: AppPalette.divider,
          borderRadius: AppRadius.brSm,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: AppIcon(
                    page.icon,
                    fontSize: 17,
                    color: selected ? AppPalette.goldBright : color,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    page.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.label.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PageView extends StatelessWidget {
  const _PageView({required this.page, super.key});

  final _Page page;

  @override
  Widget build(BuildContext context) => ListView(
    key: const Key('am-settings-panel'),
    padding: const EdgeInsets.fromLTRB(32, 20, 32, 24),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Heading(title: page.title, description: page.description),
              ...page.panels,
              const _Signature(),
            ],
          ),
        ),
      ),
    ],
  );
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, required this.description});

  final String title;
  final String description;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(title, style: AppText.h2)),
        const SizedBox(height: AppSpacing.xs),
        Text(description, style: AppText.secondary),
      ],
    ),
  );
}

class _SettingsBody extends StatelessWidget {
  const _SettingsBody();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          children: const [
            _Heading(
              title: 'Téléchargements',
              description: 'Musique hors ligne et place occupée.',
            ),
            DownloadsPanel(),
            _Heading(
              title: 'Synchronisation locale',
              description:
                  'Vos favoris et playlists restent chez vous : aucun serveur '
                  'externe, tout passe par votre réseau local.',
            ),
            _EnablePanel(),
            _DevicePanel(),
            _PairPanel(),
            _SyncPanel(),
            _Heading(
              title: 'Lecture',
              description: 'Minuteur de veille et affichage du morceau.',
            ),
            PlaybackPanel(),
            _Heading(
              title: 'Son',
              description: 'Vitesse, tonalité, réverbération et égaliseur.',
            ),
            SoundShortcut(),
            _Heading(title: 'À propos', description: 'Version installée.'),
            AboutPanel(),
            _Signature(),
            SizedBox(height: AppSpacing.xl),
          ],
        ),
      ),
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
    return SettingsCard(
      title: 'Activation',
      children: [
        SettingToggle(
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
                    'Adresse de cet appareil : '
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
    return SettingsCard(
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
      return SettingsCard(
        title: 'Appareil associé',
        children: [
          Text(
            'Ouvrez AnyMusic sur l’autre appareil, synchronisation activée et '
            'sur le même Wi-Fi : il apparaît ici. Aucun compte ; rien n’est '
            'associé sans votre accord.',
            style: textTheme.bodySmall?.copyWith(color: tokens.textSecondary),
          ),
          const SizedBox(height: 12),
          _PairForm(),
        ],
      );
    }

    return SettingsCard(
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

  Future<void> _pair(String ip) async {
    final error = await ref.read(syncStatusProvider.notifier).pair(ip);
    if (!mounted) return;
    setState(() => _errorCode = error);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.amTokens;
    final status = ref.watch(syncStatusProvider);
    final enabled = ref.watch(syncConfigProvider).value?.enabled ?? false;
    final peer = ref.watch(peerDeviceProvider);
    final found = peer.hasError ? null : peer.value;
    final ip = found?.pairIp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (found != null && ip != null)
          ListTile(
            key: const Key('sync-found-device'),
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(
              found.isPhone
                  ? MingCuteIcons.cellphoneLine
                  : MingCuteIcons.computerLine,
              fontSize: 24,
            ),
            title: Text(found.name),
            subtitle: Text('Trouvé sur le Wi-Fi ($ip)'),
            trailing: FilledButton(
              key: const Key('sync-found-pair'),
              onPressed: status.busy ? null : () => unawaited(_pair(ip)),
              child: const Text('Associer'),
            ),
          )
        else
          Text(
            enabled
                ? 'Recherche sur le Wi-Fi…'
                : 'Activez la synchronisation pour lancer la recherche.',
            key: const Key('sync-search-status'),
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: tokens.textPrimary),
          ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('sync-ip-field'),
                controller: _controller,
                enabled: !status.busy,
                decoration: const InputDecoration(
                  labelText: 'Il n’apparaît pas ? Son adresse',
                  hintText: '192.168.1.42',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                onSubmitted: (ip) => unawaited(_pair(ip)),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              key: const Key('sync-pair-button'),
              onPressed: status.busy
                  ? null
                  : () => unawaited(_pair(_controller.text)),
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

    return SettingsCard(
      title: 'Synchronisation',
      children: [
        SettingToggle(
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
            'Activez d’abord la synchronisation.',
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
          'Les musiques ajoutées depuis vos fichiers passent en Wi-Fi d’un '
          'appareil à l’autre ; pour le reste, chaque appareil garde sa propre '
          'bibliothèque de téléchargements.',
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
