import 'dart:math' as math;

import 'package:chessground/chessground.dart' as cg;
import 'package:dartchess/dartchess.dart' show Chess, Side;
import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/what_to_watch_provider.dart'
    show watchEventRating;
import 'package:chessever/desktop/state/tournament_games.dart';
import 'package:chessever/desktop/widgets/game_card_data.dart';
import 'package:chessever/desktop/widgets/phone_card_player_row.dart';
import 'package:chessever/desktop/widgets/phone_game_layout.dart';
import 'package:chessever/utils/pgn_clock_utils.dart';
import 'package:chessever/desktop/widgets/phone_board_settings.dart';
import 'package:chessever/providers/board_settings_provider_new.dart';
import 'package:chessever/theme/app_theme.dart';

/// A pending decision and a refusal both keep the position private.
enum PeekedEventGameAccess { open, locked, unknown }

/// The adjacent game as a swipe over the phone board shows it beside the
/// board: its players and, when it is free to see, a still picture of its
/// current position from the games list. Nothing here subscribes to live
/// moves or starts an engine; the game's own board does that once opened.
class PhoneGamePeekPreview extends ConsumerWidget {
  const PhoneGamePeekPreview({
    super.key,
    required this.game,
    required this.access,
    required this.flipped,
    this.leftGauge = false,
    this.rightGauge = false,
  });

  final TournamentGameSummary game;
  final PeekedEventGameAccess access;

  /// The current board's orientation, kept for the next game.
  final bool flipped;

  final bool leftGauge;
  final bool rightGauge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const gauge = kPhoneGaugeWidth + kPhoneGaugeGap;
    final left = leftGauge ? gauge : 0.0;
    final right = rightGauge ? gauge : 0.0;
    return ColoredBox(
      key: const ValueKey('phone-game-peek-preview'),
      color: context.chessColors.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.max(
            0.0,
            math.min(
              constraints.maxWidth - left - right - kPhoneBoardPadding * 2,
              constraints.maxHeight - kPhoneBoardChrome,
            ),
          );
          return Center(
            heightFactor: 1,
            child: Padding(
              padding: const EdgeInsets.all(kPhoneBoardPadding),
              child: SizedBox(
                width: side + left + right,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PeekPlayerRow(player: _side(ref, white: flipped)),
                    const SizedBox(height: kPhoneBoardPlayerGap),
                    Padding(
                      padding: EdgeInsets.only(left: left, right: right),
                      child: _StillBoard(
                        size: side,
                        access: access,
                        flipped: flipped,
                        fen: game.fen,
                        coordinates: true,
                      ),
                    ),
                    const SizedBox(height: kPhoneBoardPlayerGap),
                    _PeekPlayerRow(player: _side(ref, white: !flipped)),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  ({String title, String name, int rating, int? clock}) _side(
    WidgetRef ref, {
    required bool white,
  }) => (
    title: white ? game.whiteTitle : game.blackTitle,
    name: white ? game.whitePlayer : game.blackPlayer,
    rating: watchEventRating(
      ref,
      tourId: game.tourId,
      roundId: game.roundId,
      gameId: game.id,
      fideId: white ? game.whiteFideId : game.blackFideId,
      name: white ? game.whitePlayer : game.blackPlayer,
      fide: white ? game.whiteRating : game.blackRating,
    ),
    clock: white ? game.whiteClockSeconds : game.blackClockSeconds,
  );
}

class PhoneGameThumbnail extends StatelessWidget {
  const PhoneGameThumbnail({
    super.key,
    required this.game,
    required this.access,
    required this.side,
    required this.selected,
  });

  final TournamentGameSummary game;
  final PeekedEventGameAccess access;
  final double side;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final open = access == PeekedEventGameAccess.open;
    // Never derive a preview from protected PGN. Hidden games only show
    // player metadata and a lock or a neutral placeholder.
    final data =
        open
            ? GameCardData.fromGamesTourModel(
              gamesTourModelFromTournamentSummary(game),
            )
            : null;
    Widget player(bool white) {
      if (data == null) {
        return SizedBox(
          height: 20,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              white ? game.whitePlayer : game.blackPlayer,
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 11,
              ),
            ),
          ),
        );
      }
      return PhoneCardPlayerRow(
        data: data,
        isWhite: white,
        grid: true,
        showEvaluationBar: false,
      );
    }

    return SizedBox(
      width: side,
      child: Column(
        children: [
          player(false),
          const SizedBox(height: 2),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                width: 2,
                color:
                    selected
                        ? context.chessColors.accent
                        : const Color(0x00000000),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: _StillBoard(
                size: side - 4,
                access: access,
                flipped: false,
                fen: data?.fen,
              ),
            ),
          ),
          const SizedBox(height: 2),
          player(true),
        ],
      ),
    );
  }
}

class _StillBoard extends ConsumerWidget {
  const _StillBoard({
    required this.size,
    required this.access,
    required this.flipped,
    required this.fen,
    this.coordinates = false,
  });

  final double size;
  final PeekedEventGameAccess access;
  final bool flipped;
  final String? fen;
  final bool coordinates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (size <= 0) return const SizedBox.shrink();
    if (access != PeekedEventGameAccess.open) {
      return Container(
        key: const ValueKey('phone-game-peek-hidden'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: context.chessColors.hover,
          borderRadius: BorderRadius.circular(4),
        ),
        child:
            access == PeekedEventGameAccess.locked
                ? Center(
                  child: Icon(
                    FIcons.lock,
                    color: context.chessColors.secondary,
                    size: 28,
                  ),
                )
                : null,
      );
    }
    final settings = phonePreviewSettings(
      ref.watch(boardSettingsProviderNew).valueOrNull ??
          const BoardSettingsNew(),
    );
    final listed = fen?.trim() ?? '';
    return cg.StaticChessboard(
      size: size,
      fen: listed.isEmpty ? Chess.initial.fen : listed,
      orientation: flipped ? Side.black : Side.white,
      settings: cg.StaticChessboardSettings.fromBoardSettings(
        cg.ChessboardSettings(
          enableCoordinates: coordinates,
          colorScheme: settings.colorScheme,
          pieceAssets: settings.pieceAssets,
          animationDuration: Duration.zero,
        ),
      ),
    );
  }
}

class _PeekPlayerRow extends StatelessWidget {
  const _PeekPlayerRow({required this.player});

  final ({String title, String name, int rating, int? clock}) player;

  @override
  Widget build(BuildContext context) {
    final title = player.title.trim();
    return SizedBox(
      height: kPhoneBoardPlayerHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: TextStyle(
                color: context.chessColors.accent,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: Text(
              player.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (player.rating > 0) ...[
            const SizedBox(width: 6),
            Text(
              '${player.rating}',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
          ],
          if (player.clock != null && player.clock! >= 0) ...[
            const Spacer(),
            Text(
              formatClockDisplayFromSeconds(player.clock!),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: context.chessColors.secondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
