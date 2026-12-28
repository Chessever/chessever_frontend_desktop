import 'dart:async';

import 'package:chessever/desktop/widgets/broadcast_video_frame_cover.dart';
import 'package:chessever/utils/unfinished_work.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/desktop_global_search_intent.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/theme/app_theme.dart';

abstract class DesktopContextMenuEntry<T> {
  const DesktopContextMenuEntry();
}

class DesktopContextMenuCustom<T> extends DesktopContextMenuEntry<T> {
  const DesktopContextMenuCustom({required this.height, required this.builder});

  final double height;
  final Widget Function(
    BuildContext context,
    ValueChanged<T> onSelect,
    VoidCallback? onHover,
  )
  builder;
}

class DesktopContextMenuItem<T> extends DesktopContextMenuEntry<T> {
  const DesktopContextMenuItem({
    required this.value,
    required this.icon,
    required this.label,
    this.shortcut,
    this.enabled = true,
    this.destructive = false,
  });

  final T value;
  final IconData icon;
  final String label;
  final String? shortcut;
  final bool enabled;
  final bool destructive;
}

class DesktopContextMenuDivider<T> extends DesktopContextMenuEntry<T> {
  const DesktopContextMenuDivider();
}

class DesktopContextSubmenu<T> extends DesktopContextMenuEntry<T> {
  const DesktopContextSubmenu({
    required this.icon,
    required this.label,
    required this.entries,
    this.enabled = true,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final List<DesktopContextMenuEntry<T>> entries;
  final bool enabled;
  final bool destructive;
}

/// Cursor-anchored desktop context menu with the project's forui chrome.
///
/// This avoids Flutter's Material popup route for new desktop chrome and gives
/// all right-click menus the same short spring entrance and compact row design.
Future<T?> showDesktopContextMenu<T>({
  required BuildContext context,
  required Offset position,
  required List<DesktopContextMenuEntry<T>> entries,
  double width = 240,
}) {
  final overlay = Overlay.of(context);
  final completer = Completer<T?>();
  late final OverlayEntry entry;
  // The menu takes focus, and its overlay sits outside the shell's Actions
  // ancestor. Capture global search here so Cmd/Ctrl+F still opens it.
  final search = Actions.maybeFind<DesktopGlobalSearchIntent>(context);
  // The overlay sits outside the shell's layout scope too: read it here. A
  // phone has no keyboard to press the shortcut hints with.
  final showShortcuts = !isCompactWebLayout(context);

  entry = OverlayEntry(
    builder:
        (_) => _MenuShortcutHints(
          show: showShortcuts,
          child: _DesktopContextMenuOverlay<T>(
            position: position,
            entries: entries,
            width: width,
            onGlobalSearch:
                search == null
                    ? null
                    : () {
                      if (context.mounted) {
                        Actions.invoke(
                          context,
                          const DesktopGlobalSearchIntent(),
                        );
                      }
                    },
            onDismissed: (value) {
              entry.remove();
              if (!completer.isCompleted) completer.complete(value);
            },
          ),
        ),
  );

  overlay.insert(entry);
  return completer.future;
}

/// Whether the open menu's rows show their keyboard shortcuts.
class _MenuShortcutHints extends InheritedWidget {
  const _MenuShortcutHints({required this.show, required super.child});

  final bool show;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MenuShortcutHints>()?.show ??
      true;

  @override
  bool updateShouldNotify(_MenuShortcutHints oldWidget) =>
      show != oldWidget.show;
}

class _DesktopContextMenuOverlay<T> extends StatefulWidget {
  const _DesktopContextMenuOverlay({
    required this.position,
    required this.entries,
    required this.width,
    required this.onDismissed,
    this.onGlobalSearch,
  });

  final Offset position;
  final List<DesktopContextMenuEntry<T>> entries;
  final double width;
  final ValueChanged<T?> onDismissed;
  final VoidCallback? onGlobalSearch;

  @override
  State<_DesktopContextMenuOverlay<T>> createState() =>
      _DesktopContextMenuOverlayState<T>();
}

class _DesktopContextMenuOverlayState<T>
    extends State<_DesktopContextMenuOverlay<T>>
    with SingleTickerProviderStateMixin {
  static const _spring = SpringDescription(
    mass: 1,
    stiffness: 520,
    damping: 34,
  );

  late final AnimationController _controller = AnimationController(
    vsync: this,
    lowerBound: 0,
    upperBound: 1,
  );

  bool _closing = false;
  bool _landed = false;
  T? _result;

  // `autofocus` cannot take focus here: the shell's own autofocus node
  // already holds it, and this overlay is not in its scope. Request it once
  // the menu is on screen, and hand it back when the menu goes.
  final FocusNode _focusNode = FocusNode(debugLabel: 'desktop-context-menu');
  FocusNode? _previousFocus;

  @override
  void initState() {
    super.initState();
    openMenusOverVideo.value++;
    _previousFocus = FocusManager.instance.primaryFocus;
    unawaited(_controller.animateWith(SpringSimulation(_spring, 0, 1, 0)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    openMenusOverVideo.value--;
    // Only if the menu still has it: a dialog opened by the chosen item
    // keeps its own focus.
    final previous = _previousFocus;
    if (_focusNode.hasFocus && previous != null && previous.context != null) {
      previous.requestFocus();
    }
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _dismiss([T? result]) async {
    if (_closing) return;
    _closing = true;
    _result = result;
    // The choice is acted on once the menu has faded out: until then it counts
    // as unfinished. A timer, because a menu taken away never finishes fading.
    if (kIsWeb && result != null) {
      Timer(const Duration(seconds: 1), UnfinishedWork.begin());
    }
    try {
      await _controller.animateTo(
        0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeInCubic,
      );
    } finally {
      if (mounted) widget.onDismissed(_result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final overlaySize = MediaQuery.sizeOf(context);
    final estimatedHeight = _estimatedMenuHeight(widget.entries);
    final hasSubmenu = widget.entries.any(
      (entry) => entry is DesktopContextSubmenu<T>,
    );
    final estimatedWidth = hasSubmenu ? (widget.width * 2) + 4 : widget.width;
    final maxLeft =
        (overlaySize.width - estimatedWidth - 8)
            .clamp(8.0, double.infinity)
            .toDouble();
    final maxTop =
        (overlaySize.height - estimatedHeight - 8)
            .clamp(8.0, double.infinity)
            .toDouble();
    final left = widget.position.dx.clamp(8.0, maxLeft).toDouble();
    final top = widget.position.dy.clamp(8.0, maxTop).toDouble();

    final surface = _DesktopContextMenuSurface<T>(
      entries: widget.entries,
      width: widget.width,
      onSelect: _dismiss,
    );

    // The menu takes focus so Esc closes it, rather than reaching the
    // shell's Esc binding underneath, which would close the tab and leave
    // this overlay drawn over the next one. Global search is forwarded to
    // the shell, which this overlay is not inside.
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.escape) {
          unawaited(_dismiss());
          return KeyEventResult.handled;
        }
        final onGlobalSearch = widget.onGlobalSearch;
        if (onGlobalSearch != null &&
            event.logicalKey == LogicalKeyboardKey.keyF &&
            (HardwareKeyboard.instance.isMetaPressed ||
                HardwareKeyboard.instance.isControlPressed)) {
          unawaited(_dismiss());
          onGlobalSearch();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _dismiss(),
                onSecondaryTap: () => _dismiss(),
              ),
            ),
            Positioned(
              left: left,
              top: top,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) {
                  final t = _controller.value.clamp(0.0, 1.0);
                  final scale = 0.965 + (0.035 * t);
                  // One transform for the lift and the grow, rasterized only
                  // while it is in flight: a filtered raster glides through
                  // the sub-pixel steps, and once open the menu (usually at
                  // a fractional pointer position) paints as crisp vectors
                  // instead of a bilinear-sampled bitmap.
                  // The open spring is slightly underdamped and the
                  // controller clamps at 1, so after first reaching 1 the
                  // value dips ~3% and returns. Latch "open" the first time
                  // it lands so that dip neither dims the menu nor toggles
                  // the raster layer back on (a soft/crisp flicker).
                  if (!_closing && t >= 0.999) _landed = true;
                  final settled = _landed && !_closing;
                  return Opacity(
                    opacity: settled ? 1 : t,
                    child: Transform(
                      transform:
                          settled
                              ? Matrix4.identity()
                              : (Matrix4.diagonal3Values(scale, scale, 1)
                                ..setTranslationRaw(0, -4 * (1 - t), 0)),
                      filterQuality: settled ? null : FilterQuality.medium,
                      child: child,
                    ),
                  );
                },
                child:
                    estimatedHeight <= overlaySize.height - 16
                        ? surface
                        // Longer than the window, such as an event's list of
                        // streams on a small screen.
                        : SizedBox(
                          height: overlaySize.height - 16,
                          child: SingleChildScrollView(child: surface),
                        ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DesktopContextMenuSurface<T> extends StatefulWidget {
  const _DesktopContextMenuSurface({
    required this.entries,
    required this.width,
    required this.onSelect,
  });

  final List<DesktopContextMenuEntry<T>> entries;
  final double width;
  final ValueChanged<T> onSelect;

  @override
  State<_DesktopContextMenuSurface<T>> createState() =>
      _DesktopContextMenuSurfaceState<T>();
}

class _DesktopContextMenuSurfaceState<T>
    extends State<_DesktopContextMenuSurface<T>>
    with DeferredPointerStateMixin<_DesktopContextMenuSurface<T>> {
  int? _activeSubmenuIndex;

  @override
  Widget build(BuildContext context) {
    final activeIndex = _activeSubmenuIndex;
    final activeEntry =
        activeIndex == null || activeIndex >= widget.entries.length
            ? null
            : widget.entries[activeIndex];
    final submenu =
        activeEntry is DesktopContextSubmenu<T> && activeEntry.enabled
            ? activeEntry
            : null;
    final submenuTop =
        activeIndex == null ? 0.0 : _submenuTopFor(widget.entries, activeIndex);

    return FTheme(
      data: context.chessColors.forui,
      child: Material(
        color: Colors.transparent,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _DesktopContextMenuBox<T>(
              entries: widget.entries,
              width: widget.width,
              onSelect: widget.onSelect,
              onSubmenuHover: (index) {
                if (_activeSubmenuIndex == index) return;
                setStateAfterPointerEvent(() => _activeSubmenuIndex = index);
              },
              onPlainItemHover: () {
                if (_activeSubmenuIndex == null) return;
                setStateAfterPointerEvent(() => _activeSubmenuIndex = null);
              },
            ),
            if (submenu != null) ...[
              const SizedBox(width: 4),
              Padding(
                padding: EdgeInsets.only(top: submenuTop),
                child: _DesktopContextMenuBox<T>(
                  entries: submenu.entries,
                  width: widget.width,
                  onSelect: widget.onSelect,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DesktopContextMenuBox<T> extends StatelessWidget {
  const _DesktopContextMenuBox({
    required this.entries,
    required this.width,
    required this.onSelect,
    this.onSubmenuHover,
    this.onPlainItemHover,
  });

  final List<DesktopContextMenuEntry<T>> entries;
  final double width;
  final ValueChanged<T> onSelect;
  final ValueChanged<int>? onSubmenuHover;
  final VoidCallback? onPlainItemHover;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color:
            context.chessColors.isLight
                ? context.chessColors.popup
                : const Color(0xFF101418),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: context.chessColors.divider.withValues(alpha: 0.9),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.42),
            blurRadius: 26,
            spreadRadius: -8,
            offset: const Offset(0, 18),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.30),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < entries.length; i++)
            if (entries[i] is DesktopContextMenuDivider<T>)
              const _DesktopContextDivider()
            else if (entries[i] is DesktopContextMenuCustom<T>)
              (entries[i] as DesktopContextMenuCustom<T>).builder(
                context,
                onSelect,
                onPlainItemHover,
              )
            else if (entries[i] is DesktopContextMenuItem<T>)
              _DesktopContextMenuRow<T>(
                item: entries[i] as DesktopContextMenuItem<T>,
                onSelect: onSelect,
                onHover: onPlainItemHover,
              )
            else if (entries[i] is DesktopContextSubmenu<T>)
              _DesktopContextSubmenuRow<T>(
                item: entries[i] as DesktopContextSubmenu<T>,
                onHover: () => onSubmenuHover?.call(i),
              ),
        ],
      ),
    );
  }
}

class _DesktopContextMenuRow<T> extends StatefulWidget {
  const _DesktopContextMenuRow({
    required this.item,
    required this.onSelect,
    this.onHover,
  });

  final DesktopContextMenuItem<T> item;
  final ValueChanged<T> onSelect;
  final VoidCallback? onHover;

  @override
  State<_DesktopContextMenuRow<T>> createState() =>
      _DesktopContextMenuRowState<T>();
}

class _DesktopContextMenuRowState<T> extends State<_DesktopContextMenuRow<T>>
    with DeferredPointerStateMixin<_DesktopContextMenuRow<T>> {
  bool _hovered = false;

  void _handleEnter() {
    runAfterPointerEvent(() {
      if (!mounted) return;
      widget.onHover?.call();
      if (!mounted) return;
      setState(() => _hovered = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final disabled = !item.enabled;
    final destructiveColor = context.chessColors.destructive;
    final active = !disabled && _hovered;
    final restColor =
        disabled
            ? context.chessColors.muted.withValues(alpha: 0.52)
            : item.destructive
            ? destructiveColor
            : context.chessColors.secondary;
    final restIcon =
        disabled
            ? context.chessColors.muted.withValues(alpha: 0.42)
            : item.destructive
            ? destructiveColor
            : context.chessColors.secondary;
    final hoverColor =
        item.destructive ? destructiveColor : context.chessColors.foreground;
    final hoverFill =
        item.destructive
            ? destructiveColor.withValues(alpha: 0.13)
            : context.chessColors.foreground.withValues(alpha: 0.075);

    // Fill, label and icon ride one eased value, so the row lights as a
    // unit instead of the text snapping white beside a 110 ms fill fade.
    final row = SingleMotionBuilder(
      value: active ? 1.0 : 0.0,
      motion: _rowHoverMotion,
      builder: (context, h, _) {
        final t = h.clamp(0.0, 1.0);
        final foreground = Color.lerp(restColor, hoverColor, t)!;
        final iconColor = Color.lerp(restIcon, hoverColor, t)!;
        return Container(
          constraints: const BoxConstraints(minHeight: 40),
          margin: const EdgeInsets.symmetric(horizontal: 5),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: Color.lerp(hoverFill.withValues(alpha: 0), hoverFill, t),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 15, color: iconColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (item.shortcut != null && _MenuShortcutHints.of(context)) ...[
                const SizedBox(width: 12),
                Text(
                  item.shortcut!,
                  style: TextStyle(
                    color:
                        disabled
                            ? context.chessColors.muted.withValues(alpha: 0.42)
                            : context.chessColors.muted,
                    fontSize: 11,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );

    if (disabled) return row;

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => _handleEnter(),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelect(item.value),
          child: row,
        ),
      ),
    );
  }
}

class _DesktopContextSubmenuRow<T> extends StatefulWidget {
  const _DesktopContextSubmenuRow({required this.item, required this.onHover});

  final DesktopContextSubmenu<T> item;
  final VoidCallback onHover;

  @override
  State<_DesktopContextSubmenuRow<T>> createState() =>
      _DesktopContextSubmenuRowState<T>();
}

class _DesktopContextSubmenuRowState<T>
    extends State<_DesktopContextSubmenuRow<T>>
    with DeferredPointerStateMixin<_DesktopContextSubmenuRow<T>> {
  bool _hovered = false;

  void _handleEnter() {
    runAfterPointerEvent(() {
      if (!mounted) return;
      widget.onHover();
      if (!mounted) return;
      setState(() => _hovered = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final disabled = !item.enabled || item.entries.isEmpty;
    final destructiveColor = context.chessColors.destructive;
    final active = !disabled && _hovered;
    final restColor =
        disabled
            ? context.chessColors.muted.withValues(alpha: 0.52)
            : item.destructive
            ? destructiveColor
            : context.chessColors.secondary;
    final restIcon =
        disabled
            ? context.chessColors.muted.withValues(alpha: 0.42)
            : item.destructive
            ? destructiveColor
            : context.chessColors.secondary;
    final hoverColor =
        item.destructive ? destructiveColor : context.chessColors.foreground;
    final hoverFill =
        item.destructive
            ? destructiveColor.withValues(alpha: 0.13)
            : context.chessColors.foreground.withValues(alpha: 0.075);

    // Fill, label and icon ride one eased value, so the row lights as a
    // unit instead of the text snapping white beside a 110 ms fill fade.
    final row = SingleMotionBuilder(
      value: active ? 1.0 : 0.0,
      motion: _rowHoverMotion,
      builder: (context, h, _) {
        final t = h.clamp(0.0, 1.0);
        final foreground = Color.lerp(restColor, hoverColor, t)!;
        final iconColor = Color.lerp(restIcon, hoverColor, t)!;
        return Container(
          constraints: const BoxConstraints(minHeight: 40),
          margin: const EdgeInsets.symmetric(horizontal: 5),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          decoration: BoxDecoration(
            color: Color.lerp(hoverFill.withValues(alpha: 0), hoverFill, t),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              Icon(item.icon, size: 15, color: iconColor),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Icon(Icons.chevron_right_rounded, size: 16, color: iconColor),
            ],
          ),
        );
      },
    );

    if (disabled) return row;

    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => _handleEnter(),
        onExit: (_) => setStateAfterPointerEvent(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onHover,
          child: row,
        ),
      ),
    );
  }
}

class _DesktopContextDivider extends StatelessWidget {
  const _DesktopContextDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 9),
      color: context.chessColors.divider.withValues(alpha: 0.8),
    );
  }
}

/// The menu rows' hover fade: quick enough to track a pointer sweeping down
/// the list, eased so the light settles rather than stops.
const Motion _rowHoverMotion = Motion.curved(
  Duration(milliseconds: 110),
  Curves.easeOutCubic,
);

double _estimatedMenuHeight<T>(List<DesktopContextMenuEntry<T>> entries) {
  var height = 12.0;
  for (final entry in entries) {
    if (entry is DesktopContextMenuDivider<T>) {
      height += 11;
    } else if (entry is DesktopContextMenuCustom<T>) {
      height += entry.height;
    } else {
      height += 40;
    }
  }
  return height;
}

double _submenuTopFor<T>(List<DesktopContextMenuEntry<T>> entries, int index) {
  var top = 0.0;
  for (var i = 0; i < index; i++) {
    final entry = entries[i];
    if (entry is DesktopContextMenuDivider<T>) {
      top += 11;
    } else if (entry is DesktopContextMenuCustom<T>) {
      top += entry.height;
    } else {
      top += 40;
    }
  }
  return top;
}
