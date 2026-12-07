import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/animation.dart' show Curves;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../art/board_theme.dart';
import '../art/images.dart';
import '../art/motion.dart';
import '../art/paper.dart';
import '../art/piece_set.dart';
import '../core/diff.dart';
import '../core/position.dart';
import '../fx/shaders.dart';
import 'paper_marks.dart';
import 'shapes.dart';
import 'surface.dart';

/// Something a position change did, for sound and haptics.
enum TesseraBoardEvent { move, capture, castle, promotion, check }

/// Renders a whole chessboard: surface, highlights, pieces, shapes and
/// effects, from a single render object.
///
/// It is its own repaint boundary, so a clock ticking in the card around it
/// never re-records the board, and it animates itself through frame
/// callbacks: no AnimationController, Ticker or widget rebuild per frame,
/// and no frames at all once everything has settled.
class RenderTesseraBoard extends RenderBox {
  RenderTesseraBoard({
    required TesseraPosition position,
    required TesseraSide orientation,
    required TesseraTheme theme,
    required double devicePixelRatio,
    TesseraMove? lastMove,
    int? checkSquare,
    double borderRadius = 0,
    bool coordinates = false,
    double animationSpeed = 1,
    List<TesseraShape> shapes = const [],
    TesseraEffects effects = TesseraEffects.none,
    Map<int, Color> squareTints = const {},
    Map<int, double> pieceRotations = const {},
    this.onEvent,
  }) : _position = position,
       _orientation = orientation,
       _theme = theme,
       _dpr = devicePixelRatio,
       _lastMove = lastMove,
       _checkSquare = checkSquare,
       _borderRadius = borderRadius,
       _coordinates = coordinates,
       _animationSpeed = animationSpeed,
       _shapes = shapes,
       _effects = effects,
       _squareTints = squareTints,
       _pieceRotations = pieceRotations;

  /// Bumped by every change that alters what a still board looks like. A
  /// static effect scene is reused only while this stays the same.
  int _contentVersion = 0;

  void _changed() {
    _contentVersion++;
    markNeedsPaint();
  }

  // ---------------------------------------------------------------- config

  TesseraPosition _position;
  TesseraPosition get position => _position;
  set position(TesseraPosition value) {
    // Equality, not identity: the FEN intern cache can hand back a new but
    // equal object after eviction, and that must not replay a move.
    if (value == _position) return;
    final old = _position;
    _position = value;

    // A drag cannot outlive the piece it holds.
    final drag = _dragSquare;
    if (drag != null && value[drag] != old[drag]) _cancelDrag();

    // A dissolve snapshot taken of a square this update changed would paint
    // the old board back over the new one.
    _fx.removeWhere((f) {
      final stale = f.mode == 3 && value[f.square] != old[f.square];
      if (stale) f.dispose();
      return stale;
    });
    // So would a landing or a promotion still running on such a square
    // (stepping back during the new queen's rise, say). A landing's tilt is
    // read first, so a piece leaving mid-sway starts its flight from it.
    for (final l in _landings) {
      if (value[l.square] != old[l.square]) {
        _leavingTurn[l.square] = _landingTurn(l, l.progress(_now));
      }
    }
    _landings.removeWhere((f) => value[f.square] != old[f.square]);
    _promos.removeWhere((f) => value[f.square] != old[f.square]);

    // A picker whose pawn this update moved or removed has nothing to ask.
    final open = _promotion;
    if (open != null && value[open.from] != old[open.from]) {
      _promotion = null;
      _promotionHover = null;
    }
    markNeedsSemanticsUpdate();

    final diff = diffPositions(old, value);
    if (_hasPainted && _animationSpeed > 0 && diff.isAnimatable) {
      _animate(old, value, diff);
    } else {
      _clearMotion();
    }
    // Only collected for a listener; otherwise they would wait and fire, stale,
    // the first time one is attached.
    _pendingEvents =
        onEvent != null && !diff.isEmpty && diff.isAnimatable
            ? _classify(diff)
            : null;
    _scheduleEvents();
    _changed();
  }

  TesseraSide _orientation;
  TesseraSide get orientation => _orientation;
  set orientation(TesseraSide value) {
    if (value == _orientation) return;
    _orientation = value;
    // Every stored flight and snapshot is in the old orientation. A drag is
    // not: its point is where the pointer is, so it carries on, and the
    // widget that owns the press never has to learn it was cancelled.
    _clearMotion();
    _changed();
  }

  TesseraTheme _theme;
  TesseraTheme get theme => _theme;
  set theme(TesseraTheme value) {
    if (value == _theme) return;
    _theme = value;
    _changed();
  }

  double _dpr;
  set devicePixelRatio(double value) {
    if (value == _dpr) return;
    _dpr = value;
    _changed();
  }

  TesseraMove? _lastMove;
  set lastMove(TesseraMove? value) {
    if (value == _lastMove) return;
    _lastMove = value;
    // On paper, the destination's corner turns down once its piece lands.
    _earStart =
        value != null && _paper && _hasPainted && _animationSpeed > 0
            ? -1
            : null;
    if (_earStart != null) _requestFrame();
    markNeedsSemanticsUpdate();
    _changed();
  }

  int? _checkSquare;
  set checkSquare(int? value) {
    if (value == _checkSquare) return;
    _checkSquare = value;
    markNeedsSemanticsUpdate();
    // A tremor belongs to the king it shook; a new check replaces it.
    _fx.removeWhere((f) {
      final stale = f.mode == 2;
      if (stale) f.dispose();
      return stale;
    });
    // On paper the king's tile is cut open instead, once the move has
    // landed.
    _cutStart =
        value != null && _paper && _hasPainted && _animationSpeed > 0
            ? -1
            : null;
    if (_cutStart != null) _requestFrame();
    if (value != null &&
        _hasPainted &&
        _effects.tremor &&
        _fxReady &&
        !_paper) {
      // Starts after the move that gave check has landed.
      _fx.add(
        _FxRun(
          mode: 2,
          square: value,
          start: -1,
          delay: _longestFlight() * 0.8,
          duration: 560,
        ),
      );
      _requestFrame();
    }
    if (value != null && _pendingEvents != null) {
      _pendingEvents!.add(TesseraBoardEvent.check);
    }
    _changed();
  }

  double _borderRadius;
  set borderRadius(double value) {
    if (value == _borderRadius) return;
    _borderRadius = value;
    _changed();
  }

  bool _coordinates;
  set coordinates(bool value) {
    if (value == _coordinates) return;
    _coordinates = value;
    _changed();
  }

  double _animationSpeed;
  set animationSpeed(double value) => _animationSpeed = value;

  List<TesseraShape> _shapes;
  set shapes(List<TesseraShape> value) {
    if (listEquals(value, _shapes)) return;
    _shapes = value;
    _changed();
  }

  TesseraEffects _effects;
  set effects(TesseraEffects value) => _effects = value;

  Map<int, Color> _squareTints;

  /// Extra tints by square, painted over the move highlights and under the
  /// pieces (a decisive result, a heat map).
  set squareTints(Map<int, Color> value) {
    if (mapEquals(value, _squareTints)) return;
    _squareTints = value;
    _changed();
  }

  Map<int, double> _pieceRotations;

  /// Extra clockwise turn, in radians, of the piece resting on a square (a
  /// resigned king laid over, say). Drawn in the same atlas draw as every
  /// other piece.
  set pieceRotations(Map<int, double> value) {
    if (mapEquals(value, _pieceRotations)) return;
    _pieceRotations = value;
    _changed();
  }

  void Function(Set<TesseraBoardEvent>)? onEvent;

  // ----------------------------------------------------- interaction state
  // Written by the playable board widget; plain fields, read at paint.

  int? _selected;
  List<int> _dests = const [];

  /// The selected square and its legal destinations.
  (int?, List<int>) get selection => (_selected, _dests);
  set selection((int?, List<int>) value) {
    if (value.$1 == _selected && listEquals(value.$2, _dests)) return;
    _selected = value.$1;
    _dests = value.$2;
    _changed();
  }

  int? _dragSquare;
  Offset? _dragPoint;
  double _dragStart = -1;
  double _tilt = 0;
  double _tiltTarget = 0;
  double _lastSettle = -1;

  /// The square of the piece being dragged, if any.
  int? get dragSquare => _dragSquare;

  /// Lifts the piece on [square] under the pointer at [point] (local).
  void beginDrag(int square, Offset point) {
    // The piece may still be landing from the previous move; it is in the
    // hand now, so its flight must not draw it a second time.
    _flights.removeWhere((f) => f.to == square);
    if (_drop?.from == square) _drop = null;
    // Nor may the capture it just made fade out under it, or the promotion it
    // just made dissolve on the square it is leaving.
    _fades.removeWhere((f) => f.square == square);
    _fx.removeWhere((f) {
      final onSquare = f.mode == 3 && f.square == square;
      if (onSquare) f.dispose();
      return onSquare;
    });
    // Nor may it finish landing or promoting on the square in its own place.
    _landings.removeWhere((f) => f.square == square);
    _promos.removeWhere((f) => f.square == square);
    _dragSquare = square;
    _dragPoint = point;
    _dragStart = -1;
    _tilt = 0;
    _tiltTarget = 0;
    _requestFrame();
    _changed();
  }

  void updateDrag(Offset point) {
    final previous = _dragPoint;
    _dragPoint = point;
    if (previous != null) {
      // Tilt with horizontal speed, like a piece swinging from the fingers.
      _tiltTarget = ((point.dx - previous.dx) * 0.035).clamp(-0.22, 0.22);
    }
    _requestFrame();
    _changed();
  }

  /// Drops the dragged piece. With [to], the piece is held where it was
  /// released until the next position change moves it, and springs back
  /// home if none arrives; without, it springs back at once.
  void endDrag({int? to}) {
    final square = _dragSquare;
    final point = _dragPoint;
    _cancelDrag();
    if (square == null || point == null) {
      _changed();
      return;
    }
    final code = _position[square];
    if (code != 0) {
      if (to != null) {
        _drop = _Drop(from: square, code: code, point: point);
      } else {
        _flights.add(_snapBack(code, square, point));
      }
      _requestFrame();
    }
    _changed();
  }

  void _cancelDrag() {
    _dragSquare = null;
    _dragPoint = null;
    _tilt = 0;
    _tiltTarget = 0;
  }

  /// How much bigger a piece in the hand is drawn. A released piece keeps
  /// this size and shrinks as it settles, so it never snaps small and then
  /// swells again on its way down.
  static const double _handScale = 1.14;

  _Flight _snapBack(
    int code,
    int square,
    Offset from, {
    double startScale = _handScale,
  }) => _Flight(
    code: code,
    to: square,
    from: from,
    start: -1,
    duration: 170,
    arc: 0,
    lift: 0,
    startScale: startScale,
    lands: false,
  );

  TesseraShape? _preview;
  TesseraShape? get previewShape => _preview;
  set previewShape(TesseraShape? value) {
    if (value == _preview) return;
    _preview = value;
    _changed();
  }

  // ------------------------------------------------------ promotion picker

  ({int from, int to})? _promotion;

  /// The open promotion choice: the pawn from `from` that reached `to`.
  /// Null when no picker is open.
  ({int from, int to})? get promotion => _promotion;

  int? _promotionHover;

  /// The highlighted picker cell, 0 (queen, on the promotion square) to 3
  /// (bishop), or null.
  int? get promotionHover => _promotionHover;
  set promotionHover(int? value) {
    if (value == _promotionHover) return;
    _promotionHover = value;
    _changed();
  }

  /// Opens the picker for the pawn on [from] that reached its last rank at
  /// [to]: the board dims and a strip of queen, knight, rook and bishop
  /// stands on that file. Returns false, opening nothing, when [from] holds
  /// no pawn or [to] is not that pawn's last rank.
  bool showPromotion(int from, int to) {
    final code = _position[from];
    if (TesseraPiece.kindOf(code) != TesseraPiece.pawn) return false;
    if (TesseraSquare.rank(to) != (TesseraPiece.isBlack(code) ? 0 : 7)) {
      return false;
    }
    // The pawn leaves the hand (or its drop hold) and waits under the picker.
    if (_drop?.from == from) _drop = null;
    if (_dragSquare == from) _cancelDrag();
    _flights.removeWhere((f) => f.to == from);
    _landings.removeWhere((f) => f.square == from);
    _promotion = (from: from, to: to);
    _promotionHover = null;
    _changed();
    return true;
  }

  /// Closes the picker. With [played], the pawn stands on the promotion
  /// square until the move arrives and then turns into its new piece where it
  /// stands (springing home if no move comes). Without, it springs home now.
  void endPromotion({bool played = false}) {
    final open = _promotion;
    if (open == null) return;
    _promotion = null;
    _promotionHover = null;
    final code = _position[open.from];
    if (code != 0) {
      final standing = squareCenter(open.to);
      if (played) {
        _drop = _Drop(from: open.from, code: code, point: standing, scale: 1);
      } else {
        _flights.add(_snapBack(code, open.from, standing, startScale: 1));
      }
      _requestFrame();
    }
    _changed();
  }

