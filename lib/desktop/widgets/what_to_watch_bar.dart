import 'dart:async';

import 'package:chessever/desktop/auth/visitor_gate.dart';
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/events/what_to_watch.dart';
import 'package:chessever/desktop/events/what_to_watch_provider.dart';
import 'package:chessever/desktop/setup/visitor_player_picks.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One line of filters above a big round. A filter that matches nothing is not
/// there, unless it is the one picked; what the picked one means stands beside
/// it.
class WhatToWatchBar extends ConsumerWidget {
  const WhatToWatchBar({
    super.key,
    required this.watch,
    required this.selected,
    required this.games,
    required this.gutter,
    required this.onPress,
  });

  final WhatToWatchState watch;
  final WatchFilter? selected;
  final List<GamesTourModel> games;
  final double gutter;
  final ValueChanged<WatchFilter> onPress;

  /// The heart for somebody without an account: they pick players of this
  /// round, sign in to keep them, and see their games.
  Future<void> _invite(BuildContext context, WidgetRef ref) async {
    final players = roundPlayers(games, visitorCountry(ref));
    if (players.isEmpty) {
      await requestVisitorGate(context, VisitorGateAction.favoritePlayer);
      return;
    }
    var picked = false;
    final signedIn = await requestVisitorSheet(
      () => showVisitorPlayerPicks(
        context,
        players,
        onKeep: (players) => picked = players.isNotEmpty,
      ),
    );
    if (signedIn && picked && context.mounted) onPress(WatchFilter.favorites);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = {
      for (final filter in WatchFilter.values)
        filter:
            games
                .where((game) => watch.gamesOf(filter).contains(game.gameId))
                .length,
    };
    // Where most of the field shares a country it says nothing.
    if (counts[WatchFilter.countrymen]! * 2 > games.length) {
      counts[WatchFilter.countrymen] = 0;
    }
    final selected = this.selected;
    // Somebody without an account follows nobody yet. The heart is there all
    // the same and says how to begin.
    final visitor = ref.watch(webVisitorProvider);
    bool invites(WatchFilter filter) =>
        visitor && filter == WatchFilter.favorites;
    final shown = [
      for (final filter in WatchFilter.values)
        if (counts[filter]! > 0 || filter == selected || invites(filter))
          filter,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    final compact = isCompactWebLayout(context);
    final buttons = [
      for (final filter in shown)
        DesktopWatchFilterButton(
          key: ValueKey<String>('what-to-watch:${filter.name}'),
          filter: filter,
          meaning:
              invites(filter)
                  ? 'Sign up to follow your players'
                  : watchFilterMeaning(filter, pool: watch.pool),
          count: invites(filter) ? null : counts[filter],
          pressed: selected == filter,
          height: compact ? 44 : desktopToolbarControlHeight,
          horizontalPadding: compact ? 8 : 11,
          country:
              filter == WatchFilter.countrymen
                  ? ref
                          .watch(countryDropdownProvider)
                          .valueOrNull
                          ?.countryCode ??
                      ''
                  : '',
          onPress:
              () =>
                  invites(filter)
                      ? unawaited(_invite(context, ref))
                      : onPress(filter),
        ),
    ];
    if (compact) {
      // One line that always fits, and nothing more: a phone has no room for
      // what the picked one means.
      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(spacing: 5, children: buttons),
        ),
      );
    }
    final meaning =
        selected == null
            ? null
            : Text(
              watchFilterMeaning(selected, pool: watch.pool),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            );
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 8),
      // Always one line, so that picking a filter does not move the boards.
      child: LayoutBuilder(
        builder:
            (context, constraints) => Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(spacing: 6, children: buttons),
                  ),
                ),
                if (meaning != null)
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: meaning,
                    ),
                  ),
              ],
            ),
      ),
    );
  }
}
