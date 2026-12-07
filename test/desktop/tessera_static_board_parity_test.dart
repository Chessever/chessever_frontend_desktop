// Tessera must draw a static board exactly as chessground does before the
// CHESSEVER_TESSERA_BOARDS flag can ship. Each case renders the same
// arguments through chessground's StaticChessboard and through
// TesseraChessgroundBridge, captures both at the device pixel ratio, and
// compares them pixel by pixel.
//
// Run with TESSERA_PARITY_REPORT=1 for a per-case table.

import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chessever/desktop/widgets/app_static_chessboard.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/board_customization_utils.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Device pixel ratio of the case being run.
double _dpr = 2;

/// A middlegame with every piece kind of both sides on light and dark
/// squares.
const String _fen =
    'r1bqk2r/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R1BQK2R w KQkq - 0 1';

/// How far two captures may differ and still look the same. A channel
/// difference under 24 of 255 is invisible next to its neighbours; edge
/// antialiasing and mipmap rounding stay well under it.
const int _visibleDelta = 24;

/// Share of pixels allowed to differ visibly: about one pixel row of one
/// square's edge per board.
const double _maxVisibleShare = 0.002;

class _Diff {
  _Diff(this.maxDelta, this.meanDelta, this.visibleShare);
  final int maxDelta;
  final double meanDelta;
  final double visibleShare;

  @override
  String toString() =>
      'max ${maxDelta.toString().padLeft(3)}  '
      'mean ${meanDelta.toStringAsFixed(3)}  '
      'visible ${(visibleShare * 100).toStringAsFixed(3)}%';
}

_Diff _compare(Uint8List a, Uint8List b) {
  expect(a.length, b.length);
  var max = 0;
  var sum = 0;
  var visible = 0;
  final pixels = a.length ~/ 4;
  for (var i = 0; i < a.length; i += 4) {
    var px = 0;
    for (var c = 0; c < 4; c++) {
      final d = (a[i + c] - b[i + c]).abs();
      if (d > px) px = d;
    }
    sum += px;
    if (px > max) max = px;
    if (px > _visibleDelta) visible++;
  }
  return _Diff(max, sum / pixels, visible / pixels);
}

final GlobalKey _boundary = GlobalKey();

Future<void> _show(WidgetTester tester, Widget board) {
  return tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(devicePixelRatio: _dpr),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(key: _boundary, child: board),
        ),
      ),
    ),
  );
}

/// Lets image decodes and chessground's atlas build land, then settles.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<Uint8List> _grab(WidgetTester tester) async {
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _dpr);
    final data = await image.toByteData();
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

/// Frames of a board: settled on its first position, then, if [next] is
/// given, at each of [times] after the position changes to it.
Future<List<Uint8List>> _frames(
  WidgetTester tester,
  Widget Function(String fen, Move? lastMove) board, {
  required Move? lastMove,
  (String, Move)? next,
  List<Duration> times = const [],
}) async {
  await _show(tester, board(_fen, lastMove));
  await _settle(tester);
  final frames = [await _grab(tester)];
  if (next == null) return frames;
  await _show(tester, board(next.$1, next.$2));
  var at = Duration.zero;
  for (final t in times) {
    await tester.pump(t - at);
    at = t;
    frames.add(await _grab(tester));
  }
  await tester.pump(const Duration(seconds: 1));
  return frames;
}

cg.StaticChessboardSettings _settings(
  cg.ChessboardColorScheme scheme,
  cg.PieceAssets assets, {
  bool coordinates = false,
  Duration animation = Duration.zero,
}) {
  return cg.StaticChessboardSettings.fromBoardSettings(
    cg.ChessboardSettings(
      enableCoordinates: coordinates,
      animationDuration: animation,
      colorScheme: scheme,
      pieceAssets: assets,
    ),
  );
}

