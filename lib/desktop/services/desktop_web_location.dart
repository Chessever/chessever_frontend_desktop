import 'package:chessever/desktop/services/player_games_location.dart';
import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/head_to_head/featured_matchups.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_providers.dart'
    show
        desktopNewsArrivalLinkProvider,
        desktopNewsBrowserPathProvider,
        desktopNewsSelectedArticleIdProvider;
import 'package:chessever/desktop/reports/reports_providers.dart'
    show reportsQueryProvider;
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneHomePage, phoneHomePageProvider;
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/events/desktop_events.dart';

import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/active_team.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/board_pane_session.dart';
import 'package:chessever/desktop/state/desktop_web_board_position.dart';
import 'package:chessever/screens/chessboard/analysis/chess_game_navigator.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_calendar_directory_provider.dart';
import 'package:chessever/desktop/state/desktop_calendar_location.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/state/prepare_location.dart';
import 'package:chessever/desktop/state/database_game_search.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/screens/calendar/calendar_screen.dart';
import 'package:chessever/screens/group_event/group_event_screen.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';

/// Every shell surface owns an address, including app-only tools. Keep shared
/// paths identical to the Next.js site; adding a TabKind makes this exhaustive
/// switch fail analysis until its route is chosen.
String desktopWebBasePath(TabKind kind) => switch (kind) {
  TabKind.board => '/analysis',
  TabKind.tournaments => '/',
  TabKind.tournamentDetail => '/broadcast',
  TabKind.smartGames => '/games/search',
  TabKind.library || TabKind.databaseWorkspace => '/databases',
  TabKind.favorites => '/favorites',
  TabKind.players => '/players',
  TabKind.rankings => '/rankings',
  TabKind.calendar => '/events?filter=fide',
  TabKind.countrymen => '/countrymen',
  TabKind.settings => '/app/settings',
  TabKind.howToUse => '/how-to-use',
  TabKind.boardEditor => '/analysis?editor=1',
  TabKind.watch => '/watch',
  TabKind.playerScoreCard || TabKind.playerProfile => '/chess-players',
  TabKind.referralContest => '/referrals/year-end',
  TabKind.referrals => '/app/referrals',
  TabKind.points => '/app/points',
  TabKind.userProfile => '/app/profile',
  TabKind.boardSettings => '/app/settings/board',
  TabKind.play => '/play',
  TabKind.teamScoreCard => '/broadcast',
  TabKind.collections || TabKind.collectionWorkspace => '/collections',
  TabKind.inbox => '/app/inbox',
  TabKind.likes => '/app/likes',
  TabKind.news => '/news',
  TabKind.reports => '/app/reports',
  TabKind.repertoire => '/app/repertoire',
  TabKind.events || TabKind.eventDetail => '/events',
  TabKind.headToHead => '/head-to-head',
  TabKind.sitePage => '/about',
};

/// Parse list/tool routes BEFORE the deep-link parser: `settings`, `hubs` and
/// `search` are reserved words, never broadcast or game ids.
TabKind? desktopWebListKind(Uri uri) {
  if (parseRankingsLocation(uri) != null) return TabKind.rankings;
  if (isPositionSearchLocation(uri)) return TabKind.sitePage;
  final path = '/${uri.pathSegments.where((s) => s.isNotEmpty).join('/')}';
  if (path == '/analysis') {
    if (uri.queryParameters['editor'] == '1') return TabKind.boardEditor;
    return TabKind.board;
  }
  // Settings is /app/settings, the phone's own Settings link
  // (`/app/settings/<section>` opens that section there). The website-era
  // /broadcast/settings and the bare /settings still open it.
  if (path == '/app/settings/board') return TabKind.boardSettings;
  if (path == '/app/settings' ||
      _phoneSettingsSections.any(
        (section) => path == '/app/settings/$section',
      )) {
    return TabKind.settings;
  }
  if (path == '/broadcast/settings' || path == '/settings') {
    return uri.queryParameters['section'] == 'board'
        ? TabKind.boardSettings
        : TabKind.settings;
  }
  return switch (path) {
    '/' || '/home' || '/discovery' => TabKind.tournaments,
    '/broadcast' ||
    '/broadcasts' ||
    '/broadcast/hubs' ||
    '/calendar' ||
    '/events' ||
    '/event' => TabKind.events,
    _ when parseChesscomArchivePath(path) != null => TabKind.events,
    '/games/search' => TabKind.smartGames,
    '/library' || '/databases' || '/folders' || '/books' => TabKind.library,
    '/favorites' => TabKind.favorites,
    '/players' => TabKind.players,
    '/countrymen' => TabKind.countrymen,
    '/how-to-use' => TabKind.howToUse,
    '/watch' => TabKind.watch,
    '/referrals/year-end' => TabKind.referralContest,
    '/app/referrals' => TabKind.referrals,
    '/app/points' => TabKind.points,
    '/account' || '/app/profile' => TabKind.userProfile,
    '/play' => TabKind.play,
    '/collections' => TabKind.collections,
    '/inbox' || '/app/inbox' => TabKind.inbox,
    '/news' || '/app/news' || '/auxnews' || '/app/auxnews' => TabKind.news,
    _
        when path == '/reports' ||
            path.startsWith('/reports/') ||
            path == '/app/reports' ||
            path.startsWith('/app/reports/') =>
      TabKind.reports,
    '/repertoire' || '/app/repertoire' => TabKind.repertoire,
    _ when isHeadToHeadLocation(uri) => TabKind.headToHead,
    _ => null,
  };
}

