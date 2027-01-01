import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:chessever/desktop/head_to_head/versus_models.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

/// Time control and colour stand apart.
const double _kGroupGap = 14;

double _lineHeight(bool touch) => touch ? 40 : 34;

/// One line of [VersusSplit]: the score of one kind of game.
class VersusSplitRow {
  const VersusSplitRow({
    required this.id,
    required this.label,
    required this.tally,
    this.every,
    this.time,
    this.white,
    this.on = false,
    this.onTap,
  });

  final String id;
  final String label;
  final VersusTally tally;

  /// The same games with nothing chosen, [tally] without it. The names are
  /// lined up by these, so a choice does not move them sideways.
  final VersusTally? every;

  /// The time control this is the score of, for its mark.
  final GameTimeControlFilter? time;

  /// Or the colour the left side had.
  final bool? white;

  /// Whether the score and the games are of these alone.
  final bool on;

  /// Null where there is nothing to choose: these are all their games, or
  /// what else is chosen has left none of them.
  final VoidCallback? onTap;
}

/// The score by time control and by colour: the wins of each side with the
/// draws between them. A click on a line narrows the score and the games to
/// it, a second one brings the rest back, and one line of each group can be on
/// at a time. The phone's table (its versus_split.dart).
class VersusSplit extends StatelessWidget {
  const VersusSplit({super.key, required this.groups, required this.touch});

  final List<List<VersusSplitRow>> groups;

  /// Taller lines, for fingers.
  final bool touch;

  static const _style = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500);

  static String _draws(VersusTally tally) =>
      tally.draws == 0
          ? ''
          : ', ${tally.draws} ${tally.draws == 1 ? 'draw' : 'draws'}';

  @override
  Widget build(BuildContext context) {
    // The names start under each other: as wide as the widest of them.
    final style = DefaultTextStyle.of(context).style.merge(_style);
    var words = 0.0;
    for (final row in groups.expand((rows) => rows)) {
      final painter = TextPainter(
        text: TextSpan(
          text: '${row.label}${_draws(row.every ?? row.tally)}',
          style: style,
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      words = math.max(words, painter.width);
      painter.dispose();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, rows) in groups.indexed) ...[
          if (i > 0) const SizedBox(height: _kGroupGap),
          for (final row in rows)
            _Line(
              key: ValueKey('versus_split_${row.id}'),
              row: row,
              words: words.ceilToDouble(),
              height: _lineHeight(touch),
            ),
        ],
      ],
    );
  }
}

/// The room of the usual five lines while the score loads.
class VersusSplitPlaceholder extends StatelessWidget {
  const VersusSplitPlaceholder({super.key, required this.touch});

  final bool touch;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < 5; i++) ...[
        if (i == 3) const SizedBox(height: _kGroupGap),
        Container(
          height: _lineHeight(touch),
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: context.chessColors.hover.withValues(alpha: .3),
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ],
    ],
  );
}

class _Line extends StatefulWidget {
  const _Line({
    super.key,
    required this.row,
    required this.words,
    required this.height,
  });

  final VersusSplitRow row;
  final double words;
  final double height;

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final row = widget.row;
    final tally = row.tally;
    final tap = row.onTap;
    // The line that is on wears the other theme's ground.
    final ink = row.on ? colors.background : colors.foreground;
    final quiet =
        row.on ? colors.background.withValues(alpha: .7) : colors.secondary;
    Widget wins(int own, int other, TextAlign align) => SizedBox(
      width: 44,
      child: Text(
        '$own',
        textAlign: align,
        maxLines: 1,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          // The accent goes to whoever is ahead, as in the bar above.
          color:
              own > other && !row.on
                  ? colors.accent
                  : own >= other
                  ? ink
                  : quiet,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    final line = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        constraints: BoxConstraints(minHeight: widget.height),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color:
              row.on
                  ? colors.foreground
                  : tap == null
                  ? colors.hover.withValues(alpha: 0)
                  : colors.hover.withValues(alpha: _hovered ? 1 : .5),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Opacity(
          opacity: tally.games == 0 && !row.on ? .4 : 1,
          child: Row(
            children: [
              wins(tally.aWins, tally.bWins, TextAlign.left),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: widget.words + 24),
                    child: Row(
                      children: [
                        _mark(context),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text.rich(
                              TextSpan(
                                text: row.label,
                                children: [
                                  TextSpan(
                                    text: VersusSplit._draws(tally),
                                    style: TextStyle(color: quiet),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              style: VersusSplit._style.copyWith(color: ink),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              wins(tally.bWins, tally.aWins, TextAlign.right),
            ],
          ),
        ),
      ),
    );
    final said =
        '${row.label}: ${tally.aWins} wins, ${tally.draws} draws, '
        '${tally.bWins} losses';
    if (tap == null) {
      return Semantics(label: said, excludeSemantics: true, child: line);
    }
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: DesktopKeyboardAction(
        label: said,
        selected: row.on,
        focusRingRadius: 8,
        onPress: tap,
        child: line,
      ),
    );
  }

  /// The owl, the rabbit or the bolt; the colour of the pieces; or shuffled
  /// pieces for Chess960.
  Widget _mark(BuildContext context) {
    final colors = context.chessColors;
    final row = widget.row;
    final edge = row.on ? colors.background : colors.secondary;
    if (row.time?.assetPath case final asset?) {
      // White art for a dark ground, with a twin for a light one. The line
      // that is on wears the other ground.
      return Image.asset(
        colors.isLight != row.on
            ? asset.replaceFirst('.png', '_light.png')
            : asset,
        width: 16,
        height: 16,
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
      );
    }
    if (row.white case final white?) {
      return SizedBox.square(
        dimension: 16,
        child: Center(
          child: Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: white ? Colors.white : Colors.black,
              border: Border.all(color: edge, width: 1.2),
            ),
          ),
        ),
      );
    }
    return Icon(Icons.shuffle_rounded, size: 16, color: edge);
  }
}
