// Tessera draws chessground's boards through TesseraChessgroundRenderer, the
// `renderer:` that AppChessboard and AppStaticChessboard pass when the
// CHESSEVER_TESSERA_BOARDS flag is on. Every case here runs one board twice,
// once as chessground draws it and once through the renderer, drives both
// with the same pointer gestures and controller updates, and compares every
// captured frame pixel by pixel and every callback argument by argument.
//
// Run with TESSERA_PARITY_REPORT=1 for a per-case table, and with
// TESSERA_PARITY_DUMP=<dir> to write the frames of a failing case as PNGs.

import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chessever/desktop/widgets/app_static_chessboard.dart';
import 'package:chessever/desktop/widgets/tessera_chessground_renderer.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tessera_chess/tessera_chess.dart' show TesseraSceneBoard;

double _dpr = 2;

/// A middlegame with every piece kind of both sides, captures for both
/// sides (c4xd5, Nc3xd5, e6xd5) and castling for White.
const String _fen =
    'r1bqk2r/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R1BQK2R w KQkq - 0 1';

/// A pawn that promotes by a push (b8) or a capture (a8).
const String _promotionFen = 'r7/1P6/7k/8/8/8/6p1/4K3 w - - 0 1';

/// Black to move: White's pieces can only premove.
const String _premoveFen =
    'r1bqk2r/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R1BQK2R b KQkq - 0 1';

/// A channel difference under 24 of 255 is invisible next to its
/// neighbours; edge antialiasing stays well under it.
const int _visibleDelta = 24;

/// Share of pixels allowed to differ visibly. The renderer draws with
/// chessground's own geometry and images, so the bar is exact frames.
const double _maxVisibleShare = 0.0;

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

final bool _report = io.Platform.environment['TESSERA_PARITY_REPORT'] == '1';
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
      io.File(
        '$dir/r${n}_$name.png',
      ).writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
}

/// Compares two runs frame by frame and event by event.
Future<void> _check(
  WidgetTester tester,
  String label,
  _Run chessground,
  _Run tessera,
) async {
  expect(
    tessera.events,
    chessground.events,
    reason: '$label: callbacks differ',
  );
  expect(tessera.frames.length, chessground.frames.length);
  for (var i = 0; i < chessground.frames.length; i++) {
    final diff = _compare(chessground.frames[i], tessera.frames[i]);
    final name =
        chessground.frames.length == 1
            ? label
            : '$label #$i ${chessground.labels[i]}';
    if (_report) {
      // ignore: avoid_print
      print('${name.padRight(46)} $diff');
    }
    if (diff.visibleShare > _maxVisibleShare) {
      await _dump(tester, chessground.frames[i], tessera.frames[i]);
    }
    expect(
      diff.visibleShare,
      lessThanOrEqualTo(_maxVisibleShare),
      reason: '$name: $diff',
    );
  }
  if (_report) {
    // ignore: avoid_print
    print(
      '${'$label callbacks'.padRight(46)} ${chessground.events.length} '
      'identical: ${chessground.events.join(', ')}',
    );
  }
}

final GlobalKey _boundary = GlobalKey();

/// The run through the renderer must really be drawn by Tessera, and the
/// other by chessground's painters alone. Arrows and circles are Tessera's
/// too; a piece shape keeps chessground's shape widgets.
void _expectDrawnBy({required bool tessera, required Set<cg.Shape> shapes}) {
  expect(find.byType(TesseraSceneBoard), tessera ? findsWidgets : findsNothing);
  expect(
    find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is cg.PiecesPainter,
    ),
    tessera ? findsNothing : findsOneWidget,
  );
  final native = tessera && !shapes.any((shape) => shape is cg.PieceShape);
  expect(
    find.byType(cg.BoardShapeWidget),
    native || shapes.isEmpty ? findsNothing : findsNWidgets(shapes.length),
  );
}

/// One run of a board: its frames, what each frame shows, and every
/// callback it made.
class _Run {
  _Run(
    this.tester, {
    required this.size,
    required this.orientation,
    this.border = 0,
  });

  final WidgetTester tester;

  /// Size of the board widget, border included.
  final double size;
  final Side orientation;
  final double border;
  final List<Uint8List> frames = [];
  final List<String> labels = [];
  final List<String> events = [];

  double get _square => (size - 2 * border) / 8;

  Offset center(Square square) {
    final black = orientation == Side.black;
    final x = black ? 7 - square.file : square.file;
    final y = black ? square.rank : 7 - square.rank;
    return Offset(border + (x + 0.5) * _square, border + (y + 0.5) * _square);
  }

