import 'dart:async';
import 'dart:ui' as ui;
import 'package:chessground/src/widgets/geometry.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderPointerListener;
import 'package:flutter/widgets.dart';

import 'board_border.dart';
import 'drag_magnet.dart';
import 'board_controller.dart';
import 'board_painter.dart';
import 'color_filter.dart';
import 'positioned_square.dart';
import 'explosion.dart';
import 'promotion.dart';
import 'shape.dart';
import 'board_annotation.dart';
import 'static_board.dart';
import '../drag_piece_layer.dart';
import '../images.dart';
import '../models.dart';
import '../premove.dart';
import '../board_settings.dart';

/// Number of logical pixels that have to be dragged before a drag starts.
const double _kDragDistanceThreshold = 3.0;

const _kCancelShapesDoubleTapDelay = Duration(milliseconds: 200);

/// A chessboard widget.
///
/// This widget is primarily used to display a chessboard with interactive pieces.
///
/// For a view-only board, see also [StaticChessboard].
class Chessboard extends StatefulWidget with ChessboardGeometry {
  /// Creates a new chessboard widget with interactive pieces.
  ///
  /// Provide a [controller] to control the board position and game state.
  ///
  /// [onMove] is called when the user completes a move, including after a
  /// promotion piece has been selected. The promotion role is already set on
  /// the [Move] at that point.
  ///
  /// To make the board non-interactive (e.g. at the end of a game), drive the
  /// [controller] with game data whose `playerSide` is [PlayerSide.none]. For a
  /// fully static board, use [StaticChessboard] instead.
  const Chessboard({
    super.key,
    required double size,
    required this.controller,
    this.settings = const ChessboardSettings(),
    required this.orientation,
    this.onMove,
    this.onTouchedSquare,
    this.waitForTap = false,
    this.shapes = const {},
    this.annotations = const {},
    this.backgroundSquareColors = const {},
  }) : _size = size;

  final double _size;

  /// Size of the board in logical pixels.
  @override
  double get size => _size - (settings.border?.width ?? 0) * 2;

  /// Side by which the board is oriented.
  @override
  final Side orientation;

  /// Settings that control the theme and behavior of the board.
  final ChessboardSettings settings;

  /// Controller that drives the board position, game state, and piece animations.
  final ChessboardController controller;

  /// Called after the user completes a move, including after a promotion piece
  /// has been selected. The promotion role is already set on the [Move].
  final void Function(Move, {bool? viaDragAndDrop})? onMove;

  /// Callback called after a square has been touched.
  ///
  /// This will be called even when the board is not interactable, with each [PointerDownEvent] that
  /// targets a square.
  final void Function(Square)? onTouchedSquare;

  /// For a tap-only board inside a swipeable page. A swipe, scroll or pinch
  /// must not select a piece or play a move on the initial pointer down.
  final bool waitForTap;

  /// Optional set of [Shape] to be drawn on the board.
  final Set<Shape> shapes;

  /// Move annotations to be displayed on the board.
  final Map<Square, Annotation> annotations;

  /// Solid square tints painted by the highlights layer below all pieces.
  /// Empty by default so existing interactive boards retain their rendering.
  final Map<Square, Color> backgroundSquareColors;

  /// Whether the pieces can be moved by one side or both.
  bool get interactive => controller.interactive;

  @override
  // No need to make this class public, as it is only used internally.
  // ignore: library_private_types_in_public_api
  _BoardState createState() => _BoardState();
}

class _BoardState extends State<Chessboard> with TickerProviderStateMixin {
  ChessboardController get _controller => widget.controller;
  bool _controllerDetached = false;
  Side? _lastSideToMove;

  Pieces get pieces => _controller.pieces;

  /// Manages active explosion animations.
  late ExplosionSetNotifier _explosionNotifier;

  /// Last explosion set consumed from the controller, used to detect new triggers.
  Set<Square>? _lastSeenExplosionSquares;

  /// Currently selected square.
  Square? selected;

  /// Squares that the selected piece can premove to.
  Set<Square>? _premoveDests;

  /// Whether the selected piece should be deselected on the next tap up event.
  ///
  /// This is used to prevent the deselection of a piece when the user drags it,
  /// but to allow the deselection when the user taps on the selected piece.
  bool _shouldDeselectOnTapUp = false;

  /// Whether the premove should be canceled on the next tap up event.
  ///
  /// This is used to prevent the premove from being canceled when the user drags
  /// a piece, but to allow the cancelation when the user taps on the origin square of the premove.
  bool _shouldCancelPremoveOnTapUp = false;

  /// Avatar for the piece that is currently being dragged.
  _DragAvatar? _dragAvatar;

  /// Target follower shown while a tap-to-move destination is being chosen with
  /// the pointer still down, when [ChessboardSettings.moveOnRelease] is enabled.
  ///
  /// When non-null, the move is deferred until the pointer is released.
  _DragAvatar? _releaseMoveTarget;

  /// Once a piece is dragged, holds the square id of the piece.
  late final ValueNotifier<Square?> _draggedPieceSquareNotifier;

  /// Current pointer down event.
  ///
  /// This field is reset to null when the pointer is released (up or cancel).
  ///
  /// This is used to track board gestures, the pointer that started the drag,
  /// and to prevent other pointers from starting a drag while a piece is being
  /// dragged.
  ///
  /// Other simultaneous pointer events are ignored and will cancel the current
  /// gesture.
  PointerDownEvent? _currentPointerDownEvent;

  /// Board-local pointer samples for the current drag/flick, used to
  /// estimate flick velocity and magnet-snap the drop square on release.
  /// Reset on pointer down, cleared on up/cancel.
  final List<DragPointerSample> _pointerSamples = [];

  /// Piece an empty-square press was close to. It is picked up only when the
  /// pointer goes on to drag; see [ChessboardSettings.enablePickupMagnet].
  Square? _nearbyPiece;

  /// Empty square a drag of a nearby piece was pressed on. Letting go there
  /// again cancels the drag.
  Square? _nearbyPressSquare;

  /// Whether the dragged piece was picked up from outside its square.
  bool _pickedUpNearby = false;

  /// Pointer pressed just outside the board that may drag a piece at its edge.
  int? _outsidePointer;

  /// This board's stake in the gesture arena for [_outsidePointer].
  _OutsidePress? _outsidePress;

  /// Whether [_routeOutsidePointer] is registered.
  bool _watchesOutside = false;

  /// Whether the pointer has been outside the dragged piece's square.
  bool _leftOrigin = false;

  /// The board without its border, which local pointer positions refer to.
  final _boardKey = GlobalKey();

  /// Current render box during drag.
  // ignore: use_late_for_private_fields_and_variables
  RenderBox? _renderBox;

  /// Pointer event that started the draw mode lock.
  ///
  /// This is used to switch to draw mode when the user holds the pointer to an
  /// empty square, while drawing a shape with another finger at the same time.
  PointerEvent? _drawModeLockOrigin;

  /// Pointer event that started the shape drawing.
  PointerEvent? _drawOrigin;

  /// Double tap detection timer, used to cancel the shapes being drawn.
  Timer? _cancelShapesDoubleTapTimer;

  /// Avatar of the shape being drawn.
  Shape? _shapeAvatar;

  /// Pieces a [DragPieceLayer] is sliding, by the square they go to.
  final Map<Square, ({Piece piece, SlidingPiece slide})> _slides = {};
  final _slidesOutside = ValueNotifier<bool>(false);
  bool _slidesWaiting = false;

  /// Whether all piece images are available in the cache.
  bool _imagesLoaded = false;

  /// Whether all highlight images are available in the cache.
  bool _highlightImagesLoaded = false;

  /// Whether the pending promotion move was initiated via drag and drop.
  bool _pendingPromotionViaDragAndDrop = false;

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final colorScheme = settings.colorScheme;
    final shapes = {...widget.shapes, ..._controller.drawnShapes};
    final annotations = widget.annotations;

    final background = BrightnessHueFilter(
      hue: widget.settings.hue,
      child: settings.border == null && settings.enableCoordinates
          ? widget.orientation == Side.white
                ? colorScheme.whiteCoordBackground
                : colorScheme.blackCoordBackground
          : colorScheme.background,
    );

    final highlightsPainter = HighlightsPainter(
      interactionNotifier: _controller.highlightNotifier,
      squareSize: widget.squareSize,
      orientation: widget.orientation,
      showLastMove: settings.showLastMove,
      premoveColor: colorScheme.validPremoves,
      lastMoveDetails: colorScheme.lastMove,
      selectedDetails: colorScheme.selected,
      validMoveColor: colorScheme.validMoves,
      squareHighlights: widget.backgroundSquareColors.isEmpty
          ? const {}
          : {
              for (final entry in widget.backgroundSquareColors.entries)
                entry.key: HighlightDetails(solidColor: entry.value),
            },
      highlightImagesLoaded: _highlightImagesLoaded,
    );

