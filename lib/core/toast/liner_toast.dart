import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bus des toasts Liner : une instance pour toute la vie de l'app — le
/// [LinerToastPortal] l'écoute, les émetteurs (écouteur de téléchargement,
/// patterns offline/undo du rapport §6.3) publient dessus. Découplage
/// identique aux CustomEvents `liner:toast` de Liner (E-19).
final Provider<LinerToastBus> linerToastBusProvider = Provider<LinerToastBus>((
  ref,
) {
  final bus = LinerToastBus();
  ref.onDispose(bus.close);
  return bus;
});

enum LinerToastVariant { success, checkmark, loader, loading, error, info }

/// Durée de sortie d'une toast (E-21 : `exit y:-48 scale:.92`, 180 ms).
const Duration kLinerToastExit = Duration(milliseconds: 180);

class LinerToastAction {
  const LinerToastAction({required this.label, required this.onTap, this.icon});

  final String label;
  final VoidCallback onTap;
  final Widget? icon;
}

@immutable
class LinerToastEvent {
  const LinerToastEvent({
    required this.id,
    required this.message,
    this.variant = LinerToastVariant.info,
    this.description,
    this.action,
    this.requestId,
    this.duration = const Duration(milliseconds: 3000),
  });

  final String id;
  final String message;
  final LinerToastVariant variant;
  final String? description;
  final LinerToastAction? action;
  final String? requestId;
  final Duration duration;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is LinerToastEvent &&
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
class LinerToastDismissEvent extends LinerToastEvent {
  const LinerToastDismissEvent(String id)
    : super(id: id, message: '', duration: Duration.zero);
}

class LinerToastBus {
  LinerToastBus()
    : _controller = StreamController<LinerToastEvent>.broadcast(),
      _dismissController = StreamController<LinerToastDismissEvent>.broadcast();

  final StreamController<LinerToastEvent> _controller;
  final StreamController<LinerToastDismissEvent> _dismissController;

  Stream<LinerToastEvent> get stream => _controller.stream;

  Stream<LinerToastDismissEvent> get dismissStream => _dismissController.stream;

  void emit(LinerToastEvent event) {
    _controller.add(event);
  }

  void dismiss(String id) {
    final event = LinerToastDismissEvent(id);

    _controller.add(event);
    _dismissController.add(event);
  }

  Future<void> close() async {
    await _controller.close();
    await _dismissController.close();
  }
}

// -----------------------------------------------------------------------------
// Colors and icons
// -----------------------------------------------------------------------------

class _ToastColors {
  const _ToastColors(this.i, this.b);

  final Color i;
  final Color b;
}

_ToastColors _cfv(LinerToastVariant variant, ColorScheme cs) {
  return switch (variant) {
    LinerToastVariant.success || LinerToastVariant.checkmark => _ToastColors(
      const Color(0xFF34A853),
      cs.surfaceContainerHighest,
    ),
    LinerToastVariant.loader || LinerToastVariant.loading => _ToastColors(
      cs.primary,
      cs.surfaceContainerHighest,
    ),
    LinerToastVariant.error => _ToastColors(
      const Color(0xFFEA4335),
      cs.surfaceContainerHighest,
    ),
    LinerToastVariant.info => _ToastColors(
      const Color(0xFF4285F4),
      cs.surfaceContainerHighest,
    ),
  };
}

IconData _ifo(LinerToastVariant variant) {
  return switch (variant) {
    LinerToastVariant.success => Icons.check_circle,
    LinerToastVariant.checkmark => Icons.check,
    LinerToastVariant.loader => Icons.sync,
    LinerToastVariant.loading => Icons.hourglass_empty,
    LinerToastVariant.error => Icons.error,
    LinerToastVariant.info => Icons.info,
  };
}

// -----------------------------------------------------------------------------
// Toast Card
// -----------------------------------------------------------------------------

class LinerToastCard extends StatelessWidget {
  const LinerToastCard({
    super.key,
    required this.event,
    required this.onDismiss,
    this.onDragUpdate,
    this.onDragEnd,
  });

