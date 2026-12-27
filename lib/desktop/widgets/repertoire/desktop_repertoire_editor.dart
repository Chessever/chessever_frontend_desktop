import 'package:chessground/chessground.dart' show PieceShiftMethod;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/repertoire/phone_repertoire_editor.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/theme/app_theme.dart';

/// A draft board shared by the desktop opening and position dialogs.
/// The parent owns the line, including reseeding it from search or a FEN.
class DesktopRepertoireEditor extends StatefulWidget {
  const DesktopRepertoireEditor({
    super.key,
    required this.line,
    required this.size,
    required this.onChanged,
    this.fixed = false,
  });

  static const controlsHeight = 84.0;
  final PhoneRepertoireLine line;
  final double size;
  final VoidCallback onChanged;
  final bool fixed;

  @override
  State<DesktopRepertoireEditor> createState() =>
      _DesktopRepertoireEditorState();
}

class _DesktopRepertoireEditorState extends State<DesktopRepertoireEditor> {
  final _boardFocus = FocusNode(debugLabel: 'Repertoire board');
  final _notation = ScrollController();
  final _current = GlobalKey();
  PhoneRepertoireLine get _line => widget.line;

  @override
  void initState() {
    super.initState();
    _revealMove();
  }

  @override
  void didUpdateWidget(DesktopRepertoireEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _revealMove();
  }

  void _revealMove() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_notation.hasClients) return;
      final move = _current.currentContext?.findRenderObject();
      if (move != null) {
        _notation.position.ensureVisible(move, alignment: .75);
      } else if (_notation.offset != 0) {
        _notation.jumpTo(0);
      }
    });
  }

  @override
  void dispose() {
    _notation.dispose();
    _boardFocus.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) {
    _boardFocus.requestFocus();
    change();
    widget.onChanged();
  }

  void _jump(int ply) {
    if (ply < 0 || ply > _line.plyCount || ply == _line.currentPly) return;
    _change(() => _line.seek(ply));
  }

  void _flip() {
    _boardFocus.requestFocus();
    setState(
      () =>
          PhoneRepertoireLine.orientation =
              PhoneRepertoireLine.orientation.opposite,
    );
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    final fixed = widget.fixed;
    final ply = line.currentPly;
    final white = line.position.turn == Side.white;
    return SizedBox(
      width: widget.size,
      height: widget.size + DesktopRepertoireEditor.controlsHeight,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, includeRepeats: false):
              _flip,
          if (!fixed) ...{
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                () => _jump(ply - 1),
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                () => _jump(ply + 1),
            const SingleActivator(LogicalKeyboardKey.arrowUp): () => _jump(0),
            const SingleActivator(LogicalKeyboardKey.arrowDown):
                () => _jump(line.plyCount),
          },
        },
        child: Focus(
          focusNode: _boardFocus,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox.square(
                dimension: widget.size,
                child: Listener(
                  onPointerDown: (_) => _boardFocus.requestFocus(),
                  child: RepertoireLineBoard(
                    position: line.position,
                    lastMove: line.lastMove,
                    size: widget.size,
                    fixed: fixed,
                    pieceShiftMethod: PieceShiftMethod.either,
                    onMove: (move) => _change(() => line.play(move)),
                  ),
                ),
              ),
              SizedBox(
                height: 40,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child:
                      line.plyCount == 0
                          ? Text(
                            line.atStart
                                ? 'Starting position'
                                : 'Set-up position',
                            style: RepertoireType.note(context),
                          )
                          : SingleChildScrollView(
                            controller: _notation,
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                for (int i = 1; i <= line.plyCount; i++)
                                  DesktopTappable(
                                    key: i == ply ? _current : null,
                                    borderRadius: BorderRadius.circular(6),
                                    hoverColor: context.chessColors.hover,
                                    onPress: fixed ? null : () => _jump(i),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            i == ply
                                                ? context.chessColors.accent
                                                    .withValues(alpha: .12)
                                                : null,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        line.notation(i),
                                        style: RepertoireType.body(
                                          context,
                                        ).copyWith(
                                          color:
                                              i == ply
                                                  ? context.chessColors.accent
                                                  : i > ply
                                                  ? context
                                                      .chessColors
                                                      .secondary
                                                  : context
                                                      .chessColors
                                                      .foreground,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                ),
              ),
              Divider(height: 1, color: context.chessColors.divider),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.position.isGameOver
                            ? 'Game over'
                            : white
                            ? 'White to move'
                            : 'Black to move',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: RepertoireType.meta(context),
                      ),
                    ),
                    if (!fixed) ...[
                      DesktopDialogIconButton(
                        tooltip: 'Undo move',
                        icon: Icons.undo_rounded,
                        onPress: line.canUndo ? () => _jump(ply - 1) : null,
                      ),
                      DesktopDialogIconButton(
                        tooltip: 'Redo move',
                        icon: Icons.redo_rounded,
                        onPress: line.canRedo ? () => _jump(ply + 1) : null,
                      ),
                      DesktopDialogIconButton(
                        tooltip: 'Reset board',
                        icon: Icons.restart_alt_rounded,
                        onPress:
                            line.canReset ? () => _change(line.reset) : null,
                      ),
                    ],
                    DesktopDialogIconButton(
                      tooltip: 'Flip board',
                      icon: Icons.swap_vert_rounded,
                      onPress: _flip,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