    final piecesPainter = PiecesPainter(
      piecesNotifier: _controller.piecesNotifier,
      translatingPiecesNotifier: _controller.translatingPiecesNotifier,
      pieceAssets: settings.pieceAssets,
      squareSize: widget.squareSize,
      orientation: widget.orientation,
      draggedPieceSquareNotifier: _draggedPieceSquareNotifier,
      gameNotifier: _controller.gameNotifier,
      pendingPromotionNotifier: _controller.pendingPromotionNotifier,
      blindfoldMode: settings.blindfoldMode,
      pieceOrientationBehavior: settings.pieceOrientationBehavior,
      imagesLoaded: _imagesLoaded,
    );

    final fadingPiecesPainter = FadingPiecesPainter(
      fadingPiecesNotifier: _controller.fadingPiecesNotifier,
      squareSize: widget.squareSize,
      orientation: widget.orientation,
      pieceAssets: settings.pieceAssets,
      blindfoldMode: settings.blindfoldMode,
      pieceOrientationBehavior: settings.pieceOrientationBehavior,
      gameNotifier: _controller.gameNotifier,
      animation: _controller.fadeAnimation,
    );

    final translatingPiecesPainter = TranslatingPiecesPainter(
      translatingPiecesNotifier: _controller.translatingPiecesNotifier,
      translationOrigins: _controller.translationOriginsNotifier,
      drawnOutside: _slidesOutside,
      squareSize: widget.squareSize,
      orientation: widget.orientation,
      pieceAssets: settings.pieceAssets,
      blindfoldMode: settings.blindfoldMode,
      pieceOrientationBehavior: settings.pieceOrientationBehavior,
      gameNotifier: _controller.gameNotifier,
      animation: _controller.translationAnimation,
    );

