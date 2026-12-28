import 'package:dartchess/dartchess.dart' show Chess;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/position_game_notation.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/board_explorer_scope.dart';
import 'package:chessever/desktop/widgets/notation_opening_panel.dart'
    show rightRailActivePageProvider;

/// What `/play?moves=` asks of the board it opened: its Play from here dialog,
/// once it shows [fen]. The board clears it.
final playFromHereRequestProvider =
    StateProvider<({String tabId, String fen})?>((ref) => null);

/// Opens a new board at the end of [moves] (UCI, from the start position) or
/// on [fen] alone. It shows its Explorer, limited to one player's games by a
/// [scope], or with [playFromHere] the board's Play from here dialog. Returns
/// the tab, or an empty string if it may not open.
String openPositionBoard(
  ProviderContainer container, {
  String? fen,
  List<String> moves = const <String>[],
  BoardExplorerScope? scope,
  String label = 'Analysis',
  bool replaceActive = false,
  bool playFromHere = false,
}) {
  final position = fen ?? Chess.initial.fen;
  final setUp = moves.isEmpty && position != Chess.initial.fen;
  final tabId = openBoardGameTabFromContainer(
    container,
    BoardTabGameArgs(
      pgn:
          [
            if (setUp) '[SetUp "1"]\n[FEN "$position"]\n\n',
            ...positionGameSanTokens(
              Chess.initial.fen,
              moves,
            ).map((t) => '$t '),
            '*',
          ].join(),
      label: label,
      whiteName: 'White',
      blackName: 'Black',
      fenSeed: position,
      initialFen: position,
    ),
    reuseExisting: false,
    replaceActive: replaceActive,
  );
  if (tabId.isEmpty) return tabId;
  if (scope != null) {
    container
        .read(boardExplorerScopeByTabIdProvider.notifier)
        .update((scopes) => {...scopes, tabId: scope});
  }
  if (playFromHere) {
    container.read(playFromHereRequestProvider.notifier).state = (
      tabId: tabId,
      fen: position,
    );
  } else {
    container.read(rightRailActivePageProvider(tabId).notifier).state = 1;
  }
  return tabId;
}
