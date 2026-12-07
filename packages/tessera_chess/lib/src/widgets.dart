import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'art/board_theme.dart';
import 'core/position.dart';
import 'core/premove.dart';
import 'fx/shaders.dart';
import 'render/render_board.dart';
import 'render/shapes.dart';

/// A chessboard showing one position. Pass a new [fen] and the pieces fly
/// to their new squares.
///
/// This is the board for feeds and game cards: one element, one render
/// object, one atlas draw for the pieces, and its own repaint boundary.
class TesseraBoard extends LeafRenderObjectWidget {
  const TesseraBoard({
    super.key,
    required this.fen,
    this.orientation = TesseraSide.white,
    this.lastMove,
    this.checkSquare,
    this.theme,
    this.borderRadius = 0,
    this.coordinates = false,
    this.animate = true,
    this.shapes = const [],
    this.effects = TesseraEffects.none,
    this.squareTints = const {},
    this.pieceRotations = const {},
    this.onEvent,
    this.semanticsLabel,
  });

  /// What screen readers say for this board. By default an English
  /// description: the last move (with check) and every piece by side and
  /// kind. Pass your own when the card around the board already names the
  /// game, or to localize. Built only while a screen reader is running.
  final String? semanticsLabel;

  /// A full FEN or just its board field. Malformed input shows an empty
  /// board rather than throwing inside a feed.
  final String fen;
  final TesseraSide orientation;
  final TesseraMove? lastMove;

  /// Square of a king in check, highlighted and (with [effects]) shaken.
  final int? checkSquare;

  /// Defaults to [TesseraTheme.tide].
  final TesseraTheme? theme;

  /// Corner radius, baked into the surface so no clip layer is needed.
  final double borderRadius;
  final bool coordinates;

  /// Animate position changes. Also off when the platform asks for reduced
  /// motion.
  final bool animate;
  final List<TesseraShape> shapes;
  final TesseraEffects effects;

  /// Extra tints by square (0 = a1), over the last move and under the
  /// pieces: a decisive result, a heat map.
  final Map<int, Color> squareTints;

  /// Extra clockwise turn, in radians, of the piece resting on a square: a
  /// resigned king laid over, say.
  final Map<int, double> pieceRotations;

  /// Called after a position change with what it did (for sounds).
  final void Function(Set<TesseraBoardEvent> events)? onEvent;

  static TesseraPosition _parse(String fen) =>
      TesseraPosition.tryParse(fen) ?? TesseraPosition.empty;

  double _speed(BuildContext context) =>
      animate && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)
          ? 1
          : 0;

  TesseraEffects _effects(BuildContext context) =>
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
          ? TesseraEffects.none
          : effects;

  @override
  RenderTesseraBoard createRenderObject(BuildContext context) {
    return RenderTesseraBoard(
      position: _parse(fen),
      orientation: orientation,
      theme: theme ?? TesseraTheme.tide,
      devicePixelRatio:
          MediaQuery.maybeDevicePixelRatioOf(context) ??
          View.of(context).devicePixelRatio,
      lastMove: lastMove,
      checkSquare: checkSquare,
      borderRadius: borderRadius,
      coordinates: coordinates,
      animationSpeed: _speed(context),
      shapes: shapes,
      effects: _effects(context),
      squareTints: squareTints,
      pieceRotations: pieceRotations,
      onEvent: onEvent,
    )..semanticsLabel = semanticsLabel;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTesseraBoard renderObject,
  ) {
    renderObject
      ..animationSpeed = _speed(context)
      ..effects = _effects(context)
      ..orientation = orientation
      ..theme = theme ?? TesseraTheme.tide
      ..devicePixelRatio =
          MediaQuery.maybeDevicePixelRatioOf(context) ??
          View.of(context).devicePixelRatio
      ..onEvent = onEvent
      ..position = _parse(fen)
      ..lastMove = lastMove
      ..checkSquare = checkSquare
      ..borderRadius = borderRadius
      ..coordinates = coordinates
      ..shapes = shapes
      ..squareTints = squareTints
      ..pieceRotations = pieceRotations
      ..semanticsLabel = semanticsLabel;
  }
}

