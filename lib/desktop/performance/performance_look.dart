import 'dart:math' as math;

import 'package:chessever/screens/standings/performance/performance_event.dart'
    show performanceEventForms;
import 'package:chessever/screens/standings/performance/performance_story.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:flutter/material.dart';

/// The small shared pieces of the performance card.

const performanceGold = Color(0xFFF0C244);
const performanceSilver = Color(0xFFCDD6DE);
const performanceBronze = Color(0xFFE0A070);
const performanceGreen = Color(0xFF4FD07A);

extension PerformanceToneColors on PerformanceTone {
  /// The color of the result, as ink and as a fill.
  Color ink(BuildContext context) {
    final colors = context.chessColors;
    return switch (this) {
      PerformanceTone.gold =>
        colors.isLight ? const Color(0xFF8A6400) : performanceGold,
      PerformanceTone.silver =>
        colors.isLight ? const Color(0xFF4A5A68) : performanceSilver,
      PerformanceTone.bronze =>
        colors.isLight ? const Color(0xFF8F4D17) : performanceBronze,
      PerformanceTone.win =>
        colors.isLight ? const Color(0xFF00702F) : performanceGreen,
      PerformanceTone.none => colors.foreground,
    };
  }

  /// Text on that fill.
  Color onInk(BuildContext context) {
    final colors = context.chessColors;
    if (this == PerformanceTone.none) return colors.background;
    if (colors.isLight) return Colors.white;
    return switch (this) {
      PerformanceTone.gold => const Color(0xFF221A00),
      PerformanceTone.silver => const Color(0xFF12181D),
      PerformanceTone.bronze => const Color(0xFF231000),
      _ => const Color(0xFF04160A),
    };
  }
}

/// The chip of a place on the path: 1st, 2nd and 3rd have their own colors.
(Color, Color)? performancePlaceColors(
  BuildContext context,
  int place,
) => switch (place) {
  1 => (performanceGold, const Color(0xFF221A00)),
  2 => (
    context.chessColors.isLight ? const Color(0xFFB4C1CC) : performanceSilver,
    const Color(0xFF12181D),
  ),
  3 => (performanceBronze, const Color(0xFF231000)),
  _ => null,
};

const performanceFigures = [FontFeature.tabularFigures()];

/// [style] as a [Text] here draws it, for measuring.
TextStyle performanceDrawnStyle(BuildContext context, TextStyle style) {
  final drawn = DefaultTextStyle.of(context).style.merge(style);
  return MediaQuery.boldTextOf(context)
      ? drawn.copyWith(fontWeight: FontWeight.bold)
      : drawn;
}

double performanceTextWidth(
  BuildContext context,
  String text,
  TextStyle style,
) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: performanceDrawnStyle(context, style)),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// White or black for the pieces, the score inside.
class PerformanceDisc extends StatelessWidget {
  const PerformanceDisc(this.game, {super.key, required this.size});

  final PerformanceGame game;
  final double size;

  @override
  Widget build(BuildContext context) {
    final white = game.isWhite;
    final colors = context.chessColors;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: white ? Colors.white : Colors.black,
        border:
            white
                ? (colors.isLight
                    ? Border.all(color: colors.tertiary, width: 1.1)
                    : null)
                : colors.isLight
                ? null
                : Border.all(
                  color: Colors.white.withValues(alpha: .32),
                  width: 1.1,
                ),
      ),
      child:
          game.isPlaying
              ? Container(
                width: size * .32,
                height: size * .32,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.accent,
                ),
              )
              : Padding(
                padding: EdgeInsets.all(size * .1),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    game.score == null ? '–' : game.label,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      fontSize: size * .54,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      color: white ? Colors.black : Colors.white,
                    ),
                  ),
                ),
              ),
    );
  }
}

class PerformanceFlag extends StatelessWidget {
  const PerformanceFlag(this.federation, {super.key, required this.height});

  final String federation;
  final double height;

  @override
  Widget build(BuildContext context) =>
      federation.trim().isEmpty
          ? SizedBox(width: height * 1.4, height: height)
          : FederationFlag(
            federation: federation,
            height: height,
            width: height * 1.4,
            borderRadius: BorderRadius.circular(2),
          );
}