  /// The picker cell under [local] (0 queen .. 3 bishop), or null.
  int? promotionCellAt(Offset local) {
    final open = _promotion;
    if (open == null) return null;
    final square = squareAt(local);
    if (square == null) return null;
    if (TesseraSquare.file(square) != TesseraSquare.file(open.to)) return null;
    final i = (TesseraSquare.rank(square) - TesseraSquare.rank(open.to)).abs();
    return i < 4 ? i : null;
  }

  // ---------------------------------------------------------------- premove

  List<TesseraMove> _premoves = const [];

  /// The queued premoves, each tinted on both its squares.
  List<TesseraMove> get premoves => _premoves;
  set premoves(List<TesseraMove> value) {
    if (listEquals(value, _premoves)) return;
    _premoves = value;
    _changed();
    markNeedsSemanticsUpdate();
  }

  // ------------------------------------------------------- keyboard cursor

  int? _cursor;

  /// The square the keyboard cursor frames, or null when it is hidden.
  int? get keyboardCursor => _cursor;
  set keyboardCursor(int? value) {
    if (value == _cursor) return;
    _cursor = value;
    _changed();
  }

  // ------------------------------------------------------------- semantics

  String? _semanticsLabel;

  /// Replaces the spoken description of the board.
  set semanticsLabel(String? value) {
    if (value == _semanticsLabel) return;
    _semanticsLabel = value;
    markNeedsSemanticsUpdate();
  }

  ({bool focused, VoidCallback onFocus})? _semanticsFocus;

  /// Keyboard focus as assistive technology should see it: on the board's
  /// own node, not a wrapper around it. Null when the board cannot take
  /// focus.
  set semanticsFocus(({bool focused, VoidCallback onFocus})? value) {
    if (value == _semanticsFocus) return;
    _semanticsFocus = value;
    markNeedsSemanticsUpdate();
  }