/// The phone Home page an arrival at [uri] selects: `/discovery` (and the
/// phone's `/app/home/discovery` share form) opens Discovery, Home's other
/// addresses open Today. Null for every other address, which leaves the
/// page Home last showed.
PhoneHomePage? desktopWebHomePage(Uri uri) {
  final path = '/${uri.pathSegments.where((s) => s.isNotEmpty).join('/')}';
  return switch (path) {
    '/discovery' ||
    '/home/discovery' ||
    '/app/home/discovery' => PhoneHomePage.discovery,
    '/' ||
    '/home' ||
    '/home/today' ||
    '/app/home' ||
    '/app/home/today' => PhoneHomePage.today,
    _ => null,
  };
}

/// Whether [uri] is an address the web app no longer has a page for: it
/// lands on Home (Miniatures, `/app/miniatures[/...]` and
/// `/miniatures/<section>`), so the address bar takes the page actually
/// shown instead of keeping the retired address.
bool isRetiredWebLocation(Uri uri) {
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  final root =
      segments.firstOrNull == 'app'
          ? segments.elementAtOrNull(1)
          : segments.firstOrNull;
  return root == 'miniatures' ||
      parseChesscomArchivePath(uri.path)?.detail != null;
}

/// Settings sections the phone opens from `/app/settings/<section>` that
/// have no tab of their own here: they open Settings.
const _phoneSettingsSections = {
  'engine',
  'botvinnik',
  'notifications',
  'customization',
};

/// The address an event opened from Home carries while its canonical
/// `/events/<slug>` address is resolved: the group's broadcast link, the
/// share form the phone opens (`/broadcast/<slug>/<groupId>`) and the
/// website redirects to the event page. It is written with the click, so
/// the address bar never keeps the previous page, and replaced in place
/// (no new history entry) once the catalog answers.
String provisionalEventPath({
  required String groupId,
  required String title,
  EventSection section = EventSection.games,
  String? round,
}) {
  var path = _pathOf(buildDesktopEventShareUrl(id: groupId, title: title));
  if (round != null && section == EventSection.games) {
    path = '$path/round/${Uri.encodeComponent(round)}';
  }
  final tab = switch (section) {
    EventSection.games => null,
    EventSection.about => 'about',
    EventSection.results || EventSection.players => 'standings',
    EventSection.schedule => 'schedule',
    EventSection.news => 'news',
  };
  return tab == null ? path : '$path?tab=$tab';
}

String desktopWebPlayerPath(String name, String identity) {
  return '/player/${playerAddressSlug(name)}/${Uri.encodeComponent(identity)}';
}

String _pathOf(String url) {
  final uri = Uri.parse(url);
  return uri.hasQuery ? '${uri.path}?${uri.query}' : uri.path;
}

/// A single derived dependency graph replaces the old four hand-maintained
/// listeners. Identity and subview changes now update the address as well.
final desktopWebLocationProvider = Provider<String>((ref) {
  final tab = ref.watch(desktopTabsProvider.select((state) => state.active));
  return tab == null ? '/' : _locationOf(ref, tab);
});

/// The address of any open tab, the ones in the background too.
final desktopWebTabLocationProvider = Provider.autoDispose
    .family<String, String>((ref, tabId) {
      final tab = ref.watch(
        desktopTabsProvider.select(
          (state) => state.tabs.where((tab) => tab.id == tabId).firstOrNull,
        ),
      );
      return tab == null ? '/' : _locationOf(ref, tab);
    });

