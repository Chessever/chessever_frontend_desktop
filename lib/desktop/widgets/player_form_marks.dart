import 'dart:async';

import 'package:chessever/desktop/events/event_player_marks.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

/// The flame of a player far above their rating in the event.
class OnFireMark extends StatelessWidget {
  const OnFireMark({super.key, this.size = 14});

  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.local_fire_department_rounded,
    size: size,
    color: const Color(0xFFFF8A2B),
    semanticLabel: 'On fire',
  );
}

/// The shield of a player nobody has beaten for many games, over all events.
class UnbeatenMark extends StatelessWidget {
  const UnbeatenMark({super.key, this.size = 14});

  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.shield_rounded,
    size: size,
    color: const Color(0xFF6FA8FF),
    semanticLabel: 'Unbeaten',
  );
}

/// The marks a player wears on a board card. A click or tap on them says what
/// they mean instead of opening the game; so does hovering.
class PlayerFormMarks extends StatefulWidget {
  const PlayerFormMarks({
    super.key,
    required this.form,
    required this.size,
    required this.gap,
    this.leading,
  });

  final PlayerForm form;
  final double size;

  /// The room before each mark.
  final double gap;

  /// Drawn before the marks and part of what can be tapped: on a phone the
  /// marks alone are too small for a finger.
  final Widget? leading;

  @override
  State<PlayerFormMarks> createState() => _PlayerFormMarksState();
}

class _PlayerFormMarksState extends State<PlayerFormMarks>
    with TickerProviderStateMixin {
  late final FTooltipController _tip = FTooltipController(vsync: this);

  @override
  void dispose() {
    _tip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TapRegion(
    onTapOutside: (_) {
      if (_tip.status != AnimationStatus.dismissed) unawaited(_tip.hide());
    },
    child: DesktopTooltip(
      message: widget.form.meaning,
      controller: _tip,
      maxWidth: 260,
      child: Semantics(
        button: true,
        label: widget.form.meaning,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(_tip.show()),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.leading case final leading?) leading,
                if (widget.form.pointsAboveRating != null) ...[
                  SizedBox(width: widget.gap),
                  OnFireMark(size: widget.size),
                ],
                if (widget.form.unbeatenGames != null) ...[
                  SizedBox(width: widget.gap),
                  // The shield fills its box more than the flame does.
                  UnbeatenMark(size: widget.size - 1),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