  final LinerToastEvent event;
  final VoidCallback onDismiss;
  final void Function(DragUpdateDetails)? onDragUpdate;
  final void Function(DragEndDetails)? onDragEnd;

  @override
  Widget build(BuildContext context) {
    return _TCC(
      e: event,
      od: onDismiss,
      du: onDragUpdate,
      de: onDragEnd,
      cs: _cfv(event.variant, Theme.of(context).colorScheme),
    );
  }
}

class _TCC extends StatelessWidget {
  const _TCC({
    required this.e,
    required this.od,
    required this.cs,
    this.du,
    this.de,
  });

  final LinerToastEvent e;
  final VoidCallback od;
  final _ToastColors cs;
  final void Function(DragUpdateDetails)? du;
  final void Function(DragEndDetails)? de;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onVerticalDragUpdate: du,
      onVerticalDragEnd: de,
      child: Dismissible(
        key: ValueKey(e.id),
        direction: DismissDirection.up,
        onDismissed: (_) => od(),
        confirmDismiss: (_) async => true,
        background: const SizedBox.shrink(),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeIn,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          constraints: const BoxConstraints(minHeight: 38, maxWidth: 520),
          decoration: BoxDecoration(
            color: cs.b.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(12),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 80,
                offset: const Offset(0, 24),
              ),
            ],
          ),
          child: _TR(e: e, cs: cs),
        ),
      ),
    );
  }
}

class _TR extends StatelessWidget {
  const _TR({required this.e, required this.cs});

  final LinerToastEvent e;
  final _ToastColors cs;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(_ifo(e.variant), color: cs.i, size: 20),
        const SizedBox(width: 8),
        _TCnt(e: e),
      ],
    );
  }
}

class _TCnt extends StatelessWidget {
  const _TCnt({required this.e});

  final LinerToastEvent e;

  @override
  Widget build(BuildContext context) {
    return Flexible(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            e.message,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (e.description != null) ...[
            const SizedBox(height: 2),
            Text(
              e.description!,
              style: const TextStyle(fontSize: 12.5, color: Colors.grey),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          if (e.requestId != null || e.action != null) ...[
            const SizedBox(height: 4),
            _TM(e: e),
          ],
        ],
      ),
    );
  }
}

class _TM extends StatelessWidget {
  const _TM({required this.e});

  final LinerToastEvent e;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (e.requestId != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: Colors.grey.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              e.requestId!,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (e.action != null)
          TextButton(
            onPressed: e.action!.onTap,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              minimumSize: const Size(0, 28),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (e.action!.icon != null) ...[
                  e.action!.icon!,
                  const SizedBox(width: 4),
                ],
                Text(
                  e.action!.label,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Toast Portal
// -----------------------------------------------------------------------------

class LinerToastPortal extends StatefulWidget {
  const LinerToastPortal({super.key, required this.bus, required this.child});

  final LinerToastBus bus;
  final Widget child;

  @override
  State<LinerToastPortal> createState() => _LinerToastPortalState();
}

class _LinerToastPortalState extends State<LinerToastPortal> {
  final List<_ToastEntry> _toasts = [];

  StreamSubscription<LinerToastEvent>? _sub;
  StreamSubscription<LinerToastDismissEvent>? _dismissSub;

  @override
  void initState() {
    super.initState();

    _sub = widget.bus.stream.listen((event) {
      if (event is! LinerToastDismissEvent) {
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

  void _onToast(LinerToastEvent event) {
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

  void _onDismiss(LinerToastDismissEvent event) {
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
    entry.exitTimer = Timer(kLinerToastExit, () => _removeEntry(entry));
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
          left: 0,
          right: 0,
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
    duration: kLinerToastExit,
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
        child: LinerToastCard(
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

  final LinerToastEvent e;
  Timer? timer;

  /// Sortie E-21 en cours (la carte anime encore avant retrait).
  bool exiting = false;
  Timer? exitTimer;
}