String _locationOf(Ref ref, DesktopTab tab) {
  switch (tab.kind) {
    case TabKind.board:
      final args = ref.watch(
        boardTabGameArgsByTabIdProvider.select(
          (argsByTabId) => argsByTabId[tab.id],
        ),
      );
      // A collection game has no public address (CONTRACT §8): the bar
      // shows /analysis instead.
      final collectionContent =
          args?.accessContext?.isCollectionContent ?? false;
      final url =
          args?.sourceGame != null
              ? buildDesktopGameShareUrl(
                game: args!.sourceGame,
                collectionContent: collectionContent,
              )
              : buildDesktopGameShareUrl(
                gameId: args?.gameId,
                collectionContent: collectionContent,
              );
      final query = <String, String>{
        if (args != null &&
            hasCombinedTournamentSources(
              args.eventGames.map((game) => game.tourId),
            ))
          'combined': '1',
      };
      // A Gamebase game lives outside the broadcast games table: without
      // this marker a reload looks its id up there and finds nothing.
      if (url != null && args != null && _isGamebaseBoard(args)) {
        query['src'] = 'gamebase';
      }
      return Uri(
        path: url == null ? '/analysis' : Uri.parse(url).path,
        queryParameters: query.isEmpty ? null : query,
      ).toString();
    case TabKind.rankings:
      final location = ref.watch(
        rankingsLocationByTabProvider.select((values) => values[tab.id]),
      );
      return rankingsUri(location ?? rankingsHome).toString();
    case TabKind.events:
      final selection = ref.watch(
        eventDirectoryByTabProvider.select((values) => values[tab.id]),
      );
      final globe = ref.watch(
        eventGlobeByTabProvider.select((values) => values[tab.id] ?? false),
      );
      final address = eventDirectoryUri(selection ?? defaultEventDirectory);
      return (globe
              ? address.replace(
                queryParameters: {...address.queryParameters, 'view': 'globe'},
              )
              : address)
          .toString();
    case TabKind.eventDetail:
      final opening = ref.watch(
        eventPreviewByTabProvider.select((values) => values[tab.id]?.opening),
      );
      if (opening != null) {
        final title = ref.read(eventPreviewByTabProvider)[tab.id]?.card.title;
        return provisionalEventPath(
          groupId: opening.groupId,
          title: title == null || title.isEmpty ? tab.title : title,
          section: opening.section,
          round: opening.round,
        );
      }
      final location = ref.watch(
        eventLocationByTabProvider.select((values) => values[tab.id]),
      );
      return location == null
          ? '/events'
          : eventLocationUri(location).toString();
    case TabKind.tournamentDetail:
      final event = ref.watch(tournamentForTabProvider(tab.id));
      if (event == null) return '/broadcast';
      var path = _pathOf(
        buildDesktopEventShareUrl(id: event.id, title: event.title),
      );
      final round = ref.watch(desktopWebRoundByTabIdProvider)[tab.id];
      if (round != null && round.eventId == event.id) {
        path = '$path/round/${Uri.encodeComponent(round.roundId)}';
      }
      final segment = ref.watch(tournamentDetailSegmentByTabIdProvider(tab.id));
      final combined = ref
          .watch(combinedTournamentSelectionProvider)
          .contains(event.id);
      final query = <String, String>{
        if (segment != TournamentDetailSegment.games) 'tab': segment.name,
        if (combined) 'combined': '1',
      };
      return Uri(
        path: path,
        queryParameters: query.isEmpty ? null : query,
      ).toString();
    case TabKind.players:
      final playerId = playerWorkspacePlayerIdFromTab(tab);
      if (playerId == null) return '/players';
      final player = ref.watch(
        playerWorkspaceProvider.select(
          (state) => state.players.where((p) => p.id == playerId).firstOrNull,
        ),
      );
      if (player == null) return '/players';
      return prepareUri(
        player,
        ref.watch(prepareViewByTabIdProvider.select((views) => views[tab.id])),
      ).toString();
    case TabKind.playerProfile:
      final player = ref.watch(playerProfileByTabIdProvider)[tab.id];
      final identity =
          player?.memorialRouteId ??
          player?.fideId?.toString() ??
          player?.gamebasePlayerId;
      if (player == null || identity == null) return '/chess-players';
      final path =
          player.canonicalPath ??
          desktopWebPlayerPath(player.playerName, identity);
      final section =
          ref.watch(playerProfileSectionByTabIdProvider)[tab.id] ??
          (player.memorialRouteId == null
              ? PlayerProfileSection.overview
              : PlayerProfileSection.about);
      if (section == PlayerProfileSection.games) {
        return playerGamesPath(
          '$path/games',
          ref.watch(playerGamesByTabProvider)[tab.id],
        );
      }
      return section == PlayerProfileSection.about &&
              player.memorialRouteId != null
          ? path
          : '$path/${section.name}';
    case TabKind.playerScoreCard:
      final player = ref.watch(playerScoreCardByTabIdProvider)[tab.id];
      final context = ref.watch(playerScoreCardContextByTabIdProvider)[tab.id];
      final event = context?.selectedBroadcast;
      if (player == null) return '/chess-players';
      final id = context?.tourId ?? event?.id;
      if (context?.hasEventContext == true &&
          id != null &&
          id.isNotEmpty &&
          player.fideId != null) {
        return '${_pathOf(buildDesktopEventShareUrl(id: id, title: event?.name ?? id))}/player/${player.fideId}';
      }
      return desktopWebPlayerPath(
        player.name,
        '${player.fideId ?? player.name}',
      );
    case TabKind.teamScoreCard:
      final team = ref.watch(teamScoreCardByTabIdProvider)[tab.id];
      final event = team?.selectedBroadcast;
      if (team == null || event == null) return '/broadcast';
      return '${_pathOf(buildDesktopEventShareUrl(id: event.id, title: event.name))}/team/${Uri.encodeComponent(team.teamName)}';
    case TabKind.news:
      return ref.watch(desktopNewsBrowserPathProvider);
    case TabKind.headToHead:
      return headToHeadPath(
        ref.watch(versusSideProvider(0)),
        ref.watch(versusSideProvider(1)),
      );
    case TabKind.reports:
      return reportsQueryUri(ref.watch(reportsQueryProvider)).toString();
    case TabKind.sitePage:
      final page = sitePageForTab(
        tab,
        ref.watch(desktopSitePageByTabIdProvider),
      );
      return ref
              .watch(
                desktopSitePageLocationByTabIdProvider.select(
                  (locations) => locations[tab.id],
                ),
              )
              ?.toString() ??
          page?.path ??
          '/about';
    case TabKind.inbox:
      final selected = ref.watch(desktopInboxSelectionProvider(tab.id));
      final owner = ref.watch(inboxProvider.select((s) => s.ownerId));
      return selected == null || selected.$1 != owner
          ? '/app/inbox'
          : '/app/inbox/${Uri.encodeComponent(selected.$2)}';
    case TabKind.collectionWorkspace:
      final collection =
          ref.watch(collectionWorkspaceArgsByTabIdProvider)[tab.id];
      if (collection == null) return '/collections';
      final section = ref.watch(collectionWorkspaceSectionProvider(tab.id));
      return Uri(
        pathSegments: ['', 'collections', collection.slug],
        queryParameters: section == null ? null : {'tab': section.name},
      ).toString();
    case TabKind.databaseWorkspace:
      final database = ref.watch(databaseWorkspaceArgsByTabIdProvider)[tab.id];
      if (database == null) return '/databases';
      // Local device paths are never placed in a shareable address.
      return switch (database.source) {
        DatabaseWorkspaceSource.folder =>
          '/databases/${Uri.encodeComponent(database.folderId)}',
        DatabaseWorkspaceSource.twic => () {
          // The advanced search travels with the address so it can be
          // shared and reopened; the name search box does not.
          final query =
              ref
                  .watch(
                    databaseGameSearchByTabIdProvider.select(
                      (searches) => searches[tab.id],
                    ),
                  )
                  ?.toQueryParameters() ??
              const <String, String>{};
          return Uri(
            path: '/databases/twic',
            queryParameters: query.isEmpty ? null : query,
          ).toString();
        }(),
        DatabaseWorkspaceSource.local => '/databases?source=local',
      };
    case TabKind.likes:
      final period = ref.watch(communityLikesPeriodProvider);
      final day = ref.watch(communityLikesDayProvider);
      final section = ref.watch(communityLikesSectionProvider);
      if (section == CommunityLikesSection.about) return '/app/likes';
      final query = <String, String>{
        if (day != null)
          'date':
              '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
        if (section == CommunityLikesSection.players) 'view': 'players',
      };
      return Uri(
        path: '/app/likes/${period.name}',
        queryParameters: query.isEmpty ? null : query,
      ).toString();
    case TabKind.smartGames:
      final type = ref.watch(desktopSmartGamesTypeByTabIdProvider)[tab.id];
      // This provider is the browser address contract. Miniatures is not
      // part of the web app, so a tab still holding it (a restored session
      // from before its removal) reports Home, never the retired route.
      return type?.name == 'miniatures'
          ? '/'
          : Uri(
            path: '/games/search',
            queryParameters: type == null ? null : {'collection': type.name},
          ).toString();
    case TabKind.tournaments:
      final category = ref.watch(selectedGroupCategoryProvider);
      if (category != GroupEventCategory.forYou) {
        return '/?tab=${category.name}';
      }
      // Phone Home's Discovery page has its own address; My Space and
      // Today are Home itself.
      return ref.watch(phoneHomePageProvider) == PhoneHomePage.discovery
          ? '/discovery'
          : '/';
    case TabKind.calendar:
      final detail = ref.watch(desktopCalendarDetailByTabIdProvider)[tab.id];
      if (detail != null) return desktopCalendarEventPath(detail.event);
      final mode = ref.watch(desktopCalendarModeProvider);
      final year = ref.watch(selectedYearProvider);
      final month = ref.watch(selectedMonthProvider);
      return Uri(
        path: '/calendar',
        queryParameters: {
          'mode': mode.name,
          'month': '$year-${month.toString().padLeft(2, '0')}',
        },
      ).toString();
    default:
      return desktopWebBasePath(tab.kind);
  }
}

