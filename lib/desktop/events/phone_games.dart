import 'package:flutter/rendering.dart' show ScrollDirection;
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

/// The overlay has its own state. Scrolling it offscreen should never
/// rebuild the grid or tear down a live game's subscription.
class PhoneEventListFrame extends StatefulWidget {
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
  State<PhoneEventListFrame> createState() => _PhoneEventListFrameState();
}

class _PhoneEventListFrameState extends State<PhoneEventListFrame> {
  bool _hidden = false;

  bool _scroll(ScrollNotification event) {
    final metrics = event.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (event is ScrollUpdateNotification &&
        (metrics.extentBefore <= 0 || metrics.extentAfter <= 16)) {
      if (_hidden) setState(() => _hidden = false);
      return false;
    }
    if (event is! UserScrollNotification ||
        event.direction == ScrollDirection.idle) {
      return false;
    }
    final hide =
        event.direction == ScrollDirection.reverse &&
        metrics.extentAfter > 16 &&
        metrics.maxScrollExtent > 100;
    if (_hidden != hide) setState(() => _hidden = hide);
    return false;
  }

  @override
  void didUpdateWidget(PhoneEventListFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searching != widget.searching) _hidden = false;
  }

  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height < 420;
    return Stack(
      fit: StackFit.expand,
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: _scroll,
          child: widget.child,
        ),
        if (!widget.searching && MediaQuery.viewInsetsOf(context).bottom == 0)
          PositionedDirectional(
            bottom: 16,
            end: 16,
            child: ExcludeSemantics(
              excluding: _hidden,
              child: ExcludeFocus(
                excluding: _hidden,
                child: IgnorePointer(
                  ignoring: _hidden,
                  child: AnimatedSlide(
                    duration:
                        MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 170),
                    offset: _hidden ? const Offset(0, 1.5) : Offset.zero,
                    curve: Curves.easeOut,
                    child: Flex(
                      direction: short ? Axis.horizontal : Axis.vertical,
                      mainAxisSize: MainAxisSize.min,
                      spacing: 12,
                      children: [
                        if (widget.onLiveFirst case final toggle?)
                          PhoneGlassButton(
                            key: const ValueKey('event-live-first'),
                            label:
                                widget.liveFirst
                                    ? 'Turn off Live first'
                                    : 'Live first',
                            onPress: toggle,
                            disc: 52,
                            liveFirst: widget.liveFirst,
                          ),
                        PhoneGlassButton(
                          key: const ValueKey('event-search'),
                          label: widget.searchLabel,
                          onPress: widget.onSearch,
                          disc: 52,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
