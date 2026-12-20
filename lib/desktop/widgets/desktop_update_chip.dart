import 'dart:async';

import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/services/desktop_updater.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/pressable_scale.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// Compact title-bar action. Hover explains how the update will be applied.
/// Both buttons use the same platform-specific updater action.
///
/// Renders nothing while idle so the corner stays clean for users who are
/// already on the latest build. Major-version bumps go through
/// [MandatoryUpdateGate] instead of this chip.
class DesktopUpdateChip extends ConsumerStatefulWidget {
  const DesktopUpdateChip({super.key});

  @override
  ConsumerState<DesktopUpdateChip> createState() => _DesktopUpdateChipState();
}

class _DesktopUpdateChipState extends ConsumerState<DesktopUpdateChip>
    with
        SingleTickerProviderStateMixin,
        DeferredPointerStateMixin<DesktopUpdateChip> {
  late final FPopoverController _controller = FPopoverController(vsync: this);
  Timer? _dismissTimer;
  bool _hoveringChip = false;
  bool _hoveringPopover = false;

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _scheduleDismiss() {
    _dismissTimer?.cancel();
    _dismissTimer = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      if (_hoveringChip || _hoveringPopover) return;
      _controller.hide();
    });
  }

  void _show() {
    _dismissTimer?.cancel();
    if (_controller.status != AnimationStatus.completed &&
        _controller.status != AnimationStatus.forward) {
      _controller.show();
    }
  }

  Future<void> _handleAction(DesktopUpdateState state) async {
    _dismissTimer?.cancel();
    await _controller.hide();
    if (state.requiresManualDownload) {
      await DesktopUpdaterService.instance.openDownloadPage();
      return;
    }
    await DesktopUpdaterService.instance.applyUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(desktopUpdateStateProvider);
    final visible =
        !state.isMajor &&
        (state.isReadyToApply || state.requiresManualDownload);
    if (!visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_controller.status == AnimationStatus.completed ||
            _controller.status == AnimationStatus.forward) {
          _controller.hide();
        }
      });
      return const SizedBox.shrink();
    }

    return FTheme(
      data: context.chessColors.forui,
      child: FPopover(
        controller: _controller,
        popoverAnchor: Alignment.topLeft,
        childAnchor: Alignment.bottomLeft,
        spacing: const FPortalSpacing(8),
        hideRegion: FPopoverHideRegion.anywhere,
        popoverBuilder:
            (context, _) => MouseRegion(
              onEnter:
                  (_) => runAfterPointerEvent(() {
                    if (!mounted) return;
                    _hoveringPopover = true;
                    _show();
                  }),
              onExit:
                  (_) => runAfterPointerEvent(() {
                    if (!mounted) return;
                    _hoveringPopover = false;
                    _scheduleDismiss();
                  }),
              child: _PopoverBody(
                state: state,
                onApply: () => _handleAction(state),
              ),
            ),
        child: MouseRegion(
          onEnter:
              (_) => runAfterPointerEvent(() {
                if (!mounted) return;
                _hoveringChip = true;
                _show();
              }),
          onExit:
              (_) => runAfterPointerEvent(() {
                if (!mounted) return;
                _hoveringChip = false;
                _scheduleDismiss();
              }),
          child: ClickCursor(
            child: _UpdateButton(
              onPress: () => _handleAction(state),
              prefix: const Icon(Icons.arrow_circle_up_rounded),
              compact: true,
              child: const Text('Update'),
            ),
          ),
        ),
      ),
    );
  }
}

class _PopoverBody extends StatelessWidget {
  const _PopoverBody({required this.state, required this.onApply});

  final DesktopUpdateState state;
  final Future<void> Function() onApply;