/// One line that gets a little smaller before anything is cut.
class PerformanceSnug extends StatelessWidget {
  const PerformanceSnug(
    this.text, {
    super.key,
    required this.style,
    this.minScale = .7,
  });

  final String text;
  final TextStyle style;
  final double minScale;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = performanceTextWidth(context, text, style);
      final scale =
          box.hasBoundedWidth && wide > box.maxWidth
              ? math.max(minScale, box.maxWidth / wide)
              : 1.0;
      return Text(
        text,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: style.copyWith(fontSize: (style.fontSize ?? 14) * scale),
      );
    },
  );
}

/// "GM Praggnanandhaa 2728" on one line: the type gets a little smaller
/// before anything is cut.
class PerformanceName extends StatelessWidget {
  const PerformanceName({
    super.key,
    required this.title,
    required this.name,
    this.rating,
    required this.style,
    this.minScale = .8,
  });

  final String? title;
  final String name;
  final int? rating;
  final TextStyle style;
  final double minScale;

  @override
  Widget build(BuildContext context) {
    final drawn = performanceDrawnStyle(context, style);
    final colors = context.chessColors;
    TextSpan span(double scale) {
      final size = drawn.fontSize! * scale;
      return TextSpan(
        style: drawn.copyWith(fontSize: size),
        children: [
          if ((title ?? '').isNotEmpty)
            TextSpan(
              text: '$title ',
              style: TextStyle(color: colors.highlight),
            ),
          TextSpan(text: name),
          if ((rating ?? 0) > 0)
            TextSpan(
              text: '\u2002$rating',
              style: TextStyle(
                fontSize: size * .87,
                fontWeight: FontWeight.w500,
                color: colors.secondary,
              ),
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        var scale = 1.0;
        if (box.hasBoundedWidth) {
          final painter = TextPainter(
            textDirection: TextDirection.ltr,
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 1,
          );
          while (scale > minScale) {
            painter
              ..text = span(scale)
              ..layout();
            if (painter.width <= box.maxWidth) break;
            scale -= .04;
          }
          painter.dispose();
        }
        return Text.rich(
          span(scale),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
        );
      },
    );
  }
}

/// The ways to say a name, longest first: "Suyarov, Mukhammadzokhid",
/// "Suyarov, M.", "Suyarov".
List<String> performanceNameForms(String name) {
  final comma = name.indexOf(',');
  if (comma <= 0) return [name];
  final last = name.substring(0, comma).trim();
  final firsts = [
    for (final part in name.substring(comma + 1).split(RegExp(r'[\s-]+')))
      if (part.isNotEmpty) part[0].toUpperCase(),
  ];
  return {
    name,
    if (firsts.isNotEmpty) '$last, ${firsts.join('. ')}.',
    if (firsts.length > 1) '$last, ${firsts.first}.',
    last,
  }.toList();
}

/// The event's name on one line: a long one is said shorter, not cut.
class PerformanceEventLine extends StatelessWidget {
  const PerformanceEventLine(
    this.name, {
    super.key,
    required this.style,
    this.orNothing = false,
  });

  final String name;
  final TextStyle style;

  /// Where not even the shortest wording fits, nothing stands.
  final bool orNothing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final forms = performanceEventForms(name);
      if (forms.isEmpty ||
          orNothing &&
              performanceTextWidth(context, forms.last, style) * .8 >
                  box.maxWidth) {
        return const SizedBox.shrink();
      }
      return Semantics(
        label: forms.first,
        excludeSemantics: true,
        child: PerformanceSnug(
          forms.firstWhere(
            (form) =>
                performanceTextWidth(context, form, style) * .92 <=
                box.maxWidth,
            orElse: () => forms.last,
          ),
          minScale: .8,
          style: style,
        ),
      );
    },
  );
}

/// "Durarbayli, Vasif" and "Vasif Durarbayli" → "DV".
String performanceInitials(String name) {
  final parts =
      name.contains(',')
          ? name.split(',')
          : name.trim().split(RegExp(r'\s+')).reversed.toList();
  return [
    for (final part in parts.take(2))
      if (part.trim().isNotEmpty) part.trim()[0].toUpperCase(),
  ].join();
}

