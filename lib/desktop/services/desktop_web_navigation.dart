import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/desktop/services/friend_attribution.dart';

import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:chessever/desktop/events/web_event_filters.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';

import 'package:chessever/desktop/panes/repertoire_pane.dart'
    show RepertoireFocusRequest, repertoireFocusRequestProvider;
import 'package:chessever/desktop/position_search/position_search_location.dart';
import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/chesscom_archive_feed.dart';
import 'package:chessever/desktop/events/desktop_events.dart';

import 'package:chessever/desktop/head_to_head/featured_matchups.dart';
import 'package:chessever/desktop/head_to_head/versus_provider.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/news/news_providers.dart'
    show
        DesktopNewsFeed,
        desktopNewsArrivalLinkProvider,
        desktopNewsFeedProvider,
        desktopNewsSelectedArticleIdProvider;
import 'package:chessever/desktop/services/mac_app_store.dart';
import 'package:chessever/desktop/services/microsoft_store.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/site_page_state.dart';
import 'package:chessever/desktop/site_pages/store_edition_pages.dart';
import 'package:chessever/desktop/reports/reports_providers.dart'
    show reportsQueryProvider;
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/desktop_app.dart'
    show desktopRootNavigatorKey;
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:chessever/repository/gamebase/gamebase_repository.dart'
    show MiniatureGamesFilter;
import 'package:chessever/chat/botvinnik_provider.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/state/board_focus_mode.dart';
import 'package:chessever/desktop/state/player_workspace.dart';
import 'package:chessever/desktop/state/prepare_location.dart';
import 'package:chessever/desktop/panes/collections_pane.dart';
import 'package:chessever/desktop/services/collections_reader.dart';
import 'package:country_picker/country_picker.dart';
import 'package:chessever/utils/country_utils.dart';
import 'package:chessever/providers/country_dropdown_provider.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_mode_provider.dart';
import 'package:chessever/desktop/services/likes/community_likes_link.dart';
import 'package:chessever/desktop/services/desktop_attachment_location.dart';
import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/state/library_destination.dart';
import 'package:chessever/desktop/services/editorial/inbox_provider.dart';
import 'package:chessever/desktop/widgets/library/my_likes/my_likes_view.dart'
    show kMyLikesDestinationId;
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/desktop_pane_navigation.dart';
import 'package:chessever/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever/desktop/services/desktop_explorer_link.dart';
import 'package:chessever/desktop/widgets/collections/collection_actions.dart';
import 'package:chessever/desktop/state/combined_tournament.dart';
import 'package:chessever/desktop/state/community_likes_providers.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:dartchess/dartchess.dart';
import 'package:chessever/desktop/state/active_board_game.dart';
import 'package:chessever/desktop/state/desktop_web_board_position.dart';
import 'package:chessever/screens/board_editor/board_editor_state.dart';
import 'package:chessever/desktop/panes/library_pane.dart';
import 'package:chessever/desktop/services/desktop_deep_link_router.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/database_game_search.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/screens/group_event/group_event_screen.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_app_bar_provider.dart';

/// Cold-launch OS links can arrive before sign-in restoration and before a
/// navigator exists. Drain in order once the main shell has rendered. Both
/// command-line arguments and app_links can deliver the same launch.
final desktopAttachmentDeliveryProvider = Provider<DesktopAttachmentDelivery>(
  (ref) => DesktopAttachmentDelivery(
    (uri) => openDesktopAttachment(uri, ref.container, directEntry: true),
  ),
);

class DesktopAttachmentDelivery {
  DesktopAttachmentDelivery(this._open);
  final Future<bool> Function(Uri) _open;
  final _ready = Completer<void>();
  Future<void> _tail = Future.value();
  Uri? _previous;
  DateTime? _previousAt;

  void ready() {
    if (!_ready.isCompleted) _ready.complete();
  }

  Future<void> deliver(Uri uri) {
    final now = DateTime.now();
    if (_previous == uri &&
        now.difference(_previousAt!) < const Duration(seconds: 2)) {
      return _tail;
    }
    _previous = uri;
    _previousAt = now;
    final next = _tail.then((_) async {
      await _ready.future;
      await _open(uri);
    });
    // One failed open must not strand the next valid attachment.
    _tail = next.catchError((Object _, StackTrace _) {});
    return next;
  }

  Future<void> _files = Future.value();

  /// Opens files from the system once the shell can show a message or ask
  /// something, one delivery after the other: a second one used to cancel the
  /// first. Apart from the links, which a long import must not hold up.
  Future<void> deliverFiles(Future<void> Function() open) {
    final next = _files.then((_) async {
      await _ready.future;
      await open();
    });
    _files = next.catchError((Object _, StackTrace _) {});
    return next;
  }
}