  Future<void> grab(String label) async {
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _dpr);
      final data = await image.toByteData();
      image.dispose();
      return data!.buffer.asUint8List();
    });
    frames.add(bytes!);
    labels.add(label);
  }

  /// A primary click on [square], as a mouse makes it.
  Future<void> click(Square square) async {
    await tester.tapAt(center(square), kind: PointerDeviceKind.mouse);
    await tester.pump();
  }

  /// A secondary click on [square].
  Future<void> rightClick(Square square) async {
    await tester.tapAt(
      center(square),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pump();
  }

  /// Presses on [from] and moves the pointer towards [to] in steps, leaving
  /// the button down.
  Future<TestGesture> dragTo(Square from, Offset to, {int steps = 6}) async {
    final start = center(from);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    for (var i = 1; i <= steps; i++) {
      await gesture.moveTo(Offset.lerp(start, to, i / steps)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    return gesture;
  }

  /// Records frames over a move's animation.
  Future<void> frames180(String label) async {
    var at = Duration.zero;
    for (final t in const [
      Duration.zero,
      Duration(milliseconds: 16),
      Duration(milliseconds: 64),
      Duration(milliseconds: 120),
      Duration(milliseconds: 179),
      Duration(milliseconds: 181),
      Duration(milliseconds: 400),
    ]) {
      await tester.pump(t - at);
      at = t;
      await grab('$label ${t.inMilliseconds}ms');
    }
  }
}

/// The game a board shows, played forward the way the app plays it: each
/// move the board reports becomes the controller's next position.
class _Game {
  _Game(String fen, {this.playerSide = cg.PlayerSide.both, Move? lastMove})
    : position = Chess.fromSetup(Setup.parseFen(fen)) {
    controller = cg.ChessboardController(game: data(lastMove));
  }

  Position position;
  final cg.PlayerSide playerSide;
  late final cg.ChessboardController controller;

  cg.GameData data(Move? lastMove) => cg.GameData(
    fen: position.fen,
    playerSide: playerSide,
    sideToMove: position.turn,
    validMoves: makeLegalMoves(position),
    lastMove: lastMove,
    kingSquareInCheck:
        position.isCheck ? position.board.kingOf(position.turn) : null,
  );

  void play(Move move) {
    position = position.play(move);
    controller.updatePosition(data(move));
  }

  /// Lets the opponent move: a new position the board did not make.
  void opponent(Move move) => play(move);
}

/// The desktop board's settings (DesktopChessBoard), with [change] applied.
cg.ChessboardSettings _desktop(
  cg.PieceAssets assets, {
  cg.ChessboardColorScheme? scheme,
  cg.ChessboardSettings Function(cg.ChessboardSettings)? change,
}) {
  final settings = cg.ChessboardSettings(
    enableCoordinates: true,
    animationDuration: const Duration(milliseconds: 180),
    dragFeedbackScale: 1.05,
    dragTargetKind: cg.DragTargetKind.square,
    pieceShiftMethod: cg.PieceShiftMethod.either,
    autoQueenPromotionOnPremove: true,
    enablePremoves: true,
    pieceOrientationBehavior: cg.PieceOrientationBehavior.facingUser,
    colorScheme: _appScheme(scheme ?? cg.ChessboardColorScheme.blue),
    pieceAssets: assets,
  );
  return change == null ? settings : change(settings);
}

/// The colour scheme as the app applies it (its own highlight colours).
cg.ChessboardColorScheme _appScheme(
  cg.ChessboardColorScheme s, {
  cg.HighlightDetails? lastMove,
}) => cg.ChessboardColorScheme(
  lightSquare: s.lightSquare,
  darkSquare: s.darkSquare,
  background: s.background,
  whiteCoordBackground: s.whiteCoordBackground,
  blackCoordBackground: s.blackCoordBackground,
  lastMove:
      lastMove ??
      const cg.HighlightDetails(solidColor: kLastMoveHighlightColor),
  selected: const cg.HighlightDetails(solidColor: kPrimaryColor),
  validMoves: kPrimaryColor.withValues(alpha: 0.5),
  validPremoves: const Color(0x80CC6622),
);

Future<void> _load(
  WidgetTester tester,
  cg.PieceAssets assets,
  cg.ChessboardColorScheme scheme,
) async {
  await tester.runAsync(() async {
    await cg.ChessgroundImages.instance.loadAll(assets, devicePixelRatio: _dpr);
    for (final background in [
      scheme.background,
      scheme.whiteCoordBackground,
      scheme.blackCoordBackground,
    ]) {
      await TesseraChessgroundBridge.surfaceTheme(background).precache();
    }
    final image = scheme.lastMove.image;
    if (image != null) {
      await cg.ChessgroundImages.instance.load(image, devicePixelRatio: _dpr);
    }
  });
}

/// Lets image decodes and chessground's atlas land, then settles.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(seconds: 1));
  }
}

