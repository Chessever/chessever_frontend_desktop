import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/services/play/play_profile_repository.dart';
import 'package:chessever/theme/app_theme.dart';

/// Selectable time window for the chart's x-axis.
enum PlayRatingChartRange { last30Days, last90Days, last180Days, allTime }

extension PlayRatingChartRangeLabel on PlayRatingChartRange {
  String get label {
    switch (this) {
      case PlayRatingChartRange.last30Days:
        return '30D';
      case PlayRatingChartRange.last90Days:
        return '90D';
      case PlayRatingChartRange.last180Days:
        return '6M';
      case PlayRatingChartRange.allTime:
        return 'ALL';
    }
  }

  Duration? get window {
    switch (this) {
      case PlayRatingChartRange.last30Days:
        return const Duration(days: 30);
      case PlayRatingChartRange.last90Days:
        return const Duration(days: 90);
      case PlayRatingChartRange.last180Days:
        return const Duration(days: 180);
      case PlayRatingChartRange.allTime:
        return null;
    }
  }
}

/// Animated date-vs-Elo chart for a single rated ladder.
///
/// A plain line with one dot on the latest rating; the nearest point under
/// the cursor gets a guideline, a dot and a tooltip with its date, rating and
/// delta. The plot and the hover layer paint apart, so moving the cursor
/// never repaints (or rebuilds) the line.
class PlayRatingChart extends StatefulWidget {
  const PlayRatingChart({
    super.key,
    required this.points,
    required this.accent,
    this.range = PlayRatingChartRange.last90Days,
    this.showAxisLabels = true,
    this.axisFontFamily,
    this.height = 220,
  });

  final List<PlayRatingPoint> points;
  final Color accent;
  final PlayRatingChartRange range;
  final bool showAxisLabels;
  final String? axisFontFamily;
  final double height;

  @override
  State<PlayRatingChart> createState() => _PlayRatingChartState();
}