/// Capture page identity with the history entry. A tab can show several games
/// of the SAME kind, so remembering only its id (or calling goBack once) loses
/// the old game, collection, period or scorecard.
void Function() captureDesktopWebPage(ProviderContainer container) {
  final tabs = container.read(desktopTabsProvider);
  final tab = tabs.active;
  final boards = container.read(boardTabGameArgsByTabIdProvider);
  final sessions = container.read(boardPaneSessionByTabIdProvider);
  final capturedBoardArgs = tab == null ? null : boards[tab.id];
  final rawSession = tab == null ? null : sessions[tab.id];
  final capturedSession =
      rawSession != null &&
              (capturedBoardArgs?.gameId == null ||
                  rawSession.lastAppliedGameId == capturedBoardArgs!.gameId)
          ? rawSession
          : null;
  final events = container.read(tournamentByTabIdProvider);
  final directorySelections = container.read(eventDirectoryByTabProvider);
  final eventGlobes = container.read(eventGlobeByTabProvider);
  final rankings = container.read(rankingsLocationByTabProvider);
  final versus = [
    for (final slot in const [0, 1]) container.read(versusSideProvider(slot)),
  ];
  final newsKey = container.read(desktopNewsSelectedArticleIdProvider);
  final newsArrival = container.read(desktopNewsArrivalLinkProvider);
  final siteLocations = container.read(desktopSitePageLocationByTabIdProvider);
  final eventLocations = container.read(eventLocationByTabProvider);
  final eventPreviews = container.read(eventPreviewByTabProvider);
  final databaseSearches = container.read(databaseGameSearchByTabIdProvider);
  final event = tab == null ? null : events[tab.id];
  final combined =
      event != null &&
      container.read(combinedTournamentSelectionProvider).contains(event.id);
  final players = container.read(playerProfileByTabIdProvider);
  final playerGames = container.read(playerGamesByTabProvider);
  final playerSections = container.read(playerProfileSectionByTabIdProvider);
  final preparePlayers = container.read(playerWorkspacePlayerByTabIdProvider);
  final prepareViews = container.read(prepareViewByTabIdProvider);
  final scorecards = container.read(playerScoreCardByTabIdProvider);
  final scorecardContexts = container.read(
    playerScoreCardContextByTabIdProvider,
  );
  final teams = container.read(teamScoreCardByTabIdProvider);
  final collectionSection =
      tab?.kind == TabKind.collectionWorkspace
          ? container.read(collectionWorkspaceSectionProvider(tab!.id))
          : null;
  final inboxSelection =
      tab?.kind == TabKind.inbox
          ? container.read(desktopInboxSelectionProvider(tab!.id))
          : null;
  final collections = container.read(collectionWorkspaceArgsByTabIdProvider);
  final databases = container.read(databaseWorkspaceArgsByTabIdProvider);
  final smartTypes = container.read(desktopSmartGamesTypeByTabIdProvider);
  final period = container.read(communityLikesPeriodProvider);
  final day = container.read(communityLikesDayProvider);
  final section = container.read(communityLikesSectionProvider);
  final reportQuery = container.read(reportsQueryProvider);
  final category = container.read(selectedGroupCategoryProvider);
  final homePage = container.read(phoneHomePageProvider);
  final calendarMode = container.read(desktopCalendarModeProvider);
  final year = container.read(selectedYearProvider);
  final month = container.read(selectedMonthProvider);
  final round = container.read(userSelectedRoundProvider);
  final scopedRounds = container.read(desktopWebRoundByTabIdProvider);
  final calendarDetails = container.read(desktopCalendarDetailByTabIdProvider);
  final miniatureSection =
      tab == null
          ? null
          : container.read(desktopMiniaturesSectionByTabIdProvider(tab.id));
  final segment =
      tab == null
          ? null
          : container.read(tournamentDetailSegmentByTabIdProvider(tab.id));
  return () {
    if (tab == null) return;
    void restore<T>(
      StateProvider<Map<String, T>> provider,
      Map<String, T> values,
    ) {
      final value = values[tab.id];
      container
          .read(provider.notifier)
          .update(
            (current) =>
                value == null
                    ? ({...current}..remove(tab.id))
                    : {...current, tab.id: value},
          );
    }

    restore(desktopSitePageLocationByTabIdProvider, siteLocations);
    final siteLocation = siteLocations[tab.id];
    if (tab.kind == TabKind.sitePage && siteLocation?.hasFragment == true) {
      container
          .read(desktopSitePageAnchorByTabIdProvider.notifier)
          .update((anchors) => {...anchors, tab.id: siteLocation!.fragment});
    }
    if (tab.kind == TabKind.board) {
      final currentArgs =
          container.read(boardTabGameArgsByTabIdProvider)[tab.id];
      final sameBoard =
          (currentArgs?.gameId ?? currentArgs?.sourceGame?.gameId) ==
              (capturedBoardArgs?.gameId ??
                  capturedBoardArgs?.sourceGame?.gameId) &&
          currentArgs?.gameListSelectedId ==
              capturedBoardArgs?.gameListSelectedId;
      if (!sameBoard) {
        restore(boardTabGameArgsByTabIdProvider, boards);
      }
      if (!(sameBoard && capturedSession == null)) {
        container
            .read(boardPaneSessionByTabIdProvider.notifier)
            .update(
              (current) =>
                  capturedSession == null
                      ? ({...current}..remove(tab.id))
                      : {...current, tab.id: capturedSession},
            );
        if (capturedSession != null) {
          final fen =
              ChessGameNavigatorState(
                game: capturedSession.game,
                movePointer: capturedSession.pointer,
              ).currentFen;
          container
              .read(desktopWebBoardPositionByTabIdProvider.notifier)
              .update(
                (positions) => {
                  ...positions,
                  tab.id: DesktopWebBoardPosition(
                    fen: fen,
                    flipped: capturedSession.flipped,
                  ),
                },
              );
        }
        container
            .read(desktopWebBoardRestorationEpochProvider.notifier)
            .update((epochs) => {...epochs, tab.id: (epochs[tab.id] ?? 0) + 1});
      }
    } else {
      restore(boardTabGameArgsByTabIdProvider, boards);
      restore(boardPaneSessionByTabIdProvider, sessions);
    }
    restore(tournamentByTabIdProvider, events);
    restore(eventDirectoryByTabProvider, directorySelections);
    restore(eventGlobeByTabProvider, eventGlobes);
    restore(eventLocationByTabProvider, eventLocations);
    restore(eventPreviewByTabProvider, eventPreviews);
    restore(databaseGameSearchByTabIdProvider, databaseSearches);
    restore(rankingsLocationByTabProvider, rankings);
    restore(desktopWebRoundByTabIdProvider, scopedRounds);
    restore(playerProfileByTabIdProvider, players);
    restore(playerGamesByTabProvider, playerGames);
    restore(playerProfileSectionByTabIdProvider, playerSections);
    restore(playerWorkspacePlayerByTabIdProvider, preparePlayers);
    restore(prepareViewByTabIdProvider, prepareViews);
    restore(playerScoreCardByTabIdProvider, scorecards);
    restore(playerScoreCardContextByTabIdProvider, scorecardContexts);
    restore(teamScoreCardByTabIdProvider, teams);
    if (tab.kind == TabKind.inbox) {
      container.read(desktopInboxSelectionProvider(tab.id).notifier).state =
          inboxSelection;
    }
    if (tab.kind == TabKind.collectionWorkspace) {
      container
          .read(collectionWorkspaceSectionProvider(tab.id).notifier)
          .state = collectionSection;
    }
    restore(collectionWorkspaceArgsByTabIdProvider, collections);
    restore(databaseWorkspaceArgsByTabIdProvider, databases);
    restore(desktopSmartGamesTypeByTabIdProvider, smartTypes);
    if (tab.kind == TabKind.calendar) {
      final detail = calendarDetails[tab.id];
      container
          .read(desktopCalendarDetailByTabIdProvider.notifier)
          .update(
            (current) =>
                detail == null
                    ? ({...current}..remove(tab.id))
                    : {...current, tab.id: detail},
          );
    }
    if (tab.kind == TabKind.news) {
      container.read(desktopNewsArrivalLinkProvider.notifier).state =
          newsArrival;
      container.read(desktopNewsSelectedArticleIdProvider.notifier).state =
          newsKey;
    }
    if (tab.kind == TabKind.likes) {
      container.read(communityLikesPeriodProvider.notifier).state = period;
      container.read(communityLikesDayProvider.notifier).state = day;
      container.read(communityLikesSectionProvider.notifier).state = section;
    }
    if (tab.kind == TabKind.reports) {
      container.read(reportsQueryProvider.notifier).state = reportQuery;
    }
    if (tab.kind == TabKind.headToHead) {
      for (final (slot, side) in versus.indexed) {
        container.read(versusSideProvider(slot).notifier).state = side;
      }
    }
    if (tab.kind == TabKind.tournaments) {
      container.read(selectedGroupCategoryProvider.notifier).state = category;
      container.read(phoneHomePageProvider.notifier).state = homePage;
    }
    if (tab.kind == TabKind.calendar) {
      container.read(desktopCalendarModeProvider.notifier).state = calendarMode;
      container.read(selectedYearProvider.notifier).state = year;
      container.read(selectedMonthProvider.notifier).state = month;
    }
    if (tab.kind == TabKind.tournamentDetail) {
      container.read(userSelectedRoundProvider.notifier).state = round;
      if (event != null) {
        // Apply synchronously before history snapshots the restored page.
        container
            .read(combinedTournamentSelectionProvider.notifier)
            .select(event.id, combined);
      }
    }
    if (miniatureSection != null) {
      container
          .read(desktopMiniaturesSectionByTabIdProvider(tab.id).notifier)
          .state = miniatureSection;
    }
    if (segment != null) {
      container
          .read(tournamentDetailSegmentByTabIdProvider(tab.id).notifier)
          .state = segment;
    }
    container
        .read(desktopTabsProvider.notifier)
        .restoreBrowserRoute(tab.id, tab.route);
  };
}

