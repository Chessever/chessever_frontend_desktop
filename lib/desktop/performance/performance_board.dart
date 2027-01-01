import 'dart:async';

import 'package:chessever/desktop/performance/performance_look.dart';
import 'package:chessever/desktop/performance/performance_table.dart';
import 'package:chessever/desktop/widgets/desktop_hero_action_button.dart';
import 'package:chessever/desktop/widgets/desktop_header_action_button.dart';
import 'package:chessever/desktop/widgets/player_name_link.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/screens/standings/performance/performance_story.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The end of a game, large, beside the table: the players, the last
/// position, why the game is worth opening, and its moves at a press.
class PerformanceBoard extends ConsumerStatefulWidget {
  const PerformanceBoard({
    super.key,
    required this.story,
    required this.game,
    required this.size,
    required this.playerName,
    required this.actions,
    required this.mayPlay,
  });

  /// Everything around a board of a given size.
  static const chrome = 150.0;

  final PerformanceStory story;
  final PerformanceGame game;
  final double size;
  final String playerName;
  final PerformanceActions actions;

  /// Asked before the moves are shown; a locked game opens the paywall.
  final Future<bool> Function(PerformanceGame game) mayPlay;

  @override
  ConsumerState<PerformanceBoard> createState() => _PerformanceBoardState();
}

class _PerformanceBoardState extends ConsumerState<PerformanceBoard> {
  List<(String, Move?)>? _positions;
  int _at = 0;
  Timer? _timer;

