import 'package:flutter/material.dart';

import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/board_customization_utils.dart';
import 'package:chessever/utils/figurine_notation.dart';

/// A few moves drawn the way the move list will draw them, so the notation
/// settings show their effect before the reader opens a game: letters or the
/// piece set's figurines, a flowing paragraph or the two-column ladder, and
/// the side line that "Mainline only" hides.
///
/// The well is sized for its layout, so the paragraph never sits in a
/// half-empty box.
class SettingsNotationSample extends StatelessWidget {
  const SettingsNotationSample({
    super.key,
    required this.figurine,
    required this.inline,
    required this.mainlineOnly,
    required this.pieceIndex,
  });

  final bool figurine;
  final bool inline;
  final bool mainlineOnly;
  final int pieceIndex;

  static const _main = [
    ('1.', 'e4', 'e5'),
    ('2.', 'Nf3', 'Nc6'),
    ('3.', 'Bb5', 'Nf6'),
    ('4.', 'O-O', 'Nxe4'),
  ];

  /// The move drawn as the current one.
  static const _current = 'Bb5';

  @override
  Widget build(BuildContext context) {
    // Two lines for the paragraph, four rows for the columns; the well
    // eases between them instead of jumping.
    return LayoutBuilder(
      builder: (context, constraints) => _well(context, constraints.maxWidth),
    );
  }

  Widget _well(BuildContext context, double width) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      height: _height(context, width),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: kBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: kDividerColor),
      ),
      child: Semantics(
        label: 'Move list preview',
        child: ExcludeSemantics(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 120),
            child: KeyedSubtree(
              key: ValueKey((figurine, inline, mainlineOnly, pieceIndex)),
              child: inline ? _inline() : _ladder(),
            ),
          ),
        ),
      ),
    );
  }

  /// Two lines for the paragraph, four rows for the columns, at the
  /// reader's text size.
  double _height(BuildContext context, double width) {
    final line = MediaQuery.textScalerOf(context).scale(13.5) * 1.55;
    final lines = inline ? (width < 460 ? 3 : 2) : 4;
    return lines * line + 26;
  }

  static const _moveStyle = TextStyle(
    color: kWhiteColor,
    fontSize: 13.5,
    fontWeight: FontWeight.w500,
    height: 1.55,
  );
  static const _numberStyle = TextStyle(
    color: kSecondaryTextColor,
    fontSize: 13.5,
    height: 1.55,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static const _variationStyle = TextStyle(
    color: kSecondaryTextColor,
    fontSize: 13,
    height: 1.55,
  );

  InlineSpan _move(String san, {TextStyle style = _moveStyle}) {
    final current = san == _current;
    final effective =
        current
            ? style.copyWith(
              color: kWhiteColor,
              fontWeight: FontWeight.w700,
              background:
                  Paint()..color = kPrimaryColor.withValues(alpha: 0.22),
            )
            : style;
    if (!figurine) return TextSpan(text: san, style: effective);
    // The move list draws piece letters as the piece set's own figurines.
    final assets = getPieceSetByIndex(pieceIndex).assets;
    final size = (effective.fontSize ?? 13) + 3;
    return TextSpan(
      style: effective,
      children: [
        for (final char in san.split(''))
          if (pieceLetterToKind[char] case final kind?)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Image(
                image: assets[kind]!,
                width: size,
                height: size,
                filterQuality: FilterQuality.medium,
              ),
            )
          else
            TextSpan(text: char),
      ],
    );
  }

  Widget _inline() {
    final spans = <InlineSpan>[];
    for (final (number, white, black) in _main) {
      spans
        ..add(TextSpan(text: '$number ', style: _numberStyle))
        ..add(_move(white))
        ..add(const TextSpan(text: ' '))
        ..add(_move(black))
        ..add(const TextSpan(text: ' '));
      if (number == '2.' && !mainlineOnly) {
        spans
          ..add(const TextSpan(text: '(', style: _variationStyle))
          ..add(const TextSpan(text: '2... ', style: _variationStyle))
          ..add(_move('d6', style: _variationStyle))
          ..add(const TextSpan(text: ' 3. ', style: _variationStyle))
          ..add(_move('d4', style: _variationStyle))
          ..add(const TextSpan(text: ') ', style: _variationStyle));
      }
    }
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Text.rich(TextSpan(children: spans)),
    );
  }

  Widget _ladder() {
    Widget cell(InlineSpan span) =>
        Expanded(child: Text.rich(span, maxLines: 1));
    final rows = <Widget>[];
    for (final (number, white, black) in _main.take(3)) {
      rows.add(
        Row(
          children: [
            SizedBox(width: 28, child: Text(number, style: _numberStyle)),
            cell(_move(white)),
            cell(_move(black)),
          ],
        ),
      );
    }
    if (!mainlineOnly) {
      rows.insert(
        2,
        Padding(
          padding: const EdgeInsets.only(left: 28),
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: '2... ', style: _variationStyle),
                _move('d6', style: _variationStyle),
                const TextSpan(text: ' 3. ', style: _variationStyle),
                _move('d4', style: _variationStyle),
              ],
            ),
            maxLines: 1,
          ),
        ),
      );
    } else {
      rows.add(
        Row(
          children: [
            const SizedBox(width: 28, child: Text('4.', style: _numberStyle)),
            cell(_move('O-O')),
            cell(_move('Nxe4')),
          ],
        ),
      );
    }
    // Never scrolls; it only lets the rows sit clipped while the well
    // eases to its height.
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }
}
