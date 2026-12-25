import 'dart:math' as math;

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/widgets/desktop_chess_board.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/search/opening_search_suggestion.dart';

/// A draft only. The existing Repertoire actions handle access, saving and
/// sync after the dialog returns. Cache each ply's matches for jumping back.
class PhoneRepertoireLine {
  final _plies = <_Ply>[_Ply(Chess.initial)];
  int _index = 0;

  /// The side the reader last turned to the bottom, kept for the next line
  /// they add: a repertoire is built from one side of the board.
  static Side orientation = Side.white;
  Position get position => _plies[_index].position;
  Move? get lastMove => _plies[_index].move;
  int get currentPly => _index;
  int get plyCount => _plies.length - 1;
  bool get canUndo => _index > 0;
  bool get canRedo => _index < plyCount;
  void seek(int ply) => _index = ply.clamp(0, plyCount);

  bool get canReset => _plies.length > 1 || !atStart;
  bool get atStart =>
      repertoirePositionKey(position.fen) ==
      repertoirePositionKey(Chess.initial.fen);

  // A line from an arbitrary pasted FEN cannot replay from the initial board.
  List<String> get moves =>
      _plies.first.position == Chess.initial
          ? [for (var i = 1; i <= _index; i++) _plies[i].san]
          : const [];

  OpeningLineMatches? get matches {
    for (var i = _index; i > 0; i--) {
      final result = _plies[i].matches;
      if (result.length > 0) return result;
    }
    return null;
  }

  bool get retained => canUndo && _plies[_index].matches.length == 0;

  String notation(int index) {
    final before = _plies[index - 1].position;
    final san = _plies[index].san;
    if (before.turn == Side.white) return '${before.fullmoves}.$san';
    return index == 1 ? '${before.fullmoves}...$san' : san;
  }

  /// The last actual opening reached, never a possible continuation.
  OpeningSearchSuggestion? get label {
    for (var i = _index; i >= 0; i--) {
      if (i == 0 && _plies[i].position == Chess.initial) break;
      final result = _plies[i].matches;
      if (result.endingCount > 0) return result[0];
    }
    return null;
  }

  void play(Move move) {
    if (!position.isLegal(move)) return;
    final (next, san) = position.makeSan(move);
    _plies.removeRange(_index + 1, _plies.length);
    _plies.add(_Ply(next, move: move, san: san));
    _index++;
  }

  void reset() {
    _plies
      ..clear()
      ..add(_Ply(Chess.initial));
    _index = 0;
  }

  void load(List<String> moves, {String? fen}) {
    reset();
    for (final token in moves) {
      final move = position.parseSan(token.replaceAll(RegExp(r'[+#!?]'), ''));
      if (move == null) break;
      play(move);
    }
    if (fen != null &&
        repertoirePositionKey(position.fen) != repertoirePositionKey(fen)) {
      reset();
      _plies[0] = _Ply(Chess.fromSetup(Setup.parseFen(fen)));
    }
  }
}

class _Ply {
  _Ply(this.position, {this.move, this.san = ''});

  final Position position;
  final Move? move;
  final String san;
  late final matches = OpeningLineMatches.atPosition(position);
  late final validMoves = makeLegalMoves(position);
}

/// Both Add dialogs use the same legal move map and chessground position.
class RepertoireLineBoard extends StatelessWidget {
  const RepertoireLineBoard({
    super.key,
    required this.line,
    required this.size,
    required this.onMove,
    required this.fixed,
    required this.pieceShiftMethod,
  });
  final PhoneRepertoireLine line;
  final double size;
  final ValueChanged<Move> onMove;
  final bool fixed;
  final PieceShiftMethod pieceShiftMethod;

  @override
  Widget build(BuildContext context) {
    final position = line.position;
    if (fixed) {
      return RepertoireBoard(
        size: size,
        orientation: PhoneRepertoireLine.orientation,
        fen: position.fen,
        lastMove: line.lastMove,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: DesktopChessBoard(
        size: size,
        fen: position.fen,
        orientation: PhoneRepertoireLine.orientation,
        lastMove: line.lastMove,
        pieceShiftMethod: pieceShiftMethod,
        showInlineViewSelector: false,
        playerSide:
            position.isGameOver
                ? PlayerSide.none
                : position.turn == Side.white
                ? PlayerSide.white
                : PlayerSide.black,
        sideToMove: position.turn,
        isCheck: position.isCheck,
        validMoves: line._plies[line._index].validMoves,
        onMove: (move, {bool? viaDragAndDrop}) => onMove(move),
      ),
    );
  }
}

/// The board, move strip and pinned controls are shared by the two Add flows.
/// Scroll only the content between the header and save button, as on phone.
class PhoneRepertoireEditor extends StatefulWidget {
  const PhoneRepertoireEditor({
    super.key,
    required this.line,
    required this.title,
    required this.saveLabel,
    required this.saveKey,
    required this.onSave,
    required this.onChanged,
    required this.children,
    this.controller,
    this.fixed = false,
    this.position = false,
    this.note,
  });