/// A board the user can play on: drag or click to move, right-drag to draw
/// arrows, right-click to ring a square.
///
/// The board knows no chess rules. Pass [dests] (legal destinations per
/// origin square) to restrict moves and show them; without it any piece of
/// [sideToMove] can go anywhere, which suits analysis and editors.
///
/// A pawn that reaches the last rank asks which piece to become (see
/// [autoQueen]).
///
/// The keyboard plays once focus traversal reaches the board (Tab, or the
/// arrow keys where the app moves focus with them): arrow keys move a
/// cursor, Enter or Space acts on its square like a click, Escape puts a
/// selection down, and in the promotion picker Q, N, R, B choose. Neither a
/// click nor the picker ever moves focus, so a mouse user's keys (arrows
/// through the moves, say) keep reaching the app; a board that has keyboard
/// focus keeps it, mouse or not, until focus moves on. Keys held with Shift,
/// Ctrl, Alt or Cmd are always left to the app. See [keyboard].
///
/// With [onPremovesChanged] set, the side not to move may queue moves
/// during the opponent's turn, as many as it likes; see [premoves].
class TesseraPlayableBoard extends StatefulWidget {
  const TesseraPlayableBoard({
    super.key,
    required this.fen,
    required this.onMove,
    this.sideToMove,
    this.dests,
    this.orientation = TesseraSide.white,
    this.lastMove,
    this.checkSquare,
    this.theme,
    this.borderRadius = 0,
    this.coordinates = true,
    this.shapes = const [],
    this.onShapesChanged,
    this.effects = TesseraEffects.full,
    this.onEvent,
    this.autoQueen = false,
    this.keyboard = true,
    this.premoves = const [],
    this.onPremovesChanged,
    this.semanticsLabel,
  });

  final String fen;

  /// Called with each move the user makes. A promotion is reported once the
  /// piece is chosen, with [TesseraMove.promotion] set to its kind.
  final ValueChanged<TesseraMove> onMove;

  /// Promote straight to a queen instead of asking, for fast play.
  final bool autoQueen;

  /// Whether the board can take keyboard focus (Tab) and play from the
  /// keyboard. Turn off when the app has its own keyboard scheme for the
  /// board; the promotion picker then answers only the pointer.
  final bool keyboard;

  /// The queued premoves, oldest first. The board shows the position they
  /// lead to, with each one's squares tinted, so the user can chain moves of
  /// the same piece from where it will be. The app owns the list: it stores
  /// what [onPremovesChanged] reports and passes it back here. When its turn
  /// comes it plays the first premove if its rules allow (else clears the
  /// list) and drops it from the list in the same update that plays it.
  final List<TesseraMove> premoves;

  /// Turns premoves on. During the opponent's turn ([sideToMove] is the
  /// other side) the user's pieces can be picked up, as they stand after
  /// the queued premoves, and dropped on any square their movement pattern
  /// reaches (see [TesseraPremoves]); the board reports the longer queue
  /// here instead of playing anything. A pawn premoved to the last rank
  /// promotes to a queen. Called with an empty list when the user cancels
  /// (a click that picks up nothing, a right-click, Escape), and with the
  /// valid start of the queue when a position change breaks it: a queued
  /// piece was captured, or something else stands where it should start.
  final ValueChanged<List<TesseraMove>>? onPremovesChanged;

  /// See [TesseraBoard.semanticsLabel].
  final String? semanticsLabel;

  /// Only this side's pieces can be picked up. Null allows both.
  final TesseraSide? sideToMove;

  /// Legal destination squares per origin square.
  final Map<int, List<int>>? dests;
  final TesseraSide orientation;
  final TesseraMove? lastMove;
  final int? checkSquare;
  final TesseraTheme? theme;
  final double borderRadius;
  final bool coordinates;

  /// Shapes from the app (engine arrows). Drawn under the user's own.
  final List<TesseraShape> shapes;

  /// Called when the user draws or erases a shape.
  final ValueChanged<List<TesseraShape>>? onShapesChanged;
  final TesseraEffects effects;
  final void Function(Set<TesseraBoardEvent> events)? onEvent;

  @override
  State<TesseraPlayableBoard> createState() => _TesseraPlayableBoardState();
}

class _TesseraPlayableBoardState extends State<TesseraPlayableBoard> {
  final GlobalKey _boardKey = GlobalKey();
  List<TesseraShape> _drawn = const [];
  int? _selected;
  bool _pressedSelected = false;
  int? _press;
  Offset? _pressAt;
  bool _dragging = false;
  int? _arrowFrom;
  int _arrowColor = 0;
  MouseCursor _cursor = MouseCursor.defer;

  /// The one pointer this board follows. A second finger or button is
  /// ignored until it lifts, so it can neither hijack nor end a drag.
  int? _pointer;
  int? _pointerDevice;

  /// A touch on a legal destination of the selected piece. It plays on
  /// release, not on press: the same touch may be the start of a scroll.
  int? _tapTarget;

