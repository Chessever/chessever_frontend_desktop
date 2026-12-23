import 'dart:math' show pi;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart'
    show scrollHoverSuppressed;
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';

/// Sticky-style round header rendered above each round's games in the
/// Tournament Detail's Games sub-view.
///
/// Mirrors mobile's `RoundHeader` semantics — tap to collapse/expand, compact
/// round name + datetime on one line, chevron on the right. A desktop page sets
/// it as a plain heading over its boards: the boards are the cards here.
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
                  const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: LiveIndicator.label(),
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
    final colors = context.chessColors;
    final time = roundHeadingTime(widget.round.startsAt);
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
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          widget.round.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.foreground,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.2,
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (time.isNotEmpty) ...[
                        const SizedBox(width: 12),
                        // Sits on the title's baseline, not its middle.
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            time,
                            maxLines: 1,
                            style: TextStyle(
                              color: colors.metadata,
                              fontSize: 13,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (live) ...[
                        const SizedBox(width: 12),
                        const Padding(
                          padding: EdgeInsets.only(top: 3),
                          child: LiveIndicator.label(fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (widget.gameCount > 0)
                  Text(
                    widget.gameCount == 1
                        ? '1 game'
                        : '${widget.gameCount} games',
                    style: TextStyle(
                      color: colors.metadata,
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                const SizedBox(width: 8),
                // What a click or Enter does. It lights under the pointer,
                // and stays lit while the keyboard stands on this round.
                AnimatedContainer(
                  duration:
                      MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : DesktopMotion.feedbackDuration,
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color:
                        widget.selected
                            ? colors.accent.withValues(alpha: .14)
                            : _hovered || _pressed
                            ? colors.hover
                            : colors.hover.withValues(alpha: 0),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: RoundDisclosureIcon(
                    expanded: widget.expanded,
                    size: 20,
                    color: widget.selected ? colors.accent : null,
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

/// When a round starts, as its heading says it: "Today, 15:15", else the day
/// ("Tue Dec 22, 15:15"), with the year only when it is not this one. In the
/// reader's time zone.
String roundHeadingTime(DateTime? startsAt) {
  if (startsAt == null) return '';
  final at = startsAt.toLocal();
  final today = DateTime.now();
  final clock = DateFormat('HH:mm').format(at);
  // Calendar days, whatever daylight saving does to their length.
  final days =
      DateTime.utc(
        at.year,
        at.month,
        at.day,
      ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  final day = switch (days) {
    -1 => 'Yesterday',
    0 => 'Today',
    1 => 'Tomorrow',
    _ => DateFormat(
      at.year == today.year ? 'EEE MMM d' : 'MMM d, y',
    ).format(at),
  };
  return '$day, $clock';
}

/// The list can change length immediately without tweening its layout.
/// Only this fixed-size glyph turns, including on rapid reversals.
class RoundDisclosureIcon extends StatelessWidget {
  const RoundDisclosureIcon({
    super.key,
    required this.expanded,
    required this.size,
    this.color,
  });

  final bool expanded;
  final double size;
  final Color? color;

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
        color: color ?? context.chessColors.secondary,
      ),
    );
  }
}