    // Background and highlights get separate layers: the static board
    // background and its 16 coordinate labels never need to repaint when
    // selection, last move, or check highlights change.
    final List<Widget> highlightedBackground = [
      RepaintBoundary(
        child: SizedBox.square(dimension: widget.size, child: background),
      ),
      RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: highlightsPainter,
        ),
      ),
    ];

    final waitForTap =
        widget.waitForTap &&
        settings.pieceShiftMethod == PieceShiftMethod.tapTwoSquares &&
        !settings.drawShape.enable &&
        !settings.moveOnRelease;
    final board = Listener(
      key: _boardKey,
      behavior: HitTestBehavior.opaque, // stops hit test traversal immediately
      onPointerDown: waitForTap ? _startTap : _onPointerDown,
      onPointerMove: waitForTap ? _trackTap : _onPointerMove,
      onPointerUp: waitForTap ? _finishTap : _onPointerUp,
      onPointerCancel: waitForTap ? _cancelTap : _onPointerCancel,
      child: SizedBox.square(
        key: const ValueKey('board-container'),
        dimension: widget.size,
        child: Stack(
          alignment: Alignment.topLeft,
          clipBehavior: Clip.none,
          children: [
            if (settings.border == null &&
                (settings.boxShadow.isNotEmpty ||
                    settings.borderRadius != BorderRadius.zero))
              Container(
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  borderRadius: settings.borderRadius,
                  boxShadow: settings.boxShadow,
                ),
                child: Stack(
                  alignment: Alignment.topLeft,
                  children: highlightedBackground,
                ),
              )
            else
              ...highlightedBackground,
            // The two animated painters repaint on every animation tick. Each
            // sits in its own layer so a tick repaints only the moving pieces,
            // not the background, highlights, shapes and annotations beside it.
            RepaintBoundary(
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: fadingPiecesPainter,
                willChange: true,
              ),
            ),
            // RepaintBoundary isolates this layer so that animation ticks from the
            // fading/translating painters and highlight changes do not cause the
            // static pieces to be re-rasterized. isComplex hints to the raster cache
            // that this picture (up to 32 drawImageRect calls) is worth keeping.
            RepaintBoundary(
              child: CustomPaint(
                size: Size.square(widget.size),
                isComplex: true,
                painter: piecesPainter,
              ),
            ),
            RepaintBoundary(
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: translatingPiecesPainter,
                willChange: true,
              ),
            ),
            if (shapes.isNotEmpty || _shapeAvatar != null)
              RepaintBoundary(
                child: SizedBox.square(
                  dimension: widget.size,
                  child: Stack(
                    alignment: Alignment.topLeft,
                    clipBehavior: Clip.none,
                    children: [
                      for (final shape in shapes)
                        BoardShapeWidget(
                          shape: shape,
                          size: widget.size,
                          orientation: widget.orientation,
                        ),
                      if (_shapeAvatar != null)
                        BoardShapeWidget(
                          shape: _shapeAvatar!,
                          size: widget.size,
                          orientation: widget.orientation,
                        ),
                    ],
                  ),
                ),
              ),
            for (final entry in annotations.entries)
              BoardAnnotation(
                size: widget.size,
                orientation: widget.orientation,
                square: entry.key,
                annotation: entry.value,
              ),
            RepaintBoundary(
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: ExplosionsPainter(
                  notifier: _explosionNotifier,
                  squareSize: widget.squareSize,
                  orientation: widget.orientation,
                ),
                willChange: true,
              ),
            ),
            if (widget.settings.enableDrops)
              ...Square.values.map((square) {
                return PositionedSquare(
                  key: ValueKey('${square.name}-drag-target'),
                  size: widget.size,
                  orientation: widget.orientation,
                  square: square,
                  child: DragTarget<Piece>(
                    hitTestBehavior: HitTestBehavior.opaque,
                    builder: (context, candidateData, _) =>
                        candidateData.isNotEmpty
                        ? Transform.scale(
                            scale: 2,
                            child: Container(
                              decoration: const BoxDecoration(
                                color: Color(0x33000000),
                                shape: BoxShape.circle,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                    onAcceptWithDetails: (details) {
                      final currentGame = _controller.game;
                      final piece = details.data;
                      final backRankPawnDrop =
                          piece.role == Role.pawn &&
                          (square.rank == Rank.first ||
                              square.rank == Rank.eighth);
                      if (backRankPawnDrop) return;
                      final move = DropMove(to: square, role: piece.role);
                      if (currentGame.sideToMove == piece.color &&
                          currentGame.validDropSquares?.contains(square) ==
                              true) {
                        _controller.recordDropMove(move);
                        widget.onMove?.call(move, viaDragAndDrop: true);
                      } else if (widget.settings.enablePremoves &&
                          currentGame.sideToMove != piece.color) {
                        _controller.premove = move;
                      }
                    },
                  ),
                );
              }),
            ValueListenableBuilder<NormalMove?>(
              valueListenable: _controller.pendingPromotionNotifier,
              builder: (context, pendingMove, _) {
                if (pendingMove == null) return const SizedBox.shrink();
                final pawnColor =
                    pieces[pendingMove.from]?.color ??
                    _controller.game.sideToMove;
                return PromotionSelector(
                  pieceAssets: settings.pieceAssets,
                  move: pendingMove,
                  size: widget.size,
                  color: pawnColor,
                  orientation: widget.orientation,
                  piecesUpsideDown: _isUpsideDown(pawnColor),
                  onSelect: (role) {
                    final resolvedMove = pendingMove.withPromotion(role);
                    final viaDragAndDrop = _pendingPromotionViaDragAndDrop;
                    _pendingPromotionViaDragAndDrop = false;
                    _controller.pendingPromotion = null;
                    if (viaDragAndDrop)
                      _controller.recordDropMove(resolvedMove);
                    widget.onMove?.call(
                      resolvedMove,
                      viaDragAndDrop: viaDragAndDrop,
                    );
                  },
                  onCancel: () {
                    _pendingPromotionViaDragAndDrop = false;
                    _controller.pendingPromotion = null;
                  },
                  canPromoteToKing: widget.settings.canPromoteToKing,
                );
              },
            ),
          ],
        ),
      ),
    );

    final borderedChessboard = settings.border != null
        ? BorderedChessboard(
            size: widget.size,
            orientation: widget.orientation,
            border: settings.border!,
            showCoordinates: settings.enableCoordinates,
            child: board,
          )
        : board;

    // RepaintBoundary stops board repaints from propagating to the app's widget
    // tree. Without it, every animation tick or piece selection would dirty the
    // nearest ancestor compositing layer outside the board.
    return BrightnessHueFilter(
      brightness: widget.settings.brightness,
      child: RepaintBoundary(child: borderedChessboard),
    );
  }

  @override
  void initState() {
    super.initState();
    _syncOutsideRoute();
    _controller.attachTo(
      this,
      widget.settings.animationDuration,
      onCancelPieceGesture: _cancelGesture,
      onSlidesStart: _onSlidesStart,
      onSlidesEnd: _onSlidesEnd,
      hasArrived: _hasArrived,
    );
    _controller.addListener(_onControllerChange);
    _lastSideToMove = _controller.game.sideToMove;
    _controller.drawnShapesNotifier.addListener(_onDrawnShapesChange);
    _controller.premoveNotifier.addListener(_onPremoveChange);
    _explosionNotifier = ExplosionSetNotifier(vsync: this);
    _lastSeenExplosionSquares = _controller.pendingExplosionSquares;
    _syncHighlightNotifier();
    _draggedPieceSquareNotifier = ValueNotifier<Square?>(null);
    _imagesLoaded = ChessgroundImages.instance.isAllLoaded(
      widget.settings.pieceAssets,
    );
    if (_imagesLoaded) {
      _prepareDragPieces(widget.settings.pieceAssets);
    } else {
      _loadImages(widget.settings.pieceAssets);
    }
    _highlightImagesLoaded = _areHighlightImagesLoaded();
    if (!_highlightImagesLoaded) _loadHighlightImages();
  }

  Future<void> _loadImages(PieceAssets assets) async {
    final dpr = WidgetsBinding
        .instance
        .platformDispatcher
        .implicitView
        ?.devicePixelRatio;
    await ChessgroundImages.instance.loadAll(assets, devicePixelRatio: dpr);
    if (mounted) setState(() => _imagesLoaded = true);
    _prepareDragPieces(assets);
  }

  void _prepareDragPieces(PieceAssets assets) => DragPieceLayer.instance
      ?.prepare(
        assets,
        WidgetsBinding
                .instance
                .platformDispatcher
                .implicitView
                ?.devicePixelRatio ??
            1,
      );

  void _onSlidesStart() {
    if (_slidesWaiting || DragPieceLayer.instance == null) return;
    // After this frame the board is laid out and its place is known. The slide
    // still starts in the same browser frame.
    _slidesWaiting = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _slidesWaiting = false;
      if (mounted && !_controllerDetached) _slideOutside();
    });
  }

  bool _hasArrived(Square to) => _slides[to]?.slide.hasArrived ?? false;

  /// The board's next picture shows the pieces on their squares.
  void _onSlidesEnd() {
    for (final entry in _slides.values) {
      entry.slide.letGo();
    }
    _slides.clear();
    _slidesOutside.value = false;
  }

  /// Leaves a slide in progress to the board, or ends it with the board.
  void _dropSlides() {
    for (final entry in _slides.values) {
      entry.slide.remove();
    }
    _slides.clear();
    _slidesOutside.value = false;
    if (!_controllerDetached) _controller.resumeSlides();
  }

  void _slideOutside() {
    final next = _controller.translatingPiecesNotifier.value;
    final box = _boardKey.currentContext?.findRenderObject();
    final layer = DragPieceLayer.instance;
    if (next.isEmpty || layer == null || box is! RenderBox) return;
    final settings = widget.settings;
    final corner = box.localToGlobal(Offset.zero);
    final side = box.localToGlobal(Offset(widget.squareSize, 0)) - corner;
    final viewId = View.of(context).viewId;
    final white = widget.orientation == Side.white;
    Offset at(double file, double rank) => box.localToGlobal(
      Offset(white ? file : 7 - file, white ? 7 - rank : rank) *
          widget.squareSize,
    );
    Offset atSquare(Square square) =>
        at(square.file.toDouble(), square.rank.toDouble());
    // A dialog, a video or another view above the board must stay above it.
    bool isOnTop(Offset topLeft) {
      final result = HitTestResult();
      final half = Offset(side.dx / 2, side.dx / 2);
      WidgetsBinding.instance.hitTestInView(result, topLeft + half, viewId);
      return result.path.any((entry) => entry.target == box);
    }

    final previous = Map.of(_slides);
    final started = <Square, ({Piece piece, SlidingPiece slide})>{};
    final replaced = <Square>{};
    var possible =
        !settings.blindfoldMode &&
        settings.brightness == 1 &&
        _imagesLoaded &&
        side.dx > 0 &&
        side.dy == 0;
    for (final MapEntry(key: square, value: move) in next.entries) {
      if (!possible) break;
      final running = previous[square];
      final carried = _controller.translationOriginsNotifier.value[square];
      if (carried != null && running?.piece == move.piece) {
        // Already on its way there: it goes on as it is.
        started[square] = running!;
        continue;
      }
      final before = previous[move.from];
      final from =
          before?.piece == move.piece
              ? before!.slide.position
              : carried != null
              ? at(carried.dx, carried.dy)
              : atSquare(move.from);
      final to = atSquare(square);
      if (!isOnTop(from) || !isOnTop(to) || !isOnTop((from + to) / 2)) {
        possible = false;
        break;
      }
      final slide = layer.slide(
        asset: settings.pieceAssets[move.piece.kind]!,
        viewId: viewId,
        from: from,
        to: to,
        size: side.dx,
        duration: settings.animationDuration,
        curve: ChessboardController.slideCurve,
        upsideDown: _isUpsideDown(move.piece.color),
      );
      if (slide == null) {
        possible = false;
        break;
      }
      if (before?.piece == move.piece) replaced.add(move.from);
      started[square] = (piece: move.piece, slide: slide);
    }
    _slides.clear();
    if (!possible) {
      for (final slide in {
        ...previous.values.map((entry) => entry.slide),
        ...started.values.map((entry) => entry.slide),
      }) {
        slide.remove();
      }
      _slidesOutside.value = false;
      _controller.resumeSlides();
      return;
    }
    for (final MapEntry(key: square, value: entry) in previous.entries) {
      if (started[square]?.slide == entry.slide) continue;
      // Its new slide starts in the same place, or the board shows it next.
      replaced.contains(square) ? entry.slide.remove() : entry.slide.letGo();
    }
    _slides.addAll(started);
    _slidesOutside.value = true;
    _watchSlides(corner);
    _controller.restUntilArrival();
  }

  /// Gives the slides back to the board when it moves on the page.
  void _watchSlides(Offset corner) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_slides.isEmpty || !mounted) return;
      final box = _boardKey.currentContext?.findRenderObject();
      if (box is RenderBox && box.localToGlobal(Offset.zero) == corner) {
        _watchSlides(corner);
      } else {
        _dropSlides();
      }
    });
  }

  bool _areHighlightImagesLoaded() {
    final colorScheme = widget.settings.colorScheme;
    if (colorScheme.lastMove.image != null &&
        ChessgroundImages.instance.get(colorScheme.lastMove.image!) == null) {
      return false;
    }
    if (colorScheme.selected.image != null &&
        ChessgroundImages.instance.get(colorScheme.selected.image!) == null) {
      return false;
    }
    return true;
  }

  Future<void> _loadHighlightImages() async {
    final dpr = WidgetsBinding
        .instance
        .platformDispatcher
        .implicitView
        ?.devicePixelRatio;
    final colorScheme = widget.settings.colorScheme;
    final images = <AssetImage>[];
    if (colorScheme.lastMove.image != null)
      images.add(colorScheme.lastMove.image!);
    if (colorScheme.selected.image != null)
      images.add(colorScheme.selected.image!);
    if (images.isEmpty) return;
    await Future.wait<void>([
      for (final img in images)
        ChessgroundImages.instance.load(img, devicePixelRatio: dpr),
    ]);
    if (mounted) setState(() => _highlightImagesLoaded = true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A hidden tab stops its animations, and its slides with them.
    if (!TickerMode.of(context)) _dropSlides();
  }

  @override
  void deactivate() {
    _dropSlides();
    _controller.detach();
    _controllerDetached = true;
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _controller.attachTo(
      this,
      widget.settings.animationDuration,
      onCancelPieceGesture: _cancelGesture,
      onSlidesStart: _onSlidesStart,
      onSlidesEnd: _onSlidesEnd,
      hasArrived: _hasArrived,
    );
    _controllerDetached = false;
  }

  @override
  void dispose() {
    _clearTap();
    _syncOutsideRoute(disposed: true);
    _controller.drawnShapesNotifier.removeListener(_onDrawnShapesChange);
    _controller.premoveNotifier.removeListener(_onPremoveChange);
    _controller.removeListener(_onControllerChange);
    // deactivate() already called detach(); only call it here if activate()
    // re-attached us (i.e. the widget was temporarily removed then reinserted).
    if (!_controllerDetached) {
      _controller.detach();
    }
    _explosionNotifier.dispose();
    _draggedPieceSquareNotifier.dispose();
    _dropSlides();
    _slidesOutside.dispose();
    _dragAvatar?.cancel();
    _releaseMoveTarget?.cancel();
    _cancelShapesDoubleTapTimer?.cancel();
    super.dispose();
  }

  void _onDrawnShapesChange() {
    setState(() {});
  }

  void _onPremoveChange() {
    _syncHighlightNotifier();
  }

  void _onControllerChange() {
    if (!_controller.interactive) {
      _forgetNearbyPiece();
      _currentPointerDownEvent = null;
      _dragAvatar?.cancel();
      _dragAvatar = null;
      _releaseMoveTarget?.cancel();
      _releaseMoveTarget = null;
      _draggedPieceSquareNotifier.value = null;
      _clearPointerSamples();
      selected = null;
      _premoveDests = null;
      _controller.pendingPromotion = null;
      _pendingPromotionViaDragAndDrop = false;
    }
    final currentSideToMove = _controller.game.sideToMove;
    if (currentSideToMove != _lastSideToMove) {
      _premoveDests = null;
      _lastSideToMove = currentSideToMove;
    }
    _syncHighlightNotifier();
    final newExplosions = _controller.pendingExplosionSquares;
    if (newExplosions != null && newExplosions != _lastSeenExplosionSquares) {
      _lastSeenExplosionSquares = newExplosions;
      _explosionNotifier.trigger(newExplosions);
    }
  }

  @override
  void didUpdateWidget(Chessboard oldBoard) {
    super.didUpdateWidget(oldBoard);
    _syncOutsideRoute();
    if (oldBoard.controller != widget.controller ||
        oldBoard.orientation != widget.orientation ||
        oldBoard.waitForTap != widget.waitForTap ||
        oldBoard.size != widget.size) {
      _clearTap();
    }
    if (oldBoard.orientation != widget.orientation ||
        oldBoard.size != widget.size ||
        oldBoard.settings.pieceAssets != widget.settings.pieceAssets) {
      _dropSlides();
    }
    if (oldBoard.settings.drawShape.enable &&
        !widget.settings.drawShape.enable) {
      _drawModeLockOrigin = null;
      _drawOrigin = null;
      _shapeAvatar = null;
    }

    if (oldBoard.controller != widget.controller) {
      oldBoard.controller.removeListener(_onControllerChange);
      oldBoard.controller.drawnShapesNotifier.removeListener(
        _onDrawnShapesChange,
      );
      oldBoard.controller.premoveNotifier.removeListener(_onPremoveChange);
      oldBoard.controller.detach();
      _dropSlides();
      _controller.attachTo(
        this,
        widget.settings.animationDuration,
        onSlidesStart: _onSlidesStart,
        onSlidesEnd: _onSlidesEnd,
        hasArrived: _hasArrived,
      );
      _controller.addListener(_onControllerChange);
      _controller.drawnShapesNotifier.addListener(_onDrawnShapesChange);
      _controller.premoveNotifier.addListener(_onPremoveChange);
      _lastSideToMove = _controller.game.sideToMove;
      _pendingPromotionViaDragAndDrop = false;
    }

    _syncHighlightNotifier();

    if (oldBoard.settings.pieceAssets != widget.settings.pieceAssets) {
      _imagesLoaded = ChessgroundImages.instance.isAllLoaded(
        widget.settings.pieceAssets,
      );
      if (_imagesLoaded) {
        _prepareDragPieces(widget.settings.pieceAssets);
      } else {
        _loadImages(widget.settings.pieceAssets);
      }
    }

    if (oldBoard.settings.colorScheme != widget.settings.colorScheme) {
      _highlightImagesLoaded = _areHighlightImagesLoaded();
      if (!_highlightImagesLoaded) _loadHighlightImages();
    }

    if (oldBoard.settings.animationDuration !=
        widget.settings.animationDuration) {
      _controller.animationDuration = widget.settings.animationDuration;
    }
  }

  /// Updates the highlight notifier with the current selection state so
  /// [HighlightsPainter] repaints without a full widget rebuild.
  void _syncHighlightNotifier() {
    final game = _controller.game;
    final moveDests = widget.settings.showValidMoves && selected != null
        ? game.validMoves[selected] ?? const <Square>{}
        : const <Square>{};
    final premoveDests = widget.settings.showValidMoves
        ? _premoveDests ?? const <Square>{}
        : const <Square>{};
    final premove = _controller.premove;
    final premoveHighlight =
        premove != null && game.playerSide.name == game.sideToMove.opposite.name
        ? premove
        : null;
    final needsOccupiedSquares =
        moveDests.isNotEmpty || premoveDests.isNotEmpty;
    _controller.highlightNotifier.update(
      selected: selected,
      moveDests: moveDests,
      premoveDests: premoveDests,
      occupiedSquares:
          needsOccupiedSquares ? _controller.pieces.keys.toSet() : const {},
      lastMove: _controller.lastMove,
      premove: premoveHighlight,
      checkSquare: game.kingSquareInCheck,
    );
  }

  /// Sets interaction state and triggers a highlights repaint via the notifier.
  void _setSelection(Square? newSelected, {Set<Square>? newPremoveDests}) {
    selected = newSelected;
    _premoveDests = newPremoveDests;
    _syncHighlightNotifier();
  }

  /// Returns the position of the square target during drag as a global offset.
  Offset? _squareTargetGlobalOffset(
    Offset localPosition,
    RenderBox box, {
    required bool isLargeCircle,
  }) {
    final square = widget.offsetSquare(localPosition);
    if (square == null) return null;
    return _squareTargetGlobalOffsetForSquare(
      square,
      box,
      isLargeCircle: isLargeCircle,
    );
  }

  Offset? _squareTargetGlobalOffsetForSquare(
    Square square,
    RenderBox box, {
    required bool isLargeCircle,
  }) {
    final localOffset = widget.squareOffset(square);
    final tmpOffset = box.localToGlobal(localOffset);
    return Offset(
      (widget.settings.border?.width ?? 0) +
          tmpOffset.dx -
          (isLargeCircle ? widget.squareSize / 2 : 0),
      (widget.settings.border?.width ?? 0) +
          tmpOffset.dy -
          (isLargeCircle ? widget.squareSize / 2 : 0),
    );
  }

  Offset _squareCenter(Square square) =>
      widget.squareOffset(square) +
      Offset(widget.squareSize / 2, widget.squareSize / 2);

  /// Valid destinations of the currently selected drag piece (moves when
  /// movable, premove destinations when premovable).
  Set<Square> _selectedDragDestinations() {
    final origin = selected;
    if (origin == null) return const <Square>{};
    final piece = pieces[origin];
    if (piece == null) return const <Square>{};
    if (_isMovable(piece)) {
      return _controller.game.validMoves[origin] ?? const <Square>{};
    }
    if (_isPremovable(piece)) {
      return _premoveDests ??
          premovesOf(
            origin,
            pieces,
            canCastle: widget.settings.enablePremoveCastling,
          );
    }
    return const <Square>{};
  }

  /// Resolves where a drag at board-local [localPosition] lands: the square
  /// under the pointer, magnet-snapped to the selected piece's nearest
  /// valid destination when the release/flick intent falls within the
  /// snap radius (see `resolveDragDropSquare` in drag_magnet.dart).
  ///
  /// Live move previews pass [useVelocityPullback] `false` so the target
  /// highlight stays locked under the pointer instead of lagging behind during
  /// fast drags; releases pass `true` to catch fast-flick overshoots.
  Square? _resolveDragSquare(
    Offset localPosition,
    Duration timeStamp, {
    bool useVelocityPullback = true,
  }) {
    final pointerSquare = widget.offsetSquare(localPosition);
    if (!widget.settings.enableDragMagnet) return pointerSquare;
    // A drag picked up from beside its piece ends without a move when it is
    // released where it was pressed.
    if (pointerSquare != null && pointerSquare == _nearbyPressSquare) {
      return selected;
    }
    final origin = _currentPointerDownEvent;
    if (_pickedUpNearby &&
        pointerSquare == null &&
        origin != null &&
        (localPosition - origin.localPosition).distance <
            widget.squareSize / 2) {
      return selected;
    }
    final intent =
        useVelocityPullback
            ? dragIntentFor(
              releaseOffset: localPosition,
              timeStamp: timeStamp,
              samples: _pointerSamples,
              squareSize: widget.squareSize,
            )
            : DragIntent(localPosition, isFast: false);
    final destinations = _selectedDragDestinations();
    final resolved = resolveDragDropSquare(
      pointerSquare: pointerSquare,
      origin: selected,
      intentOffset: intent.offset,
      releaseOffset: localPosition,
      validDestinations: destinations,
      squareCenter: _squareCenter,
      squareSize: widget.squareSize,
      snapRadiusSquares:
          intent.isFast
              ? kDragMagnetSnapRadiusSquares
              : kDragMagnetSlowSnapRadiusSquares,
    );
    // Bringing a piece back home stays a cancel, however fast.
    if (!intent.isFast ||
        destinations.contains(resolved) ||
        (resolved == selected && _leftOrigin)) {
      return resolved;
    }
    return resolveShortFlick(
          releaseOffset: localPosition,
          velocity: intent.velocity,
          validDestinations: destinations,
          squareCenter: _squareCenter,
          squareSize: widget.squareSize,
        ) ??
        resolved;
  }

  /// Picks up the piece a drag pressed on an empty square was aimed at, once
  /// the pointer has travelled far enough to be a drag.
  void _pickUpNearbyPiece(PointerEvent details, {double? minTravelSquares}) {
    final square = _nearbyPiece;
    final origin = _currentPointerDownEvent;
    if (square == null || origin == null) return;
    final travel =
        (details.position - origin.position).distance / widget.squareSize;
    if (travel < (minTravelSquares ?? kPickupMagnetDragSquares)) return;
    _nearbyPiece = null;
    // It is a drag now: claim it from the taps of whatever was pressed.
    if (_outsidePress?.claim() == false) return;
    final piece = pieces[square];
    // A press outside the board leaves a selection alone until it is a drag.
    if ((selected != null && _outsidePointer == null) ||
        !(_isMovable(piece) || _isPremovable(piece))) {
      return;
    }
    _pickedUpNearby = true;
    _nearbyPressSquare = widget.offsetSquare(origin.localPosition);
    _setSelection(
      square,
      newPremoveDests:
          _isMovable(piece)
              ? null
              : premovesOf(
                square,
                pieces,
                canCastle: widget.settings.enablePremoveCastling,
              ),
    );
  }

  /// The piece a fast flick was meant for when it was pressed on the piece
  /// beside it: the release is exactly on a legal square of that neighbour and
  /// the pressed piece cannot go there. Null when the release was slow, or
  /// when no or several neighbours fit.
  Square? _flickedNeighbour(PointerUpEvent details) {
    final origin = _currentPointerDownEvent;
    final square = widget.offsetSquare(details.localPosition);
    if (!widget.settings.enablePickupMagnet ||
        origin == null ||
        square == null ||
        square == selected ||
        _selectedDragDestinations().contains(square)) {
      return null;
    }
    final intent = dragIntentFor(
      releaseOffset: details.localPosition,
      timeStamp: details.timeStamp,
      samples: _pointerSamples,
      squareSize: widget.squareSize,
    );
    if (!intent.isFast) return null;
    Square? neighbour;
    for (final MapEntry(:key, :value) in pieces.entries) {
      if (key == selected ||
          !_isMovable(value) ||
          !_canMoveTo(key, square) ||
          !isWithinPickupReach(
            offset: origin.localPosition,
            square: key,
            squareCenter: _squareCenter,
            squareSize: widget.squareSize,
          )) {
        continue;
      }
      if (neighbour != null) return null;
      neighbour = key;
    }
    return neighbour;
  }

  Square? _findNearbyPiece(Offset localPosition) => resolvePickupSquare(
    offset: localPosition,
    grabbable: [
      for (final MapEntry(:key, :value) in pieces.entries)
        if ((_isMovable(value) &&
                (_controller.game.validMoves[key]?.isNotEmpty ?? false)) ||
            _isPremovable(value))
          key,
    ],
    squareCenter: _squareCenter,
    squareSize: widget.squareSize,
  );

  /// Watches presses outside the board while the pickup magnet is on.
  void _syncOutsideRoute({bool disposed = false}) {
    final watch =
        !disposed &&
        widget.settings.enablePickupMagnet &&
        widget.settings.pieceShiftMethod != PieceShiftMethod.tapTwoSquares;
    if (watch == _watchesOutside) return;
    _watchesOutside = watch;
    final router = GestureBinding.instance.pointerRouter;
    if (watch) {
      router.addGlobalRoute(_routeOutsidePointer);
    } else {
      router.removeGlobalRoute(_routeOutsidePointer);
      _releaseOutsidePress();
    }
  }

  void _releaseOutsidePress() {
    _outsidePointer = null;
    _outsidePress?.release();
    _outsidePress = null;
  }

  /// Another widget won the press outside the board, such as a resize grip.
  void _loseOutsidePress() {
    _outsidePointer = null;
    _outsidePress = null;
    _currentPointerDownEvent = null;
    _forgetNearbyPiece();
    _clearPointerSamples();
  }

  /// Lets a drag pressed just outside the board pick up a piece at its edge.
  ///
  /// The board gets no hit there, so the press comes from a global route and
  /// its later events are passed on from here.
  void _routeOutsidePointer(PointerEvent event) {
    final isDown = event is PointerDownEvent;
    if (!mounted || (!isDown && event.pointer != _outsidePointer)) return;
    if (isDown && (event.buttons != kPrimaryButton || !_controller.interactive)) {
      return;
    }
    final box = _boardKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final transform = Matrix4.tryInvert(
      PointerEvent.removePerspectiveTransform(box.getTransformTo(null)),
    );
    if (transform == null) return;
    final local = event.transformed(transform);
    switch (local) {
      case PointerDownEvent():
        final reach = kPickupMagnetReachSquares * widget.squareSize;
        final area = Offset.zero & box.size;
        if (area.contains(local.localPosition) ||
            !area.inflate(reach).contains(local.localPosition)) {
          return;
        }
        // Another press owns the board. Only a mouse can have lost a release.
        if (_currentPointerDownEvent != null) {
          if (local.kind == PointerDeviceKind.touch) return;
          _cancelGesture();
        }
        final square = _findNearbyPiece(local.localPosition);
        if (square == null || !_isPressFree(local, box)) {
          return;
        }
        _releaseOutsidePress();
        _outsidePointer = event.pointer;
        _outsidePress = _OutsidePress(event.pointer, onLost: _loseOutsidePress);
        _currentPointerDownEvent = local;
        _resetPointerSamples(local);
        _forgetNearbyPiece();
        _nearbyPiece = square;
      case PointerMoveEvent():
        if (local.buttons & kSecondaryButton != 0) {
          if (_currentPointerDownEvent?.pointer == event.pointer) {
            _cancelGesture();
          }
          _releaseOutsidePress();
          return;
        }
        _onPointerMove(local);
      case PointerUpEvent():
        _onPointerUp(local);
        _releaseOutsidePress();
      case PointerCancelEvent():
        _onPointerCancel(local);
        _releaseOutsidePress();
      default:
    }
  }

  /// Whether the board may compete for a press beside it: the board is what
  /// shows at its nearest edge, and nothing under the pointer follows raw
  /// pointer events, as another board does. Widgets with gesture recognizers
  /// are met in the gesture arena instead.
  bool _isPressFree(PointerDownEvent event, RenderBox box) {
    final edge = Offset(
      event.localPosition.dx.clamp(1, box.size.width - 1),
      event.localPosition.dy.clamp(1, box.size.height - 1),
    );
    final atEdge = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      atEdge,
      box.localToGlobal(edge),
      event.viewId,
    );
    final around = <HitTestTarget>{};
    var visible = false;
    for (final entry in atEdge.path) {
      if (entry.target == box) visible = true;
      if (visible) around.add(entry.target);
    }
    if (!visible) return false;
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
    final atPress = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      atPress,
      event.position,
      event.viewId,
    );
    for (final entry in atPress.path) {
      final target = entry.target;
      // Meeting at the overlay means that something floats over this spot.
      if (target == overlay) return false;
      if (around.contains(target)) return true;
      if (target is RenderPointerListener &&
          (target.onPointerMove != null || target.onPointerUp != null)) {
        return false;
      }
    }
    return false;
  }

  void _forgetNearbyPiece() {
    _pickedUpNearby = false;
    _nearbyPiece = null;
    _nearbyPressSquare = null;
    _leftOrigin = false;
  }

  void _resetPointerSamples(PointerEvent details) {
    _pointerSamples
      ..clear()
      ..add(DragPointerSample(details.localPosition, details.timeStamp));
  }

  void _recordPointerSample(PointerEvent details) {
    final cutoff =
        details.timeStamp -
        kDragIntentWindow -
        const Duration(milliseconds: 40);
    _pointerSamples.removeWhere((s) => s.timeStamp < cutoff);
    _pointerSamples.add(
      DragPointerSample(details.localPosition, details.timeStamp),
    );
  }

  void _clearPointerSamples() => _pointerSamples.clear();

  /// Whether this pointer-up is a fast flick whose move events were
  /// coalesced away (common at frame rate on the web) so no drag avatar
  /// was ever created, even though the pointer travelled past the drag
  /// threshold or crossed onto a different square from its down point.
  bool _isFastFlickDrag(PointerUpEvent details) {
    if (selected == null ||
        widget.settings.pieceShiftMethod == PieceShiftMethod.tapTwoSquares) {
      return false;
    }
    // A press outside the board says nothing about an earlier selection.
    if (_outsidePointer != null && !_pickedUpNearby) return false;
    final originEvent = _currentPointerDownEvent;
    if (originEvent == null) return false;
    final upSquare = widget.offsetSquare(details.localPosition);
    final crossedSquare = upSquare != null && upSquare != selected;
    if (!crossedSquare &&
        (details.position - originEvent.position).distance <=
            _kDragDistanceThreshold) {
      return false;
    }
    final piece = pieces[selected!];
    return piece != null && (_isMovable(piece) || _isPremovable(piece));
  }

  PointerDownEvent? _tap;
  String? _tapFen;

  void _startTap(PointerDownEvent event) {
    if (_tap != null) {
      _clearTap();
      return;
    }
    if (event.buttons != kPrimaryButton) return;
    _tap = event;
    _tapFen = _controller.game.fen;
    // A pinch can start on the board and end outside its bounds.
    GestureBinding.instance.pointerRouter.addGlobalRoute(_watchSecondPointer);
  }

  void _watchSecondPointer(PointerEvent event) {
    if (event is PointerDownEvent && event.pointer != _tap?.pointer) {
      _clearTap();
    }
  }

  void _clearTap() {
    if (_tap == null) return;
    _tap = null;
    _tapFen = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(
      _watchSecondPointer,
    );
  }

  void _trackTap(PointerEvent event) {
    final down = _tap;
    if (down == null || down.pointer != event.pointer) return;
    final distance = (event.position - down.position).distance;
    if (distance > kTouchSlop || distance > widget.squareSize / 2) {
      _clearTap();
    }
  }

  void _cancelTap(PointerCancelEvent event) {
    if (_tap?.pointer == event.pointer) _clearTap();
  }

  void _finishTap(PointerUpEvent event) {
    // Web browsers may coalesce all intermediate movement into the release.
    _trackTap(event);
    final down = _tap;
    if (down == null || down.pointer != event.pointer) return;
    final unchanged = _tapFen == _controller.game.fen;
    _clearTap();
    if (!mounted || !unchanged) return;
    _onPointerDown(down);
    _onPointerUp(event);
  }

  void _onPointerDown(PointerDownEvent details) {
    if (details.buttons != kPrimaryButton) return;

    final square = widget.offsetSquare(details.localPosition);
    if (square == null) return;

    widget.onTouchedSquare?.call(square);

    final Piece? piece = pieces[square];

    if (widget.settings.drawShape.enable) {
      if (_drawModeLockOrigin == null) {
        if (piece == null) {
          // Sets a lock to the draw mode if the user holds the pointer to an
          // empty square
          _drawModeLockOrigin = details;

          // double tap on empty square to clear shapes
          if (_cancelShapesDoubleTapTimer != null) {
            _controller.clearDrawnShapes();
            _cancelShapesDoubleTapTimer?.cancel();
            _cancelShapesDoubleTapTimer = null;
          } else {
            _cancelShapesDoubleTapTimer = Timer(
              _kCancelShapesDoubleTapDelay,
              () {
                _cancelShapesDoubleTapTimer = null;
              },
            );
          }
        }
        // selecting a piece to move should clear drawn shapes
        else if (_isMovable(piece) || _isPremovable(piece)) {
          _cancelShapesDoubleTapTimer?.cancel();
          if (_controller.drawnShapes.isNotEmpty) {
            _controller.clearDrawnShapes();
          }
        }
      }
      // draw mode takes priority over play mode when the draw mode lock is set
      else if (_drawModeLockOrigin!.pointer != details.pointer) {
        _drawOrigin = details;
        setState(() {
          _shapeAvatar = Circle(
            color: widget.settings.drawShape.newShapeColor,
            orig: square,
            scale: 0.80,
          );
        });
        return;
      }
    }

    if (!_controller.interactive) return;

    // From here on, we only allow 1 pointer to interact with the board. Other
    // pointers will cancel any current gesture.
    if (_currentPointerDownEvent != null) {
      _cancelGesture();
      // Single-pointer devices (mouse, trackpad, stylus) have one primary
      // pointer: a new press means the previous gesture's release was lost
      // (it happened outside the window, or a remount or cancel ate it). Start
      // this press fresh instead of swallowing it, or the user's next drag
      // silently does nothing. Touch keeps the second-finger-cancels behaviour.
      if (details.kind == PointerDeviceKind.touch) return;
    }

    // keep a reference to the current pointer down event to handle simultaneous
    // pointer events
    _releaseOutsidePress();
    _currentPointerDownEvent = details;
    _resetPointerSamples(details);
    _forgetNearbyPiece();
    var moved = false;

    // a piece was selected and the user taps on a different square:
    // - try to move the piece to the target square
    // - if the move was not possible but there is a movable piece under the
    // target square, select it
    if (selected != null && square != selected) {
      // When moveOnRelease is enabled, don't move yet: arm the move and show a
      // target following the finger. The move is committed on pointer up.
      if (widget.settings.moveOnRelease) {
        _beginReleaseMove(details);
      } else {
        moved = _moveSelectedOrSelect(square);
      }
    }
    // the selected piece is touched again:
    // - deselect the piece on the next tap up event (as we don't want to deselect
    // the piece when the user drags it)
    else if (selected == square) {
      _shouldDeselectOnTapUp = true;
    }
    // no piece was selected yet and a movable piece is touched:
    // - select the piece
    else if (_isMovable(piece)) {
      _setSelection(square);
    }
    // no piece was selected yet and a premovable piece is touched:
    // - select the piece
    // - make the premove destinations
    else if (_isPremovable(piece)) {
      _setSelection(
        square,
        newPremoveDests: premovesOf(
          square,
          pieces,
          canCastle: widget.settings.enablePremoveCastling,
        ),
      );
    }
    // pointer down on empty square:
    // - cancel premove
    // - unselect piece
    else if (_controller.premove != null) {
      _controller.premove = null;
      _setSelection(null);
    }

    if (widget.settings.enablePickupMagnet &&
        widget.settings.pieceShiftMethod != PieceShiftMethod.tapTwoSquares &&
        piece == null &&
        selected == null &&
        !moved &&
        _releaseMoveTarget == null) {
      _nearbyPiece = _findNearbyPiece(details.localPosition);
    }

    // there is a premove set from the touched square:
    // - cancel the premove on the next tap up event
    if (_controller.premove case NormalMove(:final from) when from == square) {
      _shouldCancelPremoveOnTapUp = true;
    }

    // prevent moving the piece by 2 taps when the piece shift method is drag only
    if (widget.settings.pieceShiftMethod == PieceShiftMethod.drag) {
      _shouldDeselectOnTapUp = true;
    }
  }

  void _onPointerMove(PointerMoveEvent details) {
    if (details.buttons != kPrimaryButton) return;
    if (!mounted) return;

    // draw mode takes priority over play mode when the draw mode lock is set
    if (_shapeAvatar != null &&
        _drawOrigin != null &&
        _drawOrigin!.pointer == details.pointer) {
      final distance = (details.position - _drawOrigin!.position).distance;
      if (distance > _kDragDistanceThreshold) {
        final square = widget.offsetSquare(details.localPosition);
        if (square == null) return;
        final next = _shapeAvatar!.newDest(square);
        if (next != _shapeAvatar) {
          setState(() {
            _shapeAvatar = next;
          });
        }
      }
    }

    // While a moveOnRelease destination is being chosen, the square target
    // follows the finger; the move is committed on pointer up.
    if (_releaseMoveTarget != null) {
      if (_currentPointerDownEvent != null &&
          _currentPointerDownEvent!.pointer == details.pointer) {
        _recordPointerSample(details);
        final bool isMousePointer = details.kind == PointerDeviceKind.mouse;
        final box = _renderBox;
        if (box != null) {
          final targetSquare = _resolveDragSquare(
            details.localPosition,
            details.timeStamp,
            useVelocityPullback: false,
          );
          _releaseMoveTarget!.updateSquareTarget(
            targetSquare == null
                ? null
                : _squareTargetGlobalOffsetForSquare(
                    targetSquare,
                    box,
                    isLargeCircle:
                        !isMousePointer &&
                        widget.settings.dragTargetKind ==
                            DragTargetKind.circle,
                  ),
          );
        }
      }
      return;
    }

    if (_currentPointerDownEvent == null ||
        _currentPointerDownEvent!.pointer != details.pointer ||
        widget.settings.pieceShiftMethod == PieceShiftMethod.tapTwoSquares) {
      return;
    }

    _recordPointerSample(details);

    final distance =
        (details.position - _currentPointerDownEvent!.position).distance;
    final movedSquare = widget.offsetSquare(details.localPosition);
    _pickUpNearbyPiece(details);
    if (selected != null && movedSquare != selected) _leftOrigin = true;
    if (_dragAvatar == null &&
        (distance > _kDragDistanceThreshold ||
            (movedSquare != null && movedSquare != selected))) {
      _onDragStart(
        _currentPointerDownEvent!,
        currentPosition: details.position,
      );
    }

    // No avatar (the down piece is not movable/premovable): nothing to
    // update. Guarding here also avoids dereferencing _renderBox, which
    // _onDragStart only sets when an avatar is created.
    final avatar = _dragAvatar;
    final box = _renderBox;
    if (avatar == null || box == null) return;

    final bool isMousePointer = details.kind == PointerDeviceKind.mouse;

    avatar.update(details);
    final targetSquare = _resolveDragSquare(
      details.localPosition,
      details.timeStamp,
      useVelocityPullback: false,
    );
    avatar.updateSquareTarget(
      targetSquare == null
          ? null
          : _squareTargetGlobalOffsetForSquare(
              targetSquare,
              box,
              isLargeCircle:
                  !isMousePointer &&
                  widget.settings.dragTargetKind == DragTargetKind.circle,
            ),
    );
  }

  void _onPointerUp(PointerUpEvent details) {
    if (!mounted) return;

    if (_drawModeLockOrigin != null &&
        _drawModeLockOrigin!.pointer == details.pointer) {
      _drawModeLockOrigin = null;
    } else if (_shapeAvatar != null &&
        _drawOrigin != null &&
        _drawOrigin!.pointer == details.pointer) {
      _controller.toggleDrawnShape(_shapeAvatar!.withScale(1.0));
      setState(() {
        _shapeAvatar = null;
      });
      _drawOrigin = null;
      return;
    }

    if (_currentPointerDownEvent == null ||
        _currentPointerDownEvent!.pointer != details.pointer) {
      return;
    }

    final square = widget.offsetSquare(details.localPosition);

    // handle pointer up while choosing a moveOnRelease destination: commit the
    // move on the resolved (magnet-snapped) square under the released pointer
    if (_releaseMoveTarget != null) {
      _endReleaseMoveTarget();
      final resolvedSquare = _resolveDragSquare(
        details.localPosition,
        details.timeStamp,
      );
      if (resolvedSquare != null && resolvedSquare != selected) {
        _moveSelectedOrSelect(resolvedSquare);
      } else {
        _setSelection(null);
      }
      _shouldDeselectOnTapUp = false;
      _shouldCancelPremoveOnTapUp = false;
      _currentPointerDownEvent = null;
      _clearPointerSamples();
      return;
    }

    // Handle pointer up while dragging a piece. This also covers fast
    // flicks where every move event was coalesced away before the up
    // (frame-rate delivery on the web), so no drag avatar was created:
    // down-to-up travel past the drag threshold proves the drag intent
    // even when _dragAvatar is still null.
    // A press beside a piece that never reported a move is a flick only when
    // it was let go well away from there; otherwise it was a click.
    if (square != widget.offsetSquare(_currentPointerDownEvent!.localPosition)) {
      _pickUpNearbyPiece(details, minTravelSquares: 0.5);
    }
    final bool syntheticDrag = _dragAvatar == null && _isFastFlickDrag(details);
    if (_dragAvatar != null || syntheticDrag) {
      bool shouldDeselect = true;
      final neighbour = _flickedNeighbour(details);
      if (neighbour != null) _setSelection(neighbour);
      final origin = selected;
      final dragged = origin == null ? null : pieces[origin];
      final isTurn = dragged?.color == _controller.game.sideToMove;
      // Where the board shows the piece next: back where it was, unless a move
      // is played. A premove leaves it there too.
      var landing = origin;

      final dropSquare = _resolveDragSquare(
        details.localPosition,
        details.timeStamp,
      );
      if (dropSquare != null) {
        if (dropSquare != selected) {
          final taken = pieces[dropSquare];
          final couldMove = _tryMoveOrPremoveTo(dropSquare, drop: true);
          if (couldMove && _controller.pendingPromotion != null ||
              couldMove && taken?.color == dragged?.color) {
            // A promotion or castling onto the rook ends somewhere else.
            landing = null;
          } else if (couldMove && isTurn) {
            landing = dropSquare;
          }
          // if the premove was not possible, cancel the current premove
          if (!couldMove && _controller.premove != null) {
            _controller.premove = null;
          }
        } else {
          // if piece shift method is drag only we always deselect the piece after a drag
          shouldDeselect =
              widget.settings.pieceShiftMethod == PieceShiftMethod.drag;
        }
      }
      // if the user drags a piece outside the board, cancel the premove
      else if (_controller.premove != null) {
        _controller.premove = null;
      }
      if (_dragAvatar != null) _onDragEnd(landing: landing);
      if (shouldDeselect) _setSelection(null);
      _draggedPieceSquareNotifier.value = null;
    }
    // handle pointer up while not dragging a piece
    else if (selected != null) {
      if (square == selected && _shouldDeselectOnTapUp) {
        _shouldDeselectOnTapUp = false;
        _setSelection(null);
      }
    }

    // cancel premove if the user taps on the origin square of the premove
    if (_shouldCancelPremoveOnTapUp) {
      if (_controller.premove case NormalMove(
        :final from,
      ) when from == square) {
        _shouldCancelPremoveOnTapUp = false;
        _controller.premove = null;
      }
    }

    _shouldDeselectOnTapUp = false;
    _shouldCancelPremoveOnTapUp = false;
    _currentPointerDownEvent = null;
    _clearPointerSamples();
    _forgetNearbyPiece();
  }

  void _onPointerCancel(PointerCancelEvent details) {
    if (!mounted) return;

    if (_drawModeLockOrigin != null &&
        _drawModeLockOrigin!.pointer == details.pointer) {
      _drawModeLockOrigin = null;
    } else if (_shapeAvatar != null &&
        _drawOrigin != null &&
        _drawOrigin!.pointer == details.pointer) {
      setState(() {
        _shapeAvatar = null;
      });
      _drawOrigin = null;
      return;
    }

    if (_currentPointerDownEvent == null ||
        _currentPointerDownEvent!.pointer != details.pointer) {
      return;
    }

    _onDragEnd();
    _endReleaseMoveTarget();
    _draggedPieceSquareNotifier.value = null;
    _currentPointerDownEvent = null;
    _shouldCancelPremoveOnTapUp = false;
    _shouldDeselectOnTapUp = false;
    _clearPointerSamples();
    _forgetNearbyPiece();
  }

  void _onDragStart(PointerEvent origin, {Offset? currentPosition}) {
    final bool isMousePointer = origin.kind == PointerDeviceKind.mouse;
    // The pressed square, or the nearby piece the press was meant for.
    final square =
        _pickedUpNearby
            ? selected
            : widget.offsetSquare(origin.localPosition);
    final piece = square != null ? pieces[square] : null;
    final feedbackSize =
        widget.squareSize *
        (isMousePointer ? 1 : widget.settings.dragFeedbackScale);
    if (square != null &&
        piece != null &&
        (_isMovable(piece) || _isPremovable(piece))) {
      _draggedPieceSquareNotifier.value = square;
      _renderBox ??= context.findRenderObject()! as RenderBox;

      final dragFeedbackOffsetY =
          (_isUpsideDown(piece.color) ? -1 : 1) *
          widget.settings.dragFeedbackOffset.dy;

      final Offset feedbackOffset = feedbackSize == widget.squareSize
          ? Offset((-1 * feedbackSize) / 2, (-1 * feedbackSize) / 2)
          : Offset(
              ((widget.settings.dragFeedbackOffset.dx - 1) * feedbackSize) / 2,
              ((dragFeedbackOffsetY - 1) * feedbackSize) / 2,
            );

      final targetKind =
          isMousePointer &&
              widget.settings.dragTargetKind != DragTargetKind.none
          ? DragTargetKind.square
          : widget.settings.dragTargetKind;

      final asset = widget.settings.pieceAssets[piece.kind]!;
      final image = ChessgroundImages.instance.get(asset);
      final upsideDown = _isUpsideDown(piece.color);

      // Only for a mouse: touch shows a larger piece beside the finger.
      final drawnOutside = isMousePointer && image != null
          ? DragPieceLayer.instance?.pickUp(
              asset: asset,
              viewId: View.of(context).viewId,
              pointer: currentPosition ?? origin.position,
              size: feedbackSize,
              upsideDown: upsideDown,
            )
          : null;

      _dragAvatar = _DragAvatar(
        overlayState: Overlay.of(context, debugRequiredFor: widget),
        drawnOutside: drawnOutside,
        initialPosition: currentPosition ?? origin.position,
        initialTargetPosition: _squareTargetGlobalOffset(
          origin.localPosition,
          _renderBox!,
          isLargeCircle: targetKind == DragTargetKind.circle,
        ),
        image: image,
        feedbackSize: feedbackSize,
        feedbackOffset: feedbackOffset,
        upsideDown: upsideDown,
        targetKind: targetKind,
        squareSize: widget.squareSize,
      );
    }
  }

  void _onDragEnd({Square? landing}) {
    final box = _renderBox;
    _dragAvatar?.end(
      topLeft:
          landing == null || box == null
              ? null
              : _squareTargetGlobalOffsetForSquare(
                landing,
                box,
                isLargeCircle: false,
              ),
    );
    _dragAvatar = null;
    _renderBox = null;
  }

  /// Tries to move the selected piece to [square]; if that is not possible but a
  /// movable piece sits on [square], selects it instead; otherwise clears the
  /// selection.
  ///
  /// Returns whether a move or premove was made.
  bool _moveSelectedOrSelect(Square square) {
    final couldMove = _tryMoveOrPremoveTo(square);
    if (!couldMove && _isMovable(pieces[square])) {
      _setSelection(square);
    } else {
      _setSelection(null);
    }
    return couldMove;
  }

  /// Starts following the pointer with a square target so the user can choose a
  /// move destination, committed on pointer up (see [ChessboardSettings.moveOnRelease]).
  void _beginReleaseMove(PointerDownEvent origin) {
    _renderBox ??= context.findRenderObject()! as RenderBox;
    final bool isMousePointer = origin.kind == PointerDeviceKind.mouse;
    final targetKind =
        isMousePointer && widget.settings.dragTargetKind != DragTargetKind.none
        ? DragTargetKind.square
        : widget.settings.dragTargetKind;
    _releaseMoveTarget = _DragAvatar(
      overlayState: Overlay.of(context, debugRequiredFor: widget),
      initialPosition: origin.position,
      initialTargetPosition: _squareTargetGlobalOffset(
        origin.localPosition,
        _renderBox!,
        isLargeCircle: targetKind == DragTargetKind.circle,
      ),
      image: null,
      feedbackSize: widget.squareSize,
      feedbackOffset: Offset.zero,
      upsideDown: false,
      targetKind: targetKind,
      squareSize: widget.squareSize,
    );
  }

  void _endReleaseMoveTarget() {
    _releaseMoveTarget?.end();
    _releaseMoveTarget = null;
    _renderBox = null;
  }

  /// Cancels the current gesture and stops current selection/drag.
  void _cancelGesture() {
    _clearTap();
    _forgetNearbyPiece();
    _clearPointerSamples();
    _dragAvatar?.end();
    _dragAvatar = null;
    _releaseMoveTarget?.end();
    _releaseMoveTarget = null;
    _renderBox = null;
    _setSelection(null);
    _draggedPieceSquareNotifier.value = null;
    _currentPointerDownEvent = null;
    _shouldDeselectOnTapUp = false;
    _shouldCancelPremoveOnTapUp = false;
  }

  /// Whether the piece with this color should be displayed upside down, according to the
  /// widget settings.
  bool _isUpsideDown(Side pieceColor) =>
      switch (widget.settings.pieceOrientationBehavior) {
        PieceOrientationBehavior.facingUser => false,
        PieceOrientationBehavior.opponentUpsideDown =>
          pieceColor == widget.orientation.opposite,
        PieceOrientationBehavior.sideToPlay =>
          _controller.game.sideToMove == widget.orientation.opposite,
      };

  /// Whether the piece is movable by the current side to move.
  bool _isMovable(Piece? piece) {
    final game = _controller.game;
    return piece != null &&
        (game.playerSide == PlayerSide.both ||
            game.playerSide.name == piece.color.name) &&
        game.sideToMove == piece.color;
  }

  /// Whether the piece is premovable by the current side to move.
  bool _isPremovable(Piece? piece) {
    final game = _controller.game;
    return piece != null &&
        widget.settings.enablePremoves &&
        game.playerSide.name == piece.color.name &&
        game.sideToMove != piece.color;
  }

  /// Whether the piece is allowed to be moved to the target square.
  bool _canMoveTo(Square orig, Square dest) {
    final validDests = _controller.game.validMoves[orig];
    return orig != dest && validDests != null && validDests.contains(dest);
  }

  /// Whether the piece is allowed to be premoved to the target square.
  bool _canPremoveTo(Square orig, Square dest) {
    return orig != dest &&
        premovesOf(
          orig,
          pieces,
          canCastle: widget.settings.enablePremoveCastling,
        ).contains(dest);
  }

  /// Whether the move is pawn move to the first or eighth rank.
  bool _isPromoMove(Piece piece, Square targetSquare) {
    final rank = targetSquare.rank;
    return piece.role == Role.pawn &&
        (rank == Rank.first || rank == Rank.eighth);
  }

  /// Tries to move or set a premove the selected piece to the target square.
  ///
  /// Returns true if the move/premove was successful.
  bool _tryMoveOrPremoveTo(Square square, {bool drop = false}) {
    final selectedPiece = selected != null ? pieces[selected] : null;
    if (selectedPiece != null && _canMoveTo(selected!, square)) {
      final move = NormalMove(from: selected!, to: square);
      if (_isPromoMove(selectedPiece, square)) {
        if (widget.settings.autoQueenPromotion) {
          final promoted = move.withPromotion(Role.queen);
          if (drop) _controller.recordDropMove(promoted);
          widget.onMove?.call(promoted, viaDragAndDrop: drop);
        } else {
          _pendingPromotionViaDragAndDrop = drop;
          _controller.pendingPromotion = move;
        }
      } else {
        if (drop) _controller.recordDropMove(move);
        widget.onMove?.call(move, viaDragAndDrop: drop);
      }
      return true;
    } else if (_isPremovable(selectedPiece) &&
        _canPremoveTo(selected!, square)) {
      final isPromoPremove = _isPromoMove(selectedPiece!, square);
      final premove =
          widget.settings.autoQueenPromotionOnPremove && isPromoPremove
          ? NormalMove(from: selected!, to: square, promotion: Role.queen)
          : NormalMove(from: selected!, to: square);
      _controller.premove = premove;
      return true;
    }
    return false;
  }
}

