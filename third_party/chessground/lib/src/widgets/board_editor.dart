import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:chessground/src/widgets/geometry.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';

import 'drag_magnet.dart';
import '../board_settings.dart';
import '../images.dart';
import '../models.dart';
import '../fen.dart';
import 'board_border.dart';
import 'color_filter.dart';
import 'highlight.dart';
import 'piece.dart';
import 'positioned_square.dart';

/// Controls the behavior of pointer events on the board editor.
enum EditorPointerMode {
  /// The default mode where pieces can be dragged around the board.
  drag,

  /// The mode where pieces can be put/removed from the board when the pointer
  /// is over a square.
  edit,
}

/// A chessboard widget where pieces can be dragged around freely
/// (including dragging piece off and onto the board).
///
/// This widget can be used as the basis for a fully fledged board editor,
/// similar to https://lichess.org/editor.
///
/// This widget only provides the visual representation of the board and the
/// pieces on it, and responds to pointer events through the [onEditedSquare],
/// [onDroppedPiece], and [onDiscardedPiece] callbacks.
/// The logic for creating a board editor should be implemented by the consumer.
///
/// Use the [pointerMode] property to switch between dragging pieces and
/// adding/removing pieces from the board using pan gestures.
///
/// A [writeFen] method is provided by this package to convert the current state
/// of the board editor to a FEN string.
class ChessboardEditor extends StatefulWidget with ChessboardGeometry {
  const ChessboardEditor({
    super.key,
    required double size,
    required this.orientation,
    required this.pieces,
    this.pointerMode = EditorPointerMode.drag,
    this.settings = const ChessboardSettings(),
    this.squareHighlights = const {},
    this.onEditedSquare,
    this.onDroppedPiece,
    this.onDiscardedPiece,
  }) : _size = size;

  final double _size;

  @override
  double get size => _size - (settings.border?.width ?? 0) * 2;

  @override
  final Side orientation;

  /// The pieces to display on the board.
  ///
  /// This is read-only, it will never be modified by the board editor.
  ///
  /// See [readFen] and [writeFen] for converting between [Pieces] and FEN strings.
  final Pieces pieces;

  /// Settings that control the appearance of the board editor.
  final ChessboardSettings settings;

  /// The current mode of the pointer tool.
  final EditorPointerMode pointerMode;

  final Map<Square, SquareHighlight> squareHighlights;

  /// Called when the given square was edited by the user.
  ///
  /// This is called when the user touches or hover over a square while in edit
  /// mode (i.e. [pointerMode] is [EditorPointerMode.edit]).
  final void Function(Square square)? onEditedSquare;

  /// Called when a piece has been dragged to a new destination square.
  ///
  /// This is active only when [pointerMode] is [EditorPointerMode.drag].
  ///
  /// If `origin` is not `null`, the piece was dragged from that square of the
  /// board editor.
  /// Otherwise, it was dragged from outside the board editor.
  ///
  /// Each square of the board is a [DragTarget<Piece>], so to drop your own
  /// piece widgets onto the board, put them in a [Draggable<Piece>] and set the
  /// data to the piece you want to drop.
  final void Function(Square? origin, Square destination, Piece piece)?
  onDroppedPiece;

  /// Called when a piece that was originally at the given `square` was dragged
  /// off the board.
  ///
  /// This is active only when [pointerMode] is [EditorPointerMode.drag].
  final void Function(Square square)? onDiscardedPiece;

  @override
  State<ChessboardEditor> createState() => _BoardEditorState();
}

/// How far (in squares) outside the board a piece may be let go and still land
/// on the edge square. Small, because dragging a piece off the board is how it
/// is removed.
const double _kEdgeDropSquares = 0.15;

class _BoardEditorState extends State<ChessboardEditor> {
  Square? draggedPieceOrigin;

  /// Empty square a drag was pressed on beside the piece it picked up. Dropping
  /// the piece there leaves it where it was.
  Square? _pressedBeside;

  /// Pointers held down anywhere. Presses beside a piece are redirected to it
  /// only while none is: later hit tests look for the square to drop on.
  final Set<int> _pointersDown = {};

  final _boardKey = GlobalKey();
  bool _isPanning = false;
  Square? _lastEditedSquare;