  // The browser context menu is shared by every board on the page, so its
  // suppression is counted, not owned: moving straight from one board to
  // another keeps it off, and the app's own setting comes back when the
  // pointer leaves the last one.
  static int _menuSuppressors = 0;
  static bool _menuWasEnabled = true;
  bool _suppressingMenu = false;
  bool _restoreAfterRightDrag = false;

  /// The open promotion choice, mirrored in the render object.
  ({int from, int to})? _promo;

  /// The picker cell a pointer pressed; the choice is made on release.
  int? _promoPress;

  /// The picker cell last under the mouse. Hover only re-highlights when the
  /// mouse reaches a new cell, so it cannot overwrite a keyboard choice.
  int? _mouseCell;

  final FocusNode _focus = FocusNode(debugLabel: 'TesseraPlayableBoard');

  /// The keyboard cursor's square, and whether it shows (only once the
  /// keyboard is in use, never for a pointer).
  int? _keySquare;
  bool _keyVisible = false;

  RenderTesseraBoard? get _board =>
      _boardKey.currentContext?.findRenderObject() as RenderTesseraBoard?;

  // Parsed once per FEN: every key press and pointer event reads it.
  String? _parsedFen;
  TesseraPosition _parsed = TesseraPosition.empty;

  TesseraPosition get _position {
    final fen = widget.fen;
    if (!identical(fen, _parsedFen)) {
      _parsedFen = fen;
      _parsed = TesseraPosition.tryParse(fen) ?? TesseraPosition.empty;
    }
    return _parsed;
  }

  // The position the queued premoves lead to: what the board shows, and
  // where premoved pieces are picked up from.
  TesseraPosition? _virtualFrom;
  List<TesseraMove>? _virtualFor;
  TesseraPosition _virtualCache = TesseraPosition.empty;

  TesseraPosition get _virtual {
    final base = _position;
    final chain = widget.premoves;
    if (chain.isEmpty) return base;
    if (!identical(base, _virtualFrom) || !identical(chain, _virtualFor)) {
      _virtualFrom = base;
      _virtualFor = chain;
      _virtualCache = TesseraPremoves.after(base, chain);
    }
    return _virtualCache;
  }

  @override
  void initState() {
    super.initState();
    _KeyboardUse.ensureListening();
  }