/// Competes for a press outside the board, so that a widget there keeps its
/// taps and its own drags while a drag towards the board can move a piece.
class _OutsidePress extends GestureArenaMember {
  _OutsidePress(int pointer, {required this.onLost}) {
    _entry = GestureBinding.instance.gestureArena.add(pointer, this);
  }

  final VoidCallback onLost;
  late final GestureArenaEntry _entry;
  bool _won = false;
  bool _over = false;

  /// Takes the press. Returns false when it already belongs to another widget.
  bool claim() {
    if (!_won && !_over) _entry.resolve(GestureDisposition.accepted);
    return _won;
  }

  /// Gives the press up without reporting it as lost.
  void release() {
    if (_over) return;
    _over = true;
    if (!_won) _entry.resolve(GestureDisposition.rejected);
  }

  @override
  void acceptGesture(int pointer) => _won = true;

  @override
  void rejectGesture(int pointer) {
    if (_over) return;
    _over = true;
    onLost();
  }
}

// For the logic behind this see:
// https://github.com/flutter/flutter/blob/stable/packages/flutter/lib/src/widgets/drag_target.dart#L805
// and:
// https://github.com/flutter/flutter/blob/ee4e09cce01d6f2d7f4baebd247fde02e5008851/packages/flutter/lib/src/widgets/overlay.dart#L58
class _DragAvatar {
  final OverlayState overlayState;
  final ValueNotifier<Offset> _positionNotifier;
  final ValueNotifier<Offset?> _squareTargetNotifier;
  late final OverlayEntry _pieceEntry;
  late final OverlayEntry _squareTargetEntry;

