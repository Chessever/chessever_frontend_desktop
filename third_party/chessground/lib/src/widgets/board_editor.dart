import 'package:chessground/src/widgets/geometry.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/widgets.dart';

import '../board_settings.dart';
import '../images.dart';
import '../models.dart';
import '../fen.dart';
import 'animation.dart';
import 'board_border.dart';
import 'board_painter.dart';
import 'color_filter.dart';
import 'highlight.dart';
import 'piece.dart';
import 'positioned_square.dart';
import 'renderer.dart';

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
    this.renderer,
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

  /// Draws the background, highlights and pieces in place of chessground's
  /// widgets; null (the default) or a renderer returning null keeps them.
  /// A board with an image highlight keeps chessground's widgets.
  final ChessboardRenderer? renderer;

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

class _BoardEditorState extends State<ChessboardEditor> {
  Square? _draggedPieceOrigin;
  Square? get draggedPieceOrigin => _draggedPieceOrigin;
  set draggedPieceOrigin(Square? square) {
    _draggedPieceOrigin = square;
    _draggedSquare.value = square;
  }

  bool _isPanning = false;
  Square? _lastEditedSquare;

  // What a renderer reads. The editor draws no move state: these stay empty.
  final ValueNotifier<Square?> _draggedSquare = ValueNotifier(null);
  final ValueNotifier<Square?> _dropTarget = ValueNotifier(null);
  late final ValueNotifier<Pieces> _piecesNotifier = ValueNotifier(
    widget.pieces,
  );
  final BoardHighlightNotifier _highlightNotifier = BoardHighlightNotifier();
  final ValueNotifier<TranslatingPieces> _noTranslatingPieces = ValueNotifier(
    const {},
  );
  final ValueNotifier<Map<Square, Offset>> _noTranslationOrigins =
      ValueNotifier(const {});
  final ValueNotifier<FadingPieces> _noFadingPieces = ValueNotifier(const {});
  final ValueNotifier<GameData?> _noGame = ValueNotifier(null);
  final ValueNotifier<NormalMove?> _noPendingPromotion = ValueNotifier(null);

  @override
  void dispose() {
    _draggedSquare.dispose();
    _dropTarget.dispose();
    _piecesNotifier.dispose();
    _highlightNotifier.dispose();
    _noTranslatingPieces.dispose();
    _noTranslationOrigins.dispose();
    _noFadingPieces.dispose();
    _noGame.dispose();
    _noPendingPromotion.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (!ChessgroundImages.instance.isAllLoaded(widget.settings.pieceAssets)) {
      _loadImages(widget.settings.pieceAssets);
    }
  }

  @override
  void didUpdateWidget(covariant ChessboardEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _piecesNotifier.value = widget.pieces;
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
    final settings = widget.settings;
    final renderer = widget.renderer;
    final hasBorder = settings.border != null;
    final rendered =
        renderer == null ||
            widget.squareHighlights.values.any((h) => h.details.image != null)
        ? null
        : renderer.build(
            context,
            ChessboardLayers(
              size: widget.size,
              orientation: widget.orientation,
              colorScheme: settings.colorScheme,
              pieceAssets: settings.pieceAssets,
              coordinates: !hasBorder && settings.enableCoordinates,
              showLastMove: false,
              // The editor shows its pieces, upright, whatever the settings.
              blindfoldMode: false,
              pieceOrientationBehavior: PieceOrientationBehavior.facingUser,
              hue: settings.hue,
              borderRadius: hasBorder ? BorderRadius.zero : settings.borderRadius,
              boxShadow: hasBorder ? const [] : settings.boxShadow,
              squareHighlights: {
                for (final MapEntry(key: square, value: highlight)
                    in widget.squareHighlights.entries)
                  square: highlight.details,
              },
              pieceRotations: const {},
              highlights: _highlightNotifier,
              pieces: _piecesNotifier,
              translatingPieces: _noTranslatingPieces,
              translationOrigins: _noTranslationOrigins,
              translation: kAlwaysCompleteAnimation,
              fadingPieces: _noFadingPieces,
              fade: kAlwaysCompleteAnimation,
              game: _noGame,
              draggedPieceSquare: _draggedSquare,
              pendingPromotion: _noPendingPromotion,
              pieceSprites: false,
              dropTarget: _dropTarget,
            ),
          );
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
                // (drawn by the renderer when there is one).
                if (candidateData.isNotEmpty && rendered == null)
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
                    onDraggableCanceled: (_, _) {
                      widget.onDiscardedPiece?.call(square);
                      draggedPieceOrigin = null;
                    },
                    // A drop taken by a target off the board ends the drag
                    // too: the renderer shows the piece again.
                    onDragEnd: (_) => _draggedSquare.value = null,
                    // With a renderer the piece is drawn by it; the square
                    // keeps the piece's size to be grabbed.
                    child: rendered != null
                        ? SizedBox.square(dimension: widget.squareSize)
                        : PieceWidget(
                            piece: piece,
                            size: widget.squareSize,
                            pieceAssets: widget.settings.pieceAssets,
                          ),
                  )
                else if (piece != null && rendered == null)
                  PieceWidget(
                    piece: piece,
                    size: widget.squareSize,
                    pieceAssets: widget.settings.pieceAssets,
                  ),
              ],
            );
          },
          // Accepts as a DragTarget without the callback does; tracks the
          // square for the renderer's drop circle.
          onWillAcceptWithDetails: (_) {
            _dropTarget.value = square;
            return true;
          },
          onLeave: (_) {
            if (_dropTarget.value == square) _dropTarget.value = null;
          },
          onAcceptWithDetails: (details) {
            if (_dropTarget.value == square) _dropTarget.value = null;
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
            if (rendered != null)
              rendered
            else if (widget.settings.border == null &&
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
            ...squareWidgets,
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
