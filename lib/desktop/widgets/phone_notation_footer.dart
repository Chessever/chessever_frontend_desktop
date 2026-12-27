import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/services/engine/game_analysis_report.dart'
    show GameReportState, GameReportStatus;
import 'package:chessever/theme/app_theme.dart';

/// The phone app's notation footer buttons (`notation_footer_actions.dart`,
/// stable 40.5.12): one width for Report and Like so they read as an even
/// pair, whatever their labels say.
const double kPhoneNotationFooterButtonWidth = 140;
const double kPhoneNotationFooterButtonHeight = 44;
const double kPhoneNotationFooterGap = 10;
const double _kFooterRadius = 12;

/// The count heart's width inside the Like button, as in the phone app.
const double kPhoneNotationLikeHeartSize = 30;

/// The width each of [count] footer buttons takes in [maxWidth]: the phone
/// app's 140, less on a phone too narrow for the pair.
@visibleForTesting
double phoneNotationFooterButtonWidth({
  required double maxWidth,
  required int count,
}) {
  if (count <= 0 || !maxWidth.isFinite) {
    return kPhoneNotationFooterButtonWidth;
  }
  final share = (maxWidth - kPhoneNotationFooterGap * (count - 1)) / count;
  return math.max(0, math.min(kPhoneNotationFooterButtonWidth, share));
}