  @override
  Widget build(BuildContext context) {
    final byReload = DesktopUpdaterService.instance.appliesByReload;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: context.chessColors.popup,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: context.chessColors.divider, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.arrow_circle_up_rounded,
                    size: 16,
                    color: context.chessColors.accent,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.requiresManualDownload
                          ? 'Manual update required'
                          : 'Update available',
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                state.requiresManualDownload
                    ? 'Download the latest version of ChessEver to update manually.'
                    : byReload
                    ? 'Reload the page to apply the latest update.'
                    : 'Restart ChessEver to apply the latest update.',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: _UpdateButton(
                  onPress: onApply,
                  prefix: Icon(
                    state.requiresManualDownload
                        ? Icons.open_in_browser_rounded
                        : byReload
                        ? Icons.refresh_rounded
                        : Icons.restart_alt_rounded,
                  ),
                  child: Text(
                    state.requiresManualDownload
                        ? 'Open download page'
                        : byReload
                        ? 'Reload'
                        : 'Restart & Update',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The title bar uses a tinted button. The popover keeps a solid action.
class _UpdateButton extends StatefulWidget {
  const _UpdateButton({
    required this.onPress,
    required this.prefix,
    required this.child,
    this.compact = false,
  });

  final VoidCallback onPress;
  final Widget prefix;
  final Widget child;
  final bool compact;

  @override
  State<_UpdateButton> createState() => _UpdateButtonState();
}

class _UpdateButtonState extends State<_UpdateButton>
    with DeferredPointerStateMixin<_UpdateButton> {
  bool _hovered = false;

  void _setHovered(bool hovered) {
    if (_hovered == hovered) return;
    setStateAfterPointerEvent(() => _hovered = hovered);
  }

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      hoveredScale: 1.014,
      pressedScale: 0.96,
      child: SingleMotionBuilder(
        value: _hovered ? 1.0 : 0.0,
        motion: DesktopMotion.hover,
        builder:
            (context, hover, _) => FButton(
              style: _updateStyle(
                context,
                hover: hover.clamp(0.0, 1.0),
                compact: widget.compact,
              ),
              onPress: widget.onPress,
              onHoverChange: _setHovered,
              mainAxisSize: MainAxisSize.min,
              prefix: widget.prefix,
              child: widget.child,
            ),
      ),
    );
  }
}

FBaseButtonStyle Function(FButtonStyle style) _updateStyle(
  BuildContext context, {
  required double hover,
  required bool compact,
}) {
  final foreground =
      compact ? context.chessColors.accent : context.chessColors.background;
  BoxDecoration decoration(bool hovered) => BoxDecoration(
    color:
        compact
            ? context.chessColors.accent.withValues(
              alpha: hovered ? 0.16 : 0.10,
            )
            : hovered
            ? context.chessColors.accentHover
            : context.chessColors.accent,
    borderRadius: BorderRadius.circular(8),
    border: Border.all(
      color: context.chessColors.accent.withValues(
        alpha: hovered ? 0.55 : 0.35,
      ),
    ),
  );
  final rest = decoration(false);
  final hovered = decoration(true);
  return FButtonStyle.primary(
    (style) => style.copyWith(
      decoration: FWidgetStateMap({
        WidgetState.disabled: BoxDecoration(
          color: context.chessColors.accent.withValues(alpha: 0.24),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: context.chessColors.accent.withValues(alpha: 0.18),
          ),
        ),
        // Keyboard presses (no pointer hover) still show the full hover look.
        WidgetState.pressed: hovered,
        WidgetState.any: BoxDecoration.lerp(rest, hovered, hover)!,
      }),
      // PressableScale's filtered spring is the only press motion: forui's
      // own unfiltered 0.97 tap bounce would stack on it and re-shape the
      // label glyphs every frame.
      tappableStyle:
          (tappable) => tappable.copyWith(motion: (_) => FTappableMotion.none),
      contentStyle:
          (content) => content.copyWith(
            padding:
                compact
                    ? const EdgeInsets.symmetric(horizontal: 9, vertical: 6)
                    : const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            spacing: compact ? 5 : 7,
            textStyle: FWidgetStateMap.all(
              TextStyle(
                color: foreground,
                fontSize: compact ? 12 : 12.5,
                fontWeight: compact ? FontWeight.w600 : FontWeight.w700,
                letterSpacing: 0.2,
                height: 1,
              ),
            ),
            iconStyle: FWidgetStateMap.all(
              IconThemeData(color: foreground, size: 14),
            ),
          ),
    ),
  );
}