  // ---------------------------------------------------------------- layout

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    double side;
    if (constraints.hasBoundedWidth && constraints.hasBoundedHeight) {
      side = math.min(constraints.maxWidth, constraints.maxHeight);
    } else if (constraints.hasBoundedWidth) {
      side = constraints.maxWidth;
    } else if (constraints.hasBoundedHeight) {
      side = constraints.maxHeight;
    } else {
      side = _defaultSide;
    }
    return constraints.constrain(Size.square(side));
  }

  // A board is square: its intrinsic size along one axis is the other.
  // With the other axis unbounded, the same 320 that dry layout falls back
  // to, so intrinsic sizing and layout agree.
  static const double _defaultSide = 320;

  @override
  double computeMinIntrinsicWidth(double height) =>
      height.isFinite ? height : _defaultSide;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      height.isFinite ? height : _defaultSide;

  @override
  double computeMinIntrinsicHeight(double width) =>
      width.isFinite ? width : _defaultSide;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      width.isFinite ? width : _defaultSide;

  @override
  bool hitTestSelf(Offset position) => true;

  double get squareSize => size.shortestSide / 8;

  /// The square under [local], or null outside the board.
  int? squareAt(Offset local) {
    final sq = squareSize;
    if (sq <= 0) return null;
    final col = (local.dx / sq).floor();
    final row = (local.dy / sq).floor();
    if (col < 0 || col > 7 || row < 0 || row > 7) return null;
    return _orientation == TesseraSide.white
        ? TesseraSquare.at(col, 7 - row)
        : TesseraSquare.at(7 - col, row);
  }

  /// Top-left corner of [square] in local coordinates.
  Offset squareOrigin(int square) {
    final sq = squareSize;
    final f = TesseraSquare.file(square);
    final r = TesseraSquare.rank(square);
    return _orientation == TesseraSide.white
        ? Offset(f * sq, (7 - r) * sq)
        : Offset((7 - f) * sq, r * sq);
  }

  Offset squareCenter(int square) =>
      squareOrigin(square) + Offset(squareSize / 2, squareSize / 2);

  // ------------------------------------------------------------- animation

  final List<_Flight> _flights = [];
  final List<_Fade> _fades = [];

  // Paper boards (TesseraSurface.paper) mark the game as paper would.
  bool get _paper => _theme.board.surface == TesseraSurface.paper;

  /// When the last move's corner began turning down: null once it lies flat
  /// (then drawn from [PaperMarks]), -1 while its piece is still in the air.
  double? _earStart;

  /// When the checked king's tile began opening, as [_earStart].
  double? _cutStart;

  /// Captured pieces leaving in the piece set's way (folding, shattering,
  /// sinking...). Plain fades stay in [_fades].
  final List<_CaptureRun> _captures = [];

  /// Promoted pawns becoming their new piece in the set's way.
  final List<_PromoRun> _promos = [];

  /// Pieces arriving on their square in the set's way (squash, press...).
  final List<_Landing> _landings = [];

  TesseraMotion get _motion => _theme.pieces.motion;

  static const double _earDuration = 300;
  static const double _cutDuration = 380;
  final List<_FxRun> _fx = [];
  _Drop? _drop;
  double _now = 0;
  bool _hasPainted = false;
  bool _frameRequested = false;
  Set<TesseraBoardEvent>? _pendingEvents;
  bool _eventsScheduled = false;

  /// How long a released piece waits for the move to arrive before it
  /// springs back (a rejected or slow `onMove`).
  static const double _dropPatience = 300;

  double _longestFlight() {
    var longest = 0.0;
    for (final f in _flights) {
      longest = math.max(longest, f.duration);
    }
    return longest;
  }

  void _clearMotion() {
    _flights.clear();
    _fades.clear();
    _captures.clear();
    _promos.clear();
    _landings.clear();
    _leavingTurn.clear();
    _earStart = null;
    _cutStart = null;
    for (final f in _fx) {
      f.dispose();
    }
    _fx.clear();
    _drop = null;
  }

  void _animate(TesseraPosition old, TesseraPosition next, PositionDiff diff) {
    // Where pieces already in the air are right now, so a new move retargets
    // them from there instead of snapping.
    final inFlight = <int, Offset>{};
    final inTurn = <int, double>{..._leavingTurn};
    _leavingTurn.clear();
    for (final f in _flights) {
      inFlight[f.to] = _flightCenter(f);
      inTurn[f.to] = _flightTurn(f, f.progress(_now)).$1;
    }
    final keep = <_Flight>[
      for (final f in _flights)
        if (!f.done(_now) &&
            next[f.to] == f.landedCode &&
            !diff.motions.any((m) => m.from == f.to))
          f,
    ];
    _flights
      ..clear()
      ..addAll(keep);

    final drop = _drop;
    var dropUsed = false;
    var flightTime = 0.0;
    for (final m in diff.motions) {
      // A released piece flies from where it was let go, to wherever the
      // move put it (dropping a king on its rook castles to g1/c1).
      if (drop != null &&
          !dropUsed &&
          m.from == drop.from &&
          m.code == drop.code) {
        dropUsed = true;
        final duration = 110 / _animationSpeed;
        _flights.add(
          _Flight(
            code: m.code,
            morphTo: m.morphTo,
            to: m.to,
            from: drop.point,
            start: -1,
            duration: duration,
            arc: 0,
            lift: 0,
            startScale: drop.scale,
          ),
        );
        flightTime = math.max(flightTime, duration);
        continue;
      }
      final from = inFlight[m.from] ?? squareCenter(m.from);
      final to = squareCenter(m.to);
      final squares = (to - from).distance / squareSize;
      if (m.morphTo != null && _motion.promotion == TesseraPromotion.swap) {
        // The new piece stands on its square from the first frame; the pawn
        // fades out on the square it left.
        final steps = math.max(1, squares.round());
        final duration = _flightDuration(_motion, squares, steps);
        flightTime = math.max(flightTime, duration);
        _fades.add(
          _Fade(
            code: m.code,
            square: m.from,
            start: -1,
            delay: 0,
            duration: math.max(1.0, duration),
            plain: true,
          ),
        );
        continue;
      }
      final dir =
          squares > 0 ? (to - from) / (to - from).distance : Offset.zero;
      final kind = TesseraPiece.kindOf(m.code);
      final motion = _motion;
      final (arc, lift) = _flightShape(motion.flight, kind);
      final steps = math.max(1, squares.round());
      final duration = _flightDuration(motion, squares, steps);
      flightTime = math.max(flightTime, duration);
      _flights.add(
        _Flight(
          code: m.code,
          morphTo: m.morphTo,
          to: m.to,
          from: from,
          start: -1,
          duration: duration,
          arc: arc,
          lift: lift,
          profile: motion.flight,
          steps: steps,
          dir: dir,
          bowSide: _bowSide(from, to, dir),
          startTurn: inTurn[m.from] ?? 0,
          sways: motion.landing == TesseraLanding.sway && m.morphTo == null,
        ),
      );
    }
    if (drop != null && !dropUsed && next[drop.from] == drop.code) {
      // The update moved other pieces but not this one: send it home.
      _flights.add(
        _snapBack(drop.code, drop.from, drop.point, startScale: drop.scale),
      );
    }
    _drop = null;

    for (final (square, code) in diff.vanished) {
      // A set's own way of losing a piece is part of its material, drawn
      // from the atlas like a flight, so it plays whenever moves animate;
      // [TesseraEffects] only governs the shader effects.
      final style = _motion.capture;
      if (style == TesseraCapture.fadeAway) {
        // Gone over the whole move, from its first frame.
        _fades.add(
          _Fade(
            code: code,
            square: square,
            start: -1,
            delay: 0,
            duration: math.max(1.0, flightTime),
            plain: true,
          ),
        );
        continue;
      }
      if (style != TesseraCapture.fade) {
        // The set's own way of losing a piece, timed to the attacker's
        // arrival. A knocked-off piece leaves the way the attacker came.
        Offset? came;
        for (final m in diff.motions) {
          if (m.to == square) came = inFlight[m.from] ?? squareCenter(m.from);
        }
        _captures.add(
          _CaptureRun(
            style: style,
            code: code,
            square: square,
            from: came,
            start: -1,
            delay: flightTime * (style == TesseraCapture.fold ? 0.45 : 0.62),
            duration: _captureDuration(style) * _motion.tempo,
          ),
        );
        continue;
      }
      // A captured piece holds its ground until the attacker arrives.
      _fades.add(
        _Fade(
          code: code,
          square: square,
          start: -1,
          delay: flightTime * 0.72,
          duration: 150,
        ),
      );
      if (_effects.shockwave && _fxReady) {
        _fx.add(
          _FxRun(
            mode: 1,
            square: square,
            start: -1,
            delay: flightTime * 0.8,
            duration: 460,
          ),
        );
      }
    }
    _requestFrame();
  }

  void _requestFrame() {
    if (_frameRequested || !attached) return;
    _frameRequested = true;
    SchedulerBinding.instance.scheduleFrameCallback(_tick);
  }

  void _tick(Duration timeStamp) {
    _frameRequested = false;
    if (!attached) return;
    _now = timeStamp.inMicroseconds / 1000.0;
    for (final f in _flights) {
      if (f.start < 0) f.start = _now;
    }
    for (final f in _fades) {
      if (f.start < 0) f.start = _now;
    }
    for (final f in _fx) {
      if (f.start < 0) f.start = _now;
    }
    for (final f in _captures) {
      if (f.start < 0) f.start = _now;
    }
    for (final f in _promos) {
      if (f.start < 0) f.start = _now;
    }
    for (final f in _landings) {
      if (f.start < 0) f.start = _now;
    }
    final last = _lastMove;
    if (_earStart == -1 &&
        (last == null || !_flights.any((f) => f.to == last.to))) {
      _earStart = _now;
    }
    if (_cutStart == -1 && _flights.isEmpty) _cutStart = _now;
    if (_dragSquare != null && _dragStart < 0) _dragStart = _now;
    final drop = _drop;
    if (drop != null && drop.since < 0) drop.since = _now;
    markNeedsPaint();
  }

  /// Whether the next frame can look different from this one. Holding a
  /// piece still needs no frames once it has lifted and stopped swinging;
  /// pointer moves schedule their own.
  bool get _busy {
    if (_flights.isNotEmpty || _fades.isNotEmpty || _fx.isNotEmpty) {
      return true;
    }
    if (_captures.isNotEmpty ||
        _promos.isNotEmpty ||
        _landings.isNotEmpty ||
        _earStart != null ||
        _cutStart != null) {
      return true;
    }
    if (_drop != null) return true;
    if (_dragSquare != null) {
      final lifting = _dragStart < 0 || _now - _dragStart < 120;
      return lifting || _tilt.abs() > 0.002 || _tiltTarget.abs() > 0.002;
    }
    return false;
  }

  /// Whether the board will keep asking for frames.
  @visibleForTesting
  bool get debugAnimating => _busy;

  Offset _flightCenter(_Flight f) {
    final to = squareCenter(f.to);
    final t = f.progress(_now);
    final e = _flightEase(f, t);
    var p = Offset.lerp(f.from, to, e)!;
    if (f.profile == TesseraFlight.sweep) {
      // Bows to one side of its travel: a seventh of the distance out,
      // never more than a third of a square, so it reads as a curve and not
      // as a detour through the next rank.
      p +=
          Offset(f.dir.dy, -f.dir.dx) *
          (f.bowSide * _bowDepth(f.from, to) * math.sin(math.pi * e));
    }
    // Lift toward the top of the screen at the middle of the flight.
    final hop = 4 * e * (1 - e) * f.arc * squareSize;
    return p.translate(0, -hop);
  }

  double _bowDepth(Offset from, Offset to) =>
      math.min(0.14 * (to - from).distance, 0.34 * squareSize);

  /// Which side a sweep bows to: its left, unless that carries the piece
  /// off the board (a back-rank or edge-file move) and the right does not.
  double _bowSide(Offset from, Offset to, Offset dir) {
    if (_motion.flight != TesseraFlight.sweep || dir == Offset.zero) return 1;
    final sq = squareSize;
    final mid = (from + to) / 2;
    final out = Offset(dir.dy, -dir.dx) * _bowDepth(from, to);
    bool onBoard(Offset c) =>
        c.dx >= sq * 0.5 - 0.5 &&
        c.dx <= sq * 7.5 + 0.5 &&
        c.dy >= sq * 0.5 - 0.5 &&
        c.dy <= sq * 7.5 + 0.5;
    return !onBoard(mid + out) && onBoard(mid - out) ? -1 : 1;
  }

  /// How far a flight turns from upright at [t], in radians (clockwise on
  /// screen), and the height of the point it turns about (0 top, 1 bottom
  /// of its square). A tilt carried over from an interrupted flight or sway
  /// ([_Flight.startTurn]) dies away over the first part of the new one.
  static (double, double) _flightTurn(_Flight f, double t) {
    final (turn, pivot) = _ownTurn(f, t);
    final u = 1 - t;
    return (turn + f.startTurn * u * u, pivot);
  }

  static (double, double) _ownTurn(_Flight f, double t) {
    final sideways = f.dir.dx;
    return switch (f.profile) {
      // Rocks on its base: leans back as it sets off, forward as it stops.
      TesseraFlight.drag => (
        -0.11 * sideways * math.sin(2 * math.pi * t),
        0.89,
      ),
      // Hangs from its top: the foot lags behind, then swings ahead as the
      // piece stops; [TesseraLanding.sway] carries the swing on from there.
      // A swing that will not sway on (a promotion, another landing) comes
      // back upright as it arrives instead.
      TesseraFlight.swing => (
        _swingAngle *
            sideways *
            math.sin((f.sways ? 1.5 : 2.0) * math.pi * t) *
            (1 - 0.3 * t),
        0.1,
      ),
      // Banks a little into its curve.
      TesseraFlight.sweep => (
        0.07 * sideways * math.sin(math.pi * _flightEase(f, t)),
        0.5,
      ),
      _ => (0.0, 0.5),
    };
  }

  /// The largest swing of a hanging piece, in radians (about 9 degrees).
  static const double _swingAngle = 0.16;

  /// The tilt of a landing at [t]: only a sway turns.
  static double _landingTurn(_Landing l, double t) {
    if (l.kind != TesseraLanding.sway) return 0;
    final decay = (1 - t) * (1 - t);
    final kick = l.fromSwing ? 0.0 : -_swingAngle * 0.7 * l.sideways;
    return (l.turn0 * math.cos(3 * math.pi * t) +
            kick * math.sin(3 * math.pi * t)) *
        decay;
  }

  /// Tilts of landings retired by a position change, keyed by square, for
  /// the flight that takes the piece away to start from.
  final Map<int, double> _leavingTurn = {};

  /// The angle the piece on or arriving at [square] is drawn turned by.
  @visibleForTesting
  double debugTurnOf(int square) {
    for (final f in _flights) {
      if (f.to == square) return _flightTurn(f, f.progress(_now)).$1;
    }
    for (final l in _landings) {
      if (l.square == square) return _landingTurn(l, l.progress(_now));
    }
    return 0;
  }

  /// Arc and lift of a flight: how high a piece rises on its way.
  static (double, double) _flightShape(TesseraFlight flight, int kind) {
    final knight = kind == TesseraPiece.knight;
    return switch (flight) {
      // Personality per piece: knights hop, pawns step, sliders glide.
      TesseraFlight.glide => switch (kind) {
        TesseraPiece.knight => (0.38, 0.1),
        TesseraPiece.pawn => (0.1, 0.03),
        TesseraPiece.king => (0.06, 0.02),
        _ => (0.0, 0.02),
      },
      TesseraFlight.hop => knight ? (0.5, 0.12) : (0.24, 0.06),
      TesseraFlight.float => knight ? (0.32, 0.12) : (0.1, 0.08),
      TesseraFlight.step => (knight ? 0.18 : 0.0, 0.0),
      TesseraFlight.swing => knight ? (0.28, 0.1) : (0.08, 0.06),
      TesseraFlight.sweep => (knight ? 0.24 : 0.0, 0.03),
      // Knights still clear the pieces they jump; the rest stay down.
      TesseraFlight.drag || TesseraFlight.spring => (knight ? 0.2 : 0.0, 0.0),
      TesseraFlight.snap ||
      TesseraFlight.heavy ||
      TesseraFlight.straight => (0.0, 0.0),
    };
  }

  double _flightDuration(TesseraMotion motion, double squares, int steps) {
    final exact = motion.duration;
    if (exact != null) {
      return exact.inMicroseconds / 1000 / _animationSpeed;
    }
    final base = (150 + 45 * math.sqrt(squares)).clamp(150.0, 290.0);
    final ms = switch (motion.flight) {
      TesseraFlight.glide => base,
      TesseraFlight.hop => base * 1.08,
      TesseraFlight.float => base * 1.1,
      TesseraFlight.snap => base * 0.72,
      // Weight shows in the curve (slow start, slow stop), not in length.
      TesseraFlight.heavy => base * 1.2,
      // A beat per square crossed, the whole walk still a move's length.
      TesseraFlight.step => math.min(320.0, 90.0 + 45 * steps),
      TesseraFlight.sweep => base * 1.05,
      TesseraFlight.drag => base * 1.15,
      TesseraFlight.swing => base * 1.1,
      // Quick; the overshoot and return fit inside a glide's length.
      TesseraFlight.spring => base * 0.95,
      TesseraFlight.straight => base,
    };
    // Moves come tens of times a game: never longer than ~0.34 s.
    return math.min(ms * motion.tempo, 340.0) / _animationSpeed;
  }

  /// How far along its path a flight is at [t]: each profile its own feel.
  static double _flightEase(_Flight f, double t) => switch (f.profile) {
    // Quick out of the block and dead on arrival.
    TesseraFlight.snap => _easeInOut(t),
    // Slow to start and slow to stop.
    TesseraFlight.heavy => (1 - math.cos(math.pi * t)) / 2,
    TesseraFlight.step => _stepEase(t, f.steps),
    TesseraFlight.sweep || TesseraFlight.drag => _easeInOut(t),
    TesseraFlight.spring => _springEase(t, f.steps),
    TesseraFlight.straight => Curves.easeInOutCubic.transform(t),
    _ => _easeOut(t),
  };

  /// Past the square and back. The overshoot is a share of the distance on
  /// short moves and held to about a tenth of a square on long ones, so a
  /// queen crossing the board does not sail a square past its target.
  static double _springEase(double t, int squares) {
    const c1 = 1.3;
    const c3 = c1 + 1;
    final u = t - 1;
    final back = 1 + c3 * u * u * u + c1 * u * u;
    final plain = 1 + u * u * u;
    final k = math.min(1.0, 2.0 / squares);
    return plain + (back - plain) * k;
  }

  /// Square by square: a quick move into each square, then a beat on it.
  static double _stepEase(double t, int steps) {
    final u = t * steps;
    final k = u.floor();
    if (k >= steps) return 1;
    final into = ((u - k) * 1.8).clamp(0.0, 1.0);
    return (k + _easeOut(into)) / steps;
  }

  static double _captureDuration(TesseraCapture style) => switch (style) {
    TesseraCapture.fade || TesseraCapture.fadeAway => 150,
    TesseraCapture.fold => 420,
    TesseraCapture.shatter => 540,
    TesseraCapture.split => 480,
    TesseraCapture.sink => 380,
    TesseraCapture.slide => 330,
    TesseraCapture.unstitch => 440,
    TesseraCapture.shrink => 300,
    TesseraCapture.topple => 460,
    TesseraCapture.flatten => 420,
    TesseraCapture.pluck => 360,
  };

  static double _easeOut(double t) {
    // cubic-bezier(0.22, 1, 0.36, 1) approximated by a quintic ease-out.
    final u = 1 - t;
    return 1 - u * u * u * u * u;
  }

  void _settle() {
    // Turn landed promotions into the set's promotion, and landed moves into
    // its landing, before dropping the flights.
    final motion = _motion;
    for (final f in _flights) {
      if (!f.done(_now)) continue;
      final promotion = motion.promotion;
      if (f.morphTo != null &&
          promotion != TesseraPromotion.dissolve &&
          promotion != TesseraPromotion.swap) {
        if (!f.morphed) {
          f.morphed = true;
          _promos.add(
            _PromoRun(
              style: promotion,
              square: f.to,
              from: f.code,
              to: f.morphTo!,
              start: _now,
              duration: _promoDuration(promotion) * motion.tempo,
            ),
          );
        }
        continue;
      }
      if (f.morphTo == null &&
          f.lands &&
          !f.landed &&
          _animationSpeed > 0 &&
          (motion.landing == TesseraLanding.squash ||
              motion.landing == TesseraLanding.press ||
              motion.landing == TesseraLanding.settle ||
              motion.landing == TesseraLanding.sway)) {
        f.landed = true;
        _landings.add(
          _Landing(
            kind: motion.landing,
            square: f.to,
            code: f.code,
            start: _now,
            sideways: f.dir.dx,
            turn0: _flightTurn(f, 1).$1,
            fromSwing: f.profile == TesseraFlight.swing,
            duration:
                switch (motion.landing) {
                  TesseraLanding.squash => 240.0,
                  TesseraLanding.press => 200.0,
                  TesseraLanding.sway => 460.0,
                  _ => 300.0,
                } *
                motion.tempo,
          ),
        );
      }
      if (f.done(_now) &&
          f.morphTo != null &&
          _effects.dissolve &&
          _fxReady &&
          !f.morphed) {
        f.morphed = true;
        _fx.add(
          _FxRun(
            mode: 3,
            square: f.to,
            start: _now,
            delay: 0,
            duration: 520,
            beforeCode: f.code,
          ),
        );
      }
    }
    _flights.removeWhere((f) => f.done(_now));
    _fades.removeWhere((f) => f.done(_now));
    _captures.removeWhere((f) => f.done(_now));
    _promos.removeWhere((f) => f.done(_now));
    _landings.removeWhere((f) => f.done(_now));
    final ear = _earStart;
    if (ear != null && ear >= 0 && _now - ear >= _earDuration) _earStart = null;
    final cut = _cutStart;
    if (cut != null && cut >= 0 && _now - cut >= _cutDuration) _cutStart = null;
    _fx.removeWhere((f) {
      final done = f.done(_now);
      if (done) f.dispose();
      return done;
    });

    final drop = _drop;
    if (drop != null && drop.since >= 0 && _now - drop.since > _dropPatience) {
      _drop = null;
      if (_position[drop.from] == drop.code) {
        _flights.add(
          _snapBack(drop.code, drop.from, drop.point, startScale: drop.scale)
            ..start = _now,
        );
      }
    }

    // Tilt eases toward a target that itself relaxes to rest, by elapsed
    // time so it feels the same at 60 and 120 Hz.
    final dt = _lastSettle < 0 ? 16.0 : (_now - _lastSettle).clamp(0.0, 64.0);
    _lastSettle = _now;
    _tiltTarget *= math.exp(-dt / 70);
    _tilt += (_tiltTarget - _tilt) * (1 - math.exp(-dt / 45));
    if (_tilt.abs() < 0.002 && _tiltTarget.abs() < 0.002) {
      _tilt = 0;
      _tiltTarget = 0;
    }
  }

  Set<TesseraBoardEvent> _classify(PositionDiff diff) => {
    TesseraBoardEvent.move,
    if (diff.isCapture) TesseraBoardEvent.capture,
    if (diff.isCastle) TesseraBoardEvent.castle,
    if (diff.isPromotion) TesseraBoardEvent.promotion,
  };

  void _scheduleEvents() {
    if (onEvent == null || _eventsScheduled || _pendingEvents == null) return;
    _eventsScheduled = true;
    // After the frame: setters run during build, and listeners may setState.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _eventsScheduled = false;
      final events = _pendingEvents;
      _pendingEvents = null;
      if (events != null && attached) onEvent?.call(events);
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  // ------------------------------------------------------------- lifecycle

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    TesseraShaders.epoch.addListener(_changed);
    _attachedBoards.add(this);
    _listenForImages();
    _listenForSemantics();
    if (_busy) _requestFrame();
  }

  @override
  void detach() {
    TesseraShaders.epoch.removeListener(_changed);
    _attachedBoards.remove(this);
    _frameRequested = false;
    // Whatever was moving finished while nobody watched: show where it ended
    // up on return, rather than one frame of the old position and a replay.
    // A drag is left alone; its press belongs to the widget.
    _clearMotion();
    super.detach();
  }

  @override
  void dispose() {
    _clearMotion();
    _releaseFx();
    super.dispose();
  }

  // ------------------------------------------------------- semantics: label

  // A feed attaches hundreds of boards, and Flutter asks each for its
  // semantics configuration on attach even with no screen reader running.
  // The description is only built while one is listening; when one starts,
  // every attached board is told to describe itself.
  static final Set<RenderTesseraBoard> _attachedBoards = {};

  static bool _imagesHooked = false;

  /// One listener for every board: when an image arrives, the boards that
  /// paint from images repaint (their atlas or surface can now be built).
  static void _listenForImages() {
    if (_imagesHooked) return;
    _imagesHooked = true;
    TesseraImage.arrivals.addListener(() {
      for (final board in _attachedBoards) {
        if (board._theme.usesImages) board._changed();
      }
    });
  }
  static bool _semanticsListening = false;

  static void _listenForSemantics() {
    if (_semanticsListening) return;
    _semanticsListening = true;
    SemanticsBinding.instance.addSemanticsEnabledListener(() {
      if (!SemanticsBinding.instance.semanticsEnabled) return;
      // After the frame that creates the semantics owner, so the marks clear
      // the configurations cached while nobody was listening.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        for (final board in _attachedBoards.toList()) {
          if (board.attached) board.markNeedsSemanticsUpdate();
        }
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    });
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isImage = true;
    if (owner?.semanticsOwner == null) return;
    config
      ..label = _semanticsLabel ?? _description()
      ..textDirection = TextDirection.ltr;
    final focus = _semanticsFocus;
    if (focus != null) {
      // Setting isFocused (true or false) also marks the node focusable.
      config.isFocused = focus.focused;
      // Same rule as Flutter's Focus widget: iOS mishandles the action.
      if (defaultTargetPlatform != TargetPlatform.iOS) {
        config.onFocus = focus.onFocus;
      }
    }
  }

  (TesseraPosition, TesseraMove?, int?, List<TesseraMove>)? _describedFor;
  String _described = '';

  /// "Chessboard. Last move: knight g1 to f3, check. White: king e1; ...".
  /// English; apps that localize pass their own `semanticsLabel`.
  String _description() {
    final key = (_position, _lastMove, _checkSquare, _premoves);
    if (key == _describedFor) return _described;
    _describedFor = key;
    const kinds = ['pawn', 'knight', 'bishop', 'rook', 'queen', 'king'];
    const order = [
      TesseraPiece.king,
      TesseraPiece.queen,
      TesseraPiece.rook,
      TesseraPiece.bishop,
      TesseraPiece.knight,
      TesseraPiece.pawn,
    ];
    final parts = <String>['Chessboard'];
    final last = _lastMove;
    final check = _checkSquare;
    if (last != null) {
      parts.add(
        'Last move: ${_spokenMove(last, kinds)}'
        '${check != null ? ', check' : ''}',
      );
    } else if (check != null) {
      parts.add(
        TesseraPiece.isBlack(_position[check])
            ? 'Black in check'
            : 'White in check',
      );
    }
    var any = false;
    for (final black in [false, true]) {
      final groups = <String>[];
      for (final kind in order) {
        final code = TesseraPiece.make(kind, black: black);
        final squares = <String>[];
        // File-major, the order a reader scans a board: a1, a2 .. h8.
        for (var file = 0; file < 8; file++) {
          for (var rank = 0; rank < 8; rank++) {
            final s = TesseraSquare.at(file, rank);
            if (_position[s] == code) squares.add(TesseraSquare.name(s));
          }
        }
        if (squares.isEmpty) continue;
        final noun = kinds[kind - 1] + (squares.length > 1 ? 's' : '');
        groups.add('$noun ${squares.join(', ')}');
      }
      if (groups.isEmpty) continue;
      any = true;
      parts.add('${black ? 'Black' : 'White'}: ${groups.join('; ')}');
    }
    if (!any) parts.add('Empty board');
    if (_premoves.isNotEmpty) {
      // The board shows where the queue leads, so name squares, not pieces.
      final steps = [
        for (final m in _premoves)
          '${TesseraSquare.name(m.from)} to ${TesseraSquare.name(m.to)}',
      ];
      parts.add(
        '${_premoves.length == 1 ? 'Premove' : 'Premoves'}: '
        '${steps.join(', then ')}',
      );
    }
    return _described = '${parts.join('. ')}.';
  }

  /// [move] as already played on the current position: "knight g1 to f3",
  /// "pawn e7 to e8, promotes to queen", "White castles kingside".
  String _spokenMove(TesseraMove move, List<String> kinds) {
    final from = TesseraSquare.name(move.from);
    final to = TesseraSquare.name(move.to);
    final promoted = move.promotion;
    if (promoted != null) {
      return 'pawn $from to $to, promotes to ${kinds[promoted - 1]}';
    }
    final mover = _position[move.to];
    final rank = TesseraSquare.rank(move.from);
    if (TesseraSquare.rank(move.to) == rank && (rank == 0 || rank == 7)) {
      // Castling is written as the king's two-file step (e1g1) or as the
      // king onto its own rook (e1h1, and every Chess960 castle). Either way
      // the king now stands on the g- or c-file with its rook beside it.
      final kingSide =
          TesseraSquare.file(move.to) > TesseraSquare.file(move.from);
      final kingDest = TesseraSquare.at(kingSide ? 6 : 2, rank);
      final rookDest = TesseraSquare.at(kingSide ? 5 : 3, rank);
      final king = _position[kingDest];
      final castled =
          TesseraPiece.kindOf(king) == TesseraPiece.king &&
          _position[rookDest] ==
              TesseraPiece.make(
                TesseraPiece.rook,
                black: TesseraPiece.isBlack(king),
              ) &&
          (move.to == kingDest
              // e1g1 (or b1g1 in Chess960: only castling moves a king two
              // or more files), or a king stepping onto the square its rook
              // left for the square the king came from (f1g1).
              ? (TesseraSquare.file(move.from) - TesseraSquare.file(move.to))
                          .abs() >=
                      2 ||
                  rookDest == move.from
              // King onto rook: only castling leaves the destination empty.
              // (A Chess960 castle whose rook stays put reads as a plain move:
              // telling it from Ra1-f1 after castling needs the old position.)
              : mover == 0);
      if (castled) {
        final side = TesseraPiece.isBlack(king) ? 'Black' : 'White';
        return '$side castles ${kingSide ? 'kingside' : 'queenside'}';
      }
    }
    final name = mover == 0 ? '' : '${kinds[TesseraPiece.kindOf(mover) - 1]} ';
    return '$name$from to $to';
  }

  // ----------------------------------------------------------------- paint

  Float32List _xf = Float32List(32 * 4);
  Float32List _rc = Float32List(32 * 4);
  final Uint8List _hidden = Uint8List(64);

  final List<ui.FragmentShader> _fxShaders = [];
  ui.Image? _scene;
  int _sceneVersion = -1;
  Size _sceneSize = Size.zero;
  double _sceneDpr = 0;

  /// Set when this board's backend cannot snapshot (no `toImageSync`): its
  /// effects stop, the position keeps drawing. Other boards are unaffected.
  bool _fxFailed = false;

  @visibleForTesting
  bool get debugEffectsFailed => _fxFailed;

  /// Effects are only scheduled when they can draw; otherwise their runs
  /// would keep frames going for nothing.
  bool get _fxReady => TesseraShaders.fx != null && !_fxFailed;

  @override
  void paint(PaintingContext context, Offset offset) {
    // Nothing to draw, and a zero-sized snapshot would throw.
    if (size.isEmpty) return;
    _hasPainted = true;
    _settle();
    final canvas = context.canvas;
    final program = TesseraShaders.fx;
    var painted = false;
    if (program != null && !_fxFailed && _fx.isNotEmpty) {
      final runs = [
        for (final f in _fx)
          if (f.active(_now)) f,
      ];
      if (runs.isNotEmpty) {
        try {
          _paintWithEffects(canvas, offset, runs, program);
          painted = true;
        } catch (error) {
          _fxFailed = true;
          _releaseFx();
          debugPrint('tessera_chess: effects disabled on this board: $error');
        }
      }
    }
    if (!painted) {
      _paintBoard(canvas, offset);
      // Effects over: let go of the shaders and the cached scene so their
      // textures can be freed.
      if (_fx.isEmpty) _releaseFx();
    }
    _paintDragged(canvas, offset);
    if (_busy) _requestFrame();
  }

  void _releaseFx() {
    for (final s in _fxShaders) {
      s.dispose();
    }
    _fxShaders.clear();
    _scene?.dispose();
    _scene = null;
    _sceneVersion = -1;
  }

  /// Renders the board into a texture and redraws it through each active
  /// effect in turn (a capture that gives check shakes and ripples at once).
  void _paintWithEffects(
    Canvas canvas,
    Offset offset,
    List<_FxRun> runs,
    ui.FragmentProgram program,
  ) {
    final w = math.max(1, (size.width * _dpr).ceil());
    final h = math.max(1, (size.height * _dpr).ceil());
    ui.Image record(void Function(Canvas c) draw) {
      final recorder = ui.PictureRecorder();
      draw(Canvas(recorder)..scale(_dpr));
      final picture = recorder.endRecording();
      final image = picture.toImageSync(w, h);
      picture.dispose();
      return image;
    }

    // Snapshots made this frame. Recorded pictures keep their own reference
    // to every image they draw, so these handles can go once drawn.
    final transient = <ui.Image>[];

    // The board under an effect only changes while something moves. A
    // still board is captured once and reused for the rest of the effect,
    // which on CanvasKit saves a full-board GPU readback per frame.
    final moving =
        _flights.isNotEmpty ||
        _fades.isNotEmpty ||
        _drop != null ||
        _dragSquare != null;
    ui.Image scene;
    final cached = _scene;
    if (!moving &&
        cached != null &&
        _sceneVersion == _contentVersion &&
        _sceneSize == size &&
        _sceneDpr == _dpr) {
      scene = cached;
    } else {
      scene = record((c) => _paintBoard(c, Offset.zero));
      if (moving) {
        transient.add(scene);
      } else {
        _scene?.dispose();
        _scene = scene;
        _sceneVersion = _contentVersion;
        _sceneSize = size;
        _sceneDpr = _dpr;
      }
    }

    for (var i = 0; i < runs.length; i++) {
      final run = runs[i];
      if (run.mode == 3 && run.before == null) {
        run.before = record(
          (c) => _paintBoard(
            c,
            Offset.zero,
            overrideSquare: run.square,
            overrideCode: run.beforeCode,
          ),
        );
      }
      while (_fxShaders.length <= i) {
        _fxShaders.add(program.fragmentShader());
      }
      final paint = Paint()..shader = _configureFx(_fxShaders[i], run, scene);
      if (i < runs.length - 1) {
        scene = record((c) => c.drawRect(Offset.zero & size, paint));
        transient.add(scene);
      } else {
        canvas.save();
        canvas.translate(offset.dx, offset.dy);
        canvas.drawRect(Offset.zero & size, paint);
        canvas.restore();
      }
    }
    for (final image in transient) {
      image.dispose();
    }
  }

  ui.FragmentShader _configureFx(
    ui.FragmentShader shader,
    _FxRun run,
    ui.Image scene,
  ) {
    final center = squareCenter(run.square);
    final tint = switch (run.mode) {
      2 => _theme.board.check,
      _ => const Color(0xFFBFF3FF),
    };
    var i = 0;
    // Index-based setters keep this working on Flutter < 3.51, which has
    // no by-name uniform API.
    // ignore: deprecated_member_use
    void f(double v) => shader.setFloat(i++, v);
    f(size.width);
    f(size.height);
    f(center.dx);
    f(center.dy);
    f(run.progress(_now));
    f(run.mode.toDouble());
    f(squareSize);
    f(_effects.strength);
    f(tint.r);
    f(tint.g);
    f(tint.b);
    f(tint.a);
    f(TesseraShaders.fxFlipY ? 1 : 0);
    shader.setImageSampler(0, scene);
    shader.setImageSampler(1, run.before ?? scene);
    return shader;
  }

  void _paintBoard(
    Canvas canvas,
    Offset offset, {
    int? overrideSquare,
    int? overrideCode,
  }) {
    final side = size.shortestSide;
    final sq = side / 8;
    final board = _theme.board;
    final radius = math.min(_borderRadius, sq * 0.45);
    final rect = offset & Size.square(side);

    // 1. Surface: one baked image, or two flat draws while loading.
    final surface = SurfaceCache.lookup(board, side * _dpr, radius * _dpr);
    if (surface != null) {
      final w = surface.width.toDouble();
      final h = surface.height.toDouble();
      canvas.drawImageRect(
        surface,
        Rect.fromLTWH(0, 0, w, h),
        // A texture baked at the board's own size is drawn 1:1; its last
        // column already holds the board's partial pixel.
        SurfaceCache.drawsAtOwnSize(board)
            ? Rect.fromLTWH(offset.dx, offset.dy, w / _dpr, h / _dpr)
            : rect,
        Paint()..filterQuality = FilterQuality.low,
      );
    } else {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        Paint()..color = board.light,
      );
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.drawPath(
        FlatBoardCache.darkSquares(side, radius),
        Paint()..color = board.dark,
      );
      canvas.restore();
    }

    // 1b. Classic coordinates belong to the surface: highlights cover them.
    final cornerLabels =
        board.coordinateStyle.layout == TesseraCoordinateLayout.corners;
    if (_coordinates && cornerLabels) _paintCoordinates(canvas, offset, side);

    // 2. Highlights. Tiles on the board's corners follow its rounding.
    final paper = _paper;
    final last = _lastMove;
    if (last != null && paper) {
      // Paper: the origin keeps the crease of a corner turned and smoothed,
      // the destination's corner is turned down.
      _paintPaperMark(canvas, offset, radius, last.from, PaperMarks.scar, 1);
      _paintPaperMark(
        canvas,
        offset,
        radius,
        last.to,
        PaperMarks.dogEar,
        _paperProgress(_earStart, _earDuration),
      );
    } else if (last != null) {
      final paint = Paint()..color = board.lastMove;
      canvas.drawRRect(_tile(last.to, offset, radius), paint);
      paint.color =
          board.lastMoveOrigin ??
          board.lastMove.withValues(alpha: board.lastMove.a * 0.6);
      canvas.drawRRect(_tile(last.from, offset, radius), paint);
      final image = board.lastMoveImage;
      if (image != null) {
        _paintSquareImage(canvas, offset, image, last.to);
        _paintSquareImage(canvas, offset, image, last.from);
      }
    }
    if (_premoves.isNotEmpty) {
      final paint = Paint()..color = board.premove;
      // A square two queued moves share is tinted once, not doubled.
      final tinted = <int>{};
      for (final m in _premoves) {
        for (final s in [m.from, m.to]) {
          if (tinted.add(s)) canvas.drawRRect(_tile(s, offset, radius), paint);
        }
      }
    }
    final selected = _selected;
    if (selected != null) {
      canvas.drawRRect(
        _tile(selected, offset, radius),
        Paint()..color = board.selected,
      );
      final image = board.selectedImage;
      if (image != null) _paintSquareImage(canvas, offset, image, selected);
    }
    if (_squareTints.isNotEmpty) {
      final paint = Paint();
      for (final MapEntry(key: square, value: color) in _squareTints.entries) {
        if (square < 0 || square > 63) continue;
        paint.color = color;
        canvas.drawRRect(_tile(square, offset, radius), paint);
      }
    }
    final check = _checkSquare;
    if (check != null && paper) {
      // Paper: the king's tile is cut in an X and its flaps stand open.
      _paintPaperMark(
        canvas,
        offset,
        radius,
        check,
        PaperMarks.cut,
        _paperProgress(_cutStart, _cutDuration),
      );
    } else if (check != null) {
      // The checked king's tile is stained, like every other highlight: a
      // crisp square, not a glow behind the piece. The tremor effect carries
      // the moment itself.
      canvas.drawRRect(
        _tile(check, offset, radius),
        Paint()..color = board.check.withValues(alpha: 0.62),
      );
    }

    // 2b. Keyboard cursor: an inset frame under the pieces, so a tall piece
    // stands in front of it rather than being cut by it.
    final cursor = _cursor;
    if (cursor != null) {
      final width = math.max(2.0, sq * 0.05);
      final frame = _squareRect(cursor, offset).deflate(width / 2 + sq * 0.05);
      canvas.drawRRect(
        RRect.fromRectAndRadius(frame, Radius.circular(sq * 0.12)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = _cursorInk(cursor, board),
      );
    }
    if (_coordinates && !cornerLabels) _paintCoordinates(canvas, offset, side);

    final atlas = PieceAtlas.of(_theme.pieces, sq * _dpr);
    // Tiny squares draw an image set's pieces one by one, straight from
    // their images (PieceAtlas.drawApartBelow).
    final apart = sq < PieceAtlas.drawApartBelow ? atlas.sources : null;

    // 2c. Captures that go into the board (sinking, coming apart, going
    // flat) or fall or lift away behind it (toppling, plucked) happen under
    // the attacker, which stays in sight as it lands.
    if (_captures.isNotEmpty) {
      canvas.save();
      canvas.clipRect(offset & Size.square(8 * sq));
      for (final f in _captures) {
        if (_capturedUnder(f.style)) _paintCapture(canvas, offset, atlas, f);
      }
      canvas.restore();
    }

    // 3. Pieces: every resting piece in one atlas draw.
    final scale = sq / atlas.cell;
    final hidden = _hidden..fillRange(0, 64, 0);
    for (final f in _promos) {
      hidden[f.square] = 1;
    }
    for (final f in _landings) {
      if (_position[f.square] == f.code) hidden[f.square] = 1;
    }
    for (final f in _flights) {
      hidden[f.to] = 1;
    }
    if (_dragSquare != null) hidden[_dragSquare!] = 1;
    final drop = _drop;
    if (drop != null) hidden[drop.from] = 1;
    final promotion = _promotion;
    if (promotion != null) hidden[promotion.from] = 1;
    var n = 0;
    final turns = _pieceRotations;
    for (var s = 0; s < 64; s++) {
      var code = _position[s];
      if (s == overrideSquare && overrideCode != null) code = overrideCode;
      if (code == 0 || hidden[s] != 0) continue;
      final o = offset + squareOrigin(s);
      final turn = turns.isEmpty ? null : turns[s];
      if (apart != null) {
        _drawImagePiece(
          canvas,
          apart[TesseraPiece.atlasIndex(code)],
          Rect.fromLTWH(o.dx, o.dy, sq, sq),
          turn ?? 0,
        );
        continue;
      }
      if (turn != null && turn != 0) {
        _pushTurned(
          n++,
          atlas,
          TesseraPiece.atlasIndex(code),
          o + Offset(sq / 2, sq / 2),
          scale,
          turn,
          0.5,
        );
        continue;
      }
      _pushSprite(n++, atlas, TesseraPiece.atlasIndex(code), o.dx, o.dy, scale);
    }
    _drawSprites(canvas, atlas, n);
    for (final f in _landings) {
      if (_position[f.square] == f.code) {
        _paintLanding(canvas, offset, atlas, f);
      }
    }
    for (final f in _promos) {
      _paintPromo(canvas, offset, atlas, f);
    }
    // 3b. Captures that leave the board (folding away, shattering, knocked
    // off, shrinking) happen over the attacker that has just landed.
    if (_captures.isNotEmpty) {
      canvas.save();
      canvas.clipRect(offset & Size.square(8 * sq));
      for (final f in _captures) {
        if (!_capturedUnder(f.style)) _paintCapture(canvas, offset, atlas, f);
      }
      canvas.restore();
    }

    // 4. Captured pieces fading out under their attacker.
    for (final f in _fades) {
      final t = f.progress(_now);
      // A plain fade eases in (quadratic) and keeps its size.
      final alpha = f.plain ? 1 - t * t : 1 - t;
      if (alpha <= 0) continue;
      final o = offset + squareOrigin(f.square);
      final idx = TesseraPiece.atlasIndex(f.code);
      final shrink = f.plain ? 1.0 : 1 - 0.08 * t;
      final dst = Rect.fromCenter(
        center: o + Offset(sq / 2, sq / 2),
        width: sq * shrink,
        height: sq * shrink,
      );
      final paint = Paint()..color = Color.fromRGBO(0, 0, 0, alpha);
      final sources = atlas.sources;
      if (sources != null) {
        _drawImagePiece(canvas, sources[idx], dst, 0, paint);
        continue;
      }
      canvas.drawImageRect(
        atlas.image,
        Rect.fromLTWH(
          atlas.srcLeft(idx),
          atlas.srcTop(idx),
          atlas.cell,
          atlas.cell,
        ),
        dst,
        paint..filterQuality = atlas.filterQuality,
      );
    }

    // 5. Pieces in the air, and a released piece waiting for its move.
    if (_flights.isNotEmpty || drop != null) {
      if (_motion.flight == TesseraFlight.float ||
          _motion.flight == TesseraFlight.hop ||
          _motion.flight == TesseraFlight.swing) {
        _paintLiftShadows(canvas, offset, atlas);
      }
      var m = 0;
      for (final f in _flights) {
        final t = f.progress(_now);
        final c = offset + _flightCenter(f);
        final settle = f.startScale + (1 - f.startScale) * _easeOut(t);
        final s = scale * settle * (1 + f.lift * math.sin(math.pi * t));
        final code = t >= 1 && f.morphTo != null ? f.morphTo! : f.code;
        final (turn, pivot) = _flightTurn(f, t);
        final sources = atlas.sources;
        if (sources != null && turn == 0) {
          // An image set's piece in the air is drawn on its own, straight
          // from its image as an image drawn into a square is: a board of
          // one or two moving pieces pays nothing for it, and it lands on
          // exactly the pixels the resting piece then takes.
          final size = atlas.cell * s;
          _drawImagePiece(
            canvas,
            sources[TesseraPiece.atlasIndex(code)],
            Rect.fromCenter(center: c, width: size, height: size),
            0,
          );
          continue;
        }
        _pushTurned(
          m++,
          atlas,
          TesseraPiece.atlasIndex(code),
          c,
          s,
          turn,
          pivot,
        );
      }
      if (drop != null) {
        // Held at the size it had in the hand while the move is on its way.
        final c = offset + drop.point;
        final held = sq * drop.scale;
        _pushSprite(
          m++,
          atlas,
          TesseraPiece.atlasIndex(drop.code),
          c.dx - held / 2,
          c.dy - held / 2,
          scale * drop.scale,
        );
      }
      _drawSprites(canvas, atlas, m);
    }

    // 6. Shapes.
    if (_shapes.isNotEmpty || _preview != null) {
      final paint = Paint()..isAntiAlias = true;
      for (final shape in _shapes) {
        _paintShape(canvas, offset, shape, paint);
      }
      if (_preview != null && !_shapes.contains(_preview)) {
        _paintShape(canvas, offset, _preview!, paint);
      }
    }

    // 7. Legal destinations: one points call for empty squares, corner
    // notches for captures.
    if (selected != null && _dests.isNotEmpty) {
      final dots = <Offset>[];
      final notches = Path();
      final k = sq * 0.2;
      for (final d in _dests) {
        if (_position[d] == 0) {
          dots.add(offset + squareCenter(d));
        } else {
          final r = _squareRect(d, offset);
          notches
            ..moveTo(r.left, r.top)
            ..lineTo(r.left + k, r.top)
            ..lineTo(r.left, r.top + k)
            ..close()
            ..moveTo(r.right, r.top)
            ..lineTo(r.right, r.top + k)
            ..lineTo(r.right - k, r.top)
            ..close()
            ..moveTo(r.left, r.bottom)
            ..lineTo(r.left, r.bottom - k)
            ..lineTo(r.left + k, r.bottom)
            ..close()
            ..moveTo(r.right, r.bottom)
            ..lineTo(r.right - k, r.bottom)
            ..lineTo(r.right, r.bottom - k)
            ..close();
        }
      }
      final paint =
          Paint()
            ..color = board.destination
            ..strokeCap = StrokeCap.round
            ..strokeWidth = sq * 0.26;
      if (dots.isNotEmpty) canvas.drawPoints(ui.PointMode.points, dots, paint);
      // Notches on a corner square would poke out of the rounded corner.
      final clip = radius > 0;
      if (clip) {
        canvas.save();
        canvas.clipRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(radius)),
        );
      }
      canvas.drawPath(notches, paint..style = PaintingStyle.fill);
      if (clip) canvas.restore();
    }

    // 8. Promotion picker: the board dims under a tonal veil, and four tiles
    // cut from the board's own light squares hold what the pawn may become,
    // from the promotion square toward the centre.
    if (promotion != null) {
      _paintPromotion(canvas, offset, promotion, rect, radius, surface, atlas);
    }
  }

  void _paintPromotion(
    Canvas canvas,
    Offset offset,
    ({int from, int to}) promotion,
    Rect board,
    double radius,
    ui.Image? surface,
    PieceAtlas atlas,
  ) {
    final theme = _theme.board;
    final sq = squareSize;
    canvas.drawRRect(
      RRect.fromRectAndRadius(board, Radius.circular(radius)),
      Paint()..color = theme.veil,
    );
    final black = TesseraPiece.isBlack(_position[promotion.from]);
    // Toward the centre: down the board from rank 8, up it from rank 1.
    final step = TesseraSquare.rank(promotion.to) == 7 ? -8 : 8;
    final cells = [for (var i = 0; i < 4; i++) promotion.to + step * i];
    var strip = _squareRect(cells.first, offset);
    for (final c in cells.skip(1)) {
      strip = strip.expandToInclude(_squareRect(c, offset));
    }
    // A strip on the a- or h-file starts in a board corner: that corner takes
    // the board's own rounding, so the strip never pokes past the board.
    bool near(double a, double b) => (a - b).abs() < 0.5;
    final left = near(strip.left, board.left);
    final right = near(strip.right, board.right);
    final top = near(strip.top, board.top);
    final bottom = near(strip.bottom, board.bottom);
    final inner = Radius.circular(sq * 0.1);
    final outer = Radius.circular(math.max(radius, sq * 0.1));
    final shape = RRect.fromRectAndCorners(
      strip,
      topLeft: left && top ? outer : inner,
      topRight: right && top ? outer : inner,
      bottomLeft: left && bottom ? outer : inner,
      bottomRight: right && bottom ? outer : inner,
    );
    canvas.save();
    canvas.clipRRect(shape);
    // A light underlay first: at fractional square sizes the antialiased
    // edges of neighbouring tiles leave a sliver the veiled board would show
    // through as a dark seam.
    canvas.drawRect(strip, Paint()..color = theme.light);
    if (surface != null) {
      // Screen square (2, 2) is a light square in the middle of the baked
      // surface: same material as the board, away from its rounded corners.
      // Inset by two pixels' worth of texels: a cell edge's partly covered
      // pixel samples up to a pixel beyond the cell, and that must still
      // land on this square, never on the dark ones around it.
      final tile = surface.width / 8;
      final src = Rect.fromLTWH(
        2 * tile,
        2 * tile,
        tile,
        tile,
      ).deflate(2 * tile / sq);
      final paint = Paint()..filterQuality = FilterQuality.low;
      for (final c in cells) {
        canvas.drawImageRect(surface, src, _squareRect(c, offset), paint);
      }
    }
    final hover = _promotionHover;
    if (hover != null && hover >= 0 && hover < 4) {
      canvas.drawRect(
        _squareRect(cells[hover], offset),
        Paint()..color = theme.selected,
      );
    }
    canvas.restore();
    // A self-coloured edge, not a shadow: the strip reads as part of the
    // board pulled forward. Inset by half its width so it stays on the board.
    final edge = math.max(1.0, sq * 0.02);
    canvas.drawRRect(
      shape.deflate(edge / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = edge
        ..color = theme.dark.withValues(alpha: 0.45),
    );
    final scale = sq / atlas.cell * 0.9;
    var n = 0;
    for (var i = 0; i < 4; i++) {
      final code = TesseraPiece.make(TesseraPiece.promotions[i], black: black);
      final c = offset + squareCenter(cells[i]);
      final size = atlas.cell * scale;
      _pushSprite(
        n++,
        atlas,
        TesseraPiece.atlasIndex(code),
        c.dx - size / 2,
        c.dy - size / 2,
        scale,
      );
    }
    _drawSprites(canvas, atlas, n);
  }

  /// Progress of a paper mark that started at [start]: 1 at rest (null),
  /// 0 while it waits for its piece to land (-1).
  double _paperProgress(double? start, double duration) {
    if (start == null) return 1;
    if (start < 0) return 0;
    return _easeOut(((_now - start) / duration).clamp(0.0, 1.0));
  }

  /// A paper mark on [square]: drawn from the baked [PaperMarks] at rest,
  /// painted live while it is still folding ([progress] below 1).
  void _paintPaperMark(
    Canvas canvas,
    Offset offset,
    double radius,
    int square,
    int kind,
    double progress,
  ) {
    if (progress <= 0) return;
    final r = _squareRect(square, offset);
    final lightTile =
        (TesseraSquare.file(square) + TesseraSquare.rank(square)).isOdd;
    final f = TesseraSquare.file(square);
    final k = TesseraSquare.rank(square);
    // A mark on a board corner square must keep the board's rounding.
    final corner = radius > 0 && (f == 0 || f == 7) && (k == 0 || k == 7);
    if (corner) {
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(
          offset & Size.square(size.shortestSide),
          Radius.circular(radius),
        ),
      );
    }
    if (progress >= 1) {
      final marks = PaperMarks.of(_theme.board, squareSize * _dpr);
      canvas.drawImageRect(
        marks.image,
        marks.src(kind, lightTile: lightTile),
        r,
        Paint()..filterQuality = FilterQuality.low,
      );
    } else {
      final colors = PaperColors.of(_theme.board);
      final px = 1 / _dpr;
      switch (kind) {
        case PaperMarks.dogEar:
          paintDogEar(canvas, r, colors, lightTile, progress, px);
        case PaperMarks.cut:
          paintCutTile(
            canvas,
            r,
            colors,
            lightTile,
            paperCutRest * progress,
            px,
          );
        default:
          paintCreaseScar(canvas, r, colors, px);
      }
    }
    if (corner) canvas.restore();
  }

  /// A captured piece folding shut on its vertical crease, its right half
  /// laid over the left with the plain reverse up, then sliding out.
  void _paintFold(
    Canvas canvas,
    Offset offset,
    PieceAtlas atlas,
    _CaptureRun f,
  ) {
    final t = f.progress(_now);
    // Folding over the first half; sliding out from a third of the way, so
    // it is already on its way while the fold closes.
    final out = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
    final away = out * out;
    final alpha = 1 - away;
    if (alpha <= 0) return;
    final sq = squareSize;
    final o = offset + squareOrigin(f.square);
    final idx = TesseraPiece.atlasIndex(f.code);
    final half = atlas.cell / 2;
    final left = Rect.fromLTWH(
      atlas.srcLeft(idx),
      atlas.srcTop(idx),
      half,
      atlas.cell,
    );
    final k = math.cos(math.pi * _easeInOut((t / 0.5).clamp(0.0, 1.0)));
    final opacity = Color.fromRGBO(0, 0, 0, alpha);
    canvas.save();
    canvas.translate(o.dx + sq * 0.42 * away, o.dy + sq * 0.24 * away);
    canvas.drawImageRect(
      atlas.image,
      left,
      Rect.fromLTWH(0, 0, sq / 2, sq),
      Paint()
        ..filterQuality = atlas.filterQuality
        ..color = opacity,
    );
    canvas.translate(sq / 2, 0);
    canvas.scale(k.abs() < 0.02 ? (k.isNegative ? -0.02 : 0.02) : k, 1);
    final reverse =
        TesseraPiece.isBlack(f.code)
            ? PaperPieces.blackReverse
            : PaperPieces.whiteReverse;
    canvas.drawImageRect(
      atlas.image,
      left.translate(half, 0),
      Rect.fromLTWH(0, 0, sq / 2, sq),
      Paint()
        ..filterQuality = atlas.filterQuality
        ..color = opacity
        ..colorFilter =
            k >= 0
                // Turning away from the light as it closes.
                ? ColorFilter.mode(
                  Color.fromRGBO(0, 0, 0, (1 - k) * 0.3),
                  BlendMode.srcATop,
                )
                // Over the fold: the plain back of the paper.
                : ColorFilter.mode(reverse, BlendMode.srcIn),
    );
    canvas.restore();
  }

  /// A promoted pawn turning over like a card: the pawn narrows to its
  /// edge, and the new piece opens from it.
  void _paintFlip(Canvas canvas, Offset offset, PieceAtlas atlas, _PromoRun f) {
    final t = f.progress(_now);
    final s = math.cos(math.pi * t).abs();
    final code = t < 0.5 ? f.from : f.to;
    final idx = TesseraPiece.atlasIndex(code);
    final c = offset + squareCenter(f.square);
    final sq = squareSize;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(math.max(s, 0.02), 1);
    canvas.drawImageRect(
      atlas.image,
      Rect.fromLTWH(
        atlas.srcLeft(idx),
        atlas.srcTop(idx),
        atlas.cell,
        atlas.cell,
      ),
      Rect.fromCenter(center: Offset.zero, width: sq, height: sq),
      Paint()
        ..filterQuality = atlas.filterQuality
        ..colorFilter = ColorFilter.mode(
          Color.fromRGBO(0, 0, 0, (1 - s) * 0.35),
          BlendMode.srcATop,
        ),
    );
    canvas.restore();
  }

  /// Paper pieces in the air throw a longer, softer shadow down and to the
  /// right the higher they rise; it stays on the board under a knight's hop.
  void _paintLiftShadows(Canvas canvas, Offset offset, PieceAtlas atlas) {
    final sq = squareSize;
    final shadow = atlas.shadow;
    for (final f in _flights) {
      final t = f.progress(_now);
      final up = math.sin(math.pi * t) * (0.3 + f.arc * 1.6);
      if (up <= 0.01) continue;
      final ground =
          Offset.lerp(f.from, squareCenter(f.to), _flightEase(f, t))!;
      final c = offset + ground + const Offset(0.05, 0.075) * (sq * up);
      final idx = TesseraPiece.atlasIndex(f.code);
      canvas.drawImageRect(
        shadow,
        Rect.fromLTWH(
          atlas.srcLeft(idx),
          atlas.srcTop(idx),
          atlas.cell,
          atlas.cell,
        ),
        Rect.fromCenter(center: c, width: sq, height: sq),
        Paint()
          ..filterQuality = atlas.filterQuality
          ..color = Color.fromRGBO(0, 0, 0, 0.3 * up.clamp(0.0, 1.0)),
      );
    }
  }

  static double _promoDuration(TesseraPromotion style) => switch (style) {
    TesseraPromotion.dissolve => 520,
    TesseraPromotion.flip => 340,
    TesseraPromotion.unstitch => 440,
    TesseraPromotion.press => 260,
    TesseraPromotion.rise => 440,
    TesseraPromotion.swap => 1,
  };

  Rect _src(PieceAtlas atlas, int code) {
    final idx = TesseraPiece.atlasIndex(code);
    return Rect.fromLTWH(
      atlas.srcLeft(idx),
      atlas.srcTop(idx),
      atlas.cell,
      atlas.cell,
    );
  }

  /// A piece arriving: squashed, pressed or settling on its base.
  void _paintLanding(
    Canvas canvas,
    Offset offset,
    PieceAtlas atlas,
    _Landing l,
  ) {
    final t = l.progress(_now);
    final sq = squareSize;
    var sx = 1.0;
    var sy = 1.0;
    var dy = 0.0;
    switch (l.kind) {
      case TesseraLanding.squash:
        // Soft stuff flattens on contact and recovers.
        final a = math.sin(math.pi * math.min(1.0, t * 1.4)) * (1 - t);
        sx = 1 + 0.12 * a;
        sy = 1 - 0.16 * a;
      case TesseraLanding.press:
        // A stamp: pressed down, then lifted to rest.
        final a = math.sin(math.pi * t);
        sx = 1 - 0.07 * a;
        sy = sx;
      case TesseraLanding.settle:
        // Set down on a hard table: two small rebounds.
        dy = -math.sin(2 * math.pi * t).abs() * (1 - t) * (1 - t) * 0.045 * sq;
      case TesseraLanding.sway:
        // Still hanging: the swing the flight ended on, dying away over a
        // cycle and a half.
        final a = _landingTurn(l, t);
        if (a.abs() < 1e-4) break;
        final top = offset + squareOrigin(l.square) + Offset(sq / 2, sq * 0.1);
        canvas.save();
        canvas.translate(top.dx, top.dy);
        canvas.rotate(a);
        canvas.drawImageRect(
          atlas.image,
          _src(atlas, l.code),
          Rect.fromLTWH(-sq / 2, -sq * 0.1, sq, sq),
          Paint()..filterQuality = atlas.filterQuality,
        );
        canvas.restore();
        return;
      default:
        break;
    }
    final o = offset + squareOrigin(l.square);
    // Anchored on the piece's base, so it flattens onto the board.
    final base = Offset(o.dx + sq / 2, o.dy + sq * 0.89 + dy);
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.scale(sx, sy);
    canvas.drawImageRect(
      atlas.image,
      _src(atlas, l.code),
      Rect.fromLTWH(-sq / 2, -sq * 0.89, sq, sq),
      Paint()..filterQuality = atlas.filterQuality,
    );
    canvas.restore();
  }

  void _paintPromo(
    Canvas canvas,
    Offset offset,
    PieceAtlas atlas,
    _PromoRun f,
  ) {
    switch (f.style) {
      case TesseraPromotion.flip:
        _paintFlip(canvas, offset, atlas, f);
      case TesseraPromotion.unstitch:
        // Cell by cell, the pawn's stitches are swapped for the new piece's.
        final t = f.progress(_now);
        final o = offset + squareOrigin(f.square);
        final swapped = (t * _cells).floor();
        _drawCells(canvas, atlas, f.to, o, f.square, (i) => i < swapped, 1);
        _drawCells(canvas, atlas, f.from, o, f.square, (i) => i >= swapped, 1);
      case TesseraPromotion.press:
        // The new piece is pressed onto the square like a print.
        final t = f.progress(_now);
        final sq = squareSize;
        final c = offset + squareCenter(f.square);
        final e = _easeOut(t);
        final grow = 1.16 - 0.16 * e;
        canvas.drawImageRect(
          atlas.image,
          _src(atlas, f.from),
          Rect.fromCenter(center: c, width: sq, height: sq),
          Paint()
            ..filterQuality = atlas.filterQuality
            ..color = Color.fromRGBO(0, 0, 0, (1 - t * 2.2).clamp(0.0, 1.0)),
        );
        canvas.drawImageRect(
          atlas.image,
          _src(atlas, f.to),
          Rect.fromCenter(center: c, width: sq * grow, height: sq * grow),
          Paint()
            ..filterQuality = atlas.filterQuality
            ..color = Color.fromRGBO(0, 0, 0, (t * 1.7).clamp(0.0, 1.0)),
        );
      case TesseraPromotion.rise:
        // Below the pieces' base line is inside the board: the pawn goes
        // down into it and the new piece comes up out of it.
        final t = f.progress(_now);
        final sq = squareSize;
        final o = offset + squareOrigin(f.square);
        final down = math.pow((t / 0.55).clamp(0.0, 1.0), 2).toDouble();
        final up = _easeOut(((t - 0.35) / 0.65).clamp(0.0, 1.0));
        final paint = Paint()..filterQuality = atlas.filterQuality;
        canvas.save();
        canvas.clipRect(
          Rect.fromLTRB(o.dx - sq, o.dy - sq, o.dx + 2 * sq, o.dy + sq * 0.92),
        );
        if (down < 1) {
          canvas.drawImageRect(
            atlas.image,
            _src(atlas, f.from),
            Rect.fromLTWH(o.dx, o.dy + down * 0.9 * sq, sq, sq),
            paint,
          );
        }
        if (up > 0) {
          canvas.drawImageRect(
            atlas.image,
            _src(atlas, f.to),
            Rect.fromLTWH(o.dx, o.dy + (1 - up) * 0.9 * sq, sq, sq),
            paint,
          );
        }
        canvas.restore();
      case TesseraPromotion.dissolve || TesseraPromotion.swap:
        break;
    }
  }

  void _paintCapture(
    Canvas canvas,
    Offset offset,
    PieceAtlas atlas,
    _CaptureRun f,
  ) {
    final t = f.progress(_now);
    final sq = squareSize;
    final o = offset + squareOrigin(f.square);
    final src = _src(atlas, f.code);
    final cell = Rect.fromLTWH(0, 0, sq, sq);
    final paint = Paint()..filterQuality = atlas.filterQuality;
    switch (f.style) {
      case TesseraCapture.fold:
        _paintFold(canvas, offset, atlas, f);
      case TesseraCapture.shatter:
        // Shards break from an impact point and fly apart, falling.
        final e = _easeOut(t);
        final fall = t * t;
        final alpha = (1 - math.pow(t, 1.6)).clamp(0.0, 1.0).toDouble();
        if (alpha <= 0) return;
        paint.color = Color.fromRGBO(0, 0, 0, alpha);
        for (var i = 0; i < _shards.length; i++) {
          final shard = _shards[i];
          final c = _shardCentroid(shard);
          final dir = c - _impact;
          final len = dir.distance;
          final unit = len == 0 ? const Offset(0, -1) : dir / len;
          final spin = (i.isEven ? 1 : -1) * (0.6 + 0.25 * (i % 3)) * t;
          final at =
              o + c * sq + unit * (0.5 * sq * e) + Offset(0, 0.65 * sq * fall);
          canvas.save();
          canvas.translate(at.dx, at.dy);
          canvas.rotate(spin);
          canvas.translate(-c.dx * sq, -c.dy * sq);
          canvas.clipPath(_shardPath(shard, sq));
          canvas.drawImageRect(atlas.image, src, cell, paint);
          canvas.restore();
        }
      case TesseraCapture.split:
        // A crack runs through the piece; the halves part, tip and drop.
        final e = _easeOut(t);
        final fall = t * t;
        final alpha = (1 - t * t).clamp(0.0, 1.0);
        if (alpha <= 0) return;
        paint.color = Color.fromRGBO(0, 0, 0, alpha);
        for (final (half, side) in _halves) {
          final c = _centroid(half);
          final at = o + c * sq + Offset(side * 0.2 * sq * e, 0.6 * sq * fall);
          canvas.save();
          canvas.translate(at.dx, at.dy);
          canvas.rotate(side * 0.45 * t);
          canvas.translate(-c.dx * sq, -c.dy * sq);
          canvas.clipPath(_polygon(half, sq));
          canvas.drawImageRect(atlas.image, src, cell, paint);
          canvas.restore();
        }
      case TesseraCapture.sink:
        // Pressed into the board: shrinking on its base and darkening.
        final e = t * t;
        final s = 1 - 0.45 * e;
        final alpha = (1 - t * t * t).clamp(0.0, 1.0);
        canvas.save();
        canvas.translate(o.dx + sq / 2, o.dy + sq * 0.89 + 0.05 * sq * t);
        canvas.scale(s, s);
        canvas.drawImageRect(
          atlas.image,
          src,
          Rect.fromLTWH(-sq / 2, -sq * 0.89, sq, sq),
          paint
            ..color = Color.fromRGBO(0, 0, 0, alpha)
            ..colorFilter = ColorFilter.mode(
              Color.fromRGBO(0, 0, 0, 0.55 * t),
              BlendMode.srcATop,
            ),
        );
        canvas.restore();
      case TesseraCapture.slide:
        // Knocked off its square the way the attacker came, gathering speed.
        final center = squareCenter(f.square);
        var dir = const Offset(0.6, 0.8);
        final came = f.from;
        if (came != null && (center - came).distance > 1) {
          dir = (center - came) / (center - came).distance;
        }
        final e = t * t;
        final at = offset + center + dir * (0.95 * sq * e);
        canvas.save();
        canvas.translate(at.dx, at.dy);
        canvas.rotate(0.35 * t * (dir.dx >= 0 ? 1 : -1));
        canvas.drawImageRect(
          atlas.image,
          src,
          Rect.fromCenter(center: Offset.zero, width: sq, height: sq),
          paint..color = Color.fromRGBO(0, 0, 0, (1 - e).clamp(0.0, 1.0)),
        );
        canvas.restore();
      case TesseraCapture.unstitch:
        // Comes apart a few cells at a time, in a fixed scattered order.
        final left = ((1 - t) * _cells).ceil();
        _drawCells(canvas, atlas, f.code, o, f.square, (i) => i < left, 1);
      case TesseraCapture.shrink:
        // Shrinks to a point while turning a quarter.
        final e = t * t;
        final s = 1 - e;
        if (s <= 0.01) return;
        canvas.save();
        canvas.translate(o.dx + sq / 2, o.dy + sq / 2);
        canvas.rotate(math.pi / 2 * e);
        canvas.scale(s, s);
        canvas.drawImageRect(
          atlas.image,
          src,
          Rect.fromCenter(center: Offset.zero, width: sq, height: sq),
          paint,
        );
        canvas.restore();
      case TesseraCapture.topple:
        // Tips over on the edge of its base away from the attacker, falling
        // faster as it goes, and fades as it lies down.
        final center = squareCenter(f.square);
        final came = f.from;
        final across = came == null ? 0.0 : (center - came).dx;
        // Away from the attacker; from straight above or below, away from
        // the nearer edge; and never over the edge of the board.
        var side =
            across.abs() > 1 ? across.sign : (center.dx < 4 * sq ? 1.0 : -1.0);
        final origin = squareOrigin(f.square);
        if (side > 0 && origin.dx + sq > 7.5 * sq) side = -1;
        if (side < 0 && origin.dx < 0.5 * sq) side = 1;
        final fall = t * t;
        final alpha = (1 - (t - 0.55) / 0.45).clamp(0.0, 1.0);
        if (alpha <= 0) return;
        final edge = sq * (0.5 + 0.24 * side);
        canvas.save();
        canvas.translate(o.dx + edge, o.dy + sq * 0.89);
        canvas.rotate(side * math.pi / 2 * fall);
        canvas.drawImageRect(
          atlas.image,
          src,
          Rect.fromLTWH(-edge, -sq * 0.89, sq, sq),
          paint..color = Color.fromRGBO(0, 0, 0, alpha),
        );
        canvas.restore();
      case TesseraCapture.flatten:
        // Squashed flat where it stands, spreading as it goes down.
        final e = _easeOut(t);
        final alpha = (1 - t * t).clamp(0.0, 1.0);
        if (alpha <= 0) return;
        canvas.save();
        canvas.translate(o.dx + sq / 2, o.dy + sq * 0.89);
        canvas.scale(1 + 0.32 * e, math.max(0.04, 1 - 0.94 * e));
        canvas.drawImageRect(
          atlas.image,
          src,
          Rect.fromLTWH(-sq / 2, -sq * 0.89, sq, sq),
          paint..color = Color.fromRGBO(0, 0, 0, alpha),
        );
        canvas.restore();
      case TesseraCapture.pluck:
        // Pulled up off the board toward the viewer, growing as it comes.
        final e = _easeOut(t);
        final alpha = (1 - math.pow(t, 1.4)).clamp(0.0, 1.0).toDouble();
        if (alpha <= 0) return;
        final grow = 1 + 0.24 * e;
        final c = offset + squareCenter(f.square) + Offset(0, -0.2 * sq * e);
        canvas.drawImageRect(
          atlas.image,
          src,
          Rect.fromCenter(center: c, width: sq * grow, height: sq * grow),
          paint..color = Color.fromRGBO(0, 0, 0, alpha),
        );
      case TesseraCapture.fade || TesseraCapture.fadeAway:
        break;
    }
  }

  static bool _capturedUnder(TesseraCapture style) =>
      style == TesseraCapture.sink ||
      style == TesseraCapture.unstitch ||
      style == TesseraCapture.flatten ||
      style == TesseraCapture.topple ||
      style == TesseraCapture.pluck;

  static const int _grid = 7;
  static const int _cells = _grid * _grid;

  /// Draws the cells of piece [code] on the square at [o] that [keep]
  /// selects by their rank in a scattered order fixed per square.
  void _drawCells(
    Canvas canvas,
    PieceAtlas atlas,
    int code,
    Offset o,
    int square,
    bool Function(int rank) keep,
    double alpha,
  ) {
    final sq = squareSize;
    final step = sq / _grid;
    final clip = Path();
    var any = false;
    for (var i = 0; i < _cells; i++) {
      // A permutation of the cells: 17 is coprime with 49.
      final rank = (i * 17 + square * 5) % _cells;
      if (!keep(rank)) continue;
      any = true;
      clip.addRect(
        Rect.fromLTWH(
          o.dx + (i % _grid) * step,
          o.dy + (i ~/ _grid) * step,
          step + 0.5,
          step + 0.5,
        ),
      );
    }
    if (!any) return;
    canvas.save();
    canvas.clipPath(clip);
    canvas.drawImageRect(
      atlas.image,
      _src(atlas, code),
      o & Size.square(sq),
      Paint()
        ..filterQuality = atlas.filterQuality
        ..color = Color.fromRGBO(0, 0, 0, alpha),
    );
    canvas.restore();
  }

  // Shards of a broken piece: a fan from the impact point to the cell's
  // edge, in unit coordinates of the piece's cell.
  static const Offset _impact = Offset(0.52, 0.56);
  static const List<List<Offset>> _shards = [
    [_impact, Offset(0.05, 0.05), Offset(0.5, 0.0)],
    [_impact, Offset(0.5, 0.0), Offset(0.95, 0.05)],
    [_impact, Offset(0.95, 0.05), Offset(1.0, 0.48)],
    [_impact, Offset(1.0, 0.48), Offset(0.95, 0.95)],
    [_impact, Offset(0.95, 0.95), Offset(0.5, 1.0)],
    [_impact, Offset(0.5, 1.0), Offset(0.05, 0.95)],
    [_impact, Offset(0.05, 0.95), Offset(0.0, 0.5)],
    [_impact, Offset(0.0, 0.5), Offset(0.05, 0.05)],
  ];

  // The two halves of a cracked piece, split by a jagged line from the top
  // edge to the base; -1 is the left half, 1 the right.
  static const List<Offset> _crack = [
    Offset(0.6, 0.0),
    Offset(0.55, 0.24),
    Offset(0.62, 0.41),
    Offset(0.47, 0.6),
    Offset(0.54, 0.77),
    Offset(0.43, 1.0),
  ];
  static final List<(List<Offset>, double)> _halves = [
    ([const Offset(0, 0), ..._crack, const Offset(0, 1)], -1),
    ([const Offset(1, 0), const Offset(1, 1), ..._crack.reversed], 1),
  ];

  static Offset _centroid(List<Offset> points) {
    var sum = Offset.zero;
    for (final p in points) {
      sum += p;
    }
    return sum / points.length.toDouble();
  }

  static Path _polygon(List<Offset> points, double sq) {
    final path = Path()..moveTo(points[0].dx * sq, points[0].dy * sq);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx * sq, p.dy * sq);
    }
    return path..close();
  }

  void _paintCoordinates(Canvas canvas, Offset offset, double side) {
    final (labels, recordedSide) = CoordinateCache.of(
      side,
      _orientation,
      _theme.board,
    );
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    if (recordedSide != side) canvas.scale(side / recordedSide);
    canvas.drawPicture(labels);
    canvas.restore();
  }

  /// A highlight image ([TesseraBoardTheme.lastMoveImage], say) stretched
  /// over [square], once it has loaded.
  void _paintSquareImage(
    Canvas canvas,
    Offset offset,
    ImageProvider provider,
    int square,
  ) {
    final image = TesseraImage.of(provider).image;
    if (image == null) return;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      _squareRect(square, offset),
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  static Offset _shardCentroid(List<Offset> s) => (s[0] + s[1] + s[2]) / 3;

  static Path _shardPath(List<Offset> s, double sq) =>
      Path()
        ..moveTo(s[0].dx * sq, s[0].dy * sq)
        ..lineTo(s[1].dx * sq, s[1].dy * sq)
        ..lineTo(s[2].dx * sq, s[2].dy * sq)
        ..close();

  static double _easeInOut(double t) =>
      t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;

  /// Ink or paper for the keyboard cursor, whichever reads better against
  /// the square as actually painted (its tone plus any highlight on it).
  Color _cursorInk(int square, TesseraBoardTheme theme) {
    final dark =
        (TesseraSquare.file(square) + TesseraSquare.rank(square)).isEven;
    var under = dark ? theme.dark : theme.light;
    final last = _lastMove;
    if (last != null && last.from == square) {
      under = Color.alphaBlend(
        theme.lastMove.withValues(alpha: theme.lastMove.a * 0.6),
        under,
      );
    }
    if (last != null && last.to == square) {
      under = Color.alphaBlend(theme.lastMove, under);
    }
    if (_premoves.any((m) => m.from == square || m.to == square)) {
      under = Color.alphaBlend(theme.premove, under);
    }
    if (_selected == square) under = Color.alphaBlend(theme.selected, under);
    if (_checkSquare == square) {
      under = Color.alphaBlend(theme.check.withValues(alpha: 0.62), under);
    }
    const ink = Color(0xFF0B0A09);
    const paper = Color(0xFFFAF9F6);
    double contrast(Color a, Color b) {
      final la = a.computeLuminance();
      final lb = b.computeLuminance();
      return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
    }

    return contrast(under, ink) >= contrast(under, paper) ? ink : paper;
  }

  /// The highlight shape of [square]: its rect, with the board's rounding on
  /// whichever of its corners is also a corner of the board.
  RRect _tile(int square, Offset offset, double radius) {
    final r = _squareRect(square, offset);
    if (radius <= 0) return RRect.fromRectAndRadius(r, Radius.zero);
    final o = squareOrigin(square);
    final sq = squareSize;
    final side = sq * 8;
    final left = o.dx < sq / 2;
    final top = o.dy < sq / 2;
    final right = o.dx + sq > side - sq / 2;
    final bottom = o.dy + sq > side - sq / 2;
    final round = Radius.circular(radius);
    return RRect.fromRectAndCorners(
      r,
      topLeft: left && top ? round : Radius.zero,
      topRight: right && top ? round : Radius.zero,
      bottomLeft: left && bottom ? round : Radius.zero,
      bottomRight: right && bottom ? round : Radius.zero,
    );
  }

  void _paintDragged(Canvas canvas, Offset offset) {
    final square = _dragSquare;
    final point = _dragPoint;
    if (square == null || point == null) return;
    final code = _position[square];
    if (code == 0) return;
    final sq = squareSize;
    final lift =
        _dragStart < 0 ? 0.0 : ((_now - _dragStart) / 110).clamp(0.0, 1.0);
    final grow = 1 + (_handScale - 1) * _easeOut(lift);
    // Rasterized once at the fully lifted size: following `grow` would build
    // a new atlas for every size bucket the lift passes through.
    final atlas = PieceAtlas.of(_theme.pieces, sq * _handScale * _dpr);
    final idx = TesseraPiece.atlasIndex(code);
    final src = Rect.fromLTWH(
      atlas.srcLeft(idx),
      atlas.srcTop(idx),
      atlas.cell,
      atlas.cell,
    );
    final c = offset + point;
    final size = sq * grow;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(_tilt);
    // A tight shadow cast down and to the right, growing with the lift.
    canvas.drawImageRect(
      atlas.image,
      src,
      Rect.fromCenter(
        center: Offset(sq * 0.05 * lift, sq * 0.1 * lift),
        width: size,
        height: size,
      ),
      Paint()
        ..colorFilter = const ColorFilter.mode(
          Color(0x38000000),
          BlendMode.srcIn,
        )
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sq * 0.035 + 0.5,
          sigmaY: sq * 0.035 + 0.5,
        ),
    );
    canvas.drawImageRect(
      atlas.image,
      src,
      Rect.fromCenter(center: Offset.zero, width: size, height: size),
      Paint()..filterQuality = FilterQuality.medium,
    );
    canvas.restore();
  }

  void _paintShape(
    Canvas canvas,
    Offset offset,
    TesseraShape shape,
    Paint paint,
  ) {
    final palette = _theme.board.arrows;
    paint.color = palette[shape.color.clamp(0, palette.length - 1)];
    final sq = squareSize;
    final Path path;
    switch (shape) {
      case TesseraArrow(:final from, :final to):
        if (from == to) return;
        path = arrowPath(
          offset + squareCenter(from),
          offset + squareCenter(to),
          sq,
          bend: arrowBends(shape),
        );
      case TesseraRing(:final square):
        path = ringPath(offset + squareCenter(square), sq, square);
    }
    canvas.drawPath(path, paint);
  }

  Rect _squareRect(int square, Offset offset) =>
      (offset + squareOrigin(square)) & Size.square(squareSize);

  void _pushSprite(
    int i,
    PieceAtlas atlas,
    int index,
    double x,
    double y,
    double scale,
  ) {
    if ((i + 1) * 4 > _xf.length) {
      _xf = Float32List(_xf.length * 2)..setAll(0, _xf);
      _rc = Float32List(_rc.length * 2)..setAll(0, _rc);
    }
    final j = i * 4;
    _xf[j] = scale; // scos
    _xf[j + 1] = 0; // ssin
    _xf[j + 2] = x;
    _xf[j + 3] = y;
    final l = atlas.srcLeft(index);
    final t = atlas.srcTop(index);
    _rc[j] = l;
    _rc[j + 1] = t;
    _rc[j + 2] = l + atlas.cell;
    _rc[j + 3] = t + atlas.cell;
  }

  /// A sprite centred on [center] at [scale], turned by [angle] about the
  /// point [pivot] of the way down its cell.
  void _pushTurned(
    int i,
    PieceAtlas atlas,
    int index,
    Offset center,
    double scale,
    double angle,
    double pivot,
  ) {
    final cell = atlas.cell;
    if (angle == 0) {
      _pushSprite(
        i,
        atlas,
        index,
        center.dx - cell * scale / 2,
        center.dy - cell * scale / 2,
        scale,
      );
      return;
    }
    // RSTransform maps a source point (x, y) to
    // (tx + c*x - s*y, ty + s*x + c*y); solve for the translation that keeps
    // the pivot where it would sit unturned.
    final c = scale * math.cos(angle);
    final sn = scale * math.sin(angle);
    final ax = cell / 2;
    final ay = cell * pivot;
    final wx = center.dx;
    final wy = center.dy + (pivot - 0.5) * cell * scale;
    _pushSprite(
      i,
      atlas,
      index,
      wx - (c * ax - sn * ay),
      wy - (sn * ax + c * ay),
      scale,
    );
    final j = i * 4;
    _xf[j] = c;
    _xf[j + 1] = sn;
  }

  /// One piece of an image set drawn straight from its [image] into [dst],
  /// turned by [turn] about its centre: the call an image drawn into a
  /// square makes, so it samples (with mipmaps) as that would.
  void _drawImagePiece(
    Canvas canvas,
    ui.Image image,
    Rect dst,
    double turn, [
    Paint? paint,
  ]) {
    final p = (paint ?? Paint())..filterQuality = FilterQuality.medium;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    if (turn == 0) {
      canvas.drawImageRect(image, src, dst, p);
      return;
    }
    final c = dst.center;
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..rotate(turn)
      ..translate(-c.dx, -c.dy)
      ..drawImageRect(image, src, dst, p)
      ..restore();
  }

  void _drawSprites(Canvas canvas, PieceAtlas atlas, int n) {
    if (n == 0) return;
    canvas.drawRawAtlas(
      atlas.image,
      Float32List.sublistView(_xf, 0, n * 4),
      Float32List.sublistView(_rc, 0, n * 4),
      null,
      null,
      null,
      Paint()..filterQuality = atlas.filterQuality,
    );
  }
}

