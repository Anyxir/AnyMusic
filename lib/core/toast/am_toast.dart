import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:anymusic/core/theme/design_tokens.dart';
import 'package:anymusic/core/theme/glass.dart';
import 'package:anymusic/core/theme/typography.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bus des toasts AnyMusic : une instance pour toute la vie de l'app — le
/// [AmToastPortal] l'écoute, les émetteurs (écouteur de téléchargement,
/// patterns offline/undo du rapport §6.3) publient dessus. Découplage
/// identique aux CustomEvents `AnyMusic:toast` de AnyMusic (E-19).
final Provider<AmToastBus> amToastBusProvider = Provider<AmToastBus>((
  ref,
) {
  final bus = AmToastBus();
  ref.onDispose(bus.close);
  return bus;
});

enum AmToastVariant { success, checkmark, loader, loading, error, info }

/// Durée de sortie d'une toast (E-21 : `exit y:-48 scale:.92`, 180 ms).
const Duration kAmToastExit = Duration(milliseconds: 180);

/// Côté de l'illustration d'un message.
const double kAmToastArtwork = 40;

class AmToastAction {
  const AmToastAction({required this.label, required this.onTap, this.icon});

  final String label;
  final VoidCallback onTap;
  final Widget? icon;
}

@immutable
class AmToastEvent {
  const AmToastEvent({
    required this.id,
    required this.message,
    this.variant = AmToastVariant.info,
    this.description,
    this.action,
    this.requestId,
    this.leading,
    this.duration = const Duration(milliseconds: 3000),
  });

  final String id;
  final String message;
  final AmToastVariant variant;
  final String? description;
  final AmToastAction? action;
  final String? requestId;

  /// Illustration carrée ([kAmToastArtwork]), une pochette par exemple ;
  /// l'état se pose alors dans son coin.
  final Widget? leading;
  final Duration duration;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is AmToastEvent &&
        id == other.id &&
        message == other.message &&
        variant == other.variant &&
        description == other.description &&
        action == other.action &&
        requestId == other.requestId &&
        duration == other.duration;
  }

  @override
  int get hashCode => Object.hash(
    id,
    message,
    variant,
    description,
    action,
    requestId,
    duration,
  );
}

@immutable
class AmToastDismissEvent extends AmToastEvent {
  const AmToastDismissEvent(String id)
    : super(id: id, message: '', duration: Duration.zero);
}

class AmToastBus {
  AmToastBus()
    : _controller = StreamController<AmToastEvent>.broadcast(),
      _dismissController = StreamController<AmToastDismissEvent>.broadcast();

  final StreamController<AmToastEvent> _controller;
  final StreamController<AmToastDismissEvent> _dismissController;

  Stream<AmToastEvent> get stream => _controller.stream;

  Stream<AmToastDismissEvent> get dismissStream => _dismissController.stream;

  void emit(AmToastEvent event) {
    _controller.add(event);
  }

  void dismiss(String id) {
    final event = AmToastDismissEvent(id);

    _controller.add(event);
    _dismissController.add(event);
  }

  Future<void> close() async {
    await _controller.close();
    await _dismissController.close();
  }
}

// -----------------------------------------------------------------------------
// Toast Card
// -----------------------------------------------------------------------------

(Color, IconData) _look(AmToastVariant variant) => switch (variant) {
  AmToastVariant.success ||
  AmToastVariant.checkmark => (AppPalette.gold, Icons.check_rounded),
  AmToastVariant.loader ||
  AmToastVariant.loading => (AppPalette.gold, Icons.sync_rounded),
  AmToastVariant.error => (AppPalette.error, Icons.priority_high_rounded),
  AmToastVariant.info => (AppPalette.info, Icons.info_outline_rounded),
};

/// Message informatif : panneau de verre sombre, illustration ou médaillon
/// teinté, une ligne forte, une précision, une action éventuelle. Un geste
/// vers le haut le renvoie.
class AmToastCard extends StatelessWidget {
  const AmToastCard({super.key, required this.event, required this.onDismiss});