Future<void> _host(WidgetTester tester, Key key, double size, Widget board) {
  return tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(devicePixelRatio: _dpr),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: _boundary,
            child: SizedBox.square(
              dimension: size,
              // chessground lifts a dragged piece into the nearest overlay.
              child: Overlay(
                key: key,
                initialEntries: [OverlayEntry(builder: (_) => board)],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Runs [script] on an interactive board, once drawn by chessground and once
/// through the renderer, and compares the two.
Future<void> _interactive(
  WidgetTester tester,
  String label, {
  required String fen,
  required cg.ChessboardSettings settings,
  cg.PlayerSide playerSide = cg.PlayerSide.both,
  Side orientation = Side.white,
  double size = 400,
  Move? lastMove,
  Set<cg.Shape> shapes = const {},
  Map<Square, cg.Annotation> annotations = const {},
  Map<Square, Color> backgroundSquareColors = const {},
  required Future<void> Function(_Run run, _Game game) script,
}) async {
  await _load(tester, settings.pieceAssets, settings.colorScheme);
  final runs = <_Run>[];
  for (final tessera in [false, true]) {
    final game = _Game(fen, playerSide: playerSide, lastMove: lastMove);
    final run = _Run(
      tester,
      size: size,
      orientation: orientation,
      border: settings.border?.width ?? 0,
    );
    game.controller.premoveNotifier.addListener(() {
      run.events.add('premove ${game.controller.premove?.uci}');
    });
    final board = cg.Chessboard(
      size: size,
      controller: game.controller,
      settings: settings,
      orientation: orientation,
      shapes: shapes,
      annotations: annotations,
      backgroundSquareColors: backgroundSquareColors,
      renderer: tessera ? const TesseraChessgroundRenderer() : null,
      onTouchedSquare: (square) => run.events.add('touch ${square.name}'),
      onMove: (move, {viaDragAndDrop}) {
        run.events.add('move ${move.uci} drag=$viaDragAndDrop');
        game.play(move);
      },
    );
    await _host(tester, ValueKey(tessera), size, board);
    await _settle(tester);
    _expectDrawnBy(tessera: tessera, shapes: shapes);
    await script(run, game);
    await tester.pumpWidget(const SizedBox());
    game.controller.dispose();
    runs.add(run);
  }
  await _check(tester, label, runs[0], runs[1]);
}

/// A static board drawn by chessground, then by chessground through the
/// renderer, settled on [fen] and then (if [next] is given) at each frame
/// of its move to it.
Future<void> _static(
  WidgetTester tester,
  String label, {
  required cg.StaticChessboardSettings settings,
  double size = 320,
  Side orientation = Side.white,
  String fen = _fen,
  Move? lastMove,
  Set<cg.Shape> shapes = const {},
  Map<Square, cg.SquareHighlight> highlights = const {},
  Map<Square, double> rotations = const {},
  (String, Move)? next,
  bool touch = false,
}) async {
  await _load(tester, settings.pieceAssets, settings.colorScheme);
  final runs = <_Run>[];
  for (final tessera in [false, true]) {
    final run = _Run(
      tester,
      size: size,
      orientation: orientation,
      border: settings.border?.width ?? 0,
    );
    Widget board(String fen, Move? lastMove) => cg.StaticChessboard(
      size: size,
      orientation: orientation,
      fen: fen,
      lastMove: lastMove,
      settings: settings,
      shapes: shapes,
      squareHighlights: highlights,
      pieceRotations: rotations,
      onTouchedSquare:
          touch ? (square) => run.events.add('touch ${square.name}') : null,
      renderer: tessera ? const TesseraChessgroundRenderer() : null,
    );
    final key = ValueKey(tessera);
    // The overlay builds its entry once: a _Swap under it changes the board.
    await _host(
      tester,
      key,
      size,
      _Swap(
        first: board(fen, lastMove),
        next: next == null ? board(fen, lastMove) : board(next.$1, next.$2),
      ),
    );
    await _settle(tester);
    _expectDrawnBy(tessera: tessera, shapes: shapes);
    await run.grab('settled');
    if (touch) {
      await run.click(Square.e2);
      await run.click(Square.h8);
    }
    if (next != null) {
      _Swap.go();
      await tester.pump();
      var at = Duration.zero;
      for (final t in const [
        Duration.zero,
        Duration(milliseconds: 16),
        Duration(milliseconds: 64),
        Duration(milliseconds: 128),
        Duration(milliseconds: 199),
        Duration(milliseconds: 201),
        Duration(milliseconds: 400),
      ]) {
        await tester.pump(t - at);
        at = t;
        await run.grab('move ${t.inMilliseconds}ms');
      }
    }
    await tester.pumpWidget(const SizedBox());
    runs.add(run);
  }
  await _check(tester, label, runs[0], runs[1]);
}

/// Shows [first], then [next] once [go] is called, without rebuilding the
/// overlay entry that holds it.
class _Swap extends StatefulWidget {
  const _Swap({required this.first, required this.next});
  final Widget first;
  final Widget next;

  static _SwapState? _live;
  static void go() => _live?._go();

  @override
  State<_Swap> createState() => _SwapState();
}

class _SwapState extends State<_Swap> {
  bool _next = false;

  @override
  void initState() {
    super.initState();
    _Swap._live = this;
  }

  void _go() => setState(() => _next = true);

  @override
  void dispose() {
    if (_Swap._live == this) _Swap._live = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _next ? widget.next : widget.first;
}

cg.StaticChessboardSettings _staticSettings({
  cg.ChessboardColorScheme? scheme,
  cg.PieceAssets? assets,
  bool coordinates = true,
  cg.BoardBorder? border,
  BorderRadiusGeometry borderRadius = BorderRadius.zero,
  List<BoxShadow> boxShadow = const [],
  double brightness = 1.0,
  double hue = 0.0,
  bool blindfold = false,
  cg.PieceOrientationBehavior orientation =
      cg.PieceOrientationBehavior.facingUser,
  Duration animation = const Duration(milliseconds: 200),
}) => cg.StaticChessboardSettings(
  colorScheme: scheme ?? _appScheme(cg.ChessboardColorScheme.blue),
  pieceAssets: assets ?? cg.PieceSet.cburnett.assets,
  enableCoordinates: coordinates,
  border: border,
  borderRadius: borderRadius,
  boxShadow: boxShadow,
  brightness: brightness,
  hue: hue,
  blindfoldMode: blindfold,
  pieceOrientationBehavior: orientation,
  animationDuration: animation,
);

const List<BoxShadow> _shadow = [
  BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 4)),
];

/// Shapes of every kind, as the analysis board and the hover preview set
/// them.
/// Runs [script] on the board editor (the board editor pane's settings),
/// once drawn by chessground and once through the renderer. The editor's
/// callbacks change its pieces as the pane does.
Future<void> _editor(
  WidgetTester tester,
  String label, {
  cg.EditorPointerMode mode = cg.EditorPointerMode.drag,
  Side orientation = Side.white,
  double size = 400,
  Square? highlight,
  required Future<void> Function(_Run run) script,
}) async {
  final settings = cg.ChessboardSettings(
    colorScheme: _appScheme(cg.ChessboardColorScheme.blue),
    pieceAssets: cg.PieceSet.cburnett.assets,
    enableCoordinates: true,
    dragFeedbackScale: 2.0,
    dragFeedbackOffset: const Offset(0.0, -1.0),
  );
  await _load(tester, settings.pieceAssets, settings.colorScheme);
  final runs = <_Run>[];
  for (final tessera in [false, true]) {
    final run = _Run(tester, size: size, orientation: orientation);
    var pieces = cg.readFen(_fen);
    final board = StatefulBuilder(
      builder:
          (context, setState) => cg.ChessboardEditor(
            size: size,
            orientation: orientation,
            pieces: pieces,
            pointerMode: mode,
            settings: settings,
            squareHighlights:
                highlight == null
                    ? const {}
                    : {
                      highlight: cg.SquareHighlight(
                        details: settings.colorScheme.selected,
                      ),
                    },
            renderer: tessera ? const TesseraChessgroundRenderer() : null,
            onEditedSquare: (square) {
              run.events.add('edit ${square.name}');
              setState(() => pieces = {...pieces}..remove(square));
            },
            onDroppedPiece: (origin, dest, piece) {
              run.events.add(
                'drop ${origin?.name} ${dest.name} ${piece.kind.name}',
              );
              setState(() {
                pieces = {...pieces};
                if (origin != null) pieces.remove(origin);
                pieces[dest] = piece;
              });
            },
            onDiscardedPiece: (square) {
              run.events.add('discard ${square.name}');
              setState(() => pieces = {...pieces}..remove(square));
            },
          ),
    );
    await _host(tester, ValueKey(tessera), size, board);
    await _settle(tester);
    expect(
      find.byType(TesseraSceneBoard),
      tessera ? findsOneWidget : findsNothing,
    );
    expect(
      find.byType(cg.PieceWidget),
      tessera ? findsNothing : findsNWidgets(pieces.length),
    );
    await script(run);
    await tester.pumpWidget(const SizedBox());
    runs.add(run);
  }
  await _check(tester, label, runs[0], runs[1]);
}

Set<cg.Shape> _shapes() => {
  const cg.Arrow(color: Color(0xAA15781B), orig: Square.g1, dest: Square.f3),
  const cg.Arrow(
    color: Color(0xAA882020),
    orig: Square.d5,
    dest: Square.c4,
    scale: 0.6,
  ),
  const cg.Circle(color: Color(0xAA003088), orig: Square.e4),
  const cg.Circle(color: Color(0x99E68F00), orig: Square.a8, scale: 0.6),
  const cg.Arrow(color: Color(0x6615781B), orig: Square.b1, dest: Square.h7),
};

/// The app's shapes and a piece shape, which only chessground draws.
Set<cg.Shape> _withPieceShape() => {
  ..._shapes(),
  cg.PieceShape(
    piece: Piece.whiteQueen,
    orig: Square.h5,
    pieceAssets: cg.PieceSet.cburnett.assets,
  ),
};

void main() {
  void useDpr(double dpr) {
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

  group('interactive board (DesktopChessBoard settings)', () {
    testWidgets('select, destinations, click moves and their animation', (
      tester,
    ) async {
      await _interactive(
        tester,
        'click',
        fen: _fen,
        lastMove: NormalMove(from: Square.d7, to: Square.d5),
        settings: _desktop(cg.PieceSet.cburnett.assets),
        script: (run, game) async {
          await run.grab('start');
          // c4: a dot on c5, a ring on d5's pawn.
          await run.click(Square.c4);
          await run.grab('c4 selected');
          // Another of the mover's pieces moves the selection.
          await run.click(Square.c3);
          await run.grab('Nc3 selected');
          await run.click(Square.c4);
          await run.click(Square.d5);
          await run.frames180('cxd5');
          // Black: exd5, a capture back, animated.
          await run.click(Square.e6);
          await run.grab('e6 selected');
          await run.click(Square.d5);
          await run.frames180('exd5');
          // Castling by clicking the king, then its destination.
          await run.click(Square.e1);
          await run.grab('king selected');
          await run.click(Square.g1);
          await run.frames180('O-O');
          // A click on an empty square drops the selection.
          await run.click(Square.a7);
          await run.grab('a7 pawn selected');
          await run.click(Square.e5);
          await run.grab('deselected');
        },
      );
    });

    testWidgets('drag: lift, hover, drop, illegal drop, cancel', (
      tester,
    ) async {
      await _interactive(
        tester,
        'drag',
        fen: _fen,
        settings: _desktop(cg.PieceSet.merida.assets),
        script: (run, game) async {
          await run.grab('start');
          // Nf3 to e5, over the board, with the lifted piece and the target.
          var gesture = await run.dragTo(Square.f3, run.center(Square.e5));
          await run.grab('Nf3 over e5');
          await gesture.moveTo(run.center(Square.e5) + const Offset(9, -7));
          await tester.pump(const Duration(milliseconds: 16));
          await run.grab('Nf3 off centre');
          await gesture.up();
          await tester.pump();
          await run.frames180('Ne5 dropped');
          // A drop on an illegal square sends the piece home.
          gesture = await run.dragTo(Square.b7, run.center(Square.b4));
          await run.grab('b7 over b4');
          await gesture.up();
          await tester.pump();
          await run.frames180('b7 back');
          // The app cancels a drag in flight (Escape on the desktop).
          gesture = await run.dragTo(Square.f6, run.center(Square.e4));
          await run.grab('Nf6 over e4');
          game.controller.cancelPieceGesture();
          await tester.pump();
          await run.grab('cancelled');
          await gesture.up();
          await tester.pump();
          await run.grab('released');
          // A right click mid-selection.
          await run.click(Square.f6);
          await run.rightClick(Square.d5);
          await run.grab('right click');
          // Black takes the knight by a drag: Nc6xe5.
          gesture = await run.dragTo(Square.c6, run.center(Square.e5));
          await gesture.up();
          await tester.pump();
          await run.frames180('Nxe5 dropped');
        },
      );
    });

    testWidgets('promotion selector, push and capture', (tester) async {
      await _interactive(
        tester,
        'promotion',
        fen: _promotionFen,
        settings: _desktop(cg.PieceSet.cburnett.assets),
        script: (run, game) async {
          await run.click(Square.b7);
          await run.grab('b7 selected');
          await run.click(Square.b8);
          await tester.pump(const Duration(milliseconds: 50));
          await run.grab('selector b8');
          // The queen sits on the promotion square itself.
          await run.click(Square.b8);
          await run.frames180('b8=Q');
          // Black promotes by a drag, picking from the selector's third
          // square.
          final gesture = await run.dragTo(Square.g2, run.center(Square.g1));
          await gesture.up();
          await tester.pump(const Duration(milliseconds: 50));
          await run.grab('selector g1');
          await run.click(Square.g3);
          await run.frames180('g1 promoted');
        },
      );
    });

    testWidgets('premove: destinations, the queued move, its cancel, check', (
      tester,
    ) async {
      await _interactive(
        tester,
        'premove',
        fen: _premoveFen,
        playerSide: cg.PlayerSide.white,
        settings: _desktop(cg.PieceSet.cburnett.assets),
        script: (run, game) async {
          await run.click(Square.f3);
          await run.grab('Nf3 premove dests');
          await run.click(Square.g5);
          await run.grab('Ng5 queued');
          await run.click(Square.a3);
          await run.grab('queue dropped');
          await run.click(Square.f3);
          await run.click(Square.e5);
          await run.grab('Ne5 queued');
          // Black moves; the queued premove stays for the app to play.
          game.opponent(NormalMove(from: Square.d8, to: Square.a5));
          await tester.pump();
          await run.frames180('Qa5, premove still queued');
          await run.grab('after premove');
        },
      );
    });

    testWidgets('check, with the king in check under the gradient', (
      tester,
    ) async {
      await _interactive(
        tester,
        'check',
        fen: 'rnbqkbnr/ppp2ppp/8/3pp3/4P3/5Q2/PPPP1PPP/RNB1KBNR w KQkq - 0 3',
        settings: _desktop(cg.PieceSet.cburnett.assets),
        script: (run, game) async {
          await run.click(Square.f1);
          await run.click(Square.b5);
          await run.frames180('Bb5+');
          await run.click(Square.c7);
          await run.grab('c7 selected in check');
        },
      );
    });

    testWidgets('black at the bottom, with shapes, annotations and tints', (
      tester,
    ) async {
      await _interactive(
        tester,
        'black, shapes',
        fen: _fen,
        orientation: Side.black,
        lastMove: NormalMove(from: Square.d7, to: Square.d5),
        shapes: _shapes(),
        annotations: {
          Square.d5: const cg.Annotation(
            symbol: '!?',
            color: Color(0xFF168226),
          ),
        },
        backgroundSquareColors: {
          Square.e4: const Color(0x66E53935),
          Square.h7: const Color(0x99FFB300),
        },
        settings: _desktop(cg.PieceSet.staunty.assets),
        script: (run, game) async {
          await run.grab('start');
          // Shapes the user drew, kept on the controller. The board's draw
          // gesture is two-pointer; the controller call is what it ends in.
          // ignore: invalid_use_of_internal_member
          game.controller.toggleDrawnShape(
            const cg.Arrow(
              color: Color(0xAA15781B),
              orig: Square.f6,
              dest: Square.d5,
            ),
          );
          // ignore: invalid_use_of_internal_member
          game.controller.toggleDrawnShape(
            const cg.Circle(color: Color(0xAA882020), orig: Square.c4),
          );
          await tester.pump();
          await run.grab('drawn shapes');
          await run.click(Square.c4);
          await run.grab('c4 selected');
          final gesture = await run.dragTo(Square.c4, run.center(Square.d5));
          await run.grab('c4 over d5');
          await gesture.up();
          await tester.pump();
          await run.frames180('cxd5 dropped');
        },
      );
    });

    for (final (name, change)
        in <(String, cg.ChessboardSettings Function(cg.ChessboardSettings))>[
          (
            'border',
            (s) => s.copyWith(
              border: const cg.BoardBorder(color: Color(0xFF2B2B2B), width: 14),
            ),
          ),
          (
            'rounded with shadow',
            (s) => s.copyWith(
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              boxShadow: _shadow,
            ),
          ),
          (
            'uneven corners',
            (s) => s.copyWith(
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(18),
                bottomRight: Radius.elliptical(30, 10),
              ),
            ),
          ),
          ('hue', (s) => s.copyWith(hue: 120)),
          ('brightness', (s) => s.copyWith(brightness: 0.6)),
          ('blindfold', (s) => s.copyWith(blindfoldMode: true)),
          (
            'opponent upside down',
            (s) => s.copyWith(
              pieceOrientationBehavior:
                  cg.PieceOrientationBehavior.opponentUpsideDown,
            ),
          ),
          (
            'side to play',
            (s) => s.copyWith(
              pieceOrientationBehavior: cg.PieceOrientationBehavior.sideToPlay,
            ),
          ),
          ('no coordinates', (s) => s.copyWith(enableCoordinates: false)),
          (
            'dragged as a circle',
            (s) => s.copyWith(
              dragTargetKind: cg.DragTargetKind.circle,
              dragFeedbackScale: 2,
              dragFeedbackOffset: const Offset(0, -1),
            ),
          ),
        ]) {
      testWidgets('settings: $name', (tester) async {
        await _interactive(
          tester,
          name,
          fen: _fen,
          lastMove: NormalMove(from: Square.d7, to: Square.d5),
          settings: _desktop(
            cg.PieceSet.cburnett.assets,
            scheme: cg.ChessboardColorScheme.wood,
            change: change,
          ),
          script: (run, game) async {
            await run.grab('start');
            await run.click(Square.c4);
            await run.grab('c4 selected');
            final gesture = await run.dragTo(Square.f3, run.center(Square.e5));
            await run.grab('Nf3 over e5');
            await gesture.up();
            await tester.pump();
            await run.click(Square.c6);
            await run.click(Square.e5);
            await run.frames180('Nxe5');
          },
        );
      });
    }
  });

  group('board editor (BoardEditorPane settings)', () {
    testWidgets('drag: lift, the drop circle over pieces, drop, discard', (
      tester,
    ) async {
      for (final side in Side.values) {
        await _editor(
          tester,
          'editor ${side.name}',
          orientation: side,
          highlight: Square.e2,
          script: (run) async {
            await run.grab('start');
            final gesture = await run.dragTo(Square.e2, run.center(Square.e4));
            await run.grab('e2 over e4');
            // Over a piece: the circle runs under it and the pieces of the
            // squares after it, over the ones before.
            await gesture.moveTo(run.center(Square.d5));
            await tester.pump(const Duration(milliseconds: 16));
            await run.grab('e2 over d5');
            await gesture.up();
            await tester.pump();
            await run.grab('dropped on d5');
            // Off the board: discarded.
            final off = await run.dragTo(
              Square.h8,
              run.center(Square.h8) + Offset(0, -run.size),
            );
            await off.up();
            await tester.pump();
            await run.grab('h8 discarded');
          },
        );
      }
    });

    testWidgets('edit: taps and a sweep', (tester) async {
      await _editor(
        tester,
        'editor edit',
        mode: cg.EditorPointerMode.edit,
        script: (run) async {
          await run.click(Square.e2);
          await run.grab('e2 edited');
          final gesture = await tester.startGesture(
            run.center(Square.a7),
            kind: PointerDeviceKind.mouse,
          );
          for (final square in [Square.b7, Square.c7, Square.d7, Square.e7]) {
            await gesture.moveTo(run.center(square));
            await tester.pump(const Duration(milliseconds: 16));
          }
          await gesture.up();
          await tester.pump();
          await run.grab('swept');
        },
      );
    });
  });

  group('static board drawn through the renderer', () {
    testWidgets('every colour scheme and piece set the app offers', (
      tester,
    ) async {
      for (final scheme in [
        cg.ChessboardColorScheme.brown,
        cg.ChessboardColorScheme.blue,
        cg.ChessboardColorScheme.green,
        cg.ChessboardColorScheme.wood,
        cg.ChessboardColorScheme.maple,
        cg.ChessboardColorScheme.marble,
      ]) {
        await _static(
          tester,
          'scheme ${scheme.lightSquare.toARGB32().toRadixString(16)}',
          settings: _staticSettings(scheme: _appScheme(scheme)),
          lastMove: NormalMove(from: Square.e2, to: Square.e4),
        );
      }
      for (final set in [
        cg.PieceSet.merida,
        cg.PieceSet.staunty,
        cg.PieceSet.alpha,
        cg.PieceSet.california,
      ]) {
        await _static(
          tester,
          'pieces ${set.name}',
          settings: _staticSettings(assets: set.assets),
          orientation: Side.black,
        );
      }
    });

    testWidgets('what the fast path leaves to chessground', (tester) async {
      await _static(
        tester,
        'border',
        settings: _staticSettings(
          border: const cg.BoardBorder(color: Color(0xFF3A2A1A), width: 10),
        ),
      );
      await _static(
        tester,
        'blindfold',
        settings: _staticSettings(blindfold: true),
        lastMove: NormalMove(from: Square.g1, to: Square.f3),
      );
      await _static(tester, 'hue', settings: _staticSettings(hue: 200));
      await _static(
        tester,
        'brightness',
        settings: _staticSettings(brightness: 1.3),
      );
      await _static(
        tester,
        'opponent upside down',
        settings: _staticSettings(
          orientation: cg.PieceOrientationBehavior.opponentUpsideDown,
        ),
        orientation: Side.black,
      );
      await _static(
        tester,
        'side to play',
        settings: _staticSettings(
          orientation: cg.PieceOrientationBehavior.sideToPlay,
        ),
        fen: _premoveFen,
      );
      await _static(
        tester,
        'shapes',
        settings: _staticSettings(),
        shapes: _shapes(),
      );
      await _static(
        tester,
        'shapes, black, blindfold',
        settings: _staticSettings(blindfold: true, hue: 40),
        orientation: Side.black,
        shapes: _shapes(),
      );
      await _static(
        tester,
        'shapes with a piece shape',
        settings: _staticSettings(),
        shapes: _withPieceShape(),
      );
      await _static(
        tester,
        'touched squares',
        settings: _staticSettings(),
        touch: true,
      );
      await _static(
        tester,
        'drop as the last move',
        settings: _staticSettings(),
        lastMove: const DropMove(role: Role.knight, to: Square.e5),
      );
      final image = cg.PieceSet.cburnett.assets[PieceKind.blackKnight]!;
      await _static(
        tester,
        'highlight image',
        settings: _staticSettings(),
        highlights: {
          Square.e4: cg.SquareHighlight(
            details: cg.HighlightDetails(image: image),
          ),
          Square.d4: const cg.SquareHighlight(
            details: cg.HighlightDetails(solidColor: Color(0x8800AA00)),
          ),
        },
      );
      await _static(
        tester,
        'last move image',
        settings: _staticSettings(
          scheme: _appScheme(
            cg.ChessboardColorScheme.green,
            lastMove: cg.HighlightDetails(image: image),
          ),
        ),
        lastMove: NormalMove(from: Square.g1, to: Square.f3),
      );
      await _static(
        tester,
        'uneven corners',
        settings: _staticSettings(
          borderRadius: const BorderRadius.only(
            topRight: Radius.circular(20),
            bottomLeft: Radius.circular(6),
          ),
        ),
      );
      await _static(
        tester,
        'rounded with shadow',
        settings: _staticSettings(
          borderRadius: const BorderRadius.all(Radius.circular(10)),
          boxShadow: _shadow,
        ),
        lastMove: NormalMove(from: Square.g1, to: Square.f3),
      );
    });

    testWidgets('a capture and castling, frame by frame', (tester) async {
      await _static(
        tester,
        'capture',
        settings: _staticSettings(),
        next: (
          'r1bqk2r/pp2bppp/2n1pn2/8/2pP4/2N1PN2/PP2BPPP/R1BQK2R w KQkq - 0 2',
          NormalMove(from: Square.d5, to: Square.c4),
        ),
      );
      await _static(
        tester,
        'castle, upside down',
        settings: _staticSettings(
          orientation: cg.PieceOrientationBehavior.opponentUpsideDown,
        ),
        next: (
          'r1bqk2r/pp2bppp/2n1pn2/3p4/2PP4/2N1PN2/PP2BPPP/R1BQ1RK1 b kq - 1 1',
          NormalMove(from: Square.e1, to: Square.h1),
        ),
      );
    });

    // 3.0x pieces do not fit chessground's sprite sheet: it draws each
    // piece on its own, and so does the renderer.
    testWidgets('a ratio of 3', (tester) async {
      useDpr(3);
      await _static(
        tester,
        'dpr 3',
        size: 203,
        settings: _staticSettings(
          scheme: _appScheme(cg.ChessboardColorScheme.green),
          assets: cg.PieceSet.staunty.assets,
        ),
        lastMove: NormalMove(from: Square.g1, to: Square.f3),
        next: (
          'r1bqk2r/pp2bppp/2n1pn2/8/2pP4/2N1PN2/PP2BPPP/R1BQK2R w KQkq - 0 2',
          NormalMove(from: Square.d5, to: Square.c4),
        ),
      );
      await _interactive(
        tester,
        'dpr 3 interactive',
        fen: _fen,
        size: 300,
        settings: _desktop(cg.PieceSet.staunty.assets),
        script: (run, game) async {
          await run.grab('start');
          await run.click(Square.c4);
          await run.click(Square.d5);
          await run.frames180('cxd5');
        },
      );
    });

    testWidgets('feed sizes and squares under 16 px', (tester) async {
      for (final dpr in [1.0, 1.5, 2.0]) {
        useDpr(dpr);
        for (final size in [96.0, 117.0, 203.0, 260.5]) {
          await _static(
            tester,
            'size $size @ $dpr',
            size: size,
            settings: _staticSettings(coordinates: size > 150),
            orientation: Side.black,
            lastMove: NormalMove(from: Square.g1, to: Square.f3),
            highlights: {
              Square.e8: const cg.SquareHighlight(
                details: cg.HighlightDetails(solidColor: Color(0x99E53935)),
              ),
            },
            rotations: {Square.e8: -math.pi / 4},
          );
        }
      }
    });
  });
}