/// A released piece waiting for the position change that moves it.
class _Drop {
  _Drop({
    required this.from,
    required this.code,
    required this.point,
    this.scale = RenderTesseraBoard._handScale,
  });

  final int from;
  final int code;
  final Offset point;

  /// Size while held: the hand size for a released piece, 1 for a pawn
  /// standing on its promotion square while the chosen piece is on its way.
  final double scale;
  double since = -1;
}

class _Flight {
  _Flight({
    required this.code,
    required this.to,
    required this.from,
    required this.start,
    required this.duration,
    required this.arc,
    required this.lift,
    this.morphTo,
    this.startScale = 1,
    this.profile = TesseraFlight.glide,
    this.steps = 1,
    this.lands = true,
    this.dir = Offset.zero,
    this.bowSide = 1,
    this.startTurn = 0,
    this.sways = false,
  });

  /// Which side of its travel a sweep bows to: 1 left, -1 right.
  final double bowSide;

  /// The tilt the piece had when this flight took over from an earlier one.
  final double startTurn;

  /// Whether arriving hands the swing on to a [TesseraLanding.sway].
  final bool sways;

  /// The set's flight feel, and the squares a stepped flight counts.
  final TesseraFlight profile;
  final int steps;

  /// The unit direction of travel, for flights that lean, swing or bow.
  final Offset dir;

