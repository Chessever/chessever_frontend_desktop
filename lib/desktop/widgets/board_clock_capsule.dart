import 'package:flutter/material.dart';
import 'package:motor/motor.dart';

import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/theme/app_theme.dart';

/// A finished game's result segment at the left of the clock capsule.
typedef BoardClockResult = ({String label, Color color});

/// The clock capsule at the right end of a board player row: an optional
/// result segment, then the clock. The watching board and the play board
/// draw their clocks with this one widget, so a game you play and a game you
/// watch read the same.
///
/// The capsule springs to the accent when its side is to move. [urgent]
/// turns that accent red, for a clock in its last seconds on the play board.
class BoardClockCapsule extends StatelessWidget {
  const BoardClockCapsule({
    super.key,
    required this.isToMove,
    required this.clockBuilder,
    this.result,
    this.urgent = false,
    this.compact = false,
    this.large = false,
  });

  final bool isToMove;

  /// Builds the clock's digits in the capsule's text style. Null draws no
  /// clock segment (a finished game with no clock shows its result alone).
  final Widget Function(TextStyle style)? clockBuilder;
  final BoardClockResult? result;
  final bool urgent;
  final bool compact;

  /// For a player row with height to spare.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final result = this.result;
    final clockBuilder = this.clockBuilder;
    return RepaintBoundary(
      child: SingleMotionBuilder(
        value: isToMove && result == null ? 1.0 : 0.0,
        motion: DesktopMotion.layout,
        builder: (context, t, _) {
          final activeFill =
              urgent
                  ? context.chessColors.error.withValues(
                    alpha: context.chessColors.isLight ? .12 : .22,
                  )
                  : (context.chessColors.isLight
                      ? context.chessColors.accent.withAlpha(30)
                      : const Color(0xFF153A46));
          final activeInk =
              urgent
                  ? context.chessColors.error
                  : (context.chessColors.isLight
                      ? context.chessColors.accent
                      : const Color(0xFF9BEAFF));
          final bg = Color.lerp(
            (context.chessColors.isLight
                ? context.chessColors.panel
                : const Color(0xFF24262A)),
            activeFill,
            t,
          );
          final borderColor =
              result == null
                  ? Color.lerp(
                    context.chessColors.divider,
                    urgent
                        ? context.chessColors.error
                        : context.chessColors.accent,
                    t,
                  )!
                  : context.chessColors.divider;
          final textColor =
              result != null
                  ? context.chessColors.foreground.withValues(alpha: 0.92)
                  : Color.lerp(
                    (context.chessColors.isLight
                        ? context.chessColors.secondary
                        : const Color(0xFFC7CBD3)),
                    activeInk,
                    t,
                  );
          final textStyle = TextStyle(
            color: textColor,
            fontSize:
                compact
                    ? 14
                    : large
                    ? 20
                    : 18,
            fontWeight: compact ? FontWeight.w700 : FontWeight.w600,
            letterSpacing: compact ? null : -0.3,
            fontFeatures: const [FontFeature.tabularFigures()],
            height: 1.0,
          );
          final height =
              compact
                  ? 28.0
                  : large
                  ? 40.0
                  : 32.0;
          return Container(
            key: const Key('desktop-board-result-clock-capsule'),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(large ? 9 : 7),
              border: Border.all(color: borderColor),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (result != null)
                  Container(
                    key: const Key('desktop-board-result-status'),
                    width:
                        compact
                            ? 42
                            : large
                            ? 56
                            : 52,
                    height: height,
                    color: result.color,
                    alignment: Alignment.center,
                    child: Text(
                      result.label,
                      style: TextStyle(
                        // Result segments use saturated fills in both themes.
                        color: kWhiteColor,
                        fontSize:
                            compact
                                ? 10
                                : large
                                ? 13
                                : 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.15,
                        height: 1,
                      ),
                    ),
                  ),
                if (clockBuilder != null)
                  Container(
                    key: const Key('desktop-board-clock-segment'),
                    height: height,
                    constraints:
                        compact
                            ? const BoxConstraints(minWidth: 54, maxWidth: 66)
                            : BoxConstraints.tightFor(width: large ? 96 : 88),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    color: bg,
                    alignment: Alignment.center,
                    // Plain Text: a clock face counts down in place. The
                    // capsule's fill and border spring when the side to move
                    // flips; the digits stay calm.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: clockBuilder(textStyle),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