  final AmToastEvent event;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final action = event.action;
    return Dismissible(
      key: ValueKey(event.id),
      direction: DismissDirection.up,
      onDismissed: (_) => onDismiss(),
      child: Semantics(
        container: true,
        liveRegion: true,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            borderRadius: AppRadius.brLg,
            boxShadow: AppElevation.strong,
          ),
          child: ClipRRect(
            borderRadius: AppRadius.brLg,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 440),
                padding: const EdgeInsets.all(AppSpacing.sm),
                color: const Color(0xD91A1A1D),
                foregroundDecoration: BoxDecoration(
                  borderRadius: AppRadius.brLg,
                  border: Border.all(color: AppGlass.rim),
                ),
                // Le portail vit hors de tout Scaffold : sans Material, le
                // texte prend le style d'alerte de Flutter (rouge, souligné
                // de jaune).
                child: Material(
                  type: MaterialType.transparency,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Medallion(event: event),
                      const SizedBox(width: AppSpacing.md),
                      Flexible(child: _Texts(event: event)),
                      if (action != null) ...[
                        const SizedBox(width: AppSpacing.md),
                        TextButton(
                          onPressed: () {
                            action.onTap();
                            onDismiss();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: AppPalette.gold,
                            backgroundColor: AppPalette.goldFaint,
                            textStyle: AppText.button,
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.md,
                            ),
                            shape: const RoundedRectangleBorder(
                              borderRadius: AppRadius.brSm,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (action.icon case final icon?) ...[
                                icon,
                                const SizedBox(width: AppSpacing.xs),
                              ],
                              Text(action.label),
                            ],
                          ),
                        ),
                      ] else
                        const SizedBox(width: AppSpacing.sm),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Illustration du message, l'état dans le coin ; sans illustration, l'état
/// seul dans un carré teinté. Le symbole éclot à l'arrivée.
class _Medallion extends StatelessWidget {
  const _Medallion({required this.event});

  final AmToastEvent event;

  @override
  Widget build(BuildContext context) {
    final (color, icon) = _look(event.variant);
    final leading = event.leading;
    final symbol = TweenAnimationBuilder<double>(
      tween: Tween(begin: AppMotion.reduced(context) ? 1 : 0, end: 1),
      duration: AppMotion.of(context, AppMotion.slow),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.scale(scale: t, child: child),
      child: leading == null
          ? Icon(icon, color: color, size: 22)
          : Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: AppPalette.surfaceElevated, width: 2),
              ),
              child: Icon(icon, color: AppPalette.textOnGold, size: 12),
            ),
    );
    return SizedBox.square(
      dimension: kAmToastArtwork,
      child: leading == null
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: AppRadius.brSm,
              ),
              child: Center(child: symbol),
            )
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(child: leading),
                Positioned(right: -5, bottom: -5, child: symbol),
              ],
            ),
    );
  }
}

class _Texts extends StatelessWidget {
  const _Texts({required this.event});