/// The colour scheme as the app applies it (its own highlight colours).
cg.ChessboardColorScheme _appScheme(cg.ChessboardColorScheme s) =>
    cg.ChessboardColorScheme(
      lightSquare: s.lightSquare,
      darkSquare: s.darkSquare,
      background: s.background,
      whiteCoordBackground: s.whiteCoordBackground,
      blackCoordBackground: s.blackCoordBackground,
      lastMove: const cg.HighlightDetails(solidColor: kLastMoveHighlightColor),
      selected: const cg.HighlightDetails(solidColor: kPrimaryColor),
      validMoves: kPrimaryColor,
      validPremoves: kPrimaryColor,
    );

Future<void> _load(
  WidgetTester tester,
  cg.StaticChessboardSettings settings,
  Side orientation,
) async {
  await tester.runAsync(() async {
    await cg.ChessgroundImages.instance.loadAll(
      settings.pieceAssets,
      devicePixelRatio: _dpr,
    );
    await TesseraChessgroundBridge.pieceSet(
      settings.pieceAssets,
      resolution: _dpr,
      duration: settings.animationDuration,
    ).precache();
    await TesseraChessgroundBridge.boardTheme(settings, orientation).precache();
  });
}

Future<List<_Diff>> _case(
  WidgetTester tester, {
  required cg.StaticChessboardSettings settings,
  double size = 320,
  Side orientation = Side.white,
  Move? lastMove,
  Map<Square, cg.SquareHighlight> highlights = const {},
  Map<Square, double> rotations = const {},
  (String, Move)? next,
  List<Duration> times = const [],
}) async {
  expect(
    TesseraChessgroundBridge.supports(
      settings: settings,
      shapes: const {},
      squareHighlights: highlights,
      lastMove: lastMove,
      onTouchedSquare: null,
    ),
    isTrue,
  );
  await _load(tester, settings, orientation);
  final chessground = await _frames(
    tester,
    (fen, move) => cg.StaticChessboard(
      size: size,
      orientation: orientation,
      fen: fen,
      lastMove: move,
      settings: settings,
      squareHighlights: highlights,
      pieceRotations: rotations,
    ),
    lastMove: lastMove,
    next: next,
    times: times,
  );
  // A different widget type: the board below starts from a fresh state.
  final tessera = await _frames(
    tester,
    (fen, move) => Builder(
      builder: (context) => TesseraChessgroundBridge.board(
        context: context,
        size: size,
        orientation: orientation,
        fen: fen,
        lastMove: move,
        settings: settings,
        squareHighlights: highlights,
        pieceRotations: rotations,
      ),
    ),
    lastMove: lastMove,
    next: next,
    times: times,
  );
  final diffs = <_Diff>[];
  for (var i = 0; i < chessground.length; i++) {
    final diff = _compare(chessground[i], tessera[i]);
    if (diff.visibleShare > _maxVisibleShare) {
      await _dump(tester, chessground[i], tessera[i]);
    }
    diffs.add(diff);
  }
  return diffs;
}

final bool _report = io.Platform.environment['TESSERA_PARITY_REPORT'] == '1';

/// With `TESSERA_PARITY_DUMP=dir`, every compared frame is written there as
/// `<n>_chessground.png`, `<n>_tessera.png` and `<n>_diff.png` (red where a
/// pixel differs visibly).
final String? _dumpDir = io.Platform.environment['TESSERA_PARITY_DUMP'];
int _dumped = 0;