/// Resolves incoming browser URLs without depending on browser APIs, so the
/// same route contract can be exercised by native unit tests.
Future<bool> openDesktopWebLocation(
  Uri current,
  ProviderContainer container, {
  bool directEntry = false,
  Future<bool> Function(Uri) openWebsite = launchDesktopAttachmentWebsite,
}) async {
  // Mirror the Worker for in-app history and restored browser links.
  if ((current.path == '/broadcast' || current.path == '/broadcast/') &&
      !const {
        'filter',
        'date',
        'month',
        'page',
        'q',
      }.any(current.queryParameters.containsKey)) {
    final query = Map.of(current.queryParameters);
    if (const {'current', 'past', 'upcoming'}.contains(query['status'])) {
      query['tab'] = query.remove('status')!;
    }
    query.putIfAbsent('tab', () => 'current');
    current = current.replace(path: '/', queryParameters: query);
  }
  // Browser history can carry a relative URL, or the deployment's own host.
  // Only interpret its path here. External ingress validates the origin below.
  final attachment = desktopAttachmentLocation(
    Uri.https('app.chessever.com', '/').resolveUri(
      Uri(
        path: current.path,
        query: current.hasQuery ? current.query : null,
        // Kept so `#section` links reach the page they name.
        fragment: current.hasFragment ? current.fragment : null,
      ),
    ),
  );
  if (attachment != null) {
    return _openLocation(
      attachment,
      container,
      true,
      openWebsite,
      directEntry: directEntry,
    );
  }
  return _openWorkspaceLocation(
    current,
    container,
    browserNavigation: true,
    directEntry: directEntry,
  );
}

/// Single entry point for OS delivery, launch arguments and Inbox attachments.
Future<bool> openDesktopAttachment(
  Uri uri,
  ProviderContainer container, {
  bool browserNavigation = false,
  bool directEntry = false,
  Future<bool> Function(Uri) openWebsite = launchDesktopAttachmentWebsite,
}) async {
  final link = desktopAttachmentLocation(uri);
  if (link == null) return false;
  return _openLocation(
    link,
    container,
    browserNavigation,
    openWebsite,
    directEntry: directEntry,
  );
}

Future<bool> _openLocation(
  DesktopAttachment link,
  ProviderContainer container,
  bool browserNavigation,
  Future<bool> Function(Uri) openWebsite, {
  required bool directEntry,
}) async {
  try {
    final opened =
        link.website
            ? await openWebsite(link.location)
            : await _openWorkspaceLocation(
              link.location,
              container,
              browserNavigation: browserNavigation,
              directEntry: directEntry,
            );
    if (opened) return true;
  } on Exception {
    // The linked row, backing service or browser may be unavailable.
  }
  final context = desktopRootNavigatorKey.currentContext;
  if (context != null && context.mounted) {
    // The store edition has no website to hand this page to.
    if (!kIsWeb && isMacAppStore && link.website) {
      showStoreEditionNoPage(context);
      return false;
    }
    showDesktopToast(
      context,
      "Couldn't open the link. Please try again.",
      error: true,
    );
  }
  return false;
}

/// The addresses of the retired edition and player records: an edition opens
/// its event's results, a player their profile. A record that no longer resolves
/// opens the Chess.com list or leaderboard it belonged to.
Future<bool> _openChesscomRecord(
  ChesscomArchiveView view,
  String id,
  ProviderContainer container, {
  required bool browserNavigation,
}) async {
  final Uri target;
  if (view == ChesscomArchiveView.edition) {
    final series = chesscomEditionSeries(id);
    target =
        chesscomEventSeries.contains(series)
            ? Uri(
              path: '/events/$series/results',
              queryParameters: {'edition': id},
            )
            : Uri.parse(
              chesscomArchivePath(ChesscomArchiveView.results, series),
            );
  } else {
    ChesscomAward? player;
    try {
      final archive = await container.read(chesscomArchiveProvider.future);
      player =
          archive.editions
              .expand((edition) => edition.awards)
              .where((award) => award.id == id && award.fideId != null)
              .firstOrNull;
    } on Object {
      // The leaderboard has its own retry.
    }
    final fideId = int.tryParse(player?.fideId ?? '');
    if (player != null && fideId != null) {
      openPlayerProfileFromContainer(
        container,
        PlayerProfileArgs(
          playerName: player.name,
          fideId: fideId,
          title: player.title,
          federation: player.federation,
        ),
      );
      return true;
    }
    target = Uri(
      path: chesscomArchivePath(ChesscomArchiveView.earnings),
      queryParameters: {'q': id.replaceAll('-', ' ')},
    );
  }
  return _openWorkspaceLocation(
    target,
    container,
    browserNavigation: browserNavigation,
  );
}