/// A board opened as Gamebase content (a Gamebase list, database or a
/// `src=gamebase` link). Decided by how the board was opened, not by the
/// game's source alone: a Gamebase row opened for free elsewhere (today's
/// Likes) must not reload behind the Gamebase gate. Gamebase ids are UUIDs;
/// broadcast game ids never are.
bool _isGamebaseBoard(BoardTabGameArgs args) {
  final access = args.accessContext;
  if (access == null) return false;
  if (access.feature != DesktopFeature.gamebase &&
      access.origin != DesktopDiscoveryOrigin.gamebase) {
    return false;
  }
  final id = (args.sourceGame?.gameId ?? args.gameId)?.trim() ?? '';
  return _gamebaseIdPattern.hasMatch(id);
}

final RegExp _gamebaseIdPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

String? _broadcastPathId(Uri uri) {
  final segments = uri.pathSegments;
  if (segments.length >= 3 && segments.first == 'broadcast') {
    return segments[2];
  }
  return null;
}

String? _playerPathIdentity(Uri uri) {
  final segments = uri.pathSegments;
  if (segments.length >= 3 && segments.first == 'player') {
    return segments[2];
  }
  return null;
}

String? _collectionPathSlug(Uri uri) {
  final segments = uri.pathSegments;
  if (segments.length == 2 && segments.first == 'collections') {
    return segments[1];
  }
  return null;
}

