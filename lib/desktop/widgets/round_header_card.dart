import 'dart:math' show pi;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/theme/app_theme.dart';

/// Sticky-style round header rendered above each round's games in the
/// Tournament Detail's Games sub-view.
///
/// Mirrors mobile's `RoundHeader` semantics — tap to collapse/expand, compact
/// round name + datetime on one line, chevron on the right — retuned for
/// desktop visuals (denser padding and quiet outline border).
class RoundHeaderCard extends StatefulWidget {
  const RoundHeaderCard({
    super.key,
    required this.round,
    required this.gameCount,
    required this.expanded,
    required this.onToggle,
    this.selected = false,
  });

  final GamesAppBarModel round;
  final int gameCount;
  final bool expanded;
  final VoidCallback? onToggle;
  final bool selected;

  @override
  State<RoundHeaderCard> createState() => _RoundHeaderCardState();
}

class _RoundHeaderCardState extends State<RoundHeaderCard> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    final date = widget.round.formattedRoundDateTime;
    final live = widget.round.roundStatus == RoundStatus.live;
    if (compact) {
      return Semantics(
        expanded: widget.expanded,
        child: DesktopTappable(
          onPress: widget.onToggle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: context.chessColors.panel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color:
                    widget.selected
                        ? context.chessColors.accent
                        : context.chessColors.divider,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 20,
                  decoration: BoxDecoration(
                    color: context.chessColors.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    date.isEmpty
                        ? widget.round.name
                        : '${widget.round.name} · $date',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (live)
                  Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Text(
                      'Live',
                      style: TextStyle(
                        color: context.chessColors.success,
                        fontWeight: FontWeight.w600,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (widget.onToggle != null) ...[
                  const SizedBox(width: 12),
                  RoundDisclosureIcon(expanded: widget.expanded, size: 20),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final titleText = Text(
      widget.round.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 13.5,
        fontWeight: FontWeight.w700,
      ),
    );
    final dateText = Text(
      '· $date',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 12,
        fontWeight: FontWeight.w500,
      ),
    );
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setState(() => _hovered = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setState(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered || _pressed) {
            setState(() {
              _hovered = false;
              _pressed = false;
            });
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onToggle,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color:
                  widget.selected
                      ? context.chessColors.hover
                      : _pressed
                      ? context.chessColors.hover
                      : (_hovered
                          ? context.chessColors.hover
                          : context.chessColors.panel),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color:
                    widget.selected
                        ? context.chessColors.accent.withValues(alpha: 0.58)
                        : _pressed
                        ? context.chessColors.accent.withValues(alpha: 0.55)
                        : (_hovered
                            ? context.chessColors.accent.withValues(alpha: 0.3)
                            : context.chessColors.divider),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(child: titleText),
                      if (date.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Flexible(child: dateText),
                      ],
                    ],
                  ),
                ),
                if (live)
                  Text(
                    'Live',
                    style: TextStyle(
                      color: context.chessColors.success,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                const SizedBox(width: 10),
                if (widget.gameCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Text(
                      widget.gameCount == 1
                          ? '1 game'
                          : '${widget.gameCount} games',
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                RoundDisclosureIcon(expanded: widget.expanded, size: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The list can change length immediately without tweening its layout.
/// Only this fixed-size glyph turns, including on rapid reversals.
class RoundDisclosureIcon extends StatelessWidget {
  const RoundDisclosureIcon({
    super.key,
    required this.expanded,
    required this.size,
  });

  final bool expanded;
  final double size;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final target = expanded ? 1.0 : 0.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: target),
      duration: reduce ? Duration.zero : DesktopMotion.revealDuration,
      curve: DesktopMotion.smoothOut,
      builder: (context, progress, child) {
        final t = reduce ? target : progress;
        return Transform.rotate(
          angle: t * pi,
          filterQuality: t > .001 && t < .999 ? FilterQuality.medium : null,
          child: child,
        );
      },
      child: Icon(
        Icons.keyboard_arrow_down_rounded,
        size: size,
        color: context.chessColors.secondary,
      ),
    );
  }
}
