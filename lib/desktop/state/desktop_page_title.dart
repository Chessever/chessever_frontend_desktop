import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/desktop_events.dart';
import 'package:chessever/desktop/head_to_head/featured_matchups.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/head_to_head/versus_words.dart';
import 'package:chessever/desktop/news/news_providers.dart';
import 'package:chessever/desktop/rankings/federation_identities.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/state/prepare_location.dart';

/// The active workspace's page title for Flutter's application switcher
/// description, which also sets the browser tab title.
final desktopPageTitleProvider = Provider.autoDispose<String?>((ref) {
  final tab = ref.watch(desktopTabsProvider.select((tabs) => tabs.active));
  if (tab == null || tab.id == desktopHomeTabId) return null;
  if (tab.kind == TabKind.news) {
    return ref.watch(desktopNewsSelectedArticleProvider)?.title ?? tab.title;
  }
  if (tab.kind == TabKind.events) {
    final filter = ref.watch(
      eventDirectoryByTabProvider.select((values) => values[tab.id]?.filter),
    );
    return filter == EventDirectoryFilter.chesscom
        ? 'Chess.com Events'
        : 'Chess Events';
  }
  if (tab.kind == TabKind.rankings) {
    final location = ref.watch(
      rankingsLocationByTabProvider.select((locations) => locations[tab.id]),
    );
    if (location?.page == RankingsPage.timeMachine) {
      return 'Chess Rankings Since 1971: Time Machine';
    }
    if (location?.page == RankingsPage.game) {
      return 'Rankings Game: Test Your Chess History';
    }
    if (location?.page == RankingsPage.countryGames) {
      final name = federationIdentities[location?.slug]?.$2;
      return name == null ? tab.title : '$name Chess Games';
    }
    if (location == null || location.page != RankingsPage.country) {
      return tab.title;
    }
    final code = federationIdentities[location.slug]?.$1;
    return countryRankingTitle(code, location.list, location.all) ?? tab.title;
  }
  if (tab.kind == TabKind.headToHead) {
    final matchup = featuredMatchupOf(
      ref.watch(versusSideProvider(0)),
      ref.watch(versusSideProvider(1)),
    );
    if (matchup == null) return tab.title;
    final (a, b) = versusNames(matchup.pair.a, matchup.pair.b);
    return '$a vs $b: Head to Head';
  }
  if (tab.kind == TabKind.players) {
    // The page title leaves the app (browser history, analytics), so it
    // carries a player's public name only, never what the owner called them.
    final playerId = playerWorkspacePlayerIdFromTab(tab);
    if (playerId == null) return TabKind.players.defaultTitle;
    final player = ref.watch(
      playerWorkspaceProvider.select(
        (state) => state.players.where((p) => p.id == playerId).firstOrNull,
      ),
    );
    final name = player == null ? null : preparePublicPlayer(player)?.name;
    return name ?? TabKind.players.defaultTitle;
  }
  if (tab.kind != TabKind.eventDetail) return tab.title;

  final location = ref.watch(
    eventLocationByTabProvider.select((locations) => locations[tab.id]),
  );
  final section = location?.section;
  if (location?.coverage == 'standings') return '${tab.title} Standings';
  if (location?.coverage == 'bracket') return '${tab.title} Bracket';
  if (location != null &&
      section == EventSection.players &&
      !location.isPlayerList) {
    final event =
        ref.watch(eventDetailsProvider(detailsForEvent(location))).valueOrNull;
    if (event != null && ref.watch(eventStandingsReadyProvider(event))) {
      return '${tab.title} Standings';
    }
  }
  if (section == null ||
      section == EventSection.about ||
      tab.title == TabKind.eventDetail.defaultTitle) {
    return tab.title;
  }
  return '${tab.title} ${section.label}';
});