class _PlayRatingChartState extends State<PlayRatingChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  final ValueNotifier<double?> _hoverX = ValueNotifier<double?>(null);

  late List<PlayRatingPoint> _points = _windowedPoints();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant PlayRatingChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Compare by content, not identity: callers rebuild the list on every
    // build, and restarting the draw-in on each unrelated parent rebuild
    // made the line snap back and redraw mid-view.
    if (_samePoints(oldWidget.points, widget.points) &&
        oldWidget.range == widget.range) {
      return;
    }
    _points = _windowedPoints();
    _hoverX.value = null;
    if (!(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _controller.forward(from: 0);
    }
  }

  static bool _samePoints(List<PlayRatingPoint> a, List<PlayRatingPoint> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.playedAt != y.playedAt ||
          x.rating != y.rating ||
          x.delta != y.delta ||
          x.opponentElo != y.opponentElo ||
          x.score != y.score ||
          x.gameKey != y.gameKey) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _controller.dispose();
    _hoverX.dispose();
    super.dispose();
  }

  List<PlayRatingPoint> _windowedPoints() {
    final window = widget.range.window;
    if (window == null) return widget.points;
    final cutoff = DateTime.now().subtract(window);
    return widget.points.where((p) => !p.playedAt.isBefore(cutoff)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: MouseRegion(
        onHover: (event) => _hoverX.value = event.localPosition.dx,
        onExit: (_) => _hoverX.value = null,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.infinite,
            painter: _RatingPlotPainter(
              palette: context.chessColors,
              points: _points,
              accent: widget.accent,
              progress: _progress,
              showAxisLabels: widget.showAxisLabels,
              axisFontFamily: widget.axisFontFamily,
            ),
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size.infinite,
                painter: _RatingHoverPainter(
                  palette: context.chessColors,
                  points: _points,
                  accent: widget.accent,
                  hoverX: _hoverX,
                  fontFamily: widget.axisFontFamily,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Where the points sit in a chart of a given size. Both layers read it, so
/// the hover dot is always on the line.
class _RatingGeometry {
  factory _RatingGeometry(List<PlayRatingPoint> points, Size size) {
    final plot = Rect.fromLTRB(40, 10, size.width - 10, size.height - 26);
    var low = points.first.rating;
    var high = low;
    for (final point in points) {
      low = math.min(low, point.rating);
      high = math.max(high, point.rating);
    }
    // Round steps (2400, 2500, 2600), never the raw extremes.
    final spread = math.max(20, high - low);
    final step = const [
      10,
      20,
      50,
      100,
      200,
      500,
      1000,
    ].firstWhere((step) => spread / step <= 4, orElse: () => 1000);
    final bottom = (low / step).floor() * step;
    var top = (high / step).ceil() * step;
    if (top == bottom) top += step;
    return _RatingGeometry._(points, plot, bottom, top, step);
  }

  _RatingGeometry._(this.points, this.plot, this.low, this.high, this.step)
    : _first = points.first.playedAt.millisecondsSinceEpoch,
      _span = math.max(
        1,
        points.last.playedAt.millisecondsSinceEpoch -
            points.first.playedAt.millisecondsSinceEpoch,
      );

  final List<PlayRatingPoint> points;
  final Rect plot;
  final int low;
  final int high;
  final int step;
  final int _first;
  final int _span;

  double yOf(num rating) =>
      plot.bottom - plot.height * (rating - low) / (high - low);

  Offset at(int i) {
    final point = points[i];
    final x =
        points.length == 1
            ? plot.right
            : plot.left +
                plot.width *
                    (point.playedAt.millisecondsSinceEpoch - _first) /
                    _span;
    return Offset(x, yOf(point.rating));
  }

  DateTime dateAt(double fraction) => DateTime.fromMillisecondsSinceEpoch(
    _first + (_span * fraction).round(),
    isUtc: points.first.playedAt.isUtc,
  );

  /// Points are in date order, so the nearest one is a binary search away.
  int nearest(double x) {
    var lo = 0;
    var hi = points.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (at(mid).dx < x) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    if (lo > 0 && (at(lo - 1).dx - x).abs() <= (at(lo).dx - x).abs()) lo--;
    return lo;
  }
}

class _RatingPlotPainter extends CustomPainter {
  _RatingPlotPainter({
    required this.palette,
    required this.points,
    required this.accent,
    required this.progress,
    required this.showAxisLabels,
    required this.axisFontFamily,
  }) : super(repaint: progress);

  final ChessColors palette;
  final List<PlayRatingPoint> points;
  final Color accent;
  final Animation<double> progress;
  final bool showAxisLabels;
  final String? axisFontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) {
      final text = _label('No rated games yet.', size: 12);
      text.paint(
        canvas,
        size.center(Offset.zero).translate(-text.width / 2, -text.height / 2),
      );
      text.dispose();
      return;
    }
    final chart = _RatingGeometry(points, size);
    final plot = chart.plot;
    _paintAxes(canvas, chart);

    final line = Path()..moveTo(chart.at(0).dx, chart.at(0).dy);
    for (var i = 1; i < points.length; i++) {
      final point = chart.at(i);
      line.lineTo(point.dx, point.dy);
    }
    final fill =
        Path.from(line)
          ..lineTo(chart.at(points.length - 1).dx, plot.bottom)
          ..lineTo(chart.at(0).dx, plot.bottom)
          ..close();

    // The line draws in from the left: a clip, not a new path per frame.
    final shown = progress.value;
    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(0, 0, plot.left + (plot.width + 4) * shown, size.height),
    );
    canvas.drawPath(
      fill,
      Paint()
        ..shader = ui.Gradient.linear(plot.topLeft, plot.bottomLeft, [
          accent.withValues(alpha: 0.18),
          accent.withValues(alpha: 0),
        ]),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = accent
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();

    if (shown >= 0.98) {
      final last = chart.at(points.length - 1);
      canvas.drawCircle(last, 6, Paint()..color = palette.background);
      canvas.drawCircle(last, 4, Paint()..color = accent);
    }
  }

  void _paintAxes(Canvas canvas, _RatingGeometry chart) {
    final plot = chart.plot;
    final grid =
        Paint()
          ..color = palette.divider.withValues(alpha: 0.55)
          ..strokeWidth = 1;
    for (var value = chart.low; value <= chart.high; value += chart.step) {
      final y = chart.yOf(value);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      if (!showAxisLabels) continue;
      final text = _label('$value');
      text.paint(
        canvas,
        Offset(plot.left - text.width - 8, y - text.height / 2),
      );
      text.dispose();
    }
    if (!showAxisLabels) return;
    final first = points.first.playedAt;
    final last = points.last.playedAt;
    final sameYear = first.year == last.year;
    final steps =
        points.length > 1 && !sameYear ? (plot.width / 160).floor() : 1;
    String? previous;
    for (var i = 0; i <= math.max(1, steps); i++) {
      final t = i / math.max(1, steps);
      final date = chart.dateAt(t);
      final value =
          sameYear
              ? '${_months[date.month - 1]} ${date.day}'
              : '${_months[date.month - 1]} ${date.year}';
      if (value == previous) continue;
      previous = value;
      final text = _label(value);
      final x = plot.left + plot.width * t;
      text.paint(
        canvas,
        Offset(
          (x - text.width / 2).clamp(plot.left, plot.right - text.width),
          plot.bottom + 8,
        ),
      );
      text.dispose();
    }
  }

  TextPainter _label(String value, {double size = 11}) => TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        fontFamily: axisFontFamily,
        color: palette.hint,
        fontSize: size,
        fontWeight: FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  bool shouldRepaint(covariant _RatingPlotPainter old) =>
      old.palette != palette ||
      old.points != points ||
      old.axisFontFamily != axisFontFamily ||
      old.showAxisLabels != showAxisLabels ||
      old.accent != accent;
}

class _RatingHoverPainter extends CustomPainter {
  _RatingHoverPainter({
    required this.palette,
    required this.points,
    required this.accent,
    required this.hoverX,
    required this.fontFamily,
  }) : super(repaint: hoverX);

  final ChessColors palette;
  final List<PlayRatingPoint> points;
  final Color accent;
  final ValueNotifier<double?> hoverX;
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    final x = hoverX.value;
    if (x == null || points.isEmpty) return;
    final chart = _RatingGeometry(points, size);
    final index = chart.nearest(x);
    final at = chart.at(index);
    canvas.drawLine(
      Offset(at.dx, chart.plot.top),
      Offset(at.dx, chart.plot.bottom),
      Paint()
        ..color = palette.foreground.withValues(alpha: 0.18)
        ..strokeWidth = 1,
    );
    canvas.drawCircle(at, 6, Paint()..color = palette.background);
    canvas.drawCircle(at, 4, Paint()..color = accent);
    _paintTooltip(canvas, chart.plot, at, points[index]);
  }

  void _paintTooltip(
    Canvas canvas,
    Rect plot,
    Offset anchor,
    PlayRatingPoint point,
  ) {
    final date = point.playedAt;
    final deltaColor =
        point.delta > 0
            ? palette.statusGreen
            : point.delta < 0
            ? palette.error
            : palette.hint;
    final text = TextPainter(
      text: TextSpan(
        style: TextStyle(
          fontFamily: fontFamily,
          color: palette.foreground,
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        children: [
          TextSpan(text: '${point.rating}'),
          if (point.delta != 0)
            TextSpan(
              text: '  ${point.delta > 0 ? '+' : ''}${point.delta}',
              style: TextStyle(color: deltaColor, fontSize: 12),
            ),
          TextSpan(
            text: '\n${_months[date.month - 1]} ${date.day}, ${date.year}',
            style: TextStyle(
              color: palette.secondary,
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = text.width + 20;
    final height = text.height + 14;
    final left =
        anchor.dx + 12 + width > plot.right
            ? anchor.dx - width - 12
            : anchor.dx + 12;
    final top =
        (anchor.dy - height / 2)
            .clamp(plot.top, math.max(plot.top, plot.bottom - height))
            .toDouble();
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, width, height),
      const Radius.circular(8),
    );
    canvas.drawRRect(box, Paint()..color = palette.panel);
    canvas.drawRRect(
      box,
      Paint()
        ..color = palette.divider
        ..style = PaintingStyle.stroke,
    );
    text.paint(canvas, Offset(left + 10, top + 7));
    text.dispose();
  }

  @override
  bool shouldRepaint(covariant _RatingHoverPainter old) =>
      old.palette != palette ||
      old.points != points ||
      old.accent != accent ||
      old.fontFamily != fontFamily;
}