/// Gives the next in-tab address change its own browser Back entry, even
/// where [shouldReplaceWebHistoryEntry] would refine the page in place. The
/// URL sync clears it on its next pass.
///
/// Phone Home's Discovery › Tournaments sets it: on a phone the category
/// list replaces Home, so Back must return to Discovery, as it does from
/// every other Discovery tile. Desktop category tabs still replace.
final desktopWebPushNextLocationProvider = StateProvider<bool>((_) => false);

/// Whether an in-tab URL change refines the current page in place
/// (`history.replaceState`) rather than pushing a new browser Back entry.
///
/// Genuine page/entity transitions (opening another game, event, broadcast,
/// player, collection, article, rankings page, or position search) push;
/// in-page tabs, rounds, filters, dates, periods, paging, and anchors replace.
bool shouldReplaceWebHistoryEntry({
  required TabKind? previousKind,
  required TabKind? nextKind,
  required String previousPath,
  required String nextPath,
  required ({String? game, String? selection})? previousBoard,
  required ({String? game, String? selection})? nextBoard,
}) {
  final prevUri = Uri.parse(previousPath);
  final nextUri = Uri.parse(nextPath);
  final previousNews = NewsLink.fromAppLocation(prevUri);
  final nextNews = NewsLink.fromAppLocation(nextUri);
  if (previousNews?.key != null && previousNews?.key == nextNews?.key) {
    return true;
  }
  if (previousKind == null || previousKind != nextKind) {
    return false;
  }
  return switch (nextKind!) {
    TabKind.board => previousBoard != null && previousBoard == nextBoard,
    TabKind.tournaments => true,
    TabKind.events =>
      legacyEventDirectory(prevUri) != null &&
          legacyEventDirectory(nextUri) != null,
    TabKind.eventDetail => () {
      final prevEvent = parseEventLocation(prevUri);
      final nextEvent = parseEventLocation(nextUri);
      // Another edition of a series is another event. An address without one
      // that gains it is the same page naming its edition.
      return prevEvent != null &&
          nextEvent != null &&
          prevEvent.slug == nextEvent.slug &&
          (prevEvent.edition == null || prevEvent.edition == nextEvent.edition);
    }(),
    TabKind.tournamentDetail => () {
      final prevId = _broadcastPathId(prevUri);
      final nextId = _broadcastPathId(nextUri);
      return prevId != null && prevId == nextId;
    }(),
    TabKind.playerProfile => () {
      final prevPlayer = _playerPathIdentity(prevUri);
      final nextPlayer = _playerPathIdentity(nextUri);
      return prevPlayer != null && prevPlayer == nextPlayer;
    }(),
    // Opening a player and switching their tabs are steps; filters refine.
    TabKind.players => () {
      final prevPrepare = parsePrepareLocation(prevUri);
      final nextPrepare = parsePrepareLocation(nextUri);
      return prevPrepare != null &&
          nextPrepare != null &&
          prevPrepare.fideId == nextPrepare.fideId &&
          (prevPrepare.tab ?? PrepareTab.overview) ==
              (nextPrepare.tab ?? PrepareTab.overview);
    }(),
    TabKind.rankings => () {
      final prevRankings = parseRankingsLocation(prevUri);
      final nextRankings = parseRankingsLocation(nextUri);
      return prevRankings != null &&
          nextRankings != null &&
          prevRankings.page == nextRankings.page &&
          prevRankings.slug == nextRankings.slug;
    }(),
    TabKind.collectionWorkspace => () {
      final prevSlug = _collectionPathSlug(prevUri);
      final nextSlug = _collectionPathSlug(nextUri);
      return prevSlug != null && prevSlug == nextSlug;
    }(),
    TabKind.likes => true,
    TabKind.reports => true,
    TabKind.databaseWorkspace => prevUri.path == nextUri.path,
    TabKind.smartGames =>
      prevUri.path == '/games/search' && nextUri.path == '/games/search',
    TabKind.calendar =>
      prevUri.path == '/calendar' && nextUri.path == '/calendar',
    // Another matchup is another page.
    TabKind.headToHead => prevUri.path == nextUri.path,
    TabKind.inbox =>
      prevUri.pathSegments.length == 3 &&
          nextUri.pathSegments.length == 3 &&
          prevUri.pathSegments[0] == 'app' &&
          prevUri.pathSegments[1] == 'inbox' &&
          nextUri.pathSegments[0] == 'app' &&
          nextUri.pathSegments[1] == 'inbox',
    TabKind.sitePage => () {
      if (isPositionSearchLocation(prevUri) &&
          isPositionSearchLocation(nextUri)) {
        return false;
      }
      if (SitePage.ofPath(prevUri.path) == SitePage.creators &&
          SitePage.ofPath(nextUri.path) == SitePage.creators) {
        return true;
      }
      return prevUri.path == nextUri.path;
    }(),
    TabKind.news ||
    TabKind.playerScoreCard ||
    TabKind.teamScoreCard ||
    TabKind.library ||
    TabKind.favorites ||
    TabKind.countrymen ||
    TabKind.settings ||
    TabKind.howToUse ||
    TabKind.boardEditor ||
    TabKind.watch ||
    TabKind.referralContest ||
    TabKind.referrals ||
    TabKind.points ||
    TabKind.userProfile ||
    TabKind.boardSettings ||
    TabKind.play ||
    TabKind.collections ||
    TabKind.repertoire => false,
  };
}
