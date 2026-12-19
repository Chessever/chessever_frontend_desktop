import 'package:flutter/widgets.dart';

import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';

/// A linked round is a starting point, not a filter. The rest of the list
/// stays in the provider's order, including folded knockout legs.
List<GamesAppBarModel> phoneRoundOrder(
  List<GamesAppBarModel> rounds,
  Map<String, List<GamesTourModel>> games,
  String? linkedRound,
) {
  final linked =
      linkedRound == null
          ? null
          : rounds
              .where(
                (round) =>
                    round.id == linkedRound ||
                    round.sourceRoundIds.contains(linkedRound) ||
                    (games[round.id]?.any((g) => g.roundId == linkedRound) ??
                        false),
              )
              .firstOrNull;
  final first =
      linked ??
      rounds.where((r) => r.roundStatus == RoundStatus.live).firstOrNull;
  if (first == null || first == rounds.first) return rounds;
  return [first, ...rounds.where((round) => round.id != first.id)];
}

bool isPhoneLiveGame(GamesTourModel game) =>
    game.hasStarted && game.gameStatus.isOngoing;

/// Stable within each group. Never promote an unplayed pairing to live.
List<GamesTourModel> phoneLiveFirst(List<GamesTourModel> games) {
  final firstQuiet = games.indexWhere((game) => !isPhoneLiveGame(game));
  if (firstQuiet == -1 ||
      games.indexWhere(isPhoneLiveGame, firstQuiet + 1) == -1) {
    return games;
  }
  return [
    ...games.where(isPhoneLiveGame),
    ...games.where((game) => !isPhoneLiveGame(game)),
  ];
}

/// PageStorage is scoped to the workspace. Keep manual choices through a
/// visit to the board without placing hundreds of round providers on hold.
class PhoneRoundMemory {
  final Map<String, bool> expanded = {};
  bool liveFirst = false;

  static PhoneRoundMemory forPage(BuildContext context, String page) {
    final storage = PageStorage.maybeOf(context);
    final key = 'rounds:$page';
    final existing = storage?.readState(context, identifier: key);
    if (existing is PhoneRoundMemory) return existing;
    final memory = PhoneRoundMemory();
    storage?.writeState(context, memory, identifier: key);
    return memory;
  }
}

/// Keep the list mounted when opening or clearing the search field.
class PhoneEventListFrame extends StatelessWidget {
  const PhoneEventListFrame({
    super.key,
    required this.child,
    required this.searching,
    this.liveFirst = false,
    this.searchLabel = 'Search games',
    required this.onSearch,
    this.onLiveFirst,
  });

  final Widget child;
  final bool searching;
  final bool liveFirst;
  final String searchLabel;
  final VoidCallback onSearch;
  final VoidCallback? onLiveFirst;

  @override
  Widget build(BuildContext context) {
    final tools = !searching && !PhoneWebActions.keyboardVisibleOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tools)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: PhoneListTools(
              searchKey: const ValueKey('event-search'),
              searchLabel: searchLabel,
              onSearch: onSearch,
              liveFirst: liveFirst,
              onLiveFirst: onLiveFirst,
            ),
          ),
        Expanded(child: child),
      ],
    );
  }
}
