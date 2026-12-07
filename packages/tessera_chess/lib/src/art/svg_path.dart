import 'dart:ui';

/// Parses SVG path data (`d` attributes) into a [Path].
///
/// Piece art is stored as SVG path strings so a designer can edit it in any
/// vector tool and the same data can drive a Canvas2D/WebGL renderer on the
/// web (`new Path2D(d)`). Supports M L H V C S Q T A Z, absolute and relative.
Path parseSvgPath(String d) {
  final path = Path();
  final tokens = _SvgTokenizer(d);
  var cmd = 0;
  var x = 0.0, y = 0.0; // current point
  var sx = 0.0, sy = 0.0; // subpath start
  var cx = 0.0, cy = 0.0; // last control point (for S/T)
  var lastCmd = 0;

  while (true) {
    final next = tokens.peekCommand();
    if (next != null) {
      cmd = next;
      tokens.skipCommand();
    } else if (!tokens.hasNumber) {
      break;
    } else if (cmd == 0) {
      throw FormatException('Path data must start with a command', d);
    }
    final rel = cmd >= 0x61; // lowercase
    final upper = rel ? cmd - 0x20 : cmd;
    switch (upper) {
      case 0x4D: // M
        x = (rel ? x : 0) + tokens.number();
        y = (rel ? y : 0) + tokens.number();
        path.moveTo(x, y);
        sx = x;
        sy = y;
        cx = x;
        cy = y;
        // Subsequent pairs after M are implicit L.
        cmd = rel ? 0x6C : 0x4C;
      case 0x4C: // L
        x = (rel ? x : 0) + tokens.number();
        y = (rel ? y : 0) + tokens.number();
        path.lineTo(x, y);
        cx = x;
        cy = y;
      case 0x48: // H
        x = (rel ? x : 0) + tokens.number();
        path.lineTo(x, y);
        cx = x;
        cy = y;
      case 0x56: // V
        y = (rel ? y : 0) + tokens.number();
        path.lineTo(x, y);
        cx = x;
        cy = y;
      case 0x43: // C
        final x1 = (rel ? x : 0) + tokens.number();
        final y1 = (rel ? y : 0) + tokens.number();
        final x2 = (rel ? x : 0) + tokens.number();
        final y2 = (rel ? y : 0) + tokens.number();
        x = (rel ? x : 0) + tokens.number();
        y = (rel ? y : 0) + tokens.number();
        path.cubicTo(x1, y1, x2, y2, x, y);
        cx = x2;
        cy = y2;
      case 0x53: // S
        final reflect = lastCmd == 0x43 || lastCmd == 0x53;
        final x1 = reflect ? 2 * x - cx : x;
        final y1 = reflect ? 2 * y - cy : y;
        final x2 = (rel ? x : 0) + tokens.number();
        final y2 = (rel ? y : 0) + tokens.number();
        x = (rel ? x : 0) + tokens.number();
        y = (rel ? y : 0) + tokens.number();
        path.cubicTo(x1, y1, x2, y2, x, y);
        cx = x2;
        cy = y2;
      case 0x51: // Q
        final x1 = (rel ? x : 0) + tokens.number();
        final y1 = (rel ? y : 0) + tokens.number();
        x = (rel ? x : 0) + tokens.number();
        y = (rel ? y : 0) + tokens.number();
        path.quadraticBezierTo(x1, y1, x, y);
        cx = x1;
        cy = y1;
      case 0x54: // T
        final reflect = lastCmd == 0x51 || lastCmd == 0x54;
        final x1 = reflect ? 2 * x - cx : x;
        final y1 = reflect ? 2 * y - cy : y;
        x = (rel ? x : 0) + tokens.number();
        y = (rel ? y : 0) + tokens.number();
        path.quadraticBezierTo(x1, y1, x, y);
        cx = x1;
        cy = y1;
      case 0x41: // A
        final rx = tokens.number();
        final ry = tokens.number();
        final rotation = tokens.number();
        final largeArc = tokens.flag();
        final sweep = tokens.flag();
        x = (rel ? x : 0) + tokens.number();
        y = (rel ? y : 0) + tokens.number();
        // SVG sweep-flag 1 is the positive-angle direction, which with y
        // pointing down is clockwise on screen: the same as Flutter's.
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx, ry),
          rotation: rotation,
          largeArc: largeArc,
          clockwise: sweep,
        );
        cx = x;
        cy = y;
      case 0x5A: // Z
        path.close();
        x = sx;
        y = sy;
        cx = x;
        cy = y;
      default:
        throw FormatException(
          'Unsupported path command',
          String.fromCharCode(cmd),
        );
    }
    lastCmd = upper;
    // Z takes no arguments, so a number after it would repeat it forever.
    if (upper == 0x5A && tokens.peekCommand() == null && tokens.hasNumber) {
      throw FormatException('Unexpected number after Z', d);
    }
  }
  return path;
}

final class _SvgTokenizer {
  _SvgTokenizer(this.s);

  final String s;
  int i = 0;

  void _skipSeparators() {
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x2C || c == 0x0A || c == 0x0D || c == 0x09) {
        i++;
      } else {
        break;
      }
    }
  }

  int? peekCommand() {
    _skipSeparators();
    if (i >= s.length) return null;
    final c = s.codeUnitAt(i);
    final isLetter = (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);
    // 'e'/'E' only appear inside numbers, which number() consumes whole.
    return isLetter ? c : null;
  }

  void skipCommand() => i++;

  bool get hasNumber {
    _skipSeparators();
    if (i >= s.length) return false;
    final c = s.codeUnitAt(i);
    return (c >= 0x30 && c <= 0x39) || c == 0x2D || c == 0x2B || c == 0x2E;
  }

  bool flag() {
    _skipSeparators();
    final c = s.codeUnitAt(i++);
    if (c != 0x30 && c != 0x31) throw FormatException('Bad arc flag', s, i);
    return c == 0x31;
  }

  double number() {
    _skipSeparators();
    final start = i;
    if (i < s.length && (s.codeUnitAt(i) == 0x2D || s.codeUnitAt(i) == 0x2B)) {
      i++;
    }
    var seenDot = false;
    var seenExp = false;
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c >= 0x30 && c <= 0x39) {
        i++;
      } else if (c == 0x2E && !seenDot && !seenExp) {
        seenDot = true;
        i++;
      } else if ((c == 0x65 || c == 0x45) && !seenExp) {
        seenExp = true;
        i++;
        if (i < s.length &&
            (s.codeUnitAt(i) == 0x2D || s.codeUnitAt(i) == 0x2B)) {
          i++;
        }
      } else {
        break;
      }
    }
    if (start == i) throw FormatException('Expected a number', s, i);
    return double.parse(s.substring(start, i));
  }
}