  @override
  void didUpdateWidget(PerformanceBoard old) {
    super.didUpdateWidget(old);
    if (old.game.game.gameId != widget.game.game.gameId) {
      _timer?.cancel();
      _timer = null;
      _positions = null;
      _at = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _play() async {
    if (_timer != null) {
      _timer?.cancel();
      setState(() => _timer = null);
      return;
    }
    final game = widget.game;
    if (!await widget.mayPlay(game)) return;
    if (!mounted || widget.game.game.gameId != game.game.gameId) return;
    final positions = _positions ?? performancePositions(game.game.pgn);
    // Without moves on file the game's own board has the better answer.
    if (positions.length < 2) return widget.actions.open(game);
    setState(() {
      if (_positions == null || _at >= positions.length - 1) _at = 0;
      _positions = positions;
      _timer = Timer.periodic(const Duration(milliseconds: 450), (timer) {
        if (!mounted) return timer.cancel();
        setState(() {
          if (_at < positions.length - 1) _at++;
          if (_at >= positions.length - 1) {
            timer.cancel();
            _timer = null;
          }
        });
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chessColors;
    final game = widget.game;
    final positions = _positions;
    final (fen, move) =
        positions != null
            ? positions[_at]
            : (game.game.fen?.trim() ?? '', _move(game.game.lastMove));
    final settings =
        ref.watch(boardSettingsProviderNew).valueOrNull ??
        const BoardSettingsNew();
    final me = game.isWhite ? game.game.whitePlayer : game.game.blackPlayer;

    Widget player({
      required String federation,
      required String title,
      required String name,
      required int rating,
      VoidCallback? onTap,
    }) {
      const style = TextStyle(fontSize: 15, fontWeight: FontWeight.w600);
      return SizedBox(
        height: 36,
        child: Row(
          children: [
            PerformanceFlag(federation, height: 14),
            const SizedBox(width: 9),
            if (title.isNotEmpty) ...[
              Text(
                title,
                style: style.copyWith(
                  color: colors.highlight,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Flexible(
              child:
                  onTap == null
                      ? Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(color: colors.foreground),
                      )
                      : PlayerNameLink(
                        playerName: name,
                        onTap: onTap,
                        fontSize: style.fontSize!,
                        fontWeight: style.fontWeight!,
                      ),
            ),
            if (rating > 0) ...[
              const SizedBox(width: 7),
              Text(
                '$rating',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.metadata,
                  fontFeatures: performanceFigures,
                ),
              ),
            ],
          ],
        ),
      );
    }

    final opponent = game.opponent;
    return SizedBox(
      width: widget.size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          player(
            federation:
                opponent.federation.trim().isEmpty
                    ? opponent.countryCode
                    : opponent.federation,
            title: game.pairName == null ? opponent.title : '',
            name: game.pairName ?? opponent.displayName,
            rating: game.opponentRating,
            onTap: () => widget.actions.openOpponent(game),
          ),
          Semantics(
            label: 'Position',
            image: true,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: cg.StaticChessboard(
                size: widget.size,
                fen: fen.isEmpty ? Chess.initial.fen : fen,
                lastMove: move,
                orientation: game.isWhite ? Side.white : Side.black,
                settings: cg.StaticChessboardSettings.fromBoardSettings(
                  cg.ChessboardSettings(
                    enableCoordinates: false,
                    animationDuration: Duration.zero,
                    colorScheme: settings.colorScheme,
                    pieceAssets: settings.pieceAssets,
                  ),
                ),
              ),
            ),
          ),
          player(
            federation: widget.story.federation,
            title: me.title,
            name: widget.playerName,
            rating: game.myRating,
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Balanced(
                      performanceSays(game),
                      style: TextStyle(
                        fontSize: 19,
                        height: 24 / 19,
                        letterSpacing: -.2,
                        fontWeight: FontWeight.w700,
                        color: colors.foreground,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        game.title,
                        if (_opening(game) case final opening?) opening,
                        if (game.score != null && game.moves != null)
                          '${game.moves} moves',
                      ].join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 18 / 13,
                        fontWeight: FontWeight.w500,
                        color: colors.metadata,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              if (game.score != null) ...[
                DesktopHeaderIconButton(
                  icon:
                      _timer == null
                          ? Icons.play_arrow_rounded
                          : Icons.pause_rounded,
                  tooltip: _timer == null ? 'Play the moves' : 'Pause',
                  onPress: _play,
                ),
                const SizedBox(width: 8),
              ],
              DesktopHeroActionButton(
                label: 'Open game',
                icon: Icons.open_in_new_rounded,
                tone: DesktopHeroActionTone.primary,
                onPress: () => widget.actions.open(game),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String? _opening(PerformanceGame game) {
    final name =
        game.game.openingName?.split(RegExp('[:,]')).first.trim() ?? '';
    return name.isEmpty || name == '?' ? null : name;
  }

  static Move? _move(String? uci) {
    if (uci == null) return null;
    try {
      return Move.parse(uci);
    } catch (_) {
      return null;
    }
  }
}

/// Two lines of about the same length, not one word left over.
class _Balanced extends StatelessWidget {
  const _Balanced(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: performanceDrawnStyle(context, style),
        ),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
      );
      int lines(double width) {
        painter.layout(maxWidth: width);
        return painter.computeLineMetrics().length;
      }

      var wide = box.maxWidth;
      if (lines(wide) == 2) {
        while (wide > 80 && lines(wide - 6) == 2) {
          wide -= 6;
        }
      }
      painter.dispose();
      return SizedBox(
        width: wide,
        child: Text(
          text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: style,
        ),
      );
    },
  );
}

/// Why the game is worth opening, else simply how it ended.
String performanceSays(PerformanceGame game) {
  if (game.isPlaying) return 'Playing now';
  // Said of this game alone, as under the phone's boards.
  if (game.wordsFrom != null) return game.words!;
  return '${switch (game.score) {
    1 => 'Beat',
    0 => 'Lost to',
    _ => 'Drew with',
  }} ${game.surname}';
}

/// Every position of the main line with the move that led to it; empty when
/// the record cannot be read.
List<(String, Move?)> performancePositions(String? pgn) {
  if (pgn == null || pgn.trim().isEmpty) return const [];
  try {
    final game = PgnGame.parsePgn(pgn);
    var position = PgnGame.startingPosition(game.headers);
    final positions = <(String, Move?)>[(position.fen, null)];
    for (final node in game.moves.mainline()) {
      final move = position.parseSan(node.san);
      if (move == null) break;
      position = position.play(move);
      positions.add((position.fen, move));
    }
    return positions;
  } catch (_) {
    return const [];
  }
}