  /// Whether arriving plays the set's landing (a piece sent home does not).
  final bool lands;
  bool landed = false;

  final int code;
  final int? morphTo;
  final int to;
  final Offset from;
  double start;
  final double duration;
  final double arc;
  final double lift;

  /// Scale at take-off, easing to 1 on landing (1.14 for a piece leaving
  /// the hand).
  final double startScale;
  bool morphed = false;

  int get landedCode => morphTo ?? code;

  double progress(double now) =>
      start < 0 ? 0 : ((now - start) / duration).clamp(0.0, 1.0);

  bool done(double now) => start >= 0 && now - start >= duration;
}

class _Fade {
  _Fade({
    required this.code,
    required this.square,
    required this.start,
    required this.delay,
    required this.duration,
    this.plain = false,
  });

  final int code;
  final int square;
  double start;
  final double delay;
  final double duration;

  /// Faded from the first frame of the move, without shrinking
  /// ([TesseraCapture.fadeAway]).
  final bool plain;

  double progress(double now) =>
      start < 0 ? 0 : ((now - start - delay) / duration).clamp(0.0, 1.0);

  bool done(double now) => start >= 0 && now - start >= delay + duration;
}

/// A captured piece leaving in its set's way.
class _CaptureRun {
  _CaptureRun({
    required this.style,
    required this.code,
    required this.square,
    required this.start,
    required this.delay,
    required this.duration,
    this.from,
  });