  /// Set while a [DragPieceLayer] shows the piece instead of [_pieceEntry].
  final DraggedPiece? drawnOutside;

  _DragAvatar({
    required this.overlayState,
    this.drawnOutside,
    required Offset initialPosition,
    Offset? initialTargetPosition,
    required ui.Image? image,
    required double feedbackSize,
    required Offset feedbackOffset,
    required bool upsideDown,
    required DragTargetKind targetKind,
    required double squareSize,
  }) : _positionNotifier = ValueNotifier<Offset>(initialPosition),
       _squareTargetNotifier = ValueNotifier<Offset?>(initialTargetPosition) {
    // Paint the dragged piece and square target once into compact,
    // piece-sized RepaintBoundary layers and move them via Transform.translate
    // on pointer move, avoiding full-viewport texture re-rasterization at
    // 60-120 Hz on Skwasm/WebGL.
    final pieceLayer = RepaintBoundary(
      child: SizedBox.square(
        dimension: feedbackSize,
        child: CustomPaint(
          painter: DragPiecePainter(
            image: image,
            feedbackSize: feedbackSize,
            feedbackOffset: feedbackOffset,
            upsideDown: upsideDown,
            positionNotifier: _positionNotifier,
            useLocalOrigin: true,
          ),
        ),
      ),
    );
    _pieceEntry = OverlayEntry(
      builder: (_) => Positioned(
        left: 0,
        top: 0,
        child: IgnorePointer(
          child: ValueListenableBuilder<Offset>(
            valueListenable: _positionNotifier,
            child: pieceLayer,
            builder: (_, pos, child) => Transform.translate(
              offset: pos + feedbackOffset,
              child: child,
            ),
          ),
        ),
      ),
    );
    final targetDimension =
        targetKind == DragTargetKind.circle ? squareSize * 2 : squareSize;
    final squareTargetLayer = RepaintBoundary(
      child: SizedBox.square(
        dimension: targetDimension,
        child: CustomPaint(
          painter: DragSquareTargetPainter(
            squareSize: squareSize,
            targetKind: targetKind,
            positionNotifier: _squareTargetNotifier,
            useLocalOrigin: true,
          ),
        ),
      ),
    );
    _squareTargetEntry = OverlayEntry(
      builder: (_) => Positioned(
        left: 0,
        top: 0,
        child: IgnorePointer(
          child: ValueListenableBuilder<Offset?>(
            valueListenable: _squareTargetNotifier,
            child: squareTargetLayer,
            builder: (_, pos, child) => Offstage(
              offstage: pos == null,
              child: Transform.translate(
                offset: pos ?? Offset.zero,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
    overlayState.insert(_squareTargetEntry);
    if (drawnOutside == null) overlayState.insert(_pieceEntry);
  }

  bool _finished = false;

  void update(PointerEvent details) {
    if (_finished) return;
    _positionNotifier.value = details.position;
  }

  void updateSquareTarget(Offset? squareTargetOffset) {
    if (_finished) return;
    if (_squareTargetNotifier.value != squareTargetOffset) {
      _squareTargetNotifier.value = squareTargetOffset;
    }
  }

  void end({Offset? topLeft}) {
    _finishDrag(topLeft: topLeft);
  }

  void cancel() {
    _finishDrag();
  }

  void _finishDrag({Offset? topLeft}) {
    if (_finished) return;
    _finished = true;
    if (drawnOutside case final piece?) {
      piece.letGo(topLeft: topLeft);
    } else {
      _pieceEntry.remove();
    }
    _squareTargetEntry.remove();
    // OverlayEntry.remove() unmounts its ValueListenableBuilder on the next
    // frame; defer notifier disposal until after that frame so removeListener
    // never runs on a disposed notifier.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _positionNotifier.dispose();
      _squareTargetNotifier.dispose();
    });
  }
}