  @override
  void didUpdateWidget(TesseraPlayableBoard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Apps rebuild `dests` on every rebuild (a live board rebuilds each clock
    // tick), so a new map alone is no reason to drop a selection. Each piece
    // the user holds or has selected is checked instead: it stays while it is
    // still on its square and still allowed to move.
    if (oldWidget.fen == widget.fen &&
        oldWidget.sideToMove == widget.sideToMove &&
        identical(oldWidget.dests, widget.dests)) {
      return;
    }
    _checkPremoves();
    final before = TesseraPosition.tryParse(oldWidget.fen);
    bool stillMovable(int? square) =>
        square != null &&
        before != null &&
        before[square] == _position[square] &&
        _canPick(square);

    // An open promotion choice outlives a rebuild (a clock tick, a fresh
    // dests map) while its pawn still stands there and may still make the
    // move; otherwise the update answered it or made it moot.
    final open = _promo;
    if (open != null &&
        !(stillMovable(open.from) && _isLegal(open.from, open.to))) {
      _cancelPromotion(rebuild: false);
    }

    if (!stillMovable(_selected)) _selected = null;
    if (_press != null && !stillMovable(_press)) {
      if (_dragging) _board?.endDrag();
      _press = null;
      _dragging = false;
      _pressedSelected = false;
      _cursor = MouseCursor.defer;
    }
  }

  /// Reports the valid start of the premove queue when the new position
  /// broke it, after this frame: the app rebuilds in response.
  void _checkPremoves() {
    final chain = widget.premoves;
    if (chain.isEmpty || widget.onPremovesChanged == null) return;
    final valid = TesseraPremoves.validLength(_position, chain);
    if (valid == chain.length) return;
    final keep = List<TesseraMove>.unmodifiable(chain.sublist(0, valid));
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(widget.premoves, chain)) {
        widget.onPremovesChanged?.call(keep);
      }
    });
  }

  @override
  void dispose() {
    _arrowFrom = null;
    _releaseBrowserMenu();
    _focus.dispose();
    super.dispose();
  }

  // Right-drag draws on the board, so on the web the browser's own context
  // menu must not open over it. Only while the pointer is on the board, and
  // never in the middle of a right-drag.
  void _suppressBrowserMenu() {
    _restoreAfterRightDrag = false;
    if (!kIsWeb || _suppressingMenu) return;
    _suppressingMenu = true;
    if (_menuSuppressors++ == 0) {
      _menuWasEnabled = BrowserContextMenu.enabled;
      if (_menuWasEnabled) unawaited(BrowserContextMenu.disableContextMenu());
    }
  }

  void _restoreBrowserMenu() {
    if (!_suppressingMenu) return;
    if (_arrowFrom != null) {
      // The right button is still down: re-enabling now would open the menu
      // on release (Windows browsers fire it on mouseup).
      _restoreAfterRightDrag = true;
      return;
    }
    _releaseBrowserMenu();
  }

  void _releaseBrowserMenu() {
    if (!_suppressingMenu) return;
    _suppressingMenu = false;
    if (--_menuSuppressors == 0 && _menuWasEnabled) {
      unawaited(BrowserContextMenu.enableContextMenu());
    }
  }

  /// After a right-drag that ended off the board: let the browser's
  /// contextmenu event for this release pass first, then give the menu back.
  void _finishRightDrag() {
    if (!_restoreAfterRightDrag) return;
    _restoreAfterRightDrag = false;
    Timer(const Duration(milliseconds: 100), () {
      if (mounted) _releaseBrowserMenu();
    });
  }

  bool _canMove(int square) {
    final code = _position[square];
    if (code == 0) return false;
    final side = widget.sideToMove;
    if (side == null) return true;
    return TesseraPiece.isBlack(code) == (side == TesseraSide.black);
  }

  /// Whether the piece on [square] may be premoved: premoves are on and it
  /// belongs to the side waiting for its turn.
  bool _canPremove(int square) {
    if (widget.onPremovesChanged == null) return false;
    final side = widget.sideToMove;
    final code = _virtual[square];
    if (side == null || code == 0) return false;
    return TesseraPiece.isBlack(code) != (side == TesseraSide.black);
  }

  /// Whether the piece on [square] can be picked up, to move or to premove.
  bool _canPick(int square) => _canMove(square) || _canPremove(square);

  List<int> _destsOf(int? square) {
    if (square == null) return const [];
    if (_canPremove(square)) return TesseraPremoves.dests(_virtual, square);
    return widget.dests?[square] ?? const [];
  }

  bool _isLegal(int from, int to) {
    if (from == to) return false;
    if (_canPremove(from)) {
      return TesseraPremoves.dests(_virtual, from).contains(to);
    }
    final dests = widget.dests;
    if (dests == null) {
      final target = _position[to];
      return target == 0 ||
          TesseraPiece.isBlack(target) != TesseraPiece.isBlack(_position[from]);
    }
    return dests[from]?.contains(to) ?? false;
  }

  /// Plays [from] to [to]: asks for the piece first if a pawn promotes,
  /// and only queues it if the piece is waiting for its turn.
  void _play(int from, int to) {
    final code = _position[from];
    // Only a pawn reaching its own last rank promotes (an editor may drop a
    // white pawn on rank 1; that is not a promotion).
    final promotes =
        TesseraPiece.kindOf(code) == TesseraPiece.pawn &&
        TesseraSquare.rank(to) == (TesseraPiece.isBlack(code) ? 0 : 7);
    if (_canPremove(from)) {
      // Queued, not played: no picker, since the choice would be made before
      // the position it applies to exists.
      final piece = _virtual[from];
      final queued =
          TesseraPiece.kindOf(piece) == TesseraPiece.pawn &&
          TesseraSquare.rank(to) == (TesseraPiece.isBlack(piece) ? 0 : 7);
      setState(() => _selected = null);
      widget.onPremovesChanged!(
        List<TesseraMove>.unmodifiable([
          ...widget.premoves,
          TesseraMove(from, to, promotion: queued ? TesseraPiece.queen : null),
        ]),
      );
      return;
    }
    if (promotes && !widget.autoQueen && _openPromotion(from, to)) {
      return;
    }
    setState(() => _selected = null);
    widget.onMove(
      TesseraMove(from, to, promotion: promotes ? TesseraPiece.queen : null),
    );
  }

  // --------------------------------------------------------- promotion

  bool _openPromotion(int from, int to) {
    final board = _board;
    if (board == null || !board.showPromotion(from, to)) return false;
    setState(() {
      _promo = (from: from, to: to);
      _selected = null;
      _mouseCell = null;
    });
    // Focus stays where it is. Taking it for the picker's keys would have
    // to hand it back later, and that races routes, scopes and windows that
    // move focus in the same frame; a mouse user chooses with the mouse.
    return true;
  }

  void _commitPromotion(int cell) {
    final open = _promo;
    if (open == null) return;
    _promo = null;
    _promoPress = null;
    _mouseCell = null;
    _board?.endPromotion(played: true);
    setState(() {});
    widget.onMove(
      TesseraMove(
        open.from,
        open.to,
        promotion: TesseraPiece.promotions[cell.clamp(0, 3)],
      ),
    );
  }

  void _cancelPromotion({bool rebuild = true}) {
    if (_promo == null) return;
    _promo = null;
    _promoPress = null;
    _mouseCell = null;
    _board?.endPromotion();
    if (rebuild) setState(() {});
  }

  // --------------------------------------------------------- keyboard

  void _onFocusChange(bool focused) {
    setState(() {
      // The cursor shows when focus arrives while the keyboard is in use
      // (Tab, or the window returning to someone typing), never when it
      // follows a click or comes back after the mouse was used last.
      _keyVisible = focused && _KeyboardUse.active;
      if (_keyVisible) _keySquare ??= _initialKeySquare();
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!mounted || !widget.keyboard || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent && event.synthesized) {
      return KeyEventResult.ignored;
    }
    final keys = HardwareKeyboard.instance;
    // Modified keys belong to the app (its search shortcut among them).
    if (keys.isMetaPressed ||
        keys.isControlPressed ||
        keys.isAltPressed ||
        keys.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final open = _promo;
    if (open != null) {
      // The picker is modal: navigation keys do nothing rather than leave it.
      final board = _board;
      final hover = board?.promotionHover;
      if (key == LogicalKeyboardKey.escape) {
        _cancelPromotion();
      } else if (key == LogicalKeyboardKey.arrowDown ||
          key == LogicalKeyboardKey.arrowUp) {
        // Down the screen is further from the edge when the strip hangs from
        // the top; flip when it rises from the bottom.
        final hangs = board != null && board.squareOrigin(open.to).dy < 1;
        final down = key == LogicalKeyboardKey.arrowDown;
        final delta = (down == hangs) ? 1 : -1;
        board?.promotionHover = ((hover ?? (delta > 0 ? -1 : 4)) + delta).clamp(
          0,
          3,
        );
      } else if (key == LogicalKeyboardKey.enter ||
          key == LogicalKeyboardKey.numpadEnter ||
          key == LogicalKeyboardKey.space) {
        _commitPromotion(hover ?? 0);
      } else if (key == LogicalKeyboardKey.keyQ) {
        _commitPromotion(0);
      } else if (key == LogicalKeyboardKey.keyN) {
        _commitPromotion(1);
      } else if (key == LogicalKeyboardKey.keyR) {
        _commitPromotion(2);
      } else if (key == LogicalKeyboardKey.keyB) {
        _commitPromotion(3);
      } else if (key != LogicalKeyboardKey.arrowLeft &&
          key != LogicalKeyboardKey.arrowRight &&
          key != LogicalKeyboardKey.home &&
          key != LogicalKeyboardKey.end &&
          key != LogicalKeyboardKey.pageUp &&
          key != LogicalKeyboardKey.pageDown) {
        return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    }

    // While a pointer is pressing, dragging or drawing, it owns the board.
    if (_press != null || _tapTarget != null || _arrowFrom != null) {
      return KeyEventResult.ignored;
    }
    final white = widget.orientation == TesseraSide.white;
    final (int, int)? step = switch (key) {
      LogicalKeyboardKey.arrowRight => white ? (1, 0) : (-1, 0),
      LogicalKeyboardKey.arrowLeft => white ? (-1, 0) : (1, 0),
      LogicalKeyboardKey.arrowUp => white ? (0, 1) : (0, -1),
      LogicalKeyboardKey.arrowDown => white ? (0, -1) : (0, 1),
      _ => null,
    };
    if (step != null) {
      final from = _keySquare ?? _initialKeySquare();
      // The first press only reveals the cursor where it is.
      final next =
          !_keyVisible
              ? from
              : TesseraSquare.at(
                (TesseraSquare.file(from) + step.$1).clamp(0, 7),
                (TesseraSquare.rank(from) + step.$2).clamp(0, 7),
              );
      setState(() {
        _keySquare = next;
        _keyVisible = true;
      });
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      final square = _keySquare ?? _initialKeySquare();
      final shown = _keyVisible;
      setState(() {
        _keySquare = square;
        _keyVisible = true;
      });
      // A hidden cursor is shown first, never acted on unseen.
      if (shown) _activate(square);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _selected != null) {
      setState(() => _selected = null);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape &&
        widget.premoves.isNotEmpty &&
        widget.onPremovesChanged != null) {
      _cancelPremove();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Where the cursor starts: the selected piece, else the last move's
  /// square, else the king's pawn of the side to move.
  int _initialKeySquare() =>
      _selected ??
      widget.lastMove?.to ??
      (widget.sideToMove == TesseraSide.black
          ? TesseraSquare.at(4, 6)
          : TesseraSquare.at(4, 1));

  /// Cancels every queued premove.
  void _cancelPremove() {
    if (widget.premoves.isNotEmpty) widget.onPremovesChanged?.call(const []);
  }

  /// A keyboard Enter on [square]: exactly what a click there does.
  void _activate(int square) {
    if (_drawn.isNotEmpty) {
      _drawn = const [];
      widget.onShapesChanged?.call(_drawn);
    }
    final selected = _selected;
    if (selected != null && selected != square && _isLegal(selected, square)) {
      _play(selected, square);
      return;
    }
    if (_canPick(square)) {
      setState(() => _selected = selected == square ? null : square);
    } else {
      setState(() => _selected = null);
      _cancelPremove();
    }
  }

  int _modifierColor() {
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed) return 1;
    if (keys.isAltPressed) return 2;
    if (keys.isControlPressed || keys.isMetaPressed) return 3;
    return 0;
  }

  void _onDown(PointerDownEvent e) {
    // A press from the device that holds the stale pointer means its up
    // event was lost (released outside the window): start over.
    if (_pointer != null && e.device != _pointerDevice) return;
    final board = _board;
    if (_pointer != null) {
      _pointer = null;
      if (_dragging) board?.endDrag();
      board?.previewShape = null;
      _dragging = false;
      _press = null;
      _arrowFrom = null;
      _tapTarget = null;
      _promoPress = null;
    }
    if (board == null) return;
    // A pointer hides the keyboard cursor and forgets its square: when the
    // keyboard comes back it starts from the selection, not a stale spot.
    if (_keyVisible || _keySquare != null) {
      setState(() {
        _keyVisible = false;
        _keySquare = null;
      });
    }

    if (_promo != null) {
      final cell = board.promotionCellAt(e.localPosition);
      if (cell != null && e.buttons & kPrimaryButton != 0) {
        // Chosen on release, so a finger can slide to the piece it wants.
        _pointer = e.pointer;
        _pointerDevice = e.device;
        _promoPress = cell;
        board.promotionHover = cell;
      } else {
        // Any other press answers "never mind": the pawn goes home.
        _cancelPromotion();
      }
      return;
    }
    final square = board.squareAt(e.localPosition);
    if (square == null) return;

    if (e.kind == PointerDeviceKind.mouse &&
        e.buttons & kSecondaryMouseButton != 0) {
      // A right-click cancels a premove, as on lichess, and still draws.
      _cancelPremove();
      _pointer = e.pointer;
      _pointerDevice = e.device;
      _arrowFrom = square;
      _arrowColor = _modifierColor();
      board.previewShape = TesseraRing(square, color: _arrowColor);
      return;
    }
    if (e.buttons & kPrimaryButton == 0) return;

    if (_drawn.isNotEmpty) {
      _drawn = const [];
      widget.onShapesChanged?.call(_drawn);
    }
    final selected = _selected;
    if (selected != null && selected != square && _isLegal(selected, square)) {
      if (e.kind == PointerDeviceKind.mouse) {
        _play(selected, square);
      } else {
        // A finger landing here may be starting a scroll: decide on release.
        _pointer = e.pointer;
        _pointerDevice = e.device;
        _tapTarget = square;
        _pressAt = e.localPosition;
      }
      return;
    }
    if (_canPick(square)) {
      _pointer = e.pointer;
      _pointerDevice = e.device;
      _pressedSelected = selected == square;
      _press = square;
      _pressAt = e.localPosition;
      _dragging = false;
      setState(() => _selected = square);
    } else {
      setState(() => _selected = null);
      _cancelPremove();
    }
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    final board = _board;
    if (board == null) return;
    if (_promoPress != null) {
      final cell = board.promotionCellAt(e.localPosition);
      if (cell != null) {
        _promoPress = cell;
        board.promotionHover = cell;
      }
      return;
    }
    final from = _arrowFrom;
    if (from != null) {
      final square = board.squareAt(e.localPosition);
      // Off the board there is nothing to point at: show nothing, and a
      // release there draws nothing.
      board.previewShape =
          square == null
              ? null
              : square == from
              ? TesseraRing(from, color: _arrowColor)
              : TesseraArrow(from, square, color: _arrowColor);
      return;
    }
    // Mouse drags start at 3 px; a finger needs the platform's touch slop or
    // every slightly wobbly tap becomes a drag.
    final slop = e.kind == PointerDeviceKind.mouse ? 3.0 : kTouchSlop;
    if (_tapTarget != null) {
      if ((e.localPosition - _pressAt!).distance > slop) _tapTarget = null;
      return;
    }
    final press = _press;
    if (press == null) return;
    if (!_dragging && (e.localPosition - _pressAt!).distance > slop) {
      _dragging = true;
      board.beginDrag(press, e.localPosition);
      setState(() => _cursor = SystemMouseCursors.grabbing);
    } else if (_dragging) {
      board.updateDrag(e.localPosition);
    }
  }

  void _onUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    final board = _board;
    if (board == null) return;
    if (_promoPress != null) {
      final cell = board.promotionCellAt(e.localPosition);
      _promoPress = null;
      // Released off the strip: the picker stays open to choose again.
      if (cell != null) _commitPromotion(cell);
      return;
    }
    final from = _arrowFrom;
    if (from != null) {
      _arrowFrom = null;
      final shape = board.previewShape;
      board.previewShape = null;
      final onBoard = board.squareAt(e.localPosition) != null;
      if (shape != null && onBoard) _toggleShape(shape);
      _finishRightDrag();
      return;
    }
    final tap = _tapTarget;
    if (tap != null) {
      _tapTarget = null;
      final selected = _selected;
      if (selected != null && _isLegal(selected, tap)) {
        _play(selected, tap);
      }
      return;
    }
    final press = _press;
    _press = null;
    if (press == null) return;
    if (_dragging) {
      _dragging = false;
      _cursor = MouseCursor.defer;
      final target = board.squareAt(e.localPosition);
      if (target != null && _isLegal(press, target)) {
        // A premove is only queued: its piece goes home and waits there.
        if (_canPremove(press)) {
          board.endDrag();
        } else {
          board.endDrag(to: target);
        }
        _play(press, target);
      } else {
        board.endDrag();
        setState(() => _selected = target == press ? press : null);
      }
    } else if (_pressedSelected) {
      // Clicking the selected piece again puts it down.
      setState(() => _selected = null);
    }
  }

  void _onCancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    if (_dragging) _board?.endDrag();
    _board?.previewShape = null;
    _arrowFrom = null;
    _tapTarget = null;
    _promoPress = null;
    _finishRightDrag();
    _press = null;
    _dragging = false;
    if (_cursor != MouseCursor.defer) {
      setState(() => _cursor = MouseCursor.defer);
    }
  }

  /// Whether a touch at [local] belongs to the board: it picks up a piece, or
  /// a promotion choice is open (which owns every press on the board). Then
  /// the board wins the gesture arena and a scrolling ancestor stays still.
  bool _claims(Offset local) {
    if (_promo != null) return true;
    final square = _board?.squareAt(local);
    return square != null && _canPick(square);
  }

  void _onHover(PointerHoverEvent e) {
    final board = _board;
    MouseCursor cursor;
    if (_promo != null) {
      final cell = board?.promotionCellAt(e.localPosition);
      // Only a move onto a new cell re-highlights, and leaving the strip
      // clears nothing, so the mouse cannot undo a choice made with keys.
      if (cell != _mouseCell) {
        _mouseCell = cell;
        if (cell != null) board?.promotionHover = cell;
      }
      cursor = cell != null ? SystemMouseCursors.click : MouseCursor.defer;
    } else {
      final square = board?.squareAt(e.localPosition);
      cursor =
          square != null && _canPick(square)
              ? SystemMouseCursors.grab
              : MouseCursor.defer;
    }
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  void _toggleShape(TesseraShape shape) {
    final next = [..._drawn];
    final existing = next.indexWhere((s) => _sameTarget(s, shape));
    if (existing >= 0) {
      final same = next[existing] == shape;
      next.removeAt(existing);
      if (!same) next.add(shape); // redraw in a new color replaces
    } else {
      next.add(shape);
    }
    setState(() => _drawn = next);
    widget.onShapesChanged?.call(next);
  }

  static bool _sameTarget(TesseraShape a, TesseraShape b) => switch ((a, b)) {
    (TesseraArrow x, TesseraArrow y) => x.from == y.from && x.to == y.to,
    (TesseraRing x, TesseraRing y) => x.square == y.square,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      canRequestFocus: widget.keyboard,
      skipTraversal: !widget.keyboard,
      // The board's own semantics node reports focus (see _PlayableBoard).
      includeSemantics: false,
      onKeyEvent: _onKey,
      onFocusChange: _onFocusChange,
      child: TapRegion(
        // A press anywhere off the board answers an open promotion choice
        // with "never mind". Inert unless an app ancestor provides a
        // TapRegionSurface (WidgetsApp does).
        onTapOutside: (_) => _cancelPromotion(),
        child: MouseRegion(
          cursor: _cursor,
          onHover: _onHover,
          onEnter: (_) => _suppressBrowserMenu(),
          onExit: (_) {
            _mouseCell = null;
            _restoreBrowserMenu();
          },
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              _PieceClaimRecognizer:
                  GestureRecognizerFactoryWithHandlers<_PieceClaimRecognizer>(
                    () => _PieceClaimRecognizer(_claims),
                    (_) {},
                  ),
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _onDown,
              onPointerMove: _onMove,
              onPointerUp: _onUp,
              onPointerCancel: _onCancel,
              child: _PlayableBoard(
                key: _boardKey,
                board: TesseraBoard(
                  fen: widget.premoves.isEmpty ? widget.fen : _virtual.boardFen,
                  orientation: widget.orientation,
                  lastMove: widget.lastMove,
                  checkSquare: widget.checkSquare,
                  theme: widget.theme,
                  borderRadius: widget.borderRadius,
                  coordinates: widget.coordinates,
                  shapes: [...widget.shapes, ..._drawn],
                  effects: widget.effects,
                  onEvent: widget.onEvent,
                  semanticsLabel: widget.semanticsLabel,
                ),
                selected: _selected,
                dests: _destsOf(_selected),
                cursor: _keyVisible ? _keySquare : null,
                premoves: widget.premoves,
                focus:
                    widget.keyboard
                        ? (
                          focused: _focus.hasPrimaryFocus,
                          onFocus: _focus.requestFocus,
                        )
                        : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Joins the gesture arena only for presses the board owns (a piece that
/// may move, or anywhere while a promotion choice is open), and wins it at
/// once, so a ListView or PageView around the board does not scroll while a
/// piece is dragged. Presses elsewhere still scroll.
class _PieceClaimRecognizer extends OneSequenceGestureRecognizer {
  _PieceClaimRecognizer(this.claims);

  final bool Function(Offset local) claims;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      claims(event.localPosition) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'tessera piece claim';
}

/// [TesseraBoard] plus the selection and keyboard cursor only a playable
/// board has.
class _PlayableBoard extends LeafRenderObjectWidget {
  const _PlayableBoard({
    super.key,
    required this.board,
    required this.selected,
    required this.dests,
    required this.cursor,
    required this.premoves,
    required this.focus,
  });

  final TesseraBoard board;
  final int? selected;
  final List<int> dests;
  final int? cursor;
  final List<TesseraMove> premoves;
  final ({bool focused, VoidCallback onFocus})? focus;

  @override
  RenderTesseraBoard createRenderObject(BuildContext context) =>
      board.createRenderObject(context)
        ..selection = (selected, dests)
        ..keyboardCursor = cursor
        ..premoves = premoves
        ..semanticsFocus = focus;

  @override
  void updateRenderObject(
    BuildContext context,
    RenderTesseraBoard renderObject,
  ) {
    board.updateRenderObject(context, renderObject);
    renderObject
      ..selection = (selected, dests)
      ..keyboardCursor = cursor
      ..premoves = premoves
      ..semanticsFocus = focus;
  }
}

/// Whether the keyboard, rather than a pointer, was used last, app-wide.
///
/// Flutter's [FocusManager.highlightMode] cannot tell: a mouse counts as
/// "traditional" input just like keys. The board needs the difference to
/// show its cursor only to someone actually using the keyboard.
abstract final class _KeyboardUse {
  static bool active = false;
  static bool _listening = false;

  static final Set<LogicalKeyboardKey> _modifiers = {
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.fn,
  };

  static void ensureListening() {
    // Key handlers can be cleared from outside (HardwareKeyboard.clearState,
    // run between tests), so the handler is re-added every time; removing a
    // handler that is not there is a no-op.
    HardwareKeyboard.instance
      ..removeHandler(_onKey)
      ..addHandler(_onKey);
    if (_listening) return;
    _listening = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  // A lone modifier is not keyboard use: Cmd on its way to Cmd-Tab, Shift
  // under a mouse click.
  static bool _onKey(KeyEvent event) {
    if (event is KeyDownEvent && !_modifiers.contains(event.logicalKey)) {
      active = true;
    }
    return false;
  }

  static void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) active = false;
  }
}
