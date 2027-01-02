/// Briques communes des pages de réglages : carte titrée, ligne avec sa
/// commande à droite, interrupteur.
library;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:flutter/material.dart';

/// Titre discret au-dessus d'une carte. [rows] : un filet entre les lignes.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    required this.children,
    super.key,
    this.title,
    this.rows = false,
  });

  final String? title;
  final List<Widget> children;
  final bool rows;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.xl),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?)
          Padding(
            padding: const EdgeInsets.only(
              left: AppSpacing.xs,
              bottom: AppSpacing.sm,
            ),
            child: Semantics(
              header: true,
              child: Text(title, style: AppText.section),
            ),
          ),
        GlassPanel(
          padding: EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: rows ? AppSpacing.xs : AppSpacing.lg,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, child) in children.indexed) ...[
                if (rows && i > 0)
                  const Divider(height: 1, color: AppPalette.divider),
                child,
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

/// Titre et explication à gauche, commande à droite ; la commande passe
/// dessous si la place manque.
class SettingRow extends StatelessWidget {
  const SettingRow({
    required this.title,
    required this.trailing,
    super.key,
    this.subtitle,
    this.wraps = false,
  });

  final String title;
  final String? subtitle;
  final Widget trailing;

  /// Commande large : sous le texte sur un écran étroit.
  final bool wraps;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: AppText.bodyStrong),
        if (subtitle case final subtitle?) ...[
          const SizedBox(height: 2),
          Text(subtitle, style: AppText.secondary),
        ],
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: wraps
            ? LayoutBuilder(
                builder: (context, c) => c.maxWidth < 480
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          text,
                          const SizedBox(height: AppSpacing.sm),
                          trailing,
                        ],
                      )
                    : _line(text),
              )
            : _line(text),
      ),
    );
  }

  Widget _line(Widget text) => Row(
    children: [
      Expanded(child: text),
      const SizedBox(width: AppSpacing.lg),
      trailing,
    ],
  );
}

class SettingToggle extends StatelessWidget {
  const SettingToggle({
    required this.switchKey,
    required this.value,
    required this.onChanged,
    required this.title,
    required this.subtitle,
    super.key,
  });

  final Key switchKey;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: SettingRow(
      title: title,
      subtitle: subtitle,
      trailing: Switch(key: switchKey, value: value, onChanged: onChanged),
    ),
  );
}