  final PhoneRepertoireLine line;
  final String title;
  final String saveLabel;
  final String saveKey;
  final VoidCallback? onSave;
  final VoidCallback onChanged;
  final List<Widget> children;
  final ScrollController? controller;
  final bool fixed;
  final bool position;
  final Widget? note;

  @override
  State<PhoneRepertoireEditor> createState() => _PhoneRepertoireEditorState();
}

class _PhoneRepertoireEditorState extends State<PhoneRepertoireEditor> {
  final _notation = ScrollController();
  final _current = GlobalKey();

  @override
  void dispose() {
    _notation.dispose();
    super.dispose();
  }

  void _change(void Function(PhoneRepertoireLine line) update) {
    FocusScope.of(context).unfocus();
    update(widget.line);
    widget.onChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_notation.hasClients) return;
      final current = _current.currentContext?.findRenderObject();
      if (current != null) {
        _notation.position.ensureVisible(current, alignment: .75);
      }
    });
  }

  Widget _lineRow() {
    final line = widget.line;
    Widget action(
      String label,
      IconData icon,
      void Function(PhoneRepertoireLine)? change,
    ) =>
        change == null
            ? SizedBox.square(
              dimension: 44,
              child: Icon(
                icon,
                size: 22,
                color: context.chessColors.foreground.withValues(alpha: .28),
              ),
            )
            : PhoneEventButton(
              label: label,
              icon: Icon(icon),
              onPress: () => _change(change),
            );

    return SizedBox(
      height: 48,
      child: Row(
        children: [
          Expanded(
            child:
                line._plies.length == 1
                    ? Text(
                      widget.fixed || !line.atStart
                          ? 'Set-up position'
                          : 'Play moves',
                      style: RepertoireType.note(context),
                    )
                    : SingleChildScrollView(
                      controller: _notation,
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 1; i < line._plies.length; i++)
                            DesktopTappable(
                              key: i == line._index ? _current : null,
                              onPress:
                                  widget.fixed
                                      ? null
                                      : () =>
                                          _change((line) => line._index = i),
                              child: Container(
                                margin: const EdgeInsets.only(right: 2),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      i == line._index
                                          ? context.chessColors.hover
                                          : null,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  line.notation(i),
                                  style: RepertoireType.body(
                                    context,
                                  ).copyWith(fontSize: 15),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
          ),
          if (!widget.fixed) ...[
            action(
              'Undo move',
              Icons.undo_rounded,
              line.canUndo ? (line) => line._index-- : null,
            ),
            action(
              'Reset board',
              Icons.restart_alt_rounded,
              line.canReset ? (line) => line.reset() : null,
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onSave != null;
    return Scaffold(
      backgroundColor: context.chessColors.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: LayoutBuilder(
              builder: (context, bounds) {
                final short = bounds.maxHeight < 280;
                final header = SizedBox(
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        PhoneEventButton(
                          label: 'Back',
                          icon: const Icon(FIcons.chevronLeft),
                          onPress: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Text(
                            widget.title,
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: RepertoireType.heading(
                              context,
                            ).copyWith(fontSize: 18),
                          ),
                        ),
                        PhoneEventButton(
                          label: 'Flip board',
                          icon: const Icon(Icons.swap_vert_rounded),
                          onPress:
                              () => setState(() {
                                PhoneRepertoireLine.orientation =
                                    PhoneRepertoireLine.orientation.opposite;
                              }),
                        ),
                      ],
                    ),
                  ),
                );
                final footer = Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.note != null) ...[
                        widget.note!,
                        const SizedBox(height: 10),
                      ],
                      DesktopTappable(
                        key: ValueKey(widget.saveKey),
                        onPress: widget.onSave,
                        child: Container(
                          height: 48,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color:
                                enabled
                                    ? context.chessColors.foreground
                                    : context.chessColors.panel,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            widget.saveLabel,
                            style: RepertoireType.heading(context).copyWith(
                              color:
                                  enabled
                                      ? context.chessColors.background
                                      : context.chessColors.secondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
                return Column(
                  children: [
                    if (!short) header,
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, content) {
                          final size = math.min(
                            math.min(440.0, content.maxWidth - 32),
                            math.max(
                              128.0,
                              content.maxHeight - (widget.position ? 112 : 200),
                            ),
                          );
                          return CustomScrollView(
                            controller: widget.controller,
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.onDrag,
                            slivers: [
                              if (short) SliverToBoxAdapter(child: header),
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  4,
                                  16,
                                  0,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: Column(
                                    children: [
                                      RepertoireLineBoard(
                                        line: widget.line,
                                        size: size,
                                        fixed: widget.fixed,
                                        pieceShiftMethod:
                                            PieceShiftMethod.tapTwoSquares,
                                        onMove:
                                            (move) => _change(
                                              (line) => line.play(move),
                                            ),
                                      ),
                                      _lineRow(),
                                    ],
                                  ),
                                ),
                              ),
                              ...widget.children,
                              if (short) SliverToBoxAdapter(child: footer),
                            ],
                          );
                        },
                      ),
                    ),
                    if (!short) footer,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
