import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/board_customization_utils.dart';

/// After 1.e4 e5 2.Nf3 Nc6 3.Bb5: a real position, with every piece type on
/// the board and a last move to highlight.
const String kSettingsPreviewFen =
    'r1bqkbnr/pppp1ppp/2n5/1B2p3/4P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3';

/// The board's look, chosen on a real board: the preview on the left, every
/// board theme and every piece set on the right. Hovering or focusing a choice
/// shows it on the preview without saving; a click or Enter saves it.
class SettingsBoardLook extends StatefulWidget {
  const SettingsBoardLook({
    super.key,
    required this.themeIndex,
    required this.pieceIndex,
    required this.onTheme,
    required this.onPieces,
    this.showArrow = true,
  });

  final int themeIndex;
  final int pieceIndex;
  final ValueChanged<int> onTheme;
  final ValueChanged<int> onPieces;

  /// Draws one engine-style arrow, so the board arrows setting shows too.
  final bool showArrow;

  @override
  State<SettingsBoardLook> createState() => _SettingsBoardLookState();
}

class _SettingsBoardLookState extends State<SettingsBoardLook> {
  int? _hoverTheme;
  int? _hoverPieces;

  @override
  Widget build(BuildContext context) {
    final theme = _hoverTheme ?? widget.themeIndex;
    final pieces = _hoverPieces ?? widget.pieceIndex;
    final previewing = _hoverTheme != null || _hoverPieces != null;
    final themeName = getBoardThemeByIndex(theme).name;
    final pieceName = getPieceSetByIndex(pieces).label;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked = constraints.maxWidth < 600;
        final boardSize =
            stacked
                ? constraints.maxWidth.clamp(160.0, 300.0).toDouble()
                : 264.0;
        final preview = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SettingsPreviewBoard(
              size: boardSize,
              themeIndex: theme,
              pieceIndex: pieces,
              showArrow: widget.showArrow,
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: boardSize,
              child: Text(
                previewing
                    ? 'Previewing $themeName · $pieceName'
                    : '$themeName · $pieceName',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color:
                      previewing
                          ? context.chessColors.foreground
                          : context.chessColors.hint,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        );
        final themes = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _PickerCaption('Board theme'),
            _ChoiceGrid(
              keyPrefix: 'settings-theme',
              count: kBoardThemes.length,
              itemSize: stacked ? 40 : 38,
              selected: widget.themeIndex,
              label: (i) => kBoardThemes[i].name,
              onHover: (i) => setState(() => _hoverTheme = i),
              onSelect: widget.onTheme,
              builder: (i) => _ThemeSwatch(index: i),
            ),
          ],
        );
        final pieceSets = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _PickerCaption('Piece set'),
            _ChoiceGrid(
              keyPrefix: 'settings-pieces',
              count: kPieceSets.length,
              itemSize: stacked ? 40 : 38,
              selected: widget.pieceIndex,
              label: (i) => kPieceSets[i].label,
              onHover: (i) => setState(() => _hoverPieces = i),
              onSelect: widget.onPieces,
              builder:
                  (i) => _PieceTile(
                    pieceSet: kPieceSets[i],
                    square: getBoardThemeByIndex(theme).colorScheme.lightSquare,
                  ),
            ),
          ],
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: preview),
              const SizedBox(height: 20),
              themes,
              const SizedBox(height: 20),
              pieceSets,
            ],
          );
        }
        // Board and themes side by side, then the piece sets across the
        // whole block, so no column runs on below the board.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                preview,
                const SizedBox(width: 28),
                Expanded(child: themes),
              ],
            ),
            const SizedBox(height: 22),
            pieceSets,
          ],
        );
      },
    );
  }
}

/// A real, non-interactive board in the chosen theme and piece set.
class SettingsPreviewBoard extends StatelessWidget {
  const SettingsPreviewBoard({
    super.key,
    required this.size,
    required this.themeIndex,
    required this.pieceIndex,
    this.showArrow = true,
  });

  final double size;
  final int themeIndex;
  final int pieceIndex;
  final bool showArrow;