  @override
  void initState() {
    super.initState();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_trackPointer);
    if (!ChessgroundImages.instance.isAllLoaded(widget.settings.pieceAssets)) {
      _loadImages(widget.settings.pieceAssets);
    }
  }

  @override
  void dispose() {
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_trackPointer);
    super.dispose();
  }

  void _trackPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      final local = _toBoard(event.position);
      final beside = local == null || _pointersDown.isNotEmpty
          ? null
          : _nearbyPiece(local);
      _pressedBeside = beside == null ? null : widget.offsetSquare(local!);
      _pointersDown.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointersDown.remove(event.pointer);
    }
  }

  Offset? _toBoard(Offset global) {
    final box = _boardKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.globalToLocal(global) : null;
  }

  Offset _center(Square square) =>
      widget.squareOffset(square) +
      Offset(widget.squareSize / 2, widget.squareSize / 2);

  /// The piece a press at [local] on an empty square was meant for.
  Square? _nearbyPiece(Offset local) {
    if (!widget.settings.enablePickupMagnet ||
        widget.pointerMode != EditorPointerMode.drag) {
      return null;
    }
    final square = widget.offsetSquare(local);
    if (square == null || widget.pieces.containsKey(square)) return null;
    return resolvePickupSquare(
      offset: local,
      grabbable: widget.pieces.keys,
      squareCenter: _center,
      squareSize: widget.squareSize,
    );
  }

  /// Sends a press beside a piece to that piece.
  Offset? _redirect(Offset local) {
    if (_pointersDown.isNotEmpty) return null;
    final piece = _nearbyPiece(local);
    return piece == null ? null : _center(piece);
  }

  /// The edge square a piece let go just outside the board was meant for.
  Square? _edgeSquare(Offset global) {
    final local = _toBoard(global);
    if (local == null || !widget.settings.enablePickupMagnet) return null;
    final inside = Offset(
      local.dx.clamp(1, widget.size - 1),
      local.dy.clamp(1, widget.size - 1),
    );
    final reach = _kEdgeDropSquares * widget.squareSize;
    return (local - inside).distance <= reach
        ? widget.offsetSquare(inside)
        : null;
  }

  @override
  void didUpdateWidget(covariant ChessboardEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings.pieceAssets != widget.settings.pieceAssets &&
        !ChessgroundImages.instance.isAllLoaded(widget.settings.pieceAssets)) {
      _loadImages(widget.settings.pieceAssets);
    }
  }

  Future<void> _loadImages(PieceAssets assets) async {
    final dpr = WidgetsBinding
        .instance
        .platformDispatcher
        .implicitView
        ?.devicePixelRatio;
    await ChessgroundImages.instance.loadAll(assets, devicePixelRatio: dpr);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final List<Widget> squareWidgets = Square.values.map((square) {
      final piece = widget.pieces[square];

      return PositionedSquare(
        key: ValueKey('${square.name}-${piece ?? 'empty'}'),
        size: widget.size,
        orientation: widget.orientation,
        square: square,
        child: DragTarget<Piece>(
          hitTestBehavior: HitTestBehavior.opaque,
          builder: (context, candidateData, rejectedData) {
            return Stack(
              alignment: Alignment.topLeft,
              children: [
                // Show a drop target if a piece is dragged over the square
                if (candidateData.isNotEmpty)
                  Transform.scale(
                    scale: 2,
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Color(0x33000000),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                if (widget.pointerMode == EditorPointerMode.drag &&
                    piece != null)
                  Draggable(
                    hitTestBehavior: HitTestBehavior.translucent,
                    dragAnchorStrategy: pointerDragAnchorStrategy,
                    data: piece,
                    feedback: PieceDragFeedback(
                      squareSize: widget.squareSize,
                      scale: widget.settings.dragFeedbackScale,
                      offset: widget.settings.dragFeedbackOffset,
                      piece: piece,
                      pieceAssets: widget.settings.pieceAssets,
                    ),
                    childWhenDragging: const SizedBox.shrink(),
                    onDragStarted: () => draggedPieceOrigin = square,
                    onDraggableCanceled: (_, offset) {
                      final edge = _edgeSquare(offset);
                      if (edge != null) {
                        widget.onDroppedPiece?.call(square, edge, piece);
                      } else {
                        widget.onDiscardedPiece?.call(square);
                      }
                      draggedPieceOrigin = null;
                    },
                    child: PieceWidget(
                      piece: piece,
                      size: widget.squareSize,
                      pieceAssets: widget.settings.pieceAssets,
                    ),
                  )
                else if (piece != null)
                  PieceWidget(
                    piece: piece,
                    size: widget.squareSize,
                    pieceAssets: widget.settings.pieceAssets,
                  ),
              ],
            );
          },
          onAcceptWithDetails: (details) {
            if (draggedPieceOrigin != null && square == _pressedBeside) {
              draggedPieceOrigin = null;
              return;
            }
            widget.onDroppedPiece?.call(
              draggedPieceOrigin,
              square,
              details.data,
            );
            draggedPieceOrigin = null;
          },
        ),
      );
    }).toList();

    final background = BrightnessHueFilter(
      hue: widget.settings.hue,
      child: widget.settings.border == null && widget.settings.enableCoordinates
          ? widget.orientation == Side.white
                ? widget.settings.colorScheme.whiteCoordBackground
                : widget.settings.colorScheme.blackCoordBackground
          : widget.settings.colorScheme.background,
    );

    final List<Widget> highlightedBackground = [
      background,
      for (final MapEntry(key: square, value: highlight)
          in widget.squareHighlights.entries)
        PositionedSquare(
          key: ValueKey('${square.name}-highlight'),
          size: widget.size,
          orientation: widget.orientation,
          square: square,
          child: highlight,
        ),
    ];

    final board = SizedBox.square(
      dimension: widget.size,
      child: GestureDetector(
        onTapDown: (details) => _onTapEvent(details.localPosition),
        onPanStart: (details) => _onPanStart(details.localPosition),
        onPanUpdate: (details) => _onPanUpdate(details.localPosition),
        onPanEnd: (details) => _onPanEndOrCancel(),
        onPanCancel: _onPanEndOrCancel,
        child: Stack(
          alignment: Alignment.topLeft,
          clipBehavior: Clip.none,
          children: [
            if (widget.settings.border == null &&
                (widget.settings.boxShadow.isNotEmpty ||
                    widget.settings.borderRadius != BorderRadius.zero))
              Container(
                clipBehavior: Clip.hardEdge,
                decoration: BoxDecoration(
                  borderRadius: widget.settings.borderRadius,
                  boxShadow: widget.settings.boxShadow,
                ),
                child: Stack(
                  alignment: Alignment.topLeft,
                  children: highlightedBackground,
                ),
              )
            else
              ...highlightedBackground,
            Positioned.fill(
              child: _HitRedirect(
                key: _boardKey,
                redirect: _redirect,
                child: Stack(
                  alignment: Alignment.topLeft,
                  clipBehavior: Clip.none,
                  children: squareWidgets,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    final borderedChessboard = widget.settings.border != null
        ? BorderedChessboard(
            size: widget.size,
            orientation: widget.orientation,
            border: widget.settings.border!,
            showCoordinates: widget.settings.enableCoordinates,
            child: board,
          )
        : board;

    return BrightnessHueFilter(
      brightness: widget.settings.brightness,
      child: borderedChessboard,
    );
  }

  void _onTapEvent(Offset localPosition) {
    if (widget.pointerMode == EditorPointerMode.drag) {
      return;
    }
    final square = widget.offsetSquare(localPosition);
    if (square != null) {
      widget.onEditedSquare?.call(square);
    }
  }

  void _onPanStart(Offset localPosition) {
    if (widget.pointerMode == EditorPointerMode.drag) {
      return;
    }
    _isPanning = true;
    _lastEditedSquare = null;
    _onPanUpdate(localPosition);
  }

  void _onPanUpdate(Offset localPosition) {
    if (widget.pointerMode == EditorPointerMode.drag || !_isPanning) {
      return;
    }
    final square = widget.offsetSquare(localPosition);
    if (square != null && square != _lastEditedSquare) {
      widget.onEditedSquare?.call(square);
      _lastEditedSquare = square;
    }
  }

  void _onPanEndOrCancel() {
    _isPanning = false;
    _lastEditedSquare = null;
  }
}

/// Hit tests its child at another position when [redirect] gives one.
class _HitRedirect extends SingleChildRenderObjectWidget {
  const _HitRedirect({
    required this.redirect,
    required super.child,
    super.key,
  });

  final Offset? Function(Offset position) redirect;

  @override
  _RenderHitRedirect createRenderObject(BuildContext context) =>
      _RenderHitRedirect(redirect);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHitRedirect renderObject,
  ) => renderObject.redirect = redirect;
}

class _RenderHitRedirect extends RenderProxyBox {
  _RenderHitRedirect(this.redirect);

  Offset? Function(Offset position) redirect;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final target = redirect(position);
    if (target == null) return super.hitTest(result, position: position);
    return result.addWithPaintOffset(
      offset: position - target,
      position: position,
      hitTest: (result, position) => super.hitTest(result, position: position),
    );
  }
}

/// The [Piece] to show under the pointer when a drag is under way.
///
/// You can use this to drag pieces onto a [ChessboardEditor] with the same
/// appearance as when the pieces on the board are dragged.
class PieceDragFeedback extends StatelessWidget {
  const PieceDragFeedback({
    super.key,
    required this.piece,
    required this.squareSize,
    required this.pieceAssets,
    this.scale = 2.0,
    this.offset = const Offset(0.0, -1.0),
  });

  /// The piece that is being dragged.
  final Piece piece;

  /// Size of a square on the board.
  final double squareSize;

  /// Scale factor for the feedback widget.
  final double scale;

  /// Offset the feedback widget from the pointer position.
  final Offset offset;

  /// Piece set
  final PieceAssets pieceAssets;

  @override
  Widget build(BuildContext context) {
    final feedbackSize = squareSize * scale;
    return Transform.translate(
      offset: Offset(
        (offset.dx - 1) * feedbackSize / 2,
        (offset.dy - 1) * feedbackSize / 2,
      ),
      child: PieceWidget(
        piece: piece,
        size: feedbackSize,
        pieceAssets: pieceAssets,
      ),
    );
  }
}