  final TesseraCapture style;
  final int code;
  final int square;

  /// Where the attacker came from, for a piece knocked off its square.
  final Offset? from;
  double start;
  final double delay;
  final double duration;

  double progress(double now) =>
      start < 0 ? 0 : ((now - start - delay) / duration).clamp(0.0, 1.0);

  bool done(double now) => start >= 0 && now - start >= delay + duration;
}

/// A piece arriving on its square in its set's way.
class _Landing {
  _Landing({
    required this.kind,
    required this.square,
    required this.code,
    required this.start,
    required this.duration,
    this.sideways = 0,
    this.turn0 = 0,
    this.fromSwing = false,
  });

  final TesseraLanding kind;

  /// The angle the arriving flight ended on, which a sway carries on from.
  final double turn0;

  /// Whether that flight was a swing; any other flight starts a sway
  /// upright and swings it from there.
  final bool fromSwing;

  /// The sideways part of the arriving flight's direction, -1 to 1.
  final double sideways;
  final int square;
  final int code;
  double start;
  final double duration;

  double progress(double now) =>
      start < 0 ? 0 : ((now - start) / duration).clamp(0.0, 1.0);

  bool done(double now) => start >= 0 && now - start >= duration;
}

/// A promoted pawn becoming its new piece in its set's way.
class _PromoRun {
  _PromoRun({
    required this.style,
    required this.square,
    required this.from,
    required this.to,
    required this.start,
    required this.duration,
  });

  final TesseraPromotion style;
  final int square;
  final int from;
  final int to;
  double start;
  final double duration;

  double progress(double now) =>
      start < 0 ? 0 : ((now - start) / duration).clamp(0.0, 1.0);

  bool done(double now) => start >= 0 && now - start >= duration;
}

class _FxRun {
  _FxRun({
    required this.mode,
    required this.square,
    required this.start,
    required this.delay,
    required this.duration,
    this.beforeCode,
  });

  final int mode;
  final int square;
  double start;
  final double delay;
  final double duration;
  final int? beforeCode;
  ui.Image? before;

  bool active(double now) => start >= 0 && now - start >= delay;

  double progress(double now) =>
      start < 0 ? 0 : ((now - start - delay) / duration).clamp(0.0, 1.0);

  bool done(double now) => start >= 0 && now - start >= delay + duration;

  void dispose() {
    before?.dispose();
    before = null;
  }
}