  @override
  Widget build(BuildContext context) {
    final settings = StaticChessboardSettings(
      colorScheme: getColorSchemeByIndex(themeIndex),
      pieceAssets: getPieceSetByIndex(pieceIndex).assets,
      animationDuration: Duration.zero,
      borderRadius: BorderRadius.circular(6),
    );
    return Semantics(
      image: true,
      label:
          'Board preview: ${getBoardThemeByIndex(themeIndex).name} board, '
          '${getPieceSetByIndex(pieceIndex).label} pieces',
      child: ExcludeSemantics(
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: context.chessColors.foreground.withValues(alpha: 0.08),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: StaticChessboard(
              size: size,
              orientation: Side.white,
              fen: kSettingsPreviewFen,
              lastMove: const NormalMove(from: Square.f1, to: Square.b5),
              settings: settings,
              shapes:
                  showArrow
                      ? {
                        Arrow(
                          color: context.chessColors.accent.withValues(
                            alpha: 0.85,
                          ),
                          orig: Square.g8,
                          dest: Square.f6,
                        ),
                      }
                      : const {},
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerCaption extends StatelessWidget {
  const _PickerCaption(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          color: context.chessColors.hint,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// A wrap of square choices with one focus stop per item, arrow-key travel
/// and a selection ring.
class _ChoiceGrid extends StatelessWidget {
  const _ChoiceGrid({
    required this.keyPrefix,
    required this.count,
    required this.itemSize,
    required this.selected,
    required this.label,
    required this.onHover,
    required this.onSelect,
    required this.builder,
  });

  final String keyPrefix;
  final int count;
  final double itemSize;
  final int selected;
  final String Function(int) label;
  final ValueChanged<int?> onHover;
  final ValueChanged<int> onSelect;
  final Widget Function(int) builder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final outer = itemSize + 6;
        final fit = ((constraints.maxWidth + 8) / (outer + 8)).floor().clamp(
          1,
          count,
        );
        // Prefer a row length that divides the count, so the last row is
        // full; the gaps then widen a little to use the width.
        var perRow = fit;
        for (var d = fit; d >= (fit * 0.6).ceil(); d--) {
          if (count % d == 0) {
            perRow = d;
            break;
          }
        }
        final spacing =
            perRow <= 1
                ? 8.0
                : ((constraints.maxWidth - perRow * outer) / (perRow - 1))
                    .clamp(8.0, 18.0)
                    .toDouble();
        return SizedBox(
          width: perRow * outer + (perRow - 1) * spacing,
          child: _wrap(spacing),
        );
      },
    );
  }

  Widget _wrap(double spacing) {
    return FocusTraversalGroup(
      policy: ReadingOrderTraversalPolicy(),
      child: Wrap(
        spacing: spacing,
        runSpacing: 8,
        children: [
          for (var i = 0; i < count; i++)
            _ChoiceTile(
              key: ValueKey('$keyPrefix-$i'),
              size: itemSize,
              selected: i == selected,
              label: label(i),
              onHover: (hovering) => onHover(hovering ? i : null),
              onSelect: () => onSelect(i),
              child: builder(i),
            ),
        ],
      ),
    );
  }
}

class _ChoiceTile extends StatefulWidget {
  const _ChoiceTile({
    super.key,
    required this.size,
    required this.selected,
    required this.label,
    required this.onHover,
    required this.onSelect,
    required this.child,
  });

  final double size;
  final bool selected;
  final String label;
  final ValueChanged<bool> onHover;
  final VoidCallback onSelect;
  final Widget child;

  @override
  State<_ChoiceTile> createState() => _ChoiceTileState();
}

class _ChoiceTileState extends State<_ChoiceTile> {
  bool _hovered = false;
  bool _focused = false;

  void _setHover(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
    widget.onHover(value || _focused);
  }

  void _setFocus(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
    widget.onHover(value || _hovered);
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final ring =
        selected
            ? context.chessColors.accent
            : (_focused
                ? context.chessColors.accent.withValues(alpha: 0.6)
                : (_hovered
                    ? context.chessColors.foreground.withValues(alpha: 0.35)
                    : Colors.transparent));
    return DesktopTooltip(
      message: widget.label,
      child: Semantics(
        button: true,
        selected: selected,
        label: widget.label,
        onTap: widget.onSelect,
        child: FocusableActionDetector(
          onShowFocusHighlight: _setFocus,
          onShowHoverHighlight: _setHover,
          mouseCursor: SystemMouseCursors.click,
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onSelect();
                return null;
              },
            ),
          },
          child: ClickCursor(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: widget.onSelect,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                width: widget.size + 6,
                height: widget.size + 6,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(9),
                  border: Border.all(color: ring, width: selected ? 2 : 1.5),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: ExcludeSemantics(child: widget.child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The corner of a board in a theme: its real squares (and texture, for
/// image themes), three squares across.
class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({required this.index});
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = kBoardThemes[index].colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final full = constraints.maxWidth * 8 / 3;
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: full,
            maxWidth: full,
            minHeight: full,
            maxHeight: full,
            child: SizedBox(
              width: full,
              height: full,
              child: scheme.background,
            ),
          ),
        );
      },
    );
  }
}

/// A piece set's white knight on the current theme's light square.
class _PieceTile extends StatelessWidget {
  const _PieceTile({required this.pieceSet, required this.square});
  final PieceSet pieceSet;
  final Color square;

  @override
  Widget build(BuildContext context) {
    final px = (44 * MediaQuery.devicePixelRatioOf(context)).round();
    return ColoredBox(
      color: square,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Image(
          image: ResizeImage.resizeIfNeeded(
            px,
            px,
            pieceSet.assets[PieceKind.whiteKnight]!,
          ),
          fit: BoxFit.contain,
          gaplessPlayback: true,
        ),
      ),
    );
  }
}
