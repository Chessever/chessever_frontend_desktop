import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/widgets/deferred_pointer_state.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/pressable_scale.dart';
import 'package:chessever/desktop/widgets/sidebar_rail.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// Whether the sidebar offers the desktop download. Only the browser build
/// at app.chessever.com shows it: the desktop builds already are the app.
bool get showSidebarDownloadButton => kIsWeb;

/// "Download app" call to action pinned above Settings in the web sidebar.
///
/// Same solid cyan surface as the "New update available" chip so it reads
/// as the one action on the rail worth a look. On hover the surface eases
/// brighter on the shared hover spring and the install glyph dips 1.5 px,
/// the "it goes down to your machine" gesture. The button itself never
/// grows on hover; only a press dip.
class DesktopSidebarDownloadButton extends StatefulWidget {
  const DesktopSidebarDownloadButton({
    super.key,
    required this.expanded,
    required this.onPress,
    this.iconData = icon,
    this.collapsedSize = 44,
    this.expandedHeight = 36,
    this.topPadding = 8,
    this.bottomPadding = 8,
  });

  final bool expanded;

  /// Height of the button on the collapsed rail. The sidebar passes the
  /// same height for both rail widths so the button never changes height.
  final double collapsedSize;

  /// Height of the labelled button on the expanded rail.
  final double expandedHeight;

  final double topPadding;
  final double bottomPadding;

  /// The enclosing menu or sidebar chooses the appropriate download page.
  final VoidCallback? onPress;
  final IconData iconData;

  static const String label = 'Download app';
  static const String collapsedTooltip = 'Download the desktop app';
  static const IconData icon = DesktopNavIcons.download;

  @override
  State<DesktopSidebarDownloadButton> createState() =>
      _DesktopSidebarDownloadButtonState();
}

class _DesktopSidebarDownloadButtonState
    extends State<DesktopSidebarDownloadButton>
    with DeferredPointerStateMixin<DesktopSidebarDownloadButton> {
  bool _hovered = false;

  void _setHovered(bool hovered) {
    if (_hovered == hovered) return;
    setStateAfterPointerEvent(() => _hovered = hovered);
  }

  @override
  Widget build(BuildContext context) {
    final expanded = widget.expanded;

    // One layout on both rail widths: the button fills the rail, the glyph
    // keeps the nav icon column and the narrower rail clips the faded label,
    // so collapsing the rail leaves the glyph where it was.
    final button = SingleMotionBuilder(
      value: _hovered ? 1.0 : 0.0,
      motion: DesktopMotion.hover,
      builder: (context, h, _) {
        final t = h.clamp(0.0, 1.0);
        return FButton.raw(
          style:
              (style) => style.copyWith(
                decoration: _downloadDecoration(context, t),
                // PressableScale's filtered spring is the only press motion.
                tappableStyle:
                    (tappable) =>
                        tappable.copyWith(motion: (_) => FTappableMotion.none),
              ),
          onPress: widget.onPress,
          onHoverChange: _setHovered,
          child: SidebarRailClip(
            child: Row(
              children: [
                const SizedBox(width: SidebarRailMetrics.iconInset),
                // The glyph dips 1.5 px on hover; MotionTranslate keeps the
                // sub-pixel travel smooth.
                MotionTranslate(
                  offset: Offset(0, 1.5 * t),
                  child: Icon(
                    widget.iconData,
                    semanticLabel:
                        expanded ? null : DesktopSidebarDownloadButton.label,
                    size: SidebarRailMetrics.iconSize,
                    color: context.chessColors.background,
                  ),
                ),
                const SizedBox(width: SidebarRailMetrics.labelGap),
                Expanded(
                  child: SidebarRailLabel(
                    visible: expanded,
                    child: Text(
                      DesktopSidebarDownloadButton.label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.background,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    return FTheme(
      data: context.chessColors.forui,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          SidebarRailMetrics.inset,
          widget.topPadding,
          SidebarRailMetrics.inset,
          widget.bottomPadding,
        ),
        child: DesktopTooltip(
          message:
              expanded ? '' : DesktopSidebarDownloadButton.collapsedTooltip,
          child: Semantics(
            link: true,
            child: PressableScale(
              hoveredScale: 1.0,
              pressedScale: 0.97,
              child: SizedBox(
                height: expanded ? widget.expandedHeight : widget.collapsedSize,
                child: button,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rest and hovered surfaces of the update chip, without its glow: a solid
/// [kPrimaryColor] fill that brightens and picks up a warm edge on hover.
FWidgetStateMap<BoxDecoration> _downloadDecoration(
  BuildContext context,
  double hover,
) {
  final rest = BoxDecoration(
    color: context.chessColors.accent,
    borderRadius: BorderRadius.circular(8),
    border: Border.all(
      color: context.chessColors.accent.withValues(alpha: 0.65),
    ),
  );
  final hovered = BoxDecoration(
    color: context.chessColors.accentHover,
    borderRadius: BorderRadius.circular(8),
    border: Border.all(
      color: context.chessColors.highlight.withValues(alpha: 0.58),
    ),
  );
  return FWidgetStateMap({
    // Keyboard presses (no pointer hover) still show the full hover look.
    WidgetState.pressed: hovered,
    WidgetState.any: BoxDecoration.lerp(rest, hovered, hover)!,
  });
}