Future<bool> _openWorkspaceLocation(
  Uri current,
  ProviderContainer container, {
  bool directEntry = false,
  required bool browserNavigation,
}) async {
  if (!browserNavigation && FriendAttribution.capture(current)) {
    container.read(desktopTabsProvider.notifier).open(TabKind.userProfile);
    return true;
  }
  final segments = current.pathSegments;
  if (parseRankingsLocation(current) case final rankings?) {
    openRankingsLocation(container, rankings);
    return true;
  }
  final filters = browserNavigation ? webEventFilters(current) : null;
  if (filters != null) {
    final tab = container
        .read(desktopTabsProvider.notifier)
        .open(TabKind.tournaments);
    container
        .read(selectedGroupCategoryProvider.notifier)
        .state = switch (current.queryParameters['tab']) {
      'past' => GroupEventCategory.past,
      'upcoming' => GroupEventCategory.upcoming,
      _ => GroupEventCategory.current,
    };
    if (container.read(webVisitorProvider)) {
      final context = desktopRootNavigatorKey.currentState?.overlay?.context;
      if (context == null ||
          !await requestVisitorGate(context, VisitorGateAction.filterEvents) ||
          container.read(desktopTabsProvider).activeId != tab) {
        return true;
      }
    }
    container.read(currentPastAppliedFilterProvider.notifier).state =
        filters.filters;
    container.read(eventVideoOnlyProvider.notifier).state = filters.video;
    return true;
  }
  if (parseChesscomArchivePath(current.path) case (
    :final view,
    detail: final id?,
    series: _,
  )) {
    return _openChesscomRecord(
      view,
      id,
      container,
      browserNavigation: browserNavigation,
    );
  }
  if (legacyEventDirectory(current) case final selection?) {
    final id = container
        .read(desktopTabsProvider.notifier)
        .open(TabKind.events);
    container
        .read(eventDirectoryByTabProvider.notifier)
        .update((values) => {...values, id: selection});
    container
        .read(eventGlobeByTabProvider.notifier)
        .update(
          (values) => {
            ...values,
            id: current.queryParameters['view'] == 'globe',
          },
        );
    return true;
  }
  if (segments.firstOrNull == 'calendar' && segments.length == 3) {
    final location =
        await _resolveLegacyEvent(current, container) ??
        calendarEventFallback(current);
    if (location == null) return false;
    openEventLocation(container, location);
    return true;
  }
  if (desktopWebListKind(current) == TabKind.howToUse) {
    container.read(desktopHelpRequestedProvider.notifier).state = true;
    return true;
  }
  final path = current.path;
  // Handle the form before generic board FEN validation so an invalid
  // search stays editable. Reuse only its own tab, keeping Smart Games,
  // other site pages and any analysis board intact.
  if (isPositionSearchLocation(current)) {
    final tabs = container.read(desktopTabsProvider.notifier);
    final locations = container.read(
      desktopSitePageLocationByTabIdProvider.notifier,
    );
    final existing =
        container
            .read(desktopTabsProvider)
            .tabs
            .where(
              (tab) =>
                  tab.kind == TabKind.sitePage &&
                  isPositionSearchLocation(locations.state[tab.id]),
            )
            .firstOrNull;
    final id =
        existing?.id ??
        tabs.open(
          TabKind.sitePage,
          title: 'Position search',
          reuseExisting: false,
        );
    locations.state = {
      ...locations.state,
      id: positionSearchUri(
        current.queryParameters['fen']!,
        referral: current.queryParameters['referral'],
      ),
    };
    if (existing != null) tabs.activate(id);
    return true;
  }
  final appSegments =
      segments.firstOrNull == 'app' ? segments.sublist(1) : segments;
  if (appSegments.firstOrNull case 'news' || 'auxnews') {
    // `/news[/partners/<source>]/<id>[/<slug>]` and `/auxnews/<id>[/<slug>]`:
    // a News article opens in the reader; a bare `/news` opens the list.
    // Auxiliary News is not offered in the app, so `/auxnews` and its
    // articles open the News list.
    final link = NewsLink.fromAppLocation(current);
    if (link == null) return false;
    final key = link.key;
    container.read(desktopTabsProvider.notifier).open(TabKind.news);
    container.read(desktopNewsFeedProvider.notifier).state =
        DesktopNewsFeed.main;
    container.read(desktopNewsArrivalLinkProvider.notifier).state = link;
    container.read(desktopNewsSelectedArticleIdProvider.notifier).state =
        key == null || DesktopNewsFeed.shownOfKey(key) == null ? null : key;
    return true;
  }
  if (SitePage.ofPath(path) case final linked?) {
    final page =
        kIsWeb
            ? linked
            : isMacAppStore
            ? storeEditionPage(linked)
            : isMicrosoftStore
            ? microsoftStorePage(linked)
            : linked;
    final tabId = openSitePage(
      container.read(desktopSitePageByTabIdProvider.notifier),
      container.read(desktopTabsProvider.notifier),
      container.read(desktopTabsProvider).tabs,
      page,
    );
    final pageUri = Uri(
      path:
          page != linked
              ? page.path
              : path.endsWith('/')
              ? path.substring(0, path.length - 1)
              : path,
      query: current.hasQuery ? current.query : null,
      fragment: current.hasFragment ? current.fragment : null,
    );
    container
        .read(desktopSitePageLocationByTabIdProvider.notifier)
        .update((locations) => {...locations, tabId: pageUri});
    // `#section` lands on that heading once the page is laid out.
    final anchor = current.hasFragment ? current.fragment : null;
    final anchors = container.read(
      desktopSitePageAnchorByTabIdProvider.notifier,
    );
    anchors.state = {
      for (final entry in anchors.state.entries)
        if (entry.key != tabId) entry.key: entry.value,
      if (anchor != null && anchor.isNotEmpty) tabId: anchor,
    };
    return true;
  }
  if (isHeadToHeadLocation(current)) {
    container.read(desktopTabsProvider.notifier).open(TabKind.headToHead);
    // A famous matchup has an address of its own. Any other two sides are
    // picked on the page and kept for the visit.
    if (featuredMatchupAt(current) case final matchup?) {
      unawaited(showFeaturedMatchup(container, matchup));
    }
    return true;
  }
  if (segments.firstOrNull == 'events' || segments.firstOrNull == 'event') {
    final eventUri =
        segments.first == 'event'
            ? current.replace(pathSegments: ['', 'events', ...segments.skip(1)])
            : current;
    final location = parseEventLocation(eventUri);
    if (location == null) return false;
    openEventLocation(container, location);
    return true;
  }
  if (appSegments.firstOrNull == 'repertoire') {
    // `?position=<four-field key>` or `?eco=<code>` names one saved entry,
    // as a Repertoire push does on the phone (`position_key`, `eco_code`).
    String? query(String key) {
      final value = current.queryParameters[key]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    final position = query('position') ?? query('position_key');
    final eco = query('eco') ?? query('eco_code');
    if (position != null || eco != null) {
      container
          .read(repertoireFocusRequestProvider.notifier)
          .state = RepertoireFocusRequest(positionKey: position, ecoCode: eco);
    }
    container.read(desktopTabsProvider.notifier).open(TabKind.repertoire);
    return true;
  }
  if (appSegments.firstOrNull == 'reports') {
    // The shared form: `/app/reports[/<type|all>][?q&player&color&result&tc…]`.
    // Unknown or retired types open All; each query key validates on its own.
    container.read(reportsQueryProvider.notifier).state = parseReportsQuery(
      current,
    );
    container.read(desktopTabsProvider.notifier).open(TabKind.reports);
    return true;
  }
  if (segments.length == 2 && segments.first == 'smart-events') {
    final preset = desktopLinkedSmartPreset(segments[1]);
    if (preset == null) return false;
    final tabId = container.read(desktopSmartEventOpenerProvider).open(preset);
    container.read(desktopSmartEventViewProvider(tabId).notifier).state =
        DesktopSmartEventView.values
            .where((view) => view.name == current.queryParameters['tab'])
            .firstOrNull ??
        DesktopSmartEventView.games;
    return true;
  }
  if (parsePrepareLocation(current) case final link?) {
    final workspace = container.read(playerWorkspaceProvider.notifier);
    await workspace.rosterReady;
    final state = container.read(playerWorkspaceProvider);
    final fideId = link.fideId;
    final selected = state.selectedPlayer;
    final player =
        fideId != null
            ? state.playerForFideId(fideId)
            : selected != null && preparePublicPlayer(selected) == null
            ? selected
            : null;
    if (player == null) {
      // Not saved here: a shared link opens the public player. It never adds
      // a player to the reader's own list, which their plan may limit.
      return _openWorkspaceLocation(
        Uri(
          path:
              fideId == null
                  ? '/players'
                  : '/player/${link.slug}/$fideId'
                      '${link.tab == PrepareTab.games ? '/games' : ''}',
        ),
        container,
        browserNavigation: browserNavigation,
      );
    }
    final tabId = openPlayerWorkspaceTabFromContainer(container, player);
    updatePrepareView(
      container.read(prepareViewByTabIdProvider.notifier),
      tabId,
      player.id,
      (_) => PrepareView(
        playerId: player.id,
        tab: link.tab,
        // A source this browser does not have falls back to the default.
        source:
            prepareSourceKeys(player)[link.source] == null ? null : link.source,
        window: link.window,
        timeControl: link.timeControl,
      ),
    );
    return true;
  }
  if (segments.length == 2 && segments.first == 'my-prep') {
    final workspace = container.read(playerWorkspaceProvider.notifier);
    await workspace.rosterReady;
    final player =
        container
            .read(playerWorkspaceProvider)
            .players
            .where((p) => p.id == segments[1])
            .firstOrNull;
    if (player == null) return false;
    final tabId = openPlayerWorkspaceTabFromContainer(container, player);
    updatePrepareView(
      container.read(prepareViewByTabIdProvider.notifier),
      tabId,
      player.id,
      (view) => view.withTab(switch (current.queryParameters['tab']) {
        'games' => PrepareTab.games,
        'build-tree' => PrepareTab.buildTree,
        _ => PrepareTab.overview,
      }),
    );
    return true;
  }
  if (segments.length == 2 && segments.first == 'collection-authors') {
    final id = segments[1];
    final reader = container.read(collectionsReaderProvider);
    final page = await reader
        .searchAuthors(CollectionSearchQuery(authorId: id), 0)
        .timeout(const Duration(seconds: 12));
    final author = page.items.where((item) => item.id == id).firstOrNull;
    if (author == null) return false;
    container.read(collectionsCatalogRequestProvider.notifier).state = null;
    container.read(collectionsAuthorRequestProvider.notifier).state = author;
    container.read(desktopTabsProvider.notifier).open(TabKind.collections);
    return true;
  }
  if (path == '/search') {
    container.read(desktopSearchRequestedProvider.notifier).state = true;
    return true;
  }
  if (path == '/botvinnik') {
    if (!ChatApi.buildEnabled ||
        !await container.read(botvinnikEnabledProvider.future)) {
      return false;
    }
    container.read(boardFocusModeProvider.notifier).state = false;
    container.read(botvinnikDockProvider.notifier).open();
    return true;
  }
  if (path == '/collections') {
    container.read(collectionsAuthorRequestProvider.notifier).state = null;
    container.read(collectionsCatalogRequestProvider.notifier).state =
        current.queryParameters['tab'] ?? 'collections';
  }
  if (path == '/players') {
    final tabs = container.read(desktopTabsProvider.notifier);
    for (final tab in container.read(desktopTabsProvider).tabs) {
      if (tab.kind == TabKind.players &&
          playerWorkspacePlayerIdFromTab(tab) == null) {
        tabs.activate(tab.id);
        return true;
      }
    }
    tabs.open(TabKind.players, reuseExisting: false);
    return true;
  }
  if (path == '/my-likes' || desktopWebListKind(current) == TabKind.library) {
    openLibraryDestination(
      container.read,
      path == '/my-likes' ? kMyLikesDestinationId : null,
    );
    return true;
  }
  if (path == '/app/inbox' ||
      (segments.length == 3 &&
          segments[0] == 'app' &&
          segments[1] == 'inbox')) {
    final id = container.read(desktopTabsProvider.notifier).open(TabKind.inbox);
    final owner =
        segments.length == 3 ? container.read(inboxProvider).ownerId : null;
    container.read(desktopInboxSelectionProvider(id).notifier).state =
        segments.length == 3 ? (owner, segments.last) : null;
    return true;
  }
  if (segments.firstOrNull == 'countrymen') {
    final code = current.queryParameters['country'];
    if (code != null) {
      final country = CountryService().findByCode(
        CountryUtils.toIso2Code(code.toUpperCase()),
      );
      if (country == null) return false;
      container.read(temporaryCountryProvider.notifier).state = country;
    }
    final hold = container.listen(selectedCountrymenModeProvider, (_, _) {});
    unawaited(WidgetsBinding.instance.endOfFrame.then((_) => hold.close()));
    container
        .read(selectedCountrymenModeProvider.notifier)
        .state = switch (segments.elementAtOrNull(1)) {
      'events' => CountrymenScreenMode.events,
      'rankings' => CountrymenScreenMode.players,
      _ => CountrymenScreenMode.games,
    };
    container.read(desktopTabsProvider.notifier).open(TabKind.countrymen);
    return true;
  }
  if (path == '/favorites/games' || path == '/favorites/list') {
    final hold = container.listen(selectedFavoritesModeProvider, (_, _) {});
    unawaited(WidgetsBinding.instance.endOfFrame.then((_) => hold.close()));
    container.read(selectedFavoritesModeProvider.notifier).state =
        path.endsWith('/games')
            ? FavoritesScreenMode.games
            : FavoritesScreenMode.favorites;
    container.read(desktopTabsProvider.notifier).open(TabKind.favorites);
    return true;
  }
  if (path == '/app/likes/players' || path == '/app/likes/games') {
    openCommunityLikesLink(
      CommunityLikesLink(
        section:
            path.endsWith('/players')
                ? CommunityLikesSection.players
                : CommunityLikesSection.games,
      ),
      container,
    );
    return true;
  }
  // The opening pages' Play from here. A line that cannot be read still opens
  // the Play page below.
  if (path == '/play' &&
      (current.queryParameters.containsKey('moves') ||
          current.queryParameters.containsKey('fen')) &&
      openDesktopExplorerLink(current, container)) {
    return true;
  }
  if (path == '/explorer' ||
      path == '/positions' ||
      (path == '/analysis' && current.queryParameters['explorer'] == '1') ||
      segments.firstOrNull == 'openings') {
    return openDesktopExplorerLink(current, container);
  }
  if (path == '/app/likes' || path == '/likes' || path == '/app/likes/about') {
    container.read(desktopTabsProvider.notifier).open(TabKind.likes);
    container.read(communityLikesSectionProvider.notifier).state =
        CommunityLikesSection.about;
    return true;
  }
  final isAnalysis = segments.isNotEmpty && segments.first == 'analysis';
  final kind =
      isAnalysis
          ? desktopWebListKind(current.replace(path: '/analysis'))
          : desktopWebListKind(current);
  String? fen = current.queryParameters['fen'];
  if (isAnalysis && fen == null && segments.length > 1) {
    final ranks = segments.sublist(
      const ['standard', 'fromPosition'].contains(segments[1]) ? 2 : 1,
    );
    if (ranks.isNotEmpty) fen = ranks.join('/');
  }
  fen = fen?.replaceAll(RegExp(r'[_+\s]+'), ' ').trim();
  if (fen != null) {
    if (fen.isEmpty || fen.length > 200) return false;
    try {
      Chess.fromSetup(Setup.parseFen(fen), ignoreImpossibleCheck: true);
    } catch (_) {
      return false;
    }
  }
  final rawPly = int.tryParse(current.queryParameters['ply'] ?? '');
  final ply = rawPly != null && rawPly >= 0 && rawPly <= 100000 ? rawPly : null;
  final flipped =
      const ['1', 'true'].contains(current.queryParameters['flip']) ||
      current.queryParameters['pov'] == 'black' ||
      current.queryParameters['color'] == 'black';
  void requestPosition(String id) {
    if (ply == null && fen == null && !flipped) return;
    container
        .read(desktopWebBoardPositionByTabIdProvider.notifier)
        .update(
          (positions) => {
            ...positions,
            id: DesktopWebBoardPosition(ply: ply, fen: fen, flipped: flipped),
          },
        );
  }

  if (kind != null) {
    if (browserNavigation &&
        kind == TabKind.smartGames &&
        current.queryParameters['collection'] ==
            PremiumGamesType.miniatures.name) {
      // The Miniatures collection is not part of the web app; a shared
      // search address naming it lands on Home, like the old route above.
      container.read(desktopTabsProvider.notifier).open(TabKind.tournaments);
      return true;
    }
    final tabs = container.read(desktopTabsProvider.notifier);
    final String id;
    if ((kind == TabKind.board && fen == null && ply == null && !flipped) ||
        kind == TabKind.play) {
      openDesktopPaneFromContainer(
        container,
        kind == TabKind.board ? DesktopPane.board : DesktopPane.play,
      );
      id = container.read(desktopTabsProvider).activeId!;
    } else {
      // Opening a shared position must preserve an existing game or scratch board.
      id = tabs.open(kind, reuseExisting: kind != TabKind.board);
    }
    if (kind == TabKind.board) {
      if (fen != null) {
        container
            .read(boardTabGameArgsByTabIdProvider.notifier)
            .update(
              (games) => {
                ...games,
                id: BoardTabGameArgs(
                  pgn: '[SetUp "1"]\n[FEN "$fen"]\n\n*',
                  label: 'Analysis',
                  whiteName: 'White',
                  blackName: 'Black',
                  fenSeed: fen,
                  initialFen: fen,
                  initialBoardFlipped: flipped,
                ),
              },
            );
      }
      requestPosition(id);
    } else if (kind == TabKind.boardEditor && fen != null) {
      container.read(boardEditorProvider.notifier).loadFen(fen);
    }
    if (kind == TabKind.smartGames) {
      final name = current.queryParameters['collection'];
      final type =
          PremiumGamesType.values
              .where((type) => type.name == name)
              .firstOrNull;
      if (type != null) {
        container
            .read(desktopSmartGamesTypeByTabIdProvider.notifier)
            .update((types) => {...types, id: type});
      }
    }
    if (kind == TabKind.tournaments) {
      // Home retains its discovery feed and its own tab preferences.
      final value = current.queryParameters['tab'];
      container
          .read(selectedGroupCategoryProvider.notifier)
          .state = switch (value) {
        'current' => GroupEventCategory.current,
        'past' => GroupEventCategory.past,
        'upcoming' => GroupEventCategory.upcoming,
        'search' => GroupEventCategory.search,
        _ => GroupEventCategory.forYou,
      };
    }
    return true;
  }
  if (segments.length >= 2 &&
      segments[0] == 'app' &&
      segments[1] == 'miniatures') {
    if (browserNavigation) {
      // Miniatures is not part of the web app. Links shared while it was,
      // and bookmarks to it, land on Home rather than on a removed page.
      // OS-delivered links on native desktop (browserNavigation false)
      // still open Miniatures below, exactly as before.
      container.read(desktopTabsProvider.notifier).open(TabKind.tournaments);
      return true;
    }
    final date = current.queryParameters['date'];
    if (date != null &&
        (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
            DateTime.tryParse(date)?.toIso8601String().split('T').first !=
                date ||
            segments.elementAtOrNull(2) != 'games')) {
      return false;
    }
    final tabs = container.read(desktopTabsProvider.notifier);
    final types = container.read(desktopSmartGamesTypeByTabIdProvider);
    final existing =
        container
            .read(desktopTabsProvider)
            .tabs
            .where(
              (tab) =>
                  tab.kind == TabKind.smartGames &&
                  types[tab.id] == PremiumGamesType.miniatures,
            )
            .firstOrNull;
    final id =
        existing?.id ??
        tabs.open(
          TabKind.smartGames,
          title: 'Miniatures',
          reuseExisting: false,
        );
    if (existing != null) tabs.activate(id);
    container
        .read(desktopSmartGamesTypeByTabIdProvider.notifier)
        .update((types) => {...types, id: PremiumGamesType.miniatures});
    final filter = container.read(miniatureGamesFilterProvider);
    if (date != null || filter.dateFrom != null || filter.dateTo != null) {
      final next = MiniatureGamesFilter(dateFrom: date, dateTo: date);
      // The pane may be open already and its notifier may already own a page.
      final notifier = container.read(
        premiumGamesProvider(PremiumGamesType.miniatures).notifier,
      );
      unawaited(notifier.applyMiniatureFilter(next));
    }
    final section =
        DesktopMiniaturesSection.values
            .where(
              (section) =>
                  section.name == (segments.length > 2 ? segments[2] : 'games'),
            )
            .firstOrNull;
    if (section != null) {
      container
          .read(desktopMiniaturesSectionByTabIdProvider(id).notifier)
          .state = section;
    }
    return true;
  }
  if (current.path == '/databases/twic') {
    final tabId = openDatabaseWorkspaceTabForContainer(
      container,
      const DatabaseWorkspaceArgs.twic(),
    );
    // `?player=…&opponent=…&from=…` reopens an advanced search; a bare
    // address returns the tab to searching by name. Names already known
    // for the same ids are kept, so Back never flashes "Player".
    final search = DatabaseGameSearch.fromQueryParameters(
      current.queryParameters,
    );
    final previous = container.read(databaseGameSearchByTabIdProvider)[tabId];
    setDatabaseGameSearch(
      container.read,
      tabId,
      search.isActive
          ? search.copyWith(
            player:
                previous?.player?.id == search.player!.id
                    ? previous!.player
                    : search.player,
            opponent:
                search.opponent != null &&
                        previous?.opponent?.id == search.opponent!.id
                    ? previous!.opponent
                    : search.opponent,
          )
          : search,
    );
    return true;
  }
  if (segments.length == 2 && segments.first == 'broadcast') {
    final location = await _resolveLegacyEvent(current, container);
    if (location != null) {
      openEventLocation(container, location);
      return true;
    }
  }
  final website = current.replace(
    scheme: 'https',
    host: 'chessever.com',
    port: null,
  );
  final incoming = parseDesktopIncomingLink(website);
  if (incoming == null) return false;
  if (incoming.target == DesktopIncomingLinkTarget.broadcast &&
      segments.length >= 3 &&
      segments.first == 'broadcast' &&
      (segments.length == 3 ||
          segments.length == 5 && segments[3] == 'round') &&
      !current.queryParameters.keys.any(
        const {'game', 'view', 'embed', 'board'}.contains,
      )) {
    final query = current.queryParameters;
    try {
      final resolved = await container
          .read(desktopEventsReaderProvider)
          .resolveBroadcast(segments[1], segments[2])
          .timeout(const Duration(seconds: 3));
      if (resolved != null) {
        final section = switch (query['tab']) {
          'about' => EventSection.about,
          'standings' when segments.length == 3 && query['combined'] != '1' =>
            EventSection.players,
          // Written while an event opened from Home resolves its address.
          'schedule' when segments.length == 3 => EventSection.schedule,
          'news' when segments.length == 3 => EventSection.news,
          _ => EventSection.games,
        };
        openEventLocation(container, (
          slug: resolved.slug,
          section: section,
          edition: resolved.edition,
          tour: resolved.tour,
          round:
              section == EventSection.games
                  ? (segments.length == 5 ? segments[4] : query['round'])
                  : null,
          coverage:
              section == EventSection.games || section == EventSection.players
                  ? query['tab']
                  : null,
          combined: section == EventSection.games && query['combined'] == '1',
        ));
        return true;
      }
    } on Exception {
      // A public Events API outage should never strand a broadcast link.
    } on StateError {
      // An unavailable endpoint is equivalent to no canonical destination.
    }
  }
  String? openedTabId;
  final opened = await DesktopDeepLinkRouter.instance.handle(
    website,
    container,
    browserNavigation: browserNavigation,
    directEntry: directEntry,
    onContentOpened: (tabId) => openedTabId = tabId,
  );
  if (opened && segments.length == 2 && segments.first == 'collections') {
    final tab = container.read(desktopTabsProvider).active;
    final section =
        CollectionWorkspaceSection.values
            .where((s) => s.name == current.queryParameters['tab'])
            .firstOrNull;
    if (tab?.kind == TabKind.collectionWorkspace &&
        section != null &&
        container.read(collectionWorkspaceArgsByTabIdProvider)[tab!.id]?.slug ==
            segments[1]) {
      container
          .read(collectionWorkspaceSectionProvider(tab.id).notifier)
          .state = section;
    }
  }
  if (opened && segments.isNotEmpty && segments.first == 'games') {
    final id = openedTabId;
    if (id != null && container.read(desktopTabsProvider).activeId == id) {
      requestPosition(id);
      if (current.queryParameters['combined'] == '1') {
        final args = container.read(boardTabGameArgsByTabIdProvider)[id];
        final tourId = args?.sourceGame?.tourId;
        if (args != null && tourId != null && tourId.isNotEmpty) {
          try {
            final combined = await container.read(
              combinedTournamentLinkProvider(tourId).future,
            );
            if (combined != null &&
                combined.games.any((game) => game.id == args.gameId)) {
              final latest =
                  container.read(boardTabGameArgsByTabIdProvider)[id];
              if (latest?.gameId == args.gameId) {
                container
                    .read(boardTabGameArgsByTabIdProvider.notifier)
                    .update(
                      (all) => {
                        ...all,
                        id: latest!.copyWith(
                          eventBroadcastId: combined.eventId,
                          eventGames: combined.games,
                          clearEventGamesKey: true,
                        ),
                      },
                    );
                await container
                    .read(combinedTournamentSelectionProvider.notifier)
                    .select(combined.eventId, true);
              }
            }
          } catch (_) {
            /* The game still opens when sibling feeds are unavailable. */
          }
        }
      }
    }
  }
  if (openedTabId != null &&
      segments.isNotEmpty &&
      segments[0] == 'broadcast') {
    final id = openedTabId;
    final event = container.read(tournamentByTabIdProvider)[id];
    if (event != null) {
      await container
          .read(combinedTournamentSelectionProvider.notifier)
          .select(event.id, current.queryParameters['combined'] == '1');
    }
    final segment =
        current.queryParameters['tab'] == 'players'
            ? TournamentDetailSegment.standings
            : TournamentDetailSegment.values
                .where((s) => s.name == current.queryParameters['tab'])
                .firstOrNull;
    if (id != null && segment != null) {
      container
          .read(tournamentDetailSegmentByTabIdProvider(id).notifier)
          .state = segment;
    }
    if (segments.length == 5 && segments[3] == 'round') {
      container.read(userSelectedRoundProvider.notifier).state = (
        id: segments[4],
        userSelected: true,
      );
      final event = container.read(tournamentByTabIdProvider)[id];
      if (id != null && event != null) {
        container
            .read(desktopWebRoundByTabIdProvider.notifier)
            .update(
              (rounds) => {
                ...rounds,
                id: (eventId: event.id, roundId: segments[4]),
              },
            );
      }
    }
  }
  return opened;
}

Future<EventLocation?> _resolveLegacyEvent(
  Uri uri,
  ProviderContainer container,
) async {
  try {
    return await container
        .read(desktopEventsReaderProvider)
        .resolveLegacyPath(uri)
        .timeout(const Duration(seconds: 3));
  } on Exception {
    return null;
  } on StateError {
    return null;
  }
}
