import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/events/event_players.dart';
import 'package:chessever/desktop/events/event_players_view.dart';
import 'package:chessever/desktop/panes/player_score_card_pane.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/player_score_card_view.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_tour_repository.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_grouped_provider.dart'
    show isEventBoardGameVisible;
import 'package:chessever/screens/tour_detail/official_round_results_provider.dart';
import 'package:chessever/services/official_round_results.dart';

/// A published field is not necessarily the default broadcast section.
/// Only use a unique section match, or verify the player in the current tour.
String? rosterTourId(EventDetails event, EventPlayerSection section) {
  if (event.card.state == 'upcoming') return null;
  String normalize(String name) =>
      name
          .toLowerCase()
          .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
          .trim();
  final name = normalize(section.name ?? '');
  if (name.isNotEmpty && event.tours.length > 1) {
    final matches = event.tours.where((tour) {
      final title = normalize(tour['title'] as String? ?? '');
      return title == name || title.endsWith(' $name');
    });
    if (matches.length == 1) return matches.single['id'] as String?;
    if (event.players!.sections.length > 1) return null;
  }
  return event.tour ?? event.tours.singleOrNull?['id'] as String?;
}

/// Resolve only on tap. A direct Players link does not mount the live
/// tournament pane and its global selection can still point at another event.
class EventPlayerNavigation extends ConsumerStatefulWidget {
  const EventPlayerNavigation({
    super.key,
    required this.tabId,
    required this.event,
  });

  final String tabId;
  final EventDetails event;

  @override
  ConsumerState<EventPlayerNavigation> createState() =>
      _EventPlayerNavigationState();
}

class _EventPlayerNavigationState extends ConsumerState<EventPlayerNavigation> {
  EventPlayer? _pending;
  int _request = 0;

  @override
  Widget build(BuildContext context) {
    ref.listen(desktopTabsProvider.select((tabs) => tabs.activeId), (
      _,
      active,
    ) {
      if (active != widget.tabId && _pending != null) {
        _request++;
        setState(() => _pending = null);
      }
    });
    return EventPlayersView(
      players: widget.event.players!,
      onOpen: _open,
      pending: _pending,
    );
  }

  Future<void> _open(EventPlayerSection section, EventPlayer player) async {
    final href = player.href;
    if (href == null || identical(player, _pending)) return;
    // Only verified profile links from EventPlayers.parse carry a FIDE id.
    final fideId = int.tryParse(href.split('/').last);
    if (fideId == null) return;
    final request = ++_request;
    final tour = rosterTourId(widget.event, section);
    final location = ref.read(eventLocationByTabProvider)[widget.tabId];
    bool current() =>
        mounted &&
        request == _request &&
        ref.read(desktopTabsProvider).activeId == widget.tabId &&
        ref.read(eventLocationByTabProvider)[widget.tabId] == location;
    if (tour != null && tour.isNotEmpty) {
      setState(() => _pending = player);
      final history = ref.listenManual(
        eventPlayerGamesProvider(
          EventPlayerGamesKey(
            tourId: tour,
            playerName: player.name,
            fideId: fideId,
          ),
        ).future,
        (_, _) {},
      );
      const limit = Duration(seconds: 5);
      try {
        final group = ref
            .read(groupBroadcastRepositoryProvider)
            .getGroupBroadcastById(tour)
            .timeout(limit)
            .then<GroupBroadcast?>(
              (value) => value,
              onError: (Object _) => null,
            );
        final games = await history.read().timeout(limit);
        if (!current()) return;
        final played =
            games
                .where(
                  (game) =>
                      game.tourId == tour &&
                      isEventBoardGameVisible(game) &&
                      (game.whitePlayer.fideId == fideId ||
                          game.blackPlayer.fideId == fideId),
                )
                .toList();
        // Some organizers publish official results without broadcasting moves.
        final hasResults =
            played.isNotEmpty ||
            (await ref
                .read(officialRoundResultsProvider(tour).future)
                .timeout(limit)).any(
              (round) => round.results.any(
                (result) => officialResultMatchesPlayer(
                  result,
                  playerName: player.name,
                  playerFideId: fideId,
                ),
              ),
            );
        if (hasResults) {
          final broadcast = await group;
          if (!current()) return;
          openEventPlayerScoreCard(
            ref,
            synthesizePlayerStandingModel(
              name: player.name,
              title: player.title,
              fideId: fideId,
              countryCode: player.federation,
              rating: player.rating,
            ),
            tourId: tour,
            broadcast: broadcast,
            games: played,
          );
          return;
        }
      } catch (_) {
        // The public profile remains available when coverage is unavailable.
      } finally {
        history.close();
        if (mounted && request == _request) setState(() => _pending = null);
      }
    }
    if (!current()) return;
    if (_pending != null) setState(() => _pending = null);
    openPlayerProfile(
      ref,
      PlayerProfileArgs(
        playerName: player.name,
        fideId: fideId,
        title: player.title,
        federation: player.federation,
        rating: player.rating,
      ),
    );
  }
}
