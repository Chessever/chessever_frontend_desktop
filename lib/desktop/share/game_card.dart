import 'dart:typed_data';

import 'package:chessever/desktop/share/share_card_palette.dart';
import 'package:chessever/desktop/share/share_poster.dart';
import 'package:chessever/desktop/widgets/desktop_eval_bar.dart';
import 'package:chessever/utils/pgn_clock_utils.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';

/// One side of the board on a [GameShareImageCard].
class GameSharePlayer {
  const GameSharePlayer({
    required this.name,
    this.title,
    this.rating,
    this.federation = '',
    this.photo,
    this.clock,
    this.score,
  });

  final String name;
  final String? title;
  final int? rating;
  final String federation;

  /// Already decoded, or null for the flag.
  final ImageProvider? photo;
  final String? clock;

  /// "1", "½" or "0" once the game is over.
  final String? score;
}

/// The picture a game goes out as: both players, the position between them,
/// the event above it and the move on the board below.
class GameShareImageCard extends StatelessWidget {
  const GameShareImageCard({
    super.key,
    required this.width,
    required this.white,
    required this.black,
    required this.fen,
    required this.boardSettings,
    this.boardPng,
    this.lastMove,
    this.event,
    this.move,
    this.flipped = false,
    this.showEvalBar = false,
    this.evaluation,
    this.mate,
  });

  final double width;
  final GameSharePlayer white;
  final GameSharePlayer black;
  final String fen;
  final cg.ChessboardSettings boardSettings;

  /// The board as it stood on screen, with the reader's own arrows and marks;
  /// null where no board was open, and it is drawn from [fen].
  final Uint8List? boardPng;
  final Move? lastMove;

  /// The event and round, along the top.
  final String? event;

  /// "40…Nb6", in the corner.
  final String? move;
  final bool flipped;
  final bool showEvalBar;
  final double? evaluation;
  final int? mate;

  static const _margin = 20.0;
  static const _rail = 18.0;

  @override
  Widget build(BuildContext context) {
    return SharePoster(
      width: width,
      margin: _margin,
      kicker: event,
      footnote: move,
      emphasizeFootnote: true,
      children: [
        _PlayerLine(flipped ? white : black),
        const SizedBox(height: 10),
        _buildBoard(),
        const SizedBox(height: 10),
        _PlayerLine(flipped ? black : white),
      ],
    );
  }

  Widget _buildBoard() {
    final hasEval = showEvalBar && (evaluation != null || mate != null);
    // Without the rail the board takes its place, so it never hangs beside an
    // empty strip.
    final size = kSharePosterWidth - 2 * _margin - (hasEval ? _rail : 0);
    final drawn = cg.StaticChessboard(
      size: size,
      settings: cg.StaticChessboardSettings.fromBoardSettings(boardSettings),
      orientation: flipped ? Side.black : Side.white,
      fen: fen,
      lastMove: lastMove,
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasEval)
            SizedBox(
              width: _rail,
              height: size,
              child: DesktopEvalBar(
                width: _rail,
                height: size,
                isFlipped: flipped,
                evaluation: evaluation,
                mate: mate,
                isEvaluating: false,
                positionKey: fen,
              ),
            ),
          SizedBox.square(
            dimension: size,
            child:
                boardPng == null
                    ? drawn
                    : Image.memory(
                      boardPng!,
                      width: size,
                      height: size,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.high,
                      errorBuilder: (_, _, _) => drawn,
                    ),
          ),
        ],
      ),
    );
  }
}

class _PlayerLine extends StatelessWidget {
  const _PlayerLine(this.player);

  final GameSharePlayer player;

  @override
  Widget build(BuildContext context) {
    final p = ShareCardPalette.of(context);
    final facts = [
      if ((player.title ?? '').trim().isNotEmpty) player.title!.trim(),
      if ((player.rating ?? 0) > 0) '${player.rating}',
    ].join(' ');
    final clock = formatPgnClockForDisplay(player.clock ?? '');
    final score = player.score;
    return Row(
      children: [
        if (SharePosterPortrait.hasPicture(
          player.photo,
          player.federation,
        )) ...[
          SharePosterPortrait(
            photo: player.photo,
            federation: player.federation,
            name: player.name,
            size: 46,
            radius: 12,
          ),
          const SizedBox(width: 11),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SharePosterListName(
                player.name,
                federation: player.federation,
                size: 17,
                weight: FontWeight.w700,
              ),
              if (facts.isNotEmpty ||
                  sharePosterHasFlag(player.federation)) ...[
                const SizedBox(height: 3),
                Row(
                  children: [
                    if (player.photo != null)
                      SharePosterFlag(player.federation, height: 11),
                    Text(facts, style: sharePosterText(p.textMid, size: 13)),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (clock.isNotEmpty) ...[
          const SizedBox(width: 10),
          Text(clock, style: sharePosterText(p.textMid, size: 14)),
        ],
        if (score != null) ...[
          const SizedBox(width: 14),
          SharePosterResultChip(
            text: score,
            size: 32,
            result:
                score == '1' ? SharePosterResult.win : SharePosterResult.none,
          ),
        ],
      ],
    );
  }
}