/// Report and Like under the last move, side by side and centred as one
/// unit, inside the notation's scroll, as in the phone app. Either may be
/// absent; a lone button stays centred.
class PhoneNotationFooterActions extends StatelessWidget {
  const PhoneNotationFooterActions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return Padding(
      key: const ValueKey('phone-notation-actions'),
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = phoneNotationFooterButtonWidth(
            maxWidth: constraints.maxWidth,
            count: children.length,
          );
          return _PhoneNotationFooterWidth(
            width: width,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(width: kPhoneNotationFooterGap),
                  children[i],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PhoneNotationFooterWidth extends InheritedWidget {
  const _PhoneNotationFooterWidth({required this.width, required super.child});

  final double width;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_PhoneNotationFooterWidth>()
          ?.width ??
      kPhoneNotationFooterButtonWidth;

  @override
  bool updateShouldNotify(_PhoneNotationFooterWidth oldWidget) =>
      oldWidget.width != width;
}

/// The shared shell of a footer button: a recessed tonal surface, an icon
/// and a short label. State shows through the border tone, the icon and,
/// for the report, a progress fill.
class PhoneNotationFooterButton extends StatelessWidget {
  const PhoneNotationFooterButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.dimmed = false,
    this.borderColor,
    this.background,
    this.fill,
    this.semanticsLabel,
    this.semanticsValue,
    this.semanticsHint,
    this.toggled,
  });

  final Widget icon;
  final String label;

  /// Null while the action cannot take a tap (a like being saved).
  final VoidCallback? onTap;

  /// The unavailable look.
  final bool dimmed;
  final Color? borderColor;

  /// Tint over the surface, for an action whose panel is open.
  final Color? background;

  /// Painted under the label, clipped to the button (the report's progress).
  final Widget? fill;
  final String? semanticsLabel;
  final String? semanticsValue;
  final String? semanticsHint;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(_kFooterRadius);
    return Semantics(
      button: true,
      enabled: onTap != null,
      toggled: toggled,
      label: semanticsLabel ?? label,
      value: semanticsValue,
      hint: semanticsHint,
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: _PhoneNotationFooterWidth.of(context),
        height: kPhoneNotationFooterButtonHeight,
        child: FTheme(
          data: context.chessColors.forui,
          child: FTappable(
            onPress: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color:
                    dimmed
                        ? context.chessColors.hover.withValues(alpha: 0.5)
                        : background == null
                        ? context.chessColors.hover
                        : Color.alphaBlend(
                          background!,
                          context.chessColors.hover,
                        ),
                borderRadius: radius,
                border: Border.all(
                  color: borderColor ?? context.chessColors.divider,
                ),
              ),
              child: Stack(
                children: [
                  if (fill != null)
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(_kFooterRadius - 1),
                        child: fill,
                      ),
                    ),
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          icon,
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color:
                                    dimmed
                                        ? context.chessColors.tertiary
                                        : context.chessColors.foreground,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Report, beside Like under the notation: the phone app's
/// `GameAnalysisButton`. The label stays "Report" so the pair keeps an even
/// width; the state reads from the icon, the border and, mid-run, the
/// progress fill and a percentage. A tap shows or hides the report in the
/// engine strip, through the board's own premium rules.
class PhoneGameReportButton extends StatelessWidget {
  const PhoneGameReportButton({
    super.key,
    required this.state,
    required this.selected,
    this.desktop = false,
    required this.onTap,
  });

  /// The engine panel's report run, when it has one for this game.
  final ValueListenable<GameReportState> state;

  /// Whether the report is open in the engine strip.
  final bool selected;
  final bool desktop;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: state,
    builder: (context, report, _) {
      final running = report.isRunning;
      final completed = report.status == GameReportStatus.completed;
      final retry =
          report.status == GameReportStatus.failed ||
          report.status == GameReportStatus.cancelled;
      final progress = report.progress.clamp(0.0, 1.0);
      final percentage = (progress * 100).round();
      final enabled = onTap != null;
      return PhoneNotationFooterButton(
        key: const ValueKey('board-report'),
        onTap: onTap,
        dimmed: !enabled,
        toggled: selected,
        label:
            running
                ? 'Report $percentage%'
                : !desktop
                ? 'Report'
                : selected
                ? 'Hide report'
                : retry
                ? 'Retry report'
                : completed
                ? 'View report'
                : 'Game report',
        semanticsLabel:
            selected
                ? 'Hide report'
                : running
                ? 'Report'
                : retry
                ? 'Retry report'
                : completed
                ? 'Show report'
                : 'Generate report',
        semanticsValue: running ? '$percentage percent' : null,
        background:
            selected && !running
                ? context.chessColors.accent.withValues(alpha: .1)
                : null,
        borderColor:
            completed
                ? const Color(0xFF28833A)
                : running || selected
                ? context.chessColors.accent.withValues(alpha: 0.7)
                : null,
        fill:
            running
                ? Align(
                  alignment: Alignment.centerLeft,
                  child: AnimatedFractionallySizedBox(
                    // The same movement as the panel's own bar.
                    duration: const Duration(milliseconds: 200),
                    widthFactor: progress,
                    heightFactor: 1,
                    child: ColoredBox(
                      color: context.chessColors.accent.withValues(alpha: 0.16),
                    ),
                  ),
                )
                : null,
        icon: Icon(
          completed
              ? FIcons.circleCheck
              : retry
              ? FIcons.refreshCw
              : FIcons.chartColumn,
          size: 19,
          color:
              !enabled
                  ? context.chessColors.muted
                  : completed
                  ? context.chessColors.success
                  : context.chessColors.accent,
        ),
      );
    },
  );
}

/// A heart holding a like count, as the phone app's footer Like draws it:
/// a solid body (red once liked) with the count in white, fitted inside the
/// heart's round upper half.
class PhoneLikeCountHeart extends StatelessWidget {
  const PhoneLikeCountHeart({
    super.key,
    required this.label,
    this.size = kPhoneNotationLikeHeartSize,
    this.fill,
  });

  /// The count, already shortened ("7", "1.2K").
  final String label;
  final double size;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final width = size;
    final height = size * 0.9;
    return IgnorePointer(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _HeartPainter(fill ?? const Color(0xE00C0C0E)),
          child: Align(
            alignment: const Alignment(0, -0.22),
            child: SizedBox(
              width: width * 0.54,
              height: height * 0.4,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 13,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                    letterSpacing: -0.2,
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

class _HeartPainter extends CustomPainter {
  const _HeartPainter(this.fill);

  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Two lobes meeting in a notch at the top, a point at the bottom.
    final path =
        Path()
          ..moveTo(w * 0.5, h * 0.98)
          ..cubicTo(w * 0.18, h * 0.74, 0, h * 0.52, 0, h * 0.3)
          ..cubicTo(0, h * 0.12, w * 0.14, 0, w * 0.29, 0)
          ..cubicTo(w * 0.39, 0, w * 0.46, h * 0.06, w * 0.5, h * 0.15)
          ..cubicTo(w * 0.54, h * 0.06, w * 0.61, 0, w * 0.71, 0)
          ..cubicTo(w * 0.86, 0, w, h * 0.12, w, h * 0.3)
          ..cubicTo(w, h * 0.52, w * 0.82, h * 0.74, w * 0.5, h * 0.98)
          ..close();
    canvas.drawPath(path, Paint()..color = fill);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = kWhiteColor.withValues(alpha: 0.28),
    );
  }

  @override
  bool shouldRepaint(covariant _HeartPainter oldDelegate) =>
      oldDelegate.fill != fill;
}