  final AmToastEvent event;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        event.message,
        style: AppText.bodyStrong,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      if (event.description case final description?)
        Text(
          description,
          style: AppText.meta.copyWith(color: AppPalette.textSecondary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      if (event.requestId case final id?)
        Text(
          id,
          style: AppText.meta.copyWith(fontFamily: 'monospace'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
    ],
  );
}

// -----------------------------------------------------------------------------
// Toast Portal
// -----------------------------------------------------------------------------

class AmToastPortal extends StatefulWidget {
  const AmToastPortal({super.key, required this.bus, required this.child});

  final AmToastBus bus;
  final Widget child;

  @override
  State<AmToastPortal> createState() => _AmToastPortalState();
}

class _AmToastPortalState extends State<AmToastPortal> {
  final List<_ToastEntry> _toasts = [];

  StreamSubscription<AmToastEvent>? _sub;
  StreamSubscription<AmToastDismissEvent>? _dismissSub;

  @override
  void initState() {
    super.initState();

    _sub = widget.bus.stream.listen((event) {
      if (event is! AmToastDismissEvent) {
        _onToast(event);
      }
    });

    _dismissSub = widget.bus.dismissStream.listen(_onDismiss);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _dismissSub?.cancel();

    for (final entry in _toasts) {
      entry.timer?.cancel();
      entry.exitTimer?.cancel();
    }

    super.dispose();
  }

  void _onToast(AmToastEvent event) {
    if (!mounted) return;

    setState(() {
      final index = _toasts.indexWhere((entry) => entry.e.id == event.id);

      if (index != -1) {
        final oldEntry = _toasts.removeAt(index);
        oldEntry.timer?.cancel();
        oldEntry.exitTimer?.cancel();
      }

      final entry = _ToastEntry(e: event);

      _toasts.insert(0, entry);

      entry.timer = Timer(event.duration, () {
        if (mounted) {
          _dismissById(event.id, expectedEntry: entry);
        }
      });

      while (_toasts.length > 3) {
        final removed = _toasts.removeLast();
        removed.timer?.cancel();
        removed.exitTimer?.cancel();
      }
    });
  }

  void _onDismiss(AmToastDismissEvent event) {
    _dismissById(event.id);
  }

  void _dismissById(String id, {_ToastEntry? expectedEntry}) {
    if (!mounted) return;

    final index = _toasts.indexWhere(
      (entry) =>
          entry.e.id == id &&
          (expectedEntry == null || identical(entry, expectedEntry)),
    );
    if (index == -1) return;

    final entry = _toasts[index];
    if (entry.exiting) return;
    entry.timer?.cancel();

    // Reduced motion : sortie immédiate, aucune animation.
    if (MediaQuery.disableAnimationsOf(context)) {
      _removeEntry(entry);
      return;
    }

    // E-21 : la carte joue `y:-48 scale:.92` en 180 ms avant retrait —
    // le portail la garde montée pendant l'animation.
    entry.exiting = true;
    setState(() {});
    entry.exitTimer = Timer(kAmToastExit, () => _removeEntry(entry));
  }

  void _removeEntry(_ToastEntry entry) {
    entry.exitTimer?.cancel();
    entry.exitTimer = null;
    if (!mounted || !_toasts.contains(entry)) return;
    setState(() {
      _toasts.remove(entry);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 44,
          left: AppSpacing.md,
          right: AppSpacing.md,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in _toasts)
                  _ToastAnimatedEntry(
                    key: ValueKey(entry.e.id),
                    entry: entry,
                    onDismiss: () => _dismissById(entry.e.id),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ToastAnimatedEntry extends StatefulWidget {
  const _ToastAnimatedEntry({
    super.key,
    required this.entry,
    required this.onDismiss,
  });

  final _ToastEntry entry;
  final VoidCallback onDismiss;

  @override
  State<_ToastAnimatedEntry> createState() => _ToastAnimatedEntryState();
}

class _ToastAnimatedEntryState extends State<_ToastAnimatedEntry>
    with SingleTickerProviderStateMixin {
  /// Progression de la sortie E-21 (`y:-48 scale:.92`, 180 ms).
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: kAmToastExit,
  );

  /// Dernière valeur connue de `entry.exiting` — l'entrée est MUTÉE sur
  /// place (même objet), comparer widget/oldWidget ne la verrait pas.
  bool _exiting = false;

  void _syncExit() {
    if (widget.entry.exiting && !_exiting) {
      _exiting = true;
      _exit.forward();
    } else if (!widget.entry.exiting && _exiting) {
      // Remplacement au même id pendant une sortie : la nouvelle carte
      // reprend la position d'entrée.
      _exiting = false;
      _exit.reverse();
    }
  }

  @override
  void initState() {
    super.initState();
    _exiting = widget.entry.exiting;
    if (_exiting) _exit.value = 1;
  }

  @override
  void didUpdateWidget(covariant _ToastAnimatedEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncExit();
  }

  @override
  void dispose() {
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncExit();
    final enter = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (context, value, child) {
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: value,
            child: Transform.translate(
              offset: Offset(0, -12 * (1 - value)),
              child: Opacity(opacity: value, child: child),
            ),
          ),
        );
      },
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: AmToastCard(
          event: widget.entry.e,
          onDismiss: widget.onDismiss,
        ),
      ),
    );

    return AnimatedBuilder(
      animation: _exit,
      builder: (context, child) {
        final t = _exit.value;
        return Transform.translate(
          offset: Offset(0, -48 * t),
          child: Transform.scale(scale: 1 - 0.08 * t, child: child),
        );
      },
      child: enter,
    );
  }
}

class _ToastEntry {
  _ToastEntry({required this.e});

  final AmToastEvent e;
  Timer? timer;

  /// Sortie E-21 en cours (la carte anime encore avant retrait).
  bool exiting = false;
  Timer? exitTimer;
}