Future<void> _dump(WidgetTester tester, Uint8List a, Uint8List b) async {
  final dir = _dumpDir;
  if (dir == null) return;
  final width = math.sqrt(a.length / 4).round();
  final mask = Uint8List(a.length);
  for (var i = 0; i < a.length; i += 4) {
    var d = 0;
    for (var c = 0; c < 4; c++) {
      d = math.max(d, (a[i + c] - b[i + c]).abs());
    }
    mask[i] = d > _visibleDelta ? 255 : 0;
    mask[i + 1] = d > 4 ? 96 : 0;
    mask[i + 3] = 255;
  }
  final n = _dumped++;
  await tester.runAsync(() async {
    for (final (name, rgba) in [
      ('chessground', a),
      ('tessera', b),
      ('diff', mask),
    ]) {
      final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
      final descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: width,
        height: rgba.length ~/ 4 ~/ width,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final codec = await descriptor.instantiateCodec();
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      io.File('$dir/${n}_$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}

void _check(String label, List<_Diff> diffs) {
  for (final (i, diff) in diffs.indexed) {
    final name = diffs.length == 1 ? label : '$label #$i';
    if (_report) {
      // ignore: avoid_print
      print('${name.padRight(34)} $diff');
    }
    expect(
      diff.visibleShare,
      lessThanOrEqualTo(_maxVisibleShare),
      reason: '$name: $diff',
    );
  }
}

void main() {
  void useDpr(double dpr) {
    // chessground keeps one decode per asset, made at the ratio it was first
    // asked for; an app runs at one ratio, so start each from scratch.
    if (dpr != _dpr) cg.ChessgroundImages.instance.clear();
    _dpr = dpr;
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.devicePixelRatio = dpr;
    view.physicalSize = const Size(1600, 1600);
  }

  setUp(() => useDpr(2));

  tearDown(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view.resetDevicePixelRatio();
    view.resetPhysicalSize();
  });

  testWidgets('every colour scheme, with the last move', (tester) async {
    for (final option in kBoardThemes) {
      final diff = await _case(
        tester,
        settings: _settings(
          _appScheme(option.colorScheme),
          cg.PieceSet.cburnett.assets,
        ),
        lastMove: NormalMove(from: Square.e2, to: Square.e4),
      );
      _check('scheme ${option.name}', diff);
    }
  });

  testWidgets('every piece set', (tester) async {
    for (final set in kPieceSets) {
      final diff = await _case(
        tester,
        settings: _settings(
          _appScheme(cg.ChessboardColorScheme.brown),
          set.assets,
        ),
      );
      _check('pieces ${set.name}', diff);
    }
  });

  testWidgets('coordinates, both orientations, solid and textured', (
    tester,
  ) async {
    for (final scheme in [
      cg.ChessboardColorScheme.blue,
      cg.ChessboardColorScheme.wood,
    ]) {
      for (final side in Side.values) {
        final diff = await _case(
          tester,
          settings: _settings(
            _appScheme(scheme),
            cg.PieceSet.merida.assets,
            coordinates: true,
          ),
          orientation: side,
        );
        _check(
          'coords ${side.name} '
          '${scheme.lightSquare.toARGB32().toRadixString(16)}',
          diff,
        );
      }
    }
  });

  testWidgets('result tints and a fallen king, at feed sizes', (tester) async {
    for (final size in [148.0, 203.0, 260.5]) {
      final diff = await _case(
        tester,
        size: size,
        settings: _settings(
          _appScheme(cg.ChessboardColorScheme.blue),
          cg.PieceSet.cburnett.assets,
        ),
        orientation: Side.black,
        highlights: {
          Square.e8: const cg.SquareHighlight(
            details: cg.HighlightDetails(solidColor: Color(0x99E53935)),
          ),
        },
        rotations: {Square.e8: -math.pi / 4},
      );
      _check('feed ${size.toStringAsFixed(1)}', diff);
    }
  });

  // Below 16 px squares chessground leaves its sprite sheet and draws each
  // piece on its own, for drawImageRect's mipmapped sampling.
  testWidgets('squares under 16 px', (tester) async {
    for (final dpr in [1.0, 1.25, 1.5, 2.0]) {
      useDpr(dpr);
      for (final size in [96.0, 117.0, 120.0]) {
        final diff = await _case(
          tester,
          size: size,
          settings: _settings(
            _appScheme(cg.ChessboardColorScheme.blue),
            cg.PieceSet.cburnett.assets,
          ),
          orientation: Side.black,
          lastMove: NormalMove(from: Square.g1, to: Square.f3),
          highlights: {
            Square.e8: const cg.SquareHighlight(
              details: cg.HighlightDetails(solidColor: Color(0x99E53935)),
            ),
          },
          rotations: {Square.e8: -math.pi / 4},
        );
        _check('small $size @ $dpr', diff);
      }
    }
    final capture = await _case(
      tester,
      size: 120,
      settings: _settings(
        _appScheme(cg.ChessboardColorScheme.blue),
        cg.PieceSet.merida.assets,
        animation: const Duration(milliseconds: 250),
      ),
      next: (
        'r1bqk2r/pp2bppp/2n1pn2/8/2pP4/2N1PN2/PP2BPPP/R1BQK2R w KQkq - 0 2',
        NormalMove(from: Square.d5, to: Square.c4),
      ),
      times: const [
        Duration.zero,
        Duration(milliseconds: 64),
        Duration(milliseconds: 128),
        Duration(milliseconds: 249),
        Duration(milliseconds: 400),
      ],
    );
    _check('small capture', capture);
  });

  testWidgets('fractional device pixel ratios', (tester) async {
    for (final dpr in [1.0, 1.25, 1.5, 2.25]) {
      useDpr(dpr);
      for (final scheme in [
        cg.ChessboardColorScheme.green,
        cg.ChessboardColorScheme.maple,
      ]) {
        final diff = await _case(
          tester,
          size: 203,
          settings: _settings(
            _appScheme(scheme),
            cg.PieceSet.staunty.assets,
            coordinates: true,
          ),
          lastMove: NormalMove(from: Square.g1, to: Square.f3),
        );
        _check('dpr $dpr ${scheme.lightSquare.toARGB32().toRadixString(16)}', diff);
      }
    }
  });

  testWidgets('a move, a capture and castling, frame by frame', (
    tester,
  ) async {
    const times = [
      Duration.zero,
      Duration(milliseconds: 16),
      Duration(milliseconds: 64),
      Duration(milliseconds: 128),
      Duration(milliseconds: 192),
      // Not 250 itself: at exactly its duration an AnimationController is
      // not done yet (it ends strictly after), so chessground draws one more
      // in-flight frame there. Real frames never land on that instant.
      Duration(milliseconds: 249),
      Duration(milliseconds: 251),
      Duration(milliseconds: 400),
    ];
    final settings = _settings(
      _appScheme(cg.ChessboardColorScheme.blue),
      cg.PieceSet.cburnett.assets,
      animation: const Duration(milliseconds: 250),
    );
    // d5xc4: a pawn takes a pawn.
    final capture = await _case(
      tester,
      settings: settings,
      next: (
        'r1bqk2r/pp2bppp/2n1pn2/8/2pP4/2N1PN2/PP2BPPP/R1BQK2R w KQkq - 0 2',
        NormalMove(from: Square.d5, to: Square.c4),
      ),
      times: times,
    );
    _check('capture', capture);
    // O-O: king and rook travel together.
    final castle = await _case(
      tester,
      settings: settings,
      next: (
        'r1bqk2r/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 b kq - 1 1',
        NormalMove(from: Square.e1, to: Square.h1),
      ),
      times: times,
    );
    _check('castle', castle);
  });

  // At a ratio of 3 the 3.0x piece images no longer fit chessground's 2048 px
  // sprite sheet, and it falls back to drawing each piece on its own, which
  // samples a piece's edge slightly differently from a sprite sheet. Tessera
  // keeps its one atlas draw there. The difference is a few levels on edge
  // pixels: held to that, and to the same squares, coordinates and tints.
  testWidgets('a ratio of 3: the same board, piece edges filtered alike', (
    tester,
  ) async {
    useDpr(3);
    final diffs = await _case(
      tester,
      size: 203,
      settings: _settings(
        _appScheme(cg.ChessboardColorScheme.green),
        cg.PieceSet.staunty.assets,
        coordinates: true,
      ),
      lastMove: NormalMove(from: Square.g1, to: Square.f3),
    );
    final diff = diffs.single;
    if (_report) {
      // ignore: avoid_print
      print('${'dpr 3.0 edges'.padRight(34)} $diff');
    }
    expect(diff.meanDelta, lessThan(1.5), reason: '$diff');
    expect(diff.visibleShare, lessThan(0.03), reason: '$diff');
  });
}