/// The two lines at the top: the answer in the color of the result, then what
/// it is measured against. Both lines share one size, and the wording gives
/// way before the type gets small.
class PerformanceHeadlineText extends StatelessWidget {
  const PerformanceHeadlineText({
    super.key,
    required this.headline,
    required this.tone,
    this.size = 24,
    this.smallest = 17,
    this.quiet,
  });

  final PerformanceHeadline headline;
  final Color tone;
  final double size;
  final double smallest;
  final Color? quiet;

  @override
  Widget build(BuildContext context) {
    final style = performanceDrawnStyle(
      context,
      TextStyle(
        fontWeight: FontWeight.w700,
        height: 1.17,
        letterSpacing: -size * .018,
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          textDirection: TextDirection.ltr,
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        );
        double width(String text, double size) {
          painter
            ..text = TextSpan(text: text, style: style.copyWith(fontSize: size))
            ..layout();
          return painter.width;
        }

        // The full wording at a size that still reads as a headline, else the
        // shorter one.
        String choose(List<String> lines) => lines.firstWhere(
          (line) => width(line, size * .81) <= box.maxWidth,
          orElse: () => lines.last,
        );
        final first = choose(headline.first);
        final second = choose(headline.second);
        var fit = size;
        while (fit > smallest &&
            (width(first, fit) > box.maxWidth ||
                width(second, fit) > box.maxWidth)) {
          fit -= .5;
        }
        painter.dispose();
        return Semantics(
          header: true,
          label: '$first $second',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (text, color) in [
                (first, tone),
                (second, quiet ?? context.chessColors.metadata),
              ])
                Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.copyWith(fontSize: fit, color: color),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Where a place stands across the lane: 1st at the left. The front of the
/// field gets more room, since there one place is worth more.
double Function(int place) performanceLane(
  Iterable<int> places, {
  required double from,
  required double to,
  int least = 46,
}) {
  final most = places.fold(least, math.max);
  final best = places.fold(most, math.min);
  final power = math.min(1.0, .5 + .8 * best / most);
  final span = math.pow(most, power) - 1;
  return (place) => from + (to - from) * (math.pow(place, power) - 1) / span;
}

/// One line through all places: straight down through a round, across between
/// two of them.
class PerformancePathPainter extends CustomPainter {
  const PerformancePathPainter({
    required this.points,
    required this.color,
    required this.stroke,
    this.turns = const [],
    this.bend = 0,
    this.tail = 0,
  });

  final List<Offset> points;
  final Color color;
  final double stroke;

  /// Where each round begins, the height at which the line goes across. Without
  /// them it bends softly all the way, for rows too low to stand in.
  final List<double> turns;

  /// How far above and below that height a turn reaches.
  final double bend;

  /// Dots after the last place: the event goes on.
  final double tail;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final paint =
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final from = points[i - 1].dx, to = points[i].dx;
      if (turns.isEmpty) {
        final a = points[i - 1].dy, b = points[i].dy, reach = (b - a) * .55;
        path.cubicTo(from, a + reach, to, b - reach, to, b);
        continue;
      }
      final y = turns[i - 1];
      if ((to - from).abs() < .5) continue;
      path.lineTo(from, y - bend);
      if ((to - from).abs() < bend * 2.4) {
        path.cubicTo(from, y, to, y, to, y + bend);
      } else {
        final side = to > from ? bend : -bend;
        path
          ..quadraticBezierTo(from, y, from + side, y)
          ..lineTo(to - side, y)
          ..quadraticBezierTo(to, y, to, y + bend);
      }
    }
    path.lineTo(points.last.dx, points.last.dy);
    canvas.drawPath(path, paint);
    if (tail <= 0) return;
    final from = points.last;
    for (var d = 0.0; d <= tail; d += stroke * 3) {
      canvas.drawCircle(
        Offset(from.dx, from.dy + 26 * stroke / 2.5 + d),
        stroke / 2,
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(PerformancePathPainter old) =>
      old.color != color ||
      old.stroke != stroke ||
      old.tail != tail ||
      old.bend != bend ||
      old.points.length != points.length ||
      [
        for (var i = 0; i < points.length; i++) old.points[i] != points[i],
      ].any((changed) => changed);
}
