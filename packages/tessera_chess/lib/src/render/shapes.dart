import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../core/position.dart';

/// An annotation drawn over the board.
@immutable
sealed class TesseraShape {
  const TesseraShape({this.color = 0});

  /// Index into the board theme's `arrows` palette.
  final int color;
}

/// An arrow between two squares. Knight jumps bend around a rounded corner.
final class TesseraArrow extends TesseraShape {
  const TesseraArrow(this.from, this.to, {super.color});

  final int from;
  final int to;

  @override
  bool operator ==(Object other) =>
      other is TesseraArrow &&
      other.from == from &&
      other.to == to &&
      other.color == color;

  @override
  int get hashCode => Object.hash(from, to, color);
}

/// A hand-drawn ring around a square.
final class TesseraRing extends TesseraShape {
  const TesseraRing(this.square, {super.color});

  final int square;

  @override
  bool operator ==(Object other) =>
      other is TesseraRing && other.square == square && other.color == color;

  @override
  int get hashCode => Object.hash(square, color);
}

bool _isKnightJump(int a, int b) {
  final df = (TesseraSquare.file(a) - TesseraSquare.file(b)).abs();
  final dr = (TesseraSquare.rank(a) - TesseraSquare.rank(b)).abs();
  return (df == 1 && dr == 2) || (df == 2 && dr == 1);
}

/// Builds the filled outline of an arrow from [a] to [b] (square centers),
/// tapering from a thin tail to a swept-back head. [progress] grows it from
/// the tail (0..1) for draw-on animation.
Path arrowPath(
  Offset a,
  Offset b,
  double sq, {
  bool bend = false,
  double progress = 1,
}) {
  // Centerline as a polyline. Knight arrows travel the long leg first and
  // round the corner, the way a hand would draw them.
  final line = <Offset>[];
  if (bend) {
    final dx = (b.dx - a.dx).abs();
    final dy = (b.dy - a.dy).abs();
    final corner = dx > dy ? Offset(b.dx, a.dy) : Offset(a.dx, b.dy);
    final r = sq * 0.4;
    final inDir = _unit(corner - a);
    final outDir = _unit(b - corner);
    final p0 = corner - inDir * r;
    final p1 = corner + outDir * r;
    line.add(a);
    line.add(p0);
    for (var i = 1; i < 8; i++) {
      final t = i / 8;
      final u = 1 - t;
      line.add(p0 * (u * u) + corner * (2 * u * t) + p1 * (t * t));
    }
    line.add(p1);
    line.add(b);
  } else {
    line
      ..add(a)
      ..add(b);
  }

  // Cumulative lengths.
  final cum = <double>[0];
  for (var i = 1; i < line.length; i++) {
    cum.add(cum.last + (line[i] - line[i - 1]).distance);
  }
  final total = cum.last;
  final start = sq * 0.14;
  final tip = (total - sq * 0.12) * progress.clamp(0.0, 1.0);
  final headLength = math.min(sq * 0.42, (tip - start) * 0.6);
  final headBase = tip - headLength;
  if (headBase <= start) return Path();

  Offset at(double s) {
    for (var i = 1; i < line.length; i++) {
      if (s <= cum[i] || i == line.length - 1) {
        final seg = cum[i] - cum[i - 1];
        final t = seg == 0 ? 0.0 : ((s - cum[i - 1]) / seg).clamp(0.0, 1.0);
        return Offset.lerp(line[i - 1], line[i], t)!;
      }
    }
    return line.last;
  }

  Offset dirAt(double s) {
    final eps = sq * 0.02;
    return _unit(at(math.min(s + eps, total)) - at(math.max(s - eps, 0)));
  }

  final w0 = sq * 0.045; // tail half-width
  final w1 = sq * 0.088; // half-width where the head begins
  final headHalf = sq * 0.25;
  const samples = 18;
  final left = <Offset>[];
  final right = <Offset>[];
  for (var i = 0; i <= samples; i++) {
    final s = start + (headBase - start) * i / samples;
    final t = i / samples;
    final w = w0 + (w1 - w0) * (t * t * (3 - 2 * t));
    final p = at(s);
    final n = _normal(dirAt(s));
    left.add(p + n * w);
    right.add(p - n * w);
  }

  final baseP = at(headBase);
  final dir = dirAt(headBase);
  final n = _normal(dir);
  final tipP = at(tip);
  final sweep = dir * (sq * 0.07);

  final path = Path()..moveTo(left.first.dx, left.first.dy);
  for (final p in left.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  final barbL = baseP + n * headHalf - sweep;
  final barbR = baseP - n * headHalf - sweep;
  path
    ..lineTo(barbL.dx, barbL.dy)
    ..lineTo(tipP.dx, tipP.dy)
    ..lineTo(barbR.dx, barbR.dy);
  for (final p in right.reversed) {
    path.lineTo(p.dx, p.dy);
  }
  // Round tail.
  final tailDir = dirAt(start);
  path.arcToPoint(
    left.first,
    radius: Radius.circular(w0),
    clockwise: _cross(tailDir, left.first - right.first) > 0,
  );
  path.close();
  return path;
}

/// Builds an open ink ring around [center]: not quite closed, ends tapered,
/// starting at an angle derived from the square so every ring differs but a
/// ring never jumps between frames.
Path ringPath(Offset center, double sq, int square, {double progress = 1}) {
  final seed = math.sin(square * 12.9898) * 43758.5453;
  final start = (seed - seed.floorToDouble()) * math.pi * 2;
  final sweep = math.pi * 2 * 0.93 * progress.clamp(0.0, 1.0);
  final r = sq * 0.43;
  final w = sq * 0.04;
  const samples = 40;
  final outer = <Offset>[];
  final inner = <Offset>[];
  for (var i = 0; i <= samples; i++) {
    final t = i / samples;
    final a = start + sweep * t;
    // Slightly elliptical, like a ring drawn in one quick stroke.
    final rr = r * (1 + 0.025 * math.sin(a * 2 + start));
    final taper = math.sqrt(math.min(1, math.min(t, 1 - t) / 0.14));
    final half = w * (0.25 + 0.75 * taper);
    final dir = Offset(math.cos(a), math.sin(a));
    outer.add(center + dir * (rr + half));
    inner.add(center + dir * (rr - half));
  }
  final path = Path()..moveTo(outer.first.dx, outer.first.dy);
  for (final p in outer.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  for (final p in inner.reversed) {
    path.lineTo(p.dx, p.dy);
  }
  return path..close();
}

/// Whether an arrow between these squares bends.
bool arrowBends(TesseraArrow arrow) => _isKnightJump(arrow.from, arrow.to);

Offset _unit(Offset o) {
  final d = o.distance;
  return d == 0 ? Offset.zero : o / d;
}

Offset _normal(Offset dir) => Offset(-dir.dy, dir.dx);

double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;
