import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart'
    show desktopWebPushNextLocationProvider;
import 'package:chessever/desktop/shell/desktop_nav_icons.dart';
import 'package:chessever/desktop/auth/web_account.dart'
    show VisitorGateAction, needsWebAccount, requestVisitorGate;
import 'package:chessever/desktop/auth/web_visitor.dart';
import 'package:chessever/desktop/events/event_artwork.dart'
    show desktopEventBannerDecodeWidth;
import 'package:chessever/desktop/events/event_player_marks.dart'
    show EventPlayerMarks;
import 'package:chessever/desktop/events/event_tint.dart';
import 'package:chessever/desktop/events/event_artwork.dart';
import 'package:chessever/desktop/events/visitor_live_feed.dart';
import 'package:chessever/desktop/events/web_event_filters.dart';
import 'package:chessever/desktop/events/what_to_watch_provider.dart'
    show watchRatingsOfGames;
import 'package:chessever/desktop/site_pages/widgets/site_watch_directory.dart'
    show watchGroupIdsProvider;
import 'package:chessever/desktop/state/current_user_profile.dart'
    show openMyGamesTab;
import 'package:chessever/desktop/state/signed_out_events_presentation.dart';
import 'package:chessever/widgets/logo_pattern_fallback.dart';
import 'package:chessever/widgets/event_card/event_image_provider.dart';
import 'package:chessever/utils/date_time_provider.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cached_network_image_platform_interface/cached_network_image_platform_interface.dart'
    show ImageRenderMethodForWeb;
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/widgets/desktop_compact_player_identity.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/auth/desktop_event_discovery_access.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/compact_web_chrome.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/shell/desktop_pane.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/widgets/phone_today_cards.dart';
import 'package:chessever/desktop/widgets/desktop_event_discovery_gate.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/global_search_query.dart';
import 'package:chessever/desktop/state/tournament_live_first.dart';
import 'package:chessever/desktop/utils/event_game_card_keyboard_navigation.dart';
import 'package:chessever/desktop/utils/list_keyboard_nav.dart';
import 'package:chessever/desktop/utils/tournament_event_grid_layout.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/reports/reports_providers.dart'
    show reportsQueryProvider;
import 'package:chessever/desktop/reports/reports_query.dart';
import 'package:chessever/desktop/setup/web_setup_card.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/player_search_failed_notice.dart';
import 'package:chessever/desktop/widgets/desktop_event_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_event_favorite_button.dart';
import 'package:chessever/desktop/widgets/desktop_event_countdown.dart';
import 'package:chessever/desktop/widgets/desktop_collection_cards.dart';
import 'package:chessever/desktop/widgets/smart_event/desktop_smart_event_card.dart';
import 'package:chessever/desktop/widgets/smart_event/desktop_smart_event_shelf.dart';
import 'package:chessever/desktop/widgets/desktop_for_you_game_context.dart';
import 'package:chessever/desktop/widgets/desktop_for_you_strip_layout.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart';
import 'package:chessever/desktop/widgets/game_cards_pending.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_team_match_grouping.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/desktop_underline_tab.dart';
import 'package:chessever/desktop/widgets/game_view_mode_toggle.dart';
import 'package:chessever/desktop/widgets/motion_card.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_live_first_toggle.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart'
    show
        ScrollIdleTimer,
        holdGameCardEvalScrollGate,
        releaseGameCardEvalScrollGate;
import 'package:chessever/desktop/widgets/scroll_settled_entrance.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;
import 'package:chessever/providers/for_you_games_logic.dart';
import 'package:chessever/providers/for_you_games_provider.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart';
import 'package:chessever/screens/chessboard/provider/game_pgn_stream_provider.dart';
import 'package:chessever/screens/countrymen/provider/countrymen_mode_provider.dart';
import 'package:chessever/screens/favorites/provider/favorites_mode_provider.dart';
import 'package:chessever/providers/group_event_category.dart' as ge;
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart'
    show smartEventRequestFromFilterState;
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/providers/group_event_screen_provider.dart';
import 'package:chessever/screens/group_event/providers/supabase_combined_search_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_provider.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/filter_popup_state.dart';
import 'package:chessever/screens/group_event/widget/filter_popup/group_event_filter_provider.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_tour_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/utils/knockout_match_detector.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/location_service_provider.dart';
import 'package:chessever/desktop/state/event_artwork_provider.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/search/enhanced_group_broadcast_local_storage.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/live_indicator.dart';
import 'package:chessever/desktop/state/live_event_ids.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';

LiveGamesBatchKey _desktopForYouLiveBatchKey({
  required String eventId,
  required String tourId,
  required List<GamesTourModel> games,
}) {
  return forYouEventLiveBatchKey(
    eventId: eventId,
    tourId: tourId,
    games: games,
    maxGames: kDesktopForYouGamesPerEvent,
  );
}

/// The bounded RPC snapshot is authoritative for both the visible strip and
/// board navigation. The For You surface never hydrates a full tour locally.
DesktopForYouGameContext _forYouGameContext(ForYouEventGamesSnapshot snapshot) {
  return buildDesktopForYouGameContext(
    snapshotGames: snapshot.visibleGames,
    fullVisibleGames: const [],
    fullEventGames: const [],
  );
}

String _smartCollectionTitle(PremiumGamesType type) {
  return switch (type) {
    PremiumGamesType.live => 'Live',
    PremiumGamesType.gm => 'GM',
    PremiumGamesType.classical => 'Classical',
    PremiumGamesType.miniatures => 'Miniatures',
    PremiumGamesType.favorites => 'Favorites',
    PremiumGamesType.countrymen => 'Countrymen',
  };
}

/// A signed-out visitor reads the same For You feed as a signed-in reader,
/// with no favourites. Only when that feed failed with nothing to show does
/// the visitor see the public live feed instead ([visitorNeedsForYouFallback]).
final _visitorForYouFallbackProvider = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(webVisitorProvider) &&
      ref.watch(forYouEventsProvider.select(visitorNeedsForYouFallback)),
);

final _desktopForYouEventsProvider = Provider.autoDispose<ForYouState>((ref) {
  final state = ref.watch(forYouEventsProvider);
  if (!ref.watch(_visitorForYouFallbackProvider)) return state;
  return ref
      .watch(visitorLiveFeedProvider)
      .when(
        skipError: true,
        data: (data) {
          final fallback = data.forYouState;
          return fallback.events.isEmpty ? state : fallback;
        },
        error: (_, _) => state,
        loading: () => const ForYouState(isLoading: true, hasMore: false),
      );
});

/// Desktop tournaments pane.
///
/// Wraps the same `groupEventScreenProvider` the mobile screen drives. The
/// difference is purely presentational: instead of a swipable PageView of
/// large cards, we render top Forui tabs, search, a For You feed, and a
/// responsive Current/Past event-card grid for desktop tournament discovery.
class TournamentsPane extends HookConsumerWidget {
  const TournamentsPane({
    super.key,
    required this.tabId,
    this.readOnlyPresentation = false,
    this.presentationData,
  });

  final String tabId;
  final bool readOnlyPresentation;
  final SignedOutEventsPresentationData? presentationData;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = isCompactWebLayout(context);
    final phone =
        compact && tabId == desktopHomeTabId && !readOnlyPresentation
            ? PhoneWebActions.maybeOf(context)
            : null;
    final todayKey = useMemoized(() => GlobalKey<_ForYouFeedState>());
    final selectedTournamentId = useState<String?>(null);
    final loadingId = useState<String?>(null);
    final selectedCategory =
        readOnlyPresentation
            ? presentationData?.selectedCategory ?? ge.GroupEventCategory.forYou
            : ref.watch(ge.selectedGroupCategoryProvider);
    final access = ref.watch(
      desktopEventDiscoveryAccessProvider(selectedCategory),
    );
    final visitor = ref.watch(webVisitorProvider);
    final forYouFilterState =
        readOnlyPresentation
            ? defaultFilterPopupState
            : ref.watch(forYouAppliedFilterProvider);
    final currentPastFilterState =
        readOnlyPresentation
            ? defaultFilterPopupState
            : ref.watch(currentPastAppliedFilterProvider);
    final selectedFilterState =
        selectedCategory == ge.GroupEventCategory.forYou
            ? forYouFilterState
            : currentPastFilterState;
    final activeFilterCount = _activeEventFilterCount(selectedFilterState);
    // Pulls live events the For You feed has not paged in yet into the feed,
    // and asks for a fresh ranking when one of them is newly live. Ordering
    // itself belongs to the feed providers' queries. Only while Home shows:
    // a hidden tab stays mounted under TickerMode(false), and the live-id
    // queries behind this poll every minute. They are autoDispose, so they
    // stop when hidden and query again on reveal.
    if (!readOnlyPresentation &&
        access.isAllowed &&
        TickerMode.valuesOf(context).enabled) {
      ref.watch(tournamentLiveEventPrefetchProvider);
    }
    final globalSearchQuery =
        readOnlyPresentation
            ? null
            : ref.watch(desktopGlobalSearchQueryProvider);
    // Stable per-tournament-id GlobalKeys so we can `Scrollable.ensureVisible`
    // the highlighted row when the user navigates with the arrow keys.
    final tileKeys = useRef(<String, GlobalKey>{});
    final listFocusNode = useFocusNode(debugLabel: 'tournaments-list');
    final listScrollController = useDesktopScrollController(
      keepScrollOffset: !readOnlyPresentation,
    );

    // Current/Past rows. The "For You" body is `_ForYouFeed`, which watches
    // forYouEventsProvider itself; watching it here too rebuilt the whole
    // pane (toolbar, Discovery grid, mosaic) on every feed emission.
    final asyncTournaments =
        readOnlyPresentation
            ? presentationData?.selectedEvents ??
                const AsyncValue<List<GroupEventCardModel>>.loading()
            : !access.isAllowed ||
                selectedCategory == ge.GroupEventCategory.forYou
            ? const AsyncValue<List<GroupEventCardModel>>.data([])
            : ref.watch(groupEventScreenProvider);

    // Match the mobile screen: refresh stale data when the user lands on
    // the For You tab.
    useEffect(() {
      var disposed = false;
      if (!readOnlyPresentation &&
          access.isAllowed &&
          selectedCategory == ge.GroupEventCategory.forYou) {
        Future<void>(() async {
          if (disposed) return;
          await ref.read(forYouEventsProvider.notifier).refreshIfStale();
        });
      }
      return () => disposed = true;
    }, [selectedCategory, access.isAllowed, readOnlyPresentation]);
    useEffect(() {
      selectedTournamentId.value = null;
      return null;
    }, [selectedCategory, globalSearchQuery]);
    // Home v3's fold, now the shared CollapsingHeaderLayout. The toolbar
    // dock listens to it; the pane never rebuilds for a fold.
    final discoveryFold = useMemoized(CollapsingHeaderController.new);
    useEffect(() => discoveryFold.dispose, [discoveryFold]);
    // Keeps the list body's state when the compact toolbar swaps for the
    // Discovery fold. A new key under the signed-out scope remounts it there.
    final bodyKey = useMemoized(GlobalKey.new, [readOnlyPresentation]);
    // Set by Discovery › Tournaments; Home reopens on Discovery once.
    final returnToDiscovery = useRef(false);

    Future<void> openTournament(GroupEventCardModel tournament) async {
      if (readOnlyPresentation) return;
      // Show the card immediately while its canonical Events URL resolves.
      await setActiveTournament(
        ref,
        tournament,
        openInNewTab: isNewTabModifierPressed(),
        fromPastList: selectedCategory == ge.GroupEventCategory.past,
      );
    }

    final searchQuery = globalSearchQuery?.trim() ?? '';
    final hasQuery = searchQuery.length >= 2;

    void openFilters() async {
      if (readOnlyPresentation) return;
      if (needsWebAccount &&
          (!await requestVisitorGate(context, VisitorGateAction.filterEvents) ||
              !context.mounted)) {
        return;
      }
      ref.read(filterPopupProvider.notifier).setState(selectedFilterState);
      showDesktopFDialog<void>(
        context: context,
        builder:
            (dialogContext, _, animation) => _DesktopEventFilterDialog(
              animation: animation,
              initialCategory: selectedCategory,
              onApply: (filterState) {
                if (selectedCategory == ge.GroupEventCategory.forYou) {
                  ref.read(forYouAppliedFilterProvider.notifier).state =
                      filterState;
                  ref.invalidate(forYouEventsProvider);
                } else {
                  ref.read(currentPastAppliedFilterProvider.notifier).state =
                      filterState;
                }
                Navigator.of(dialogContext).pop();
              },
              onReset: () {
                ref.invalidate(eventVideoOnlyProvider);
                if (selectedCategory == ge.GroupEventCategory.forYou) {
                  ref.read(forYouAppliedFilterProvider.notifier).state =
                      defaultFilterPopupState;
                  ref.invalidate(forYouEventsProvider);
                } else {
                  ref.read(currentPastAppliedFilterProvider.notifier).state =
                      defaultFilterPopupState;
                }
                ref
                    .read(filterPopupProvider.notifier)
                    .setState(defaultFilterPopupState);
                Navigator.of(dialogContext).pop();
              },
            ),
      );
    }

    // One instance per presentation mode: the callbacks only read providers
    // when tapped. A stable instance lets the memoized Discovery grid below
    // skip its rebuild (and the mosaic's ~60 face circles) on pane rebuilds.
    final discoveryActions = useMemoized(
      () => DesktopDiscoveryActions(
        onCollectionsTap: () {
          if (readOnlyPresentation) return;
          ref.read(desktopTabsProvider.notifier).open(TabKind.collections);
        },
        onFavoritesTap: () {
          if (readOnlyPresentation) return;
          ref
              .read(selectedFavoritesModeProvider.notifier)
              .update((_) => FavoritesScreenMode.games);
          ref
              .read(desktopTabsProvider.notifier)
              .navigateActive(TabKind.favorites);
        },
        onCountrymenTap: () {
          if (readOnlyPresentation) return;
          ref
              .read(selectedCountrymenModeProvider.notifier)
              .update((_) => CountrymenScreenMode.games);
          ref
              .read(desktopTabsProvider.notifier)
              .navigateActive(TabKind.countrymen);
        },
        onSmartCollectionTap: (type) {
          if (readOnlyPresentation) return;
          final tabId = ref
              .read(desktopTabsProvider.notifier)
              .open(
                TabKind.smartGames,
                title: _smartCollectionTitle(type),
                reuseExisting: false,
              );
          ref
              .read(desktopSmartGamesTypeByTabIdProvider.notifier)
              .update((types) => {...types, tabId: type});
        },
        onLikesTap: () {
          if (readOnlyPresentation) return;
          ref.read(desktopTabsProvider.notifier).open(TabKind.likes);
        },
        onNewsTap: () {
          if (readOnlyPresentation) return;
          ref.read(desktopTabsProvider.notifier).open(TabKind.news);
        },
        onReportsTap: () {
          if (readOnlyPresentation) return;
          // A new visit starts from every report: filters live in the
          // address only (Trello #1535), never across visits.
          ref.read(reportsQueryProvider.notifier).state = ReportsQuery.empty;
          ref.read(desktopTabsProvider.notifier).open(TabKind.reports);
        },
        onRepertoireTap: () {
          if (readOnlyPresentation) return;
          ref.read(desktopTabsProvider.notifier).open(TabKind.repertoire);
        },
        onMyGamesTap: () {
          if (readOnlyPresentation) return;
          openMyGamesTab(ref);
        },
        // Head to Head is hidden for now (see DesktopDiscoveryActions).
        // onHeadToHeadTap: () {
        //   if (readOnlyPresentation) return;
        //   ref.read(desktopTabsProvider.notifier).open(TabKind.headToHead);
        // },
      ),
      [readOnlyPresentation],
    );
    final discoveryGrid = useMemoized(
      () => Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: kTournamentEventGridPadding,
        ),
        child: DesktopCollectionCards(actions: discoveryActions),
      ),
      [discoveryActions],
    );

    final showLiveFirst =
        access.isAllowed && shouldShowTournamentLiveFirst(selectedCategory);
    final showGameView =
        access.isAllowed && selectedCategory == ge.GroupEventCategory.forYou;

    void openExplore() {
      if (readOnlyPresentation) return;
      showDesktopFDialog<void>(
        context: context,
        builder:
            (dialogContext, _, animation) => _CompactEventsExploreDialog(
              animation: animation,
              actions: [
                (
                  'Favorites',
                  DesktopNavIcons.favorites,
                  discoveryActions.onFavoritesTap,
                ),
                (
                  'Countrymen',
                  DesktopNavIcons.countrymen,
                  discoveryActions.onCountrymenTap,
                ),
                ('Likes', DesktopNavIcons.likes, discoveryActions.onLikesTap),
                (
                  'Collections',
                  DesktopNavIcons.collections,
                  discoveryActions.onCollectionsTap,
                ),
                (
                  'My Games',
                  DesktopNavIcons.myProfile,
                  discoveryActions.onMyGamesTap,
                ),
                (
                  'Repertoire',
                  DesktopNavIcons.repertoire,
                  discoveryActions.onRepertoireTap,
                ),
                (
                  'Reports',
                  DesktopNavIcons.reports,
                  discoveryActions.onReportsTap,
                ),
                ('News', DesktopNavIcons.news, discoveryActions.onNewsTap),
                // Miniatures is native-only; the web app never offers it.
                if (!kIsWeb)
                  (
                    'Miniatures',
                    DesktopNavIcons.miniatures,
                    () => discoveryActions.onSmartCollectionTap(
                      PremiumGamesType.miniatures,
                    ),
                  ),
              ],
              showGameView: showGameView,
            ),
      );
    }

    void selectCategory(ge.GroupEventCategory category) {
      if (readOnlyPresentation) return;
      ref.read(desktopGlobalSearchQueryProvider.notifier).state = null;
      ref.read(ge.selectedGroupCategoryProvider.notifier).state = category;
    }

    final forYou = selectedCategory == ge.GroupEventCategory.forYou;
    final categories = Row(
      children: [
        FTheme(
          data: context.chessColors.forui,
          child: SizedBox(
            height: 48,
            child: FButton(
              style: desktopSegmentButtonStyle(context, selected: forYou),
              selected: forYou,
              mainAxisSize: MainAxisSize.min,
              onPress: () => selectCategory(ge.GroupEventCategory.forYou),
              child: const Text('For You'),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: DesktopSegmentedTabs<ge.GroupEventCategory>(
            tabs: _compactCategoryTabs,
            selected: selectedCategory,
            expand: true,
            height: 48,
            onChanged: selectCategory,
          ),
        ),
      ],
    );
    final showFormats = !forYou && !hasQuery && access.isAllowed;
    final videoOnly =
        showFormats &&
        !visitor &&
        !readOnlyPresentation &&
        ref.watch(eventVideoOnlyProvider);
    final videoGroups = videoOnly ? ref.watch(watchGroupIdsProvider) : null;
    final formats = FTheme(
      data: context.chessColors.forui,
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          _DesktopFilterChip(
            label: 'With video',
            selected: videoOnly,
            onPressed: () async {
              if (readOnlyPresentation) return;
              if (needsWebAccount &&
                  (!await requestVisitorGate(
                        context,
                        VisitorGateAction.filterEvents,
                      ) ||
                      !context.mounted)) {
                return;
              }
              ref.read(eventVideoOnlyProvider.notifier).state = !videoOnly;
            },
          ),
          for (final format in EventFormat.values.reversed)
            _DesktopFilterChip(
              label: _formatCaption(format),
              asset: _eventTimeControlAsset(format.name),
              selected: currentPastFilterState.formatsAndStates.contains(
                format.name,
              ),
              onPressed: () async {
                if (readOnlyPresentation) return;
                if (needsWebAccount &&
                    (!await requestVisitorGate(
                          context,
                          VisitorGateAction.filterEvents,
                        ) ||
                        !context.mounted)) {
                  return;
                }
                ref.read(currentPastAppliedFilterProvider.notifier).update((
                  state,
                ) {
                  final values = {...state.formatsAndStates};
                  if (!values.add(format.name)) values.remove(format.name);
                  return state.copyWith(formatsAndStates: values);
                });
              },
            ),
        ],
      ),
    );
    final filters = _DesktopEventFilterButton(
      activeCount: activeFilterCount,
      onPressed: openFilters,
      height: compact ? 44 : 38,
    );

    // The list body, under either toolbar.
    final body = KeyedSubtree(
      key: bodyKey,
      child: DesktopEventDiscoveryGate(
        category: selectedCategory,
        builder:
            (context) =>
                hasQuery
                    ? _SearchResultsView(
                      query: searchQuery,
                      pendingQuery: null,
                      onClearSearch: () {
                        ref
                            .read(desktopGlobalSearchQueryProvider.notifier)
                            .state = null;
                      },
                      onOpenTournament: openTournament,
                    )
                    : selectedCategory == ge.GroupEventCategory.forYou
                    ? _ForYouFeed(
                      key:
                          phone == null
                              ? ValueKey(readOnlyPresentation)
                              : todayKey,
                      tabId: tabId,
                      readOnlyPresentation: readOnlyPresentation,
                      presentationData: presentationData,
                      onOpenTournament: openTournament,
                      todayCards:
                          compact && (phone != null || readOnlyPresentation)
                              ? PhoneTodayCards(
                                readOnly: readOnlyPresentation,
                                onFavorites: discoveryActions.onFavoritesTap,
                                onCountrymen: discoveryActions.onCountrymenTap,
                              )
                              : null,
                    )
                    : asyncTournaments.when(
                      data: (tournaments) {
                        // Rendered in provider order. Live first re-runs the
                        // Current query and republishes a ranked list, so
                        // re-sorting here would only fight it.
                        // Past is the finished-broadcast bucket; calendar
                        // date_end can still be in the future (weekend
                        // leagues), so force Completed chips in this tab.
                        if (videoGroups != null) {
                          if (videoGroups.hasError) {
                            return _ErrorState(
                              message: 'Could not load Watch videos.',
                              onRetry:
                                  () => ref.invalidate(watchGroupIdsProvider),
                            );
                          }
                          final ids = videoGroups.valueOrNull;
                          if (ids == null) return const _LoadingState();
                          tournaments =
                              tournaments
                                  .where((event) => ids.contains(event.id))
                                  .toList();
                        }
                        final displayTournaments =
                            selectedCategory == ge.GroupEventCategory.past
                                ? [
                                  for (final tournament in tournaments)
                                    tournament.asCompleted(),
                                ]
                                : tournaments;
                        return _TournamentEventGridKeyboardHost(
                          key: ValueKey(readOnlyPresentation),
                          enabled: !readOnlyPresentation,
                          focusNode: listFocusNode,
                          tournaments: displayTournaments,
                          selectedId: selectedTournamentId.value,
                          onSelectedIdChanged: (id) {
                            selectedTournamentId.value = id;
                          },
                          onActivate: openTournament,
                          tileKeys: tileKeys.value,
                          child: _TournamentBrowser(
                            tournaments: displayTournaments,
                            storageKey: PageStorageKey<String>(
                              'desktop_tournament_rows_${tabId}_${selectedCategory.name}',
                            ),
                            selectedId: selectedTournamentId.value,
                            onSelect: (id) {
                              if (readOnlyPresentation) return;
                              selectedTournamentId.value = id;
                              listFocusNode.requestFocus();
                            },
                            onActivate: openTournament,
                            loadingId: loadingId.value,
                            tileKeys: tileKeys.value,
                            scrollController: listScrollController,
                            // Every Past event is finished; a Completed
                            // chip on each tile is redundant there.
                            showStatusBadge:
                                selectedCategory != ge.GroupEventCategory.past,
                          ),
                        );
                      },
                      loading: () => const _LoadingState(),
                      error:
                          (e, _) => _ErrorState(
                            message: e.toString(),
                            onRetry: () {
                              if (!readOnlyPresentation) {
                                ref.invalidate(groupEventScreenProvider);
                              }
                            },
                          ),
                    ),
      ),
    );

    final Widget content;
    if (compact &&
        (phone != null || readOnlyPresentation) &&
        forYou &&
        !hasQuery) {
      // The signed-out backdrop is inert. Never mount private shortcut
      // data, account controls, or a persisted settings read behind it.
      Widget shortcuts(bool personal) =>
          phone == null
              ? const SizedBox.shrink()
              : PhoneHomeTiles(
                personal: personal,
                actions: discoveryActions,
                onPrepare: () => phone.onPane(DesktopPane.players),
                onLibrary: () => phone.onPane(DesktopPane.library),
                onRankings: () => phone.onPane(DesktopPane.rankings),
                onTournaments: () {
                  if (readOnlyPresentation) return;
                  // The category list replaces Home on a phone: give it its
                  // own Back entry, and land Back on Discovery again.
                  returnToDiscovery.value = true;
                  ref.read(desktopWebPushNextLocationProvider.notifier).state =
                      true;
                  selectCategory(ge.GroupEventCategory.current);
                },
              );
      final liveFirst =
          !readOnlyPresentation && ref.watch(tournamentLiveFirstProvider);
      // Share the existing live sweep with the feed. Do not wake it behind
      // the sign-in barrier, an access gate or another workspace.
      final showLiveFirst =
          liveFirst ||
          readOnlyPresentation ||
          (access.isAllowed &&
              TickerMode.valuesOf(context).enabled &&
              ref.watch(
                tournamentLiveGameEventIdsProvider.select(
                  (ids) => ids.isNotEmpty,
                ),
              ));
      void openTodayOptions() {
        showDesktopFDialog<void>(
          context: context,
          builder:
              (_, _, animation) => _CompactEventsExploreDialog(
                title: 'Today',
                animation: animation,
                actions: [('Event filters', Icons.tune_rounded, openFilters)],
                showGameView: true,
              ),
        );
      }

      final openOnDiscovery = returnToDiscovery.value;
      returnToDiscovery.value = false;
      content = PhoneWebHome(
        openOnDiscovery: openOnDiscovery,
        space: shortcuts(true),
        today: body,
        discovery: shortcuts(false),
        onTodayTop: () => todayKey.currentState?.scrollToTop(),
        onSearch: phone?.onSearch ?? () {},
        liveFirst: liveFirst,
        onLiveFirst:
            !showLiveFirst
                ? null
                : () {
                  if (readOnlyPresentation) return;
                  ref.read(tournamentLiveFirstProvider.notifier).toggle();
                  if (!liveFirst) todayKey.currentState?.scrollToTop();
                },
        dockBuilder:
            (onHome) =>
                phone == null
                    ? const SizedBox.shrink()
                    : PhoneRootDock(
                      section: PhoneDockSection.home,
                      onHome: onHome,
                      onEvents: () => phone.onPane(DesktopPane.events),
                      onBotvinnik: phone.onBotvinnik,
                      onProfile:
                          () =>
                              phone.onProfile(onTodayOptions: openTodayOptions),
                    ),
      );
    } else if (compact) {
      // The category tabs again, sized for the folded bar.
      final barCategories = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FTheme(
            data: context.chessColors.forui,
            child: SizedBox(
              height: 40,
              child: FButton(
                style: desktopSegmentButtonStyle(context, selected: forYou),
                selected: forYou,
                mainAxisSize: MainAxisSize.min,
                onPress: () => selectCategory(ge.GroupEventCategory.forYou),
                child: const Text('For You'),
              ),
            ),
          ),
          const SizedBox(width: 6),
          DesktopSegmentedTabs<ge.GroupEventCategory>(
            tabs: _compactCategoryTabs,
            selected: selectedCategory,
            height: 40,
            onChanged: selectCategory,
          ),
        ],
      );
      content = Column(
        children: [
          if (phone != null)
            CompactWebToolbar(
              title: hasQuery ? 'Search' : 'Tournaments',
              onBack: () => selectCategory(ge.GroupEventCategory.forYou),
              onSearch: phone.onSearch,
              onMenu: phone.onProfile,
            ),
          // The tabs, formats and actions fold into one line of tabs while
          // the list scrolls, as on the wide Home. A new list (category,
          // search) opens with them shown.
          Expanded(
            child: CollapsingHeaderLayout(
              resetKey: (selectedCategory, globalSearchQuery),
              header: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    categories,
                    if (showFormats) ...[const SizedBox(height: 6), formats],
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (access.isAllowed) filters,
                        if (showLiveFirst)
                          const TournamentLiveFirstToggle(height: 44),
                        SizedBox(
                          height: 44,
                          child: FTheme(
                            data: context.chessColors.forui,
                            child: FButton(
                              style: desktopSegmentButtonStyle(
                                context,
                                selected: false,
                              ),
                              onPress:
                                  readOnlyPresentation ? null : openExplore,
                              prefix: const Icon(Icons.explore_outlined),
                              child: const Text('Explore'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              collapsedBar: CollapsedHeaderBar(
                title: hasQuery ? 'Search' : 'Tournaments',
                horizontalPadding: 12,
                revealLabel: 'Show event filters',
                navigation: barCategories,
                trailingMinWidth: 560,
                trailing: [
                  if (access.isAllowed)
                    _DesktopEventFilterButton(
                      activeCount: activeFilterCount,
                      onPressed: openFilters,
                      height: 40,
                    ),
                ],
              ),
              body: body,
            ),
          ),
          if (phone != null)
            PhoneRootDock(
              section: PhoneDockSection.home,
              onHome: () => selectCategory(ge.GroupEventCategory.forYou),
              onEvents: () => phone.onPane(DesktopPane.events),
              onBotvinnik: phone.onBotvinnik,
              onProfile: phone.onProfile,
            ),
        ],
      );
    } else {
      final toolbar = _HomeToolbar(
        selected: hasQuery ? null : selectedCategory,
        onSelect: selectCategory,
        formats: showFormats ? formats : null,
        controls: [
          if (access.isAllowed) filters,
          if (showLiveFirst) const TournamentLiveFirstToggle(),
          if (showGameView)
            const GameViewModeToggle(segmented: true, buttonSize: 38),
        ],
        // The folded Discovery grid, between the lists and the controls.
        dock: ListenableBuilder(
          listenable: discoveryFold,
          builder:
              (context, _) => DesktopDiscoveryDock(
                visible: discoveryFold.collapsed,
                actions: discoveryActions,
              ),
        ),
      );
      // Keep the discovery shortcuts mounted above all category bodies.
      // The fold slides the toolbar and list down by paint only, so the
      // list viewport keeps one height for the whole transition. A new
      // list (category, search) opens at its top, Discovery unfolded.
      content = Padding(
        padding: const EdgeInsets.only(top: 14),
        child: CollapsingHeaderLayout(
          controller: discoveryFold,
          resetKey: (selectedCategory, globalSearchQuery),
          // A folded Home builds no tiles (and none of the mosaic's faces).
          keepHeaderMounted: false,
          header: discoveryGrid,
          body: Column(children: [toolbar, Expanded(child: body)]),
        ),
      );
    }
    if (!readOnlyPresentation) return content;
    return SignedOutEventsPresentationScope(
      data: presentationData,
      child: ProviderScope(
        overrides: [
          // AtomicCountdownText uses the captured clock, not its periodic
          // app-wide provider. No live-game clock timer behind sign-in.
          dateTimeProvider.overrideWith(
            (ref) =>
                presentationData == null
                    ? const Stream<DateTime>.empty()
                    : Stream.value(presentationData!.capturedAt),
          ),
        ],
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: TickerMode(
            enabled: false,
            child: ExcludeSemantics(
              child: ExcludeFocus(child: AbsorbPointer(child: content)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Live search results body that hits [supabaseCombinedSearchProvider] and
/// renders both tournament hits and player hits inline. Replaces the
/// category sidebar + grid layout while a query is active.
class _SearchResultsView extends ConsumerWidget {
  const _SearchResultsView({
    required this.query,
    required this.pendingQuery,
    required this.onClearSearch,
    required this.onOpenTournament,
  });

  final String query;
  final String? pendingQuery;
  final VoidCallback onClearSearch;
  final void Function(GroupEventCardModel) onOpenTournament;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(supabaseCombinedSearchProvider(query));
    final isPending = pendingQuery != null;
    void retry() => ref.invalidate(supabaseCombinedSearchProvider(query));
    Widget failed() =>
        async.isLoading
            ? const _LoadingState()
            : _ErrorState(
              title: "Search didn't finish",
              message: 'Try again in a moment.',
              onRetry: retry,
            );

    return async.when(
      loading: () => const _LoadingState(),
      error: (_, _) => failed(),
      data: (result) {
        if (result.isEmpty && !isPending) {
          return result.playersFailed ? failed() : _EmptySearch(query: query);
        }
        return _SearchResultsBody(
          result: result,
          query: query,
          isPending: isPending,
          onRetryPlayers: result.playersFailed ? retry : null,
          retrying: async.isLoading,
          onClearSearch: onClearSearch,
          onOpenTournament: onOpenTournament,
          onOpenPlayer:
              (player) => openPlayerProfile(
                ref,
                PlayerProfileArgs(
                  playerName: player.name,
                  fideId: player.fideId,
                  title: player.title,
                  federation: player.fed,
                  rating: player.rating,
                ),
              ),
        );
      },
    );
  }
}

class _SearchResultsBody extends StatelessWidget {
  const _SearchResultsBody({
    required this.result,
    required this.query,
    required this.isPending,
    required this.onRetryPlayers,
    required this.retrying,
    required this.onClearSearch,
    required this.onOpenTournament,
    required this.onOpenPlayer,
  });

  final EnhancedSearchResult result;
  final String query;
  final bool isPending;

  /// Set when the player search failed, so the players shown may be missing
  /// some.
  final VoidCallback? onRetryPlayers;
  final bool retrying;
  final VoidCallback onClearSearch;
  final void Function(GroupEventCardModel) onOpenTournament;
  final void Function(SearchPlayer) onOpenPlayer;

  @override
  Widget build(BuildContext context) {
    final tournaments = result.tournamentResults;
    final players = result.playerResults;
    final compact = isCompactWebLayout(context);
    // Slivers, so the grids build only the tiles near the viewport. Measure
    // width outside CustomScrollView so scrolling never triggers
    // SliverLayoutBuilder delegate recreation and child rebuild storms.
    return DesktopScrollHost(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding =
              compact ? 12.0 : kTournamentEventGridPadding;
          final width = math.max(
            0.0,
            constraints.maxWidth - horizontalPadding * 2,
          );
          final playerCols = width < 480 ? 1 : (width >= 800 ? 3 : 2);
          final eventCols =
              compact
                  ? (width < 520 ? 1 : 2)
                  : calculateTournamentEventGridColumns(constraints.maxWidth);
          Widget event(BuildContext context, int i) {
            final tournament = tournaments[i].tournament;
            return _TournamentRowTile(
              tournament: tournament,
              selected: false,
              loading: false,
              width: tournamentEventGridCardWidth(
                width: constraints.maxWidth,
                columns: eventCols,
              ),
              onTap: () => onOpenTournament(tournament),
            );
          }

          return CustomScrollView(
            physics: const DesktopScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  compact ? 4 : 18,
                  horizontalPadding,
                  24,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverToBoxAdapter(
                      child: _SearchResultsHeader(
                        query: query,
                        onClear: onClearSearch,
                      ),
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 12)),
                    if (isPending)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 12,
                                height: 12,
                                child: DesktopSpinner(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation(
                                    context.chessColors.accent,
                                  ),
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Refreshing…',
                                style: TextStyle(
                                  color: context.chessColors.metadata,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (onRetryPlayers case final onRetry?)
                      SliverToBoxAdapter(
                        child: PlayerSearchFailedNotice(
                          onRetry: onRetry,
                          retrying: retrying,
                          padding: const EdgeInsets.only(bottom: 16),
                        ),
                      ),
                    if (players.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: _SectionHeading(
                          label: 'Players',
                          icon: Icons.person_rounded,
                          count: players.length,
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 8)),
                      SliverGrid.builder(
                        addAutomaticKeepAlives: false,
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          // On desktop, in the columns of the events under it.
                          crossAxisCount: compact ? playerCols : eventCols,
                          mainAxisSpacing: 12,
                          crossAxisSpacing:
                              compact ? 12 : kTournamentEventGridSpacing,
                          mainAxisExtent: compact ? 66 : 60,
                        ),
                        itemCount: players.length.clamp(0, 12),
                        itemBuilder: (context, i) {
                          final r = players[i];
                          final p = r.player;
                          if (p == null) return const SizedBox.shrink();
                          return _PlayerSearchCard(
                            player: p,
                            onTap: () => onOpenPlayer(p),
                          );
                        },
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 24)),
                    ],
                    if (tournaments.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: _SectionHeading(
                          label: 'Events',
                          icon: Icons.emoji_events_rounded,
                          count: tournaments.length,
                        ),
                      ),
                      const SliverToBoxAdapter(child: SizedBox(height: 8)),
                      if (compact)
                        SliverGrid.builder(
                          addAutomaticKeepAlives: false,
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: eventCols,
                                mainAxisSpacing: kTournamentEventGridSpacing,
                                crossAxisSpacing: kTournamentEventGridSpacing,
                                mainAxisExtent: _compactEventCardHeight(
                                  context,
                                ),
                              ),
                          itemCount: tournaments.length,
                          itemBuilder: event,
                        )
                      else
                        SliverList.builder(
                          addAutomaticKeepAlives: false,
                          itemCount: _EventRow.countFor(
                            tournaments.length,
                            eventCols,
                          ),
                          itemBuilder:
                              (context, row) => _EventRow(
                                row: row,
                                columns: eventCols,
                                itemCount: tournaments.length,
                                itemBuilder: event,
                              ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SearchResultsHeader extends StatelessWidget {
  const _SearchResultsHeader({required this.query, required this.onClear});

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            'Search results for "$query"',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        ClickCursor(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onClear,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: context.chessColors.hover,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: context.chessColors.divider),
              ),
              child: Text(
                'Clear',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.label,
    required this.icon,
    required this.count,
  });

  final String label;
  final IconData icon;
  final int count;

  @override
  Widget build(BuildContext context) {
    if (!isCompactWebLayout(context)) {
      final colors = context.chessColors;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        spacing: 10,
        children: [
          Text(
            label,
            style: PageTitleRow.sectionStyle.copyWith(color: colors.foreground),
          ),
          Text(
            '$count',
            style: TextStyle(
              color: colors.metadata,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        Icon(icon, size: 14, color: context.chessColors.secondary),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: context.chessColors.hover,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: context.chessColors.divider),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// Hover/selection fade for tournament cards; matches [MotionCard]'s
/// shadow so every part of a card's hover lands on the same frame.
const Duration _kCardHoverFade = Duration(milliseconds: 140);

class _PlayerSearchCard extends StatefulWidget {
  const _PlayerSearchCard({required this.player, required this.onTap});
  final SearchPlayer player;
  final VoidCallback onTap;

  @override
  State<_PlayerSearchCard> createState() => _PlayerSearchCardState();
}

class _PlayerSearchCardState extends State<_PlayerSearchCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final pieces = <String>[
      if (p.fed != null && p.fed!.isNotEmpty) p.fed!.toUpperCase(),
      if (p.fideId != null && p.fideId! > 0) 'FIDE ${p.fideId}',
    ];
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed) setState(() => _hovered = true);
        },
        onHover: (_) {
          if (!_hovered && !scrollHoverSuppressed) {
            setState(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: MotionCard(
            borderRadius: 8,
            // Same duration/curve as MotionCard's shadow so fill, border
            // and shadow arrive together instead of snapping beside a fade.
            child: AnimatedContainer(
              duration: _kCardHoverFade,
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color:
                    _hovered
                        ? context.chessColors.hover
                        : context.chessColors.panel,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color:
                      _hovered
                          ? context.chessColors.accent
                          : context.chessColors.divider,
                ),
              ),
              child:
                  isCompactWebLayout(context) ? _boxed(p, pieces) : _typed(p),
            ),
          ),
        ),
      ),
    );
  }

  /// Flag, title and name as on a game card, with the rating at the end.
  Widget _typed(SearchPlayer p) {
    final colors = context.chessColors;
    final title = p.title?.trim() ?? '';
    final id = p.fideId ?? 0;
    final rating = p.rating ?? 0;
    return Row(
      children: [
        if (p.fed case final fed? when fed.isNotEmpty) ...[
          FederationFlag(
            federation: fed,
            width: 24,
            height: 16,
            borderRadius: BorderRadius.circular(3),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: 2,
            children: [
              Row(
                spacing: 6,
                children: [
                  if (title.isNotEmpty) DesktopPlainPlayerTitle(title: title),
                  Flexible(
                    child: DesktopCompactPlayerNameText(
                      name: p.name,
                      writtenFirst: true,
                      style: TextStyle(
                        color: colors.foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (id > 0)
                Text(
                  'FIDE $id',
                  maxLines: 1,
                  style: TextStyle(color: colors.metadata, fontSize: 11.5),
                ),
            ],
          ),
        ),
        if (rating > 0) ...[
          const SizedBox(width: 10),
          Text(
            '$rating',
            style: TextStyle(
              color: colors.secondary,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    );
  }

  Widget _boxed(SearchPlayer p, List<String> pieces) => Row(
    children: [
      Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: context.chessColors.background,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: context.chessColors.divider),
        ),
        child: Text(
          p.title ?? p.name.substring(0, 1).toUpperCase(),
          style: TextStyle(
            color: context.chessColors.accent,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (p.fed != null && p.fed!.isNotEmpty) ...[
                  FederationFlag(
                    federation: p.fed,
                    width: 16,
                    height: 11,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              pieces.isEmpty ? 'Player' : pieces.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
      if (p.rating != null && p.rating! > 0)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: context.chessColors.background,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: context.chessColors.divider),
          ),
          child: Text(
            p.rating.toString(),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
    ],
  );
}

/// The address of [event]'s picture, or null for an event without one.
String? _watchEventImage(
  BuildContext context,
  WidgetRef ref,
  GroupEventCardModel event,
) {
  final presentation = SignedOutEventsPresentationScope.maybeOf(context);
  if (presentation != null)
    return presentation.data?.artwork[event.id]?.imageUrl;
  if (event.eventSource == EventSource.communityEvent) return null;
  return ref.watch(
    eventArtworkProvider(
      event.id,
    ).select((artwork) => artwork.valueOrNull?.imageUrl),
  );
}

/// Builds with the colour of [event]'s picture, which this page shows [width]
/// wide. The open event's header wears the same colour.
class _HomeEventTint extends ConsumerWidget {
  const _HomeEventTint({
    required this.event,
    required this.width,
    required this.builder,
  });

  final GroupEventCardModel event;
  final double width;
  final Widget Function(BuildContext context, EventTint? tint) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => EventTintBuilder(
    url: _watchEventImage(context, ref, event),
    width: width,
    builder: builder,
  );
}

/// An event in Home's lists: its whole picture over its name, on the
/// picture's own colour.
class _HomeEventCard extends StatefulWidget {
  const _HomeEventCard({
    required this.event,
    required this.width,
    required this.onOpen,
    this.selected = false,
    this.loading = false,
    this.showCompleted = true,
  });

  final GroupEventCardModel event;
  final double width;
  final VoidCallback onOpen;
  final bool selected;
  final bool loading;
  final bool showCompleted;

  @override
  State<_HomeEventCard> createState() => _HomeEventCardState();
}

class _HomeEventCardState extends State<_HomeEventCard> {
  bool _hovered = false;

  void _setHovered(bool hovered) {
    if (_hovered != hovered) setState(() => _hovered = hovered);
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final colors = context.chessColors;
    final radius = BorderRadius.circular(12);
    return DesktopEventContextMenu(
      event: event,
      onOpen: widget.onOpen,
      child: ClickCursor(
        child: MouseRegion(
          // Cards sliding under a resting cursor stay quiet.
          onEnter: (_) {
            if (!scrollHoverSuppressed) _setHovered(true);
          },
          onHover: (_) {
            if (!scrollHoverSuppressed) _setHovered(true);
          },
          onExit: (_) => _setHovered(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpen,
            child: DecoratedBox(
              // The edge paints over the cover so the ring is never cropped
              // by the rounded clip below it.
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color:
                      widget.selected
                          ? colors.accent
                          : colors.foreground.withValues(
                            alpha: _hovered ? .2 : .07,
                          ),
                  width: widget.selected ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: _HomeEventTint(
                  event: event,
                  width: widget.width,
                  builder:
                      (context, tint) => AnimatedContainer(
                        duration:
                            MediaQuery.disableAnimationsOf(context)
                                ? Duration.zero
                                : _kCardHoverFade,
                        curve: Curves.easeOutCubic,
                        color:
                            _hovered
                                ? tint?.glow(colors) ?? colors.hover
                                : tint?.surface(colors) ?? colors.panel,
                        child: _content(context),
                      ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final event = widget.event;
    final colors = context.chessColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: kEventCardCoverAspect,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _DesktopEventVisual(
                event: event,
                borderRadius: BorderRadius.zero,
              ),
              Positioned(
                right: 8,
                top: 8,
                child: DesktopEventFavoriteIconButton(
                  event: event,
                  compact: true,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  event.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.foreground,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 5),
                // The place right under the dates, as on the Events page.
                Consumer(
                  builder:
                      (_, ref, _) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final line in [
                            eventCardMetaLine(watchEventCardSpeed(ref, event)),
                            eventLocationLabel(event.location),
                          ])
                            if (line.isNotEmpty)
                              Text(
                                line,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.secondary,
                                  fontSize: 12.5,
                                  height: 1.4,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                        ],
                      ),
                ),
                const SizedBox(height: 5),
                // Kept while empty: the next round's start arrives a moment
                // after the card, and must not move the rows under it.
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: kEventCardStatusHeight,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _EventCardStatus(
                          event: event,
                          showCompleted: widget.showCompleted,
                        ),
                      ),
                      if (widget.loading)
                        SizedBox.square(
                          dimension: 14,
                          child: DesktopSpinner(
                            strokeWidth: 1.6,
                            valueColor: AlwaysStoppedAnimation(colors.accent),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DesktopEventVisual extends HookConsumerWidget {
  const _DesktopEventVisual({required this.event, required this.borderRadius});

  final GroupEventCardModel event;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Every Home event card draws its cover here, whatever its layout.
    final signedOut = SignedOutEventsPresentationScope.maybeOf(context) != null;
    useEffect(() {
      if (signedOut) return null;
      var visible = true;
      final warmup = ref.read(eventAddressWarmupProvider);
      final timer = Timer(
        EventAddressWarmup.delay,
        () => warmup.request(event, () => visible),
      );
      return () {
        visible = false;
        timer.cancel();
      };
    }, [event.id, signedOut]);
    return ExcludeSemantics(child: _artwork(context, ref));
  }

  Widget _artwork(BuildContext context, WidgetRef ref) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: ColoredBox(
        color: context.chessColors.hover,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final presentation = SignedOutEventsPresentationScope.maybeOf(
              context,
            );
            // Lazy: the artwork's own fallback code usually answers first,
            // and a photo needs no flag at all.
            late final fallbackCountry =
                presentation != null
                    ? presentation.data?.artwork[event.id]?.fallbackCountryCode
                    : _countryCodeFromLocation(ref, event.location);
            final compact = isCompactWebLayout(context);
            Widget standIn(String? country) =>
                compact
                    ? _EventFallbackVisual(event: event, countryCode: country)
                    : _EventStandIn(event: event, country: country);
            if (event.eventSource == EventSource.communityEvent) {
              return standIn(fallbackCountry);
            }

            final dpr = MediaQuery.devicePixelRatioOf(context);
            final logicalWidth =
                constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : (constraints.maxHeight.isFinite
                        ? constraints.maxHeight * 1.6
                        : 360.0);
            // Width-only: ResizeImage decodes to an exact width x height box
            // when both are given, squashing the source photo to the card's
            // aspect ratio before the selected BoxFit is applied. One free
            // axis keeps the source aspect intact through decode.
            //
            // Rounded up to a 128 px bucket: the exact width changed on every
            // frame of a window, sidebar or divider drag, and each new width
            // was a new cache key, so every visible banner decoded again.
            final cacheWidth = desktopEventBannerDecodeWidth(
              logicalWidth * dpr,
            );
            final image =
                presentation != null
                    ? AsyncValue<EventImageData>.data(
                      presentation.data?.artwork[event.id] ??
                          const EventImageData(),
                    )
                    : ref.watch(eventArtworkProvider(event.id));

            return image.when(
              data: (data) {
                final countryCode = data.fallbackCountryCode ?? fallbackCountry;
                if (data.hasImage) {
                  final url = data.imageUrl!;
                  return CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    imageBuilder:
                        compact
                            ? null
                            : (_, _) => EventPicture(
                              image: eventBannerImage(url, cacheWidth),
                            ),
                    memCacheWidth: cacheWidth,
                    // The browser's default <img> path decodes at the source
                    // size and ignores memCacheWidth; fetching the bytes lets
                    // the banner decode at its display width, as on desktop.
                    imageRenderMethodForWeb: ImageRenderMethodForWeb.HttpGet,
                    // Frozen presentation must paint the decoded image fully;
                    // a muted fade ticker can strand it at zero opacity.
                    fadeInDuration:
                        presentation != null
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                    fadeOutDuration:
                        presentation != null
                            ? Duration.zero
                            : const Duration(milliseconds: 120),
                    placeholder: (_, __) => const _EventImageSkeleton(),
                    errorWidget: (_, __, ___) => standIn(countryCode),
                  );
                }
                return standIn(countryCode);
              },
              loading: () => const _EventImageSkeleton(),
              error: (_, __) => standIn(fallbackCountry),
            );
          },
        ),
      ),
    );
  }
}

class _EventImageSkeleton extends StatelessWidget {
  const _EventImageSkeleton();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: context.chessColors.hover),
    );
  }
}

/// An event without a picture: the host country's flag, else what the open
/// event's own header shows ([EventFallbackArtwork]).
class _EventStandIn extends StatelessWidget {
  const _EventStandIn({required this.event, required this.country});

  final GroupEventCardModel event;
  final String? country;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder:
        (context, constraints) =>
            country?.isNotEmpty == true
                ? RasterCountryFlag(
                  country!,
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  borderRadius: BorderRadius.zero,
                )
                : EventFallbackArtwork(
                  location: event.location,
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                ),
  );
}

/// The stand-in on the phone's list: the flag or a pattern, with the event's
/// initials.
class _EventFallbackVisual extends StatelessWidget {
  const _EventFallbackVisual({required this.event, required this.countryCode});

  final GroupEventCardModel event;
  final String? countryCode;

  @override
  Widget build(BuildContext context) {
    final accent = _eventFallbackAccent(event);
    final secondary = _eventFallbackSecondary(event);
    final code = countryCode;
    if (code != null && code.isNotEmpty) {
      return Stack(
        fit: StackFit.expand,
        children: [
          LayoutBuilder(
            builder:
                (context, constraints) => RasterCountryFlag(
                  code,
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: kBlackColor.withValues(alpha: 0.18),
            ),
          ),
          Positioned(
            left: 10,
            bottom: 10,
            child: _EventFallbackInitialBadge(event: event, accent: accent),
          ),
        ],
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(accent, kBlackColor, 0.58)!,
            Color.lerp(secondary, kBlackColor, 0.48)!,
          ],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const LogoPatternFallback(
            batchTiles: true,
            opacity: 0.16,
            backgroundOpacity: 0.16,
          ),
          Positioned(
            right: -34,
            top: -36,
            child: Transform.rotate(
              angle: -0.18,
              child: Container(
                width: 108,
                height: 210,
                decoration: BoxDecoration(
                  color: secondary.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: context.chessColors.foreground.withValues(
                      alpha: 0.06,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            bottom: 12,
            child: _EventFallbackInitialBadge(event: event, accent: accent),
          ),
        ],
      ),
    );
  }
}

class _EventFallbackInitialBadge extends StatelessWidget {
  const _EventFallbackInitialBadge({required this.event, required this.accent});

  final GroupEventCardModel event;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: kBlackColor.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.72)),
      ),
      child: Text(
        _eventInitials(event.title),
        style: const TextStyle(
          color: kWhiteColor,
          fontSize: 14,
          height: 1,
          fontWeight: FontWeight.w900,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

const List<Color> _eventFallbackPalette = [
  Color(0xFF355A46),
  Color(0xFF40506F),
  Color(0xFF694A3D),
  Color(0xFF5D4D74),
  Color(0xFF35616A),
  Color(0xFF686139),
  Color(0xFF6A3F4B),
  Color(0xFF3E6654),
];

Color _eventFallbackAccent(GroupEventCardModel event) {
  final hash = _stableEventHash(event);
  final base = _eventFallbackPalette[hash % _eventFallbackPalette.length];
  return Color.lerp(base, _categoryColor(event.tourEventCategory), 0.22)!;
}

Color _eventFallbackSecondary(GroupEventCardModel event) {
  final hash = _stableEventHash(event) + 3;
  return _eventFallbackPalette[hash % _eventFallbackPalette.length];
}

Color _categoryColor(TourEventCategory category) {
  return switch (category) {
    TourEventCategory.live => kPrimaryColor,
    TourEventCategory.ongoing => kWhiteColor70,
    TourEventCategory.upcoming => kPrimaryColor,
    TourEventCategory.completed => kWhiteColor70,
  };
}

int _stableEventHash(GroupEventCardModel event) {
  var hash = 0;
  final source = '${event.id}:${event.title}';
  for (final unit in source.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return hash;
}

String _eventInitials(String title) {
  final matches = RegExp(r'[A-Za-z0-9]+').allMatches(title);
  final parts = [
    for (final match in matches)
      if ((match.group(0) ?? '').isNotEmpty) match.group(0)!,
  ];
  if (parts.isEmpty) return 'EV';
  if (parts.length == 1) {
    return parts.first
        .substring(0, parts.first.length.clamp(1, 2))
        .toUpperCase();
  }
  return '${parts.first[0]}${parts[1][0]}'.toUpperCase();
}

/// Resolved country codes by raw location string. A miss walks every part of
/// the location through the country tables (hundreds of objects, and a thrown
/// and caught parse error per failed part), and it ran on every build and
/// relayout of every event card. The answer depends only on the string.
final Map<String, String?> _locationCountryCodes = <String, String?>{};
const int _locationCountryCodesLimit = 512;

String? _countryCodeFromLocation(WidgetRef ref, String? location) {
  if (location == null || location.trim().isEmpty) return null;
  if (_locationCountryCodes.containsKey(location)) {
    return _locationCountryCodes[location];
  }
  final code = resolveDesktopEventCountryCode(
    ref.read(locationServiceProvider),
    location,
  );
  if (_locationCountryCodes.length >= _locationCountryCodesLimit) {
    _locationCountryCodes.remove(_locationCountryCodes.keys.first);
  }
  return _locationCountryCodes[location] = code;
}

/// The country an event [location] names, uncached.
@visibleForTesting
String? resolveDesktopEventCountryCode(
  LocationService locationService,
  String location,
) {
  final direct = locationService.getValidCountryCode(location.trim());
  if (direct.isNotEmpty) return direct.toUpperCase();

  for (final part in location.split(RegExp(r'[,|/]'))) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) continue;

    final fromCode = locationService.getValidCountryCode(trimmed);
    if (fromCode.isNotEmpty) return fromCode.toUpperCase();

    final fromName = locationService.getValidCountryCodeFromName(trimmed);
    if (fromName.isNotEmpty) return fromName.toUpperCase();
  }

  return null;
}

class _EmptySearch extends StatelessWidget {
  const _EmptySearch({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.search_off_rounded,
              size: 28,
              color: context.chessColors.metadata,
            ),
            const SizedBox(height: 12),
            Text(
              'No matches for "$query"',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Try a player surname, an event keyword, or a country code.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const _compactCategoryTabs = [
  DesktopSegmentedTab(value: ge.GroupEventCategory.past, label: 'Past'),
  DesktopSegmentedTab(value: ge.GroupEventCategory.current, label: 'Current'),
  DesktopSegmentedTab(value: ge.GroupEventCategory.upcoming, label: 'Upcoming'),
];

/// Home's lists as one line of type over a rule, with what narrows and shows
/// them at its end. The line stays while the list scrolls under it.
class _HomeToolbar extends StatelessWidget {
  const _HomeToolbar({
    required this.selected,
    required this.onSelect,
    required this.formats,
    required this.controls,
    required this.dock,
  });

  /// Null while search results are shown.
  final ge.GroupEventCategory? selected;
  final ValueChanged<ge.GroupEventCategory> onSelect;

  /// The time controls and other quick filters of a dated list. They take a
  /// line of their own where the first has no room.
  final Widget? formats;
  final List<Widget> controls;
  final Widget dock;

  static const List<(ge.GroupEventCategory, String)> _lists = [
    (ge.GroupEventCategory.forYou, 'For You'),
    (ge.GroupEventCategory.past, 'Past'),
    (ge.GroupEventCategory.current, 'Current'),
    (ge.GroupEventCategory.upcoming, 'Upcoming'),
  ];
  static const double _height = 52;
  static const double _labelSize = 15;
  static const double _formatsWidth = 356;
  static const double _controlsWidth = 330;

  @override
  Widget build(BuildContext context) {
    final line = Border(bottom: BorderSide(color: context.chessColors.divider));
    return LayoutBuilder(
      builder: (context, constraints) {
        final tabs = DesktopUnderlineTab.widthOf(context, [
          for (final (_, label) in _lists) label,
        ], fontSize: _labelSize);
        final room =
            constraints.maxWidth -
            2 * kTournamentEventGridPadding -
            tabs -
            _controlsWidth;
        final inline = formats != null && room >= _formatsWidth;
        final spare = room - (inline ? _formatsWidth : 0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: _height,
              decoration: BoxDecoration(border: line),
              padding: const EdgeInsets.only(
                left: kTournamentEventGridPadding - DesktopUnderlineTab.padding,
                right: kTournamentEventGridPadding,
              ),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.max(
                        tabs - math.max(0, -room),
                        constraints.maxWidth * .4,
                      ),
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final (list, label) in _lists)
                            DesktopUnderlineTab(
                              label: label,
                              selected: list == selected,
                              height: _height,
                              fontSize: _labelSize,
                              onPress: () => onSelect(list),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child:
                        spare >= DesktopDiscoveryDock.width + 24
                            ? Center(child: dock)
                            : const SizedBox.shrink(),
                  ),
                  if (inline) ...[formats!, const SizedBox(width: 8)],
                  for (final (index, control) in controls.indexed) ...[
                    if (index > 0) const SizedBox(width: 8),
                    control,
                  ],
                ],
              ),
            ),
            if (formats != null && !inline)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  kTournamentEventGridPadding,
                  12,
                  kTournamentEventGridPadding,
                  0,
                ),
                child: Align(alignment: Alignment.centerLeft, child: formats),
              ),
          ],
        );
      },
    );
  }
}

String _formatCaption(EventFormat format) =>
    format == EventFormat.standard ? 'Classical' : format.caption;

int _activeEventFilterCount(FilterPopupState state) {
  final rangeChanged =
      state.eloRange.start > defaultFilterPopupState.eloRange.start ||
      state.eloRange.end < defaultFilterPopupState.eloRange.end;
  return state.formatsAndStates.length + (rangeChanged ? 1 : 0);
}

class _DesktopEventFilterButton extends StatelessWidget {
  const _DesktopEventFilterButton({
    required this.activeCount,
    required this.onPressed,
    required this.height,
  });

  final int activeCount;
  final VoidCallback onPressed;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isActive = activeCount > 0;
    return DesktopTooltip(
      message: isActive ? '$activeCount active event filters' : 'Event filters',
      // Render as a one-segment sibling of the DesktopSegmentedTabs beside it:
      // the identical 38px dark-zinc forui pill (surface, radius, divider
      // border) wrapping a segment-styled FButton, reusing the tabs' own
      // segment style. So Filters belongs to the same forui chrome instead of
      // reading as a stray, differently-shaped button.
      child: FTheme(
        data: context.chessColors.forui,
        child: Container(
          height: height,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: context.chessColors.panel,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: context.chessColors.divider),
          ),
          child: FButton(
            style: desktopSegmentButtonStyle(context, selected: isActive),
            mainAxisSize: MainAxisSize.min,
            onPress: onPressed,
            prefix: const Icon(Icons.tune_rounded),
            child: Text(isActive ? 'Filters · $activeCount' : 'Filters'),
          ),
        ),
      ),
    );
  }
}

class _CompactEventsExploreDialog extends StatelessWidget {
  const _CompactEventsExploreDialog({
    this.title = 'Explore',
    required this.animation,
    required this.actions,
    required this.showGameView,
  });

  final String title;
  final Animation<double> animation;
  final List<(String, IconData, VoidCallback)> actions;
  final bool showGameView;

  @override
  Widget build(BuildContext context) {
    return FDialog(
      animation: animation,
      title: Text(title),
      direction: Axis.horizontal,
      style: _compactEventsDialogStyle,
      actions: [
        FButton(
          style: FButtonStyle.ghost(),
          onPress: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
      body: SizedBox(
        width: 320,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (label, icon, open) in actions)
                SizedBox(
                  height: 44,
                  child: FButton(
                    style: desktopSegmentButtonStyle(context, selected: false),
                    mainAxisAlignment: MainAxisAlignment.start,
                    prefix: Icon(icon),
                    onPress: () {
                      Navigator.of(context).pop();
                      open();
                    },
                    child: Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              if (showGameView) ...[
                const SizedBox(height: 12),
                const Text('Game view'),
                const GameViewModeToggle(buttonSize: 44),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

FDialogStyle _compactEventsDialogStyle(FDialogStyle style) =>
    style.copyWith(insetPadding: const EdgeInsets.all(12));

class _DesktopEventFilterDialog extends ConsumerWidget {
  const _DesktopEventFilterDialog({
    required this.animation,
    required this.initialCategory,
    required this.onApply,
    required this.onReset,
  });

  final Animation<double> animation;
  final ge.GroupEventCategory initialCategory;
  final ValueChanged<FilterPopupState> onApply;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = isCompactWebLayout(context);
    final state = ref.watch(filterPopupProvider);
    final filterController = ref.read(groupEventFilterProvider);
    final formatLabels = EventFormat.values.map(_formatCaption).toList();
    final formats = filterController.getFormats();
    final statusLabels = filterController.getReadableGameState();
    final statuses = filterController.getGameState();
    final reset = FButton(
      style: compact ? FButtonStyle.ghost() : FButtonStyle.outline(),
      onPress: onReset,
      child:
          compact
              ? const Flexible(child: Text('Reset', maxLines: 1))
              : const Text('Reset'),
    );
    final apply = FButton(
      style: FButtonStyle.primary(),
      onPress: () => onApply(state),
      child:
          compact
              ? const Flexible(child: Text('Apply', maxLines: 1))
              : const Text('Apply'),
    );

    return FDialog(
      animation: animation,
      direction: Axis.horizontal,
      style: compact ? _compactEventsDialogStyle : null,
      title: Row(
        children: [
          const Expanded(child: Text('Event filters')),
          FButton.icon(
            style: FButtonStyle.ghost(),
            onPress: () => Navigator.of(context).maybePop(),
            child: const Icon(Icons.close_rounded, size: 16),
          ),
        ],
      ),
      body: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.chessColors.hover,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: context.chessColors.divider),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.travel_explore_rounded,
                        size: 16,
                        color: context.chessColors.secondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          initialCategory == ge.GroupEventCategory.forYou
                              ? 'For You feed'
                              : 'Past, Current and Upcoming events',
                          style: TextStyle(
                            color: context.chessColors.secondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const _DesktopFilterSectionLabel('Format'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < formats.length; i++)
                    _DesktopFilterChip(
                      asset: _eventTimeControlAsset(formats[i]),
                      label: formatLabels[i],
                      selected: state.formatsAndStates.contains(formats[i]),
                      onPressed:
                          () => ref
                              .read(filterPopupProvider.notifier)
                              .toggleFormatOrState(formats[i]),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const _DesktopFilterSectionLabel('Event status'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < statuses.length; i++)
                    _DesktopFilterChip(
                      label: statusLabels[i],
                      selected: state.formatsAndStates.contains(statuses[i]),
                      onPressed:
                          () => ref
                              .read(filterPopupProvider.notifier)
                              .toggleFormatOrState(statuses[i]),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const _DesktopFilterSectionLabel('Average rating'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _DesktopRatingPresetChip(
                    label: 'All ratings',
                    range: defaultFilterPopupState.eloRange,
                    state: state,
                  ),
                  _DesktopRatingPresetChip(
                    label: '2600+',
                    range: const RangeValues(2600, 3200),
                    state: state,
                  ),
                  _DesktopRatingPresetChip(
                    label: '2400–2599',
                    range: const RangeValues(2400, 2599),
                    state: state,
                  ),
                  _DesktopRatingPresetChip(
                    label: 'Under 2400',
                    range: const RangeValues(0, 2399),
                    state: state,
                  ),
                ],
              ),
              // On For You these filters are a Smart Event: show the one
              // they make before the reader applies them.
              if (initialCategory == ge.GroupEventCategory.forYou)
                if (smartEventRequestFromFilterState(state)
                    case final preview?) ...[
                  const SizedBox(height: 18),
                  SmartEventFilterPreview(request: preview),
                ],
            ],
          ),
        ),
      ),
      actions: [
        if (compact) Expanded(child: reset) else reset,
        if (compact) Expanded(child: apply) else apply,
      ],
    );
  }
}

class _DesktopFilterSectionLabel extends StatelessWidget {
  const _DesktopFilterSectionLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class _DesktopRatingPresetChip extends ConsumerWidget {
  const _DesktopRatingPresetChip({
    required this.label,
    required this.range,
    required this.state,
  });

  final String label;
  final RangeValues range;
  final FilterPopupState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected =
        state.eloRange.start == range.start && state.eloRange.end == range.end;
    return _DesktopFilterChip(
      label: label,
      selected: selected,
      onPressed:
          () => ref.read(filterPopupProvider.notifier).setEloRange(range),
    );
  }
}

class _DesktopFilterChip extends StatelessWidget {
  const _DesktopFilterChip({
    this.asset,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String? asset;
  final String label;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    // Same forui pill as the segmented tabs + Filters button: selected reads
    // as a primary tint, not a heavy outline/solid FButton. Keeps the dialog
    // consistent with the rest of the desktop chrome. No check-icon prefix —
    // it shifted width on toggle; the tint already signals selection.
    final text = Text(label, maxLines: 2, overflow: TextOverflow.ellipsis);
    final button = FButton(
      style: desktopSegmentButtonStyle(context, selected: selected, wrap: true),
      mainAxisSize: MainAxisSize.min,
      selected: selected,
      prefix:
          asset == null
              ? null
              : Image.asset(
                asset!,
                color: context.chessColors.tempoAssetTint(asset!),
                width: 18,
                height: 18,
                excludeFromSemantics: true,
              ),
      onPress: onPressed,
      child: compact ? Flexible(child: text) : text,
    );
    return compact
        ? ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: button,
        )
        : button;
  }
}

class _TournamentBrowser extends StatelessWidget {
  const _TournamentBrowser({
    required this.tournaments,
    required this.storageKey,
    required this.selectedId,
    required this.onSelect,
    required this.onActivate,
    required this.loadingId,
    required this.tileKeys,
    required this.scrollController,
    this.showStatusBadge = true,
  });

  final List<GroupEventCardModel> tournaments;
  final PageStorageKey<String> storageKey;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final ValueChanged<GroupEventCardModel> onActivate;
  final String? loadingId;
  final Map<String, GlobalKey> tileKeys;
  final ScrollController scrollController;
  final bool showStatusBadge;

  @override
  Widget build(BuildContext context) {
    if (tournaments.isEmpty) {
      return const _EmptyTournamentList();
    }

    return _TournamentEventGrid(
      tournaments: tournaments,
      storageKey: storageKey,
      selectedId: selectedId,
      loadingId: loadingId,
      onSelect: onSelect,
      onActivate: onActivate,
      tileKeys: tileKeys,
      scrollController: scrollController,
      showStatusBadge: showStatusBadge,
    );
  }
}

/// Owns arrow/Page/Home/End/Enter for the Current/Past event grid the same
/// way For You owns its selection host: local [Focus] first, with a
/// [HardwareKeyboard] fallback when shell chrome (or [PaneKeyboardScroll])
/// holds primary focus so selection still moves instead of bare scrolling.
class _TournamentEventGridKeyboardHost extends StatefulWidget {
  const _TournamentEventGridKeyboardHost({
    super.key,
    required this.focusNode,
    this.enabled = true,
    required this.tournaments,
    required this.selectedId,
    required this.onSelectedIdChanged,
    required this.onActivate,
    required this.tileKeys,
    required this.child,
  });

  final FocusNode focusNode;
  final bool enabled;
  final List<GroupEventCardModel> tournaments;
  final String? selectedId;
  final ValueChanged<String> onSelectedIdChanged;
  final ValueChanged<GroupEventCardModel> onActivate;
  final Map<String, GlobalKey> tileKeys;
  final Widget child;

  @override
  State<_TournamentEventGridKeyboardHost> createState() =>
      _TournamentEventGridKeyboardHostState();
}

class _TournamentEventGridKeyboardHostState
    extends State<_TournamentEventGridKeyboardHost> {
  ValueListenable<TickerModeData>? _tickerMode;

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyboard);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (TickerMode.valuesOf(context).enabled) {
        widget.focusNode.requestFocus();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.enabled) return;
    // PersistentIndexedStack wraps inactive tabs in TickerMode+ExcludeFocus.
    // Reclaim focus when this pane becomes the live tab again.
    final notifier = TickerMode.getValuesNotifier(context);
    if (!identical(notifier, _tickerMode)) {
      _tickerMode?.removeListener(_handleTickerModeChanged);
      _tickerMode = notifier..addListener(_handleTickerModeChanged);
    }
  }

  void _handleTickerModeChanged() {
    if (_tickerMode?.value.enabled != true) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && TickerMode.valuesOf(context).enabled) {
        widget.focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _tickerMode?.removeListener(_handleTickerModeChanged);
    if (widget.enabled) {
      HardwareKeyboard.instance.removeHandler(_handleGlobalKeyboard);
    }
    super.dispose();
  }

  bool _hasNavigationModifier() {
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight) ||
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
  }

  bool _hasEditableTextFocus() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _handleGlobalKeyboard(KeyEvent event) {
    if (!mounted || !widget.focusNode.canRequestFocus) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final key = event.logicalKey;
    final isRelevant = _isGridNavigationKey(key) || _isActivationKey(key);
    // Inactive tabs stay mounted under TickerMode(false). Must not steal
    // arrow/Page/Home/End from the active pane (For You activeId /
    // PaneKeyboardScroll TickerMode contract).
    if (!shouldTournamentEventGridHandleGlobalKey(
      mounted: mounted,
      tickerModeEnabled: TickerMode.valuesOf(context).enabled,
      hostHasFocus: widget.focusNode.hasFocus,
      hasNavigationModifier: _hasNavigationModifier(),
      hasEditableTextFocus: _hasEditableTextFocus(),
      isRelevantKey: isRelevant,
    )) {
      return false;
    }
    final result = _handleKeyEvent(event);
    if (result == KeyEventResult.handled) return true;
    // Active host only: never fall back to PaneKeyboardScroll pixel-scroll.
    return _isGridNavigationKey(key);
  }

  bool _isGridNavigationKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end;
  }

  bool _isActivationKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
  }

  KeyEventResult _handleKeyEvent(KeyEvent event) {
    final tournaments = widget.tournaments;
    if (tournaments.isEmpty) return KeyEventResult.ignored;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final isEnter = _isActivationKey(key);
    if (!_isGridNavigationKey(key) && !isEnter) {
      return KeyEventResult.ignored;
    }

    final tournamentIds = [for (final tournament in tournaments) tournament.id];
    final base = resolveTournamentEventGridSelectionIndex(
      ids: tournamentIds,
      selectedId: widget.selectedId,
    );
    final currentTournament = tournaments[base];
    // Nothing is marked until a key is used: the first one marks a card, and
    // Enter never opens one that is not marked.
    if (!tournamentIds.contains(widget.selectedId)) {
      if (isEnter) return KeyEventResult.ignored;
      if (!widget.focusNode.hasFocus) widget.focusNode.requestFocus();
      widget.onSelectedIdChanged(currentTournament.id);
      return KeyEventResult.handled;
    }

    void scrollEventIntoView(String id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = widget.tileKeys[id]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.5,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
          );
        }
      });
    }

    if (isEnter) {
      if (!widget.focusNode.hasFocus) widget.focusNode.requestFocus();
      widget.onActivate(currentTournament);
      return KeyEventResult.handled;
    }

    final paneWidth = context.size?.width ?? MediaQuery.sizeOf(context).width;
    final columns =
        isCompactWebLayout(context)
            ? calculateCompactTournamentEventGridColumns(paneWidth)
            : calculateTournamentEventGridColumns(paneWidth);
    final intent = switch (key) {
      LogicalKeyboardKey.arrowRight =>
        TournamentEventGridNavigationIntent.right,
      LogicalKeyboardKey.arrowLeft => TournamentEventGridNavigationIntent.left,
      LogicalKeyboardKey.arrowDown => TournamentEventGridNavigationIntent.down,
      LogicalKeyboardKey.arrowUp => TournamentEventGridNavigationIntent.up,
      LogicalKeyboardKey.pageDown =>
        TournamentEventGridNavigationIntent.pageDown,
      LogicalKeyboardKey.pageUp => TournamentEventGridNavigationIntent.pageUp,
      LogicalKeyboardKey.home => TournamentEventGridNavigationIntent.home,
      LogicalKeyboardKey.end => TournamentEventGridNavigationIntent.end,
      _ => null,
    };
    if (intent == null) return KeyEventResult.ignored;

    final newId = nextTournamentEventGridSelectedId(
      ids: tournamentIds,
      selectedId: widget.selectedId,
      columns: columns,
      intent: intent,
      pageRows: kDesktopListPageStep,
    );
    if (newId == null) return KeyEventResult.handled;
    if (!widget.focusNode.hasFocus) widget.focusNode.requestFocus();
    // Edge clamp: resolved target is the same card already highlighted.
    if (newId == currentTournament.id) {
      return KeyEventResult.handled;
    }
    widget.onSelectedIdChanged(newId);
    scrollEventIntoView(newId);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Focus(
      focusNode: widget.focusNode,
      autofocus: true,
      canRequestFocus: true,
      onKeyEvent: (node, event) => _handleKeyEvent(event),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: (_) {
          if (!widget.focusNode.hasFocus) widget.focusNode.requestFocus();
        },
        child: widget.child,
      ),
    );
  }
}

class _TournamentEventGrid extends StatelessWidget {
  const _TournamentEventGrid({
    required this.tournaments,
    required this.storageKey,
    required this.selectedId,
    required this.loadingId,
    required this.onSelect,
    required this.onActivate,
    required this.tileKeys,
    required this.scrollController,
    this.showStatusBadge = true,
  });

  final List<GroupEventCardModel> tournaments;
  final PageStorageKey<String> storageKey;

  /// The card the arrow keys stand on, or the event last opened.
  final String? selectedId;
  final String? loadingId;
  final ValueChanged<String> onSelect;
  final ValueChanged<GroupEventCardModel> onActivate;
  final Map<String, GlobalKey> tileKeys;
  final ScrollController scrollController;
  final bool showStatusBadge;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            compact
                ? calculateCompactTournamentEventGridColumns(
                  constraints.maxWidth,
                )
                : calculateTournamentEventGridColumns(constraints.maxWidth);
        Widget tile(BuildContext context, int i) {
          final tournament = tournaments[i];
          final key = tileKeys.putIfAbsent(
            tournament.id,
            () => GlobalKey(debugLabel: 'tournament-tile-${tournament.id}'),
          );
          return KeyedSubtree(
            key: key,
            child: _TournamentRowTile(
              tournament: tournament,
              selected: !compact && tournament.id == selectedId,
              width: tournamentEventGridCardWidth(
                width: constraints.maxWidth,
                columns: columns,
              ),
              loading: tournament.id == loadingId,
              showStatusBadge: showStatusBadge,
              onTap: () {
                onSelect(tournament.id);
                onActivate(tournament);
              },
            ),
          );
        }

        final padding = EdgeInsets.fromLTRB(
          compact ? 12 : kTournamentEventGridPadding,
          compact ? 8 : 18,
          compact ? 12 : kTournamentEventGridPadding,
          24,
        );
        if (!compact) {
          return ListView.builder(
            key: storageKey,
            controller: scrollController,
            physics: const DesktopScrollPhysics(),
            padding: padding,
            itemCount: _EventRow.countFor(tournaments.length, columns),
            itemBuilder:
                (context, row) => _EventRow(
                  row: row,
                  columns: columns,
                  itemCount: tournaments.length,
                  itemBuilder: tile,
                ),
          );
        }
        return GridView.builder(
          key: storageKey,
          controller: scrollController,
          clipBehavior: Clip.none,
          physics: const DesktopScrollPhysics(),
          padding: padding,
          itemCount: tournaments.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: kCompactEventGridSpacing,
            crossAxisSpacing: kCompactEventGridSpacing,
            mainAxisExtent: _compactEventCardHeight(context),
          ),
          itemBuilder: tile,
        );
      },
    );
  }
}

/// Home's event cards for another page's list, in Home's own columns.
class HomeEventSliverGrid extends StatelessWidget {
  const HomeEventSliverGrid({
    super.key,
    required this.events,
    required this.onOpen,
  });

  final List<GroupEventCardModel> events;
  final ValueChanged<GroupEventCardModel> onOpen;

  @override
  Widget build(BuildContext context) {
    final compact = isCompactWebLayout(context);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        final columns =
            compact
                ? calculateCompactTournamentEventGridColumns(width)
                : calculateTournamentEventGridColumns(width);
        Widget tile(BuildContext context, int i) => _TournamentRowTile(
          key: ValueKey(events[i].id),
          tournament: events[i],
          selected: false,
          loading: false,
          width: tournamentEventGridCardWidth(width: width, columns: columns),
          onTap: () => onOpen(events[i]),
        );
        if (compact) {
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: kCompactEventGridSpacing,
              crossAxisSpacing: kCompactEventGridSpacing,
              mainAxisExtent: _compactEventCardHeight(context),
            ),
            itemCount: events.length,
            itemBuilder: tile,
          );
        }
        return SliverList.builder(
          itemCount: _EventRow.countFor(events.length, columns),
          itemBuilder:
              (context, row) => _EventRow(
                row: row,
                columns: columns,
                itemCount: events.length,
                itemBuilder: tile,
              ),
        );
      },
    );
  }
}

/// One row of Home's event cards, as tall as its longest name needs.
class _EventRow extends StatelessWidget {
  const _EventRow({
    required this.row,
    required this.columns,
    required this.itemCount,
    required this.itemBuilder,
  });

  final int row;
  final int columns;

  /// Cards in the whole list.
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  static int countFor(int itemCount, int columns) =>
      (itemCount / columns).ceil();

  @override
  Widget build(BuildContext context) {
    final last = row == countFor(itemCount, columns) - 1;
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : kTournamentEventGridSpacing),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: kTournamentEventGridSpacing,
          children: [
            for (var i = row * columns; i < (row + 1) * columns; i++)
              Expanded(
                child:
                    i < itemCount
                        ? itemBuilder(context, i)
                        : const SizedBox.shrink(),
              ),
          ],
        ),
      ),
    );
  }
}

class _TournamentRowTile extends StatefulWidget {
  const _TournamentRowTile({
    super.key,
    required this.tournament,
    required this.selected,
    required this.loading,
    required this.onTap,
    this.width = 0,
    this.showStatusBadge = true,
  });

  /// The desktop card's width in its grid.
  final double width;

  final GroupEventCardModel tournament;
  final bool selected;
  final bool showStatusBadge;
  final bool loading;
  final VoidCallback onTap;

  @override
  State<_TournamentRowTile> createState() => _TournamentRowTileState();
}

class _TournamentRowTileState extends State<_TournamentRowTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = widget.tournament;
    if (isCompactWebLayout(context)) {
      return DesktopEventContextMenu(
        event: t,
        onOpen: widget.onTap,
        child: ClickCursor(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            // The title and star are sibling actions for assistive technology.
            excludeFromSemantics: true,
            onTap: widget.onTap,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            child: _CompactEventCardBody(
              event: t,
              showStatus: widget.showStatusBadge,
              pressed: _pressed,
              onOpen: widget.onTap,
            ),
          ),
        ),
      );
    }
    return _HomeEventCard(
      event: t,
      width: widget.width,
      selected: widget.selected,
      loading: widget.loading,
      showCompleted: widget.showStatusBadge,
      onOpen: widget.onTap,
    );
  }
}

double _compactEventCardHeight(BuildContext context) {
  final extraLineHeight = MediaQuery.textScalerOf(context).scale(15) - 15;
  return 116 + extraLineHeight.clamp(0, double.infinity) * 5;
}

class _CompactEventCardBody extends ConsumerWidget {
  const _CompactEventCardBody({
    required this.event,
    required this.showStatus,
    required this.pressed,
    required this.onOpen,
  });

  final VoidCallback onOpen;
  final GroupEventCardModel event;
  final bool showStatus;
  final bool pressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = showStatus && _eventCardIsLive(context, ref, event);
    final status =
        showStatus && !live
            ? switch (event.tourEventCategory) {
              TourEventCategory.live => null,
              TourEventCategory.upcoming => 'Upcoming',
              TourEventCategory.completed =>
                watchCardNextRound(context, ref, event) == null
                    ? 'Completed'
                    : null,
              TourEventCategory.ongoing => null,
            }
            : null;
    final speed = watchEventCardSpeed(ref, event).timeControl.trim();
    final metadata = [
      if (speed.isNotEmpty) speed,
      if (_eventDates(event) case final dates when dates.isNotEmpty) dates,
    ].join(' · ');

    return AnimatedContainer(
      duration:
          MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : _kCardHoverFade,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: pressed ? context.chessColors.hover : context.chessColors.panel,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
        child: Row(
          children: [
            SizedBox.square(
              dimension: 62,
              child: _DesktopEventVisual(
                event: event,
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                container: true,
                button: true,
                onTap: onOpen,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (live)
                      const LiveIndicator.label(fontSize: 11)
                    else if (status != null)
                      Text(
                        status,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _categoryInk(context, event.tourEventCategory),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    Text(
                      event.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 15,
                        height: 1.17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (metadata.isNotEmpty)
                      Text(
                        metadata,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 11,
                        ),
                      ),
                    DesktopEventCountdownLine(event: event, topGap: 2),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            SizedBox.square(
              dimension: 44,
              child: DesktopEventFavoriteIconButton(event: event),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card's one status line: live now, the next round's countdown, or
/// finished. An upcoming event with no scheduled round says "Upcoming".
class _EventCardStatus extends ConsumerWidget {
  const _EventCardStatus({required this.event, required this.showCompleted});

  final GroupEventCardModel event;
  final bool showCompleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (_eventCardIsLive(context, ref, event)) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: LiveIndicator.label(),
      );
    }
    if (watchCardNextRound(context, ref, event) != null) {
      // "Round 7 · starts in 16h 50m", in the accent.
      return Align(
        alignment: Alignment.centerLeft,
        child: DesktopEventCountdownLine(event: event),
      );
    }
    switch (event.tourEventCategory) {
      case TourEventCategory.live:
        return const SizedBox.shrink();
      case TourEventCategory.completed:
        return Text(
          showCompleted ? 'Completed' : '',
          style: TextStyle(
            color: context.chessColors.subduedText(darkAlpha: 0.6),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        );
      case TourEventCategory.ongoing:
      case TourEventCategory.upcoming:
        return Text(
          event.tourEventCategory == TourEventCategory.upcoming
              ? 'Upcoming'
              : '',
          style: TextStyle(
            color: context.chessColors.subduedText(darkAlpha: 0.6),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        );
    }
  }
}

/// The shared Live rule ([isEventLive]) for a Home event card: its live
/// category, or its id in the live event set. The signed-out projection is a
/// detached snapshot and keeps the category it was rendered with; an archive
/// (completed) card is never live.
bool _eventCardIsLive(
  BuildContext context,
  WidgetRef ref,
  GroupEventCardModel event,
) {
  final category = event.tourEventCategory;
  if (category == TourEventCategory.completed) return false;
  final live = category == TourEventCategory.live;
  if (SignedOutEventsPresentationScope.maybeOf(context) != null) return live;
  return watchIsEventLive(ref, isLiveCategory: live, eventIds: [event.id]);
}

Color _categoryInk(BuildContext context, TourEventCategory category) =>
    switch (category) {
      TourEventCategory.live || TourEventCategory.upcoming =>
        context.chessColors.isLight
            ? context.chessColors.active
            : context.chessColors.accent,
      TourEventCategory.ongoing ||
      TourEventCategory.completed => context.chessColors.metadata,
    };

/// Broadcast pictures are made twice as wide as high, so none is cropped.
const double kEventCardCoverAspect = 2;
const double kEventCardStatusHeight = 16;

/// The text under the cover for a name on one line, which the placeholders
/// draw: the dates, the place and the round under it.
const double kEventCardBodyHeight = 105;

/// An event's days as the Events page writes them.
String _eventDates(GroupEventCardModel event, {DateTime? now}) =>
    groupEventDatesLabel(event, now: now ?? DateTime.now());

/// "Dec 1–11 · Blitz · Avg 2576": the dates, the time control unless it is
/// the default Standard, and the average.
@visibleForTesting
String eventCardMetaLine(GroupEventCardModel event, {DateTime? now}) {
  final dates = _eventDates(event, now: now);
  final control = event.timeControl.trim();
  return [
    if (dates.isNotEmpty) dates,
    if (control.isNotEmpty && control.toLowerCase() != 'standard') control,
    if (event.maxAvgElo > 0) 'Avg ${event.maxAvgElo}',
  ].join(' · ');
}

String _eventMetaLine(GroupEventCardModel tournament) {
  final dates = _eventDates(tournament);
  final parts = <String>[
    if (dates.isNotEmpty) dates,
    if (eventLocationLabel(tournament.location) case final place
        when place.isNotEmpty)
      place,
  ];
  return parts.isEmpty ? 'Dates to be announced' : parts.join(' · ');
}

/// A broadcast's own word for its time control, as the filters say it.
String _tempoCaption(String timeControl) {
  final name = timeControl.trim();
  return name.isEmpty || name.toLowerCase() == 'standard' ? 'Classical' : name;
}

String _eventTimeControlAsset(String timeControl) {
  final normalized = timeControl.toLowerCase();
  if (normalized.contains('ultra')) return 'assets/pngs/ultra_bullet.png';
  if (normalized.contains('bullet')) return 'assets/pngs/bullet.png';
  if (normalized.contains('blitz')) return 'assets/pngs/blitz.png';
  if (normalized.contains('rapid')) return 'assets/pngs/rapid.png';
  return 'assets/pngs/classical.png';
}

class _LoadingState extends ConsumerWidget {
  const _LoadingState({this.feed = false});

  /// The For You feed is loading, not a grid of events.
  final bool feed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isCompactWebLayout(context)) {
      return Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: DesktopSpinner(
            fixedArc: true,
            semanticsLabel: 'Loading events',
            strokeWidth: 2.5,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!feed) {
          return EventCardsPending(
            columns: calculateTournamentEventGridColumns(constraints.maxWidth),
            coverAspect: kEventCardCoverAspect,
            bodyHeight: kEventCardBodyHeight,
          );
        }
        final available = math.max(
          0.0,
          constraints.maxWidth -
              2 * kTournamentEventGridPadding -
              _ForYouEventSection.besideGames,
        );
        return EventFeedPending(
          eventWidth: _ForYouEventSection.eventCardWidth,
          gap: _ForYouEventSection.eventToGamesGap,
          inset: _ForYouEventField.padding,
          rowGap: _ForYouEventSection.rowGap,
          gameWidth:
              DesktopForYouStripLayout.compute(
                available: available,
                gameCount: 1,
              ).cardWidth,
          gameGap: DesktopForYouStripLayout.gap,
          gameHeight: DesktopForYouStripLayout.heightFor(
            DesktopCardLayout.grid,
            available: available,
          ),
        );
      },
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    this.title = 'Could not load tournaments',
    required this.message,
    required this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: context.chessColors.error,
              size: 28,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            FTheme(
              data: context.chessColors.forui,
              child: FButton(
                style: FButtonStyle.ghost(),
                onPress: onRetry,
                child: const Text('Retry'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyTournamentList extends StatelessWidget {
  const _EmptyTournamentList();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.event_busy_outlined,
              color: context.chessColors.metadata,
              size: 28,
            ),
            SizedBox(height: 12),
            Text(
              'No tournaments in this view',
              style: TextStyle(
                color: context.chessColors.secondary,
                fontSize: 13,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Try a different category or sign in to load For You.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// FOR YOU FEED
// ============================================================================

class _ForYouCardSelection {
  const _ForYouCardSelection({
    required this.eventId,
    required this.column,
    this.gameIndex = 0,
    this.gameId,
  });

  final String eventId;
  final EventGameCardFocusColumn column;
  final int gameIndex;
  final String? gameId;

  bool get isEvent => column == EventGameCardFocusColumn.event;
  bool get isGame => column == EventGameCardFocusColumn.game;

  bool matches(_ForYouCardSelection other) {
    return eventId == other.eventId &&
        column == other.column &&
        gameIndex == other.gameIndex &&
        gameId == other.gameId;
  }
}

class _ForYouNavigationBookmark {
  const _ForYouNavigationBookmark({this.selection, this.scrollOffset = 0});

  final _ForYouCardSelection? selection;
  final double scrollOffset;
}

final _forYouNavigationBookmarkProvider =
    StateProvider.family<_ForYouNavigationBookmark, String>(
      (ref, tabId) => const _ForYouNavigationBookmark(),
    );

/// Full-width desktop version of the tablet For You hierarchy: compact
/// destination cards, then one event per row with a responsive line of larger
/// board previews.
///
/// Sources:
///   - `forYouEventsProvider`         → paginated events
///   - `forYouEventSnapshotProvider`  → per-event games (lazily watched per row)
/// The real For You feed for widget tests, without the pane chrome and
/// access gate around it.
@visibleForTesting
Widget buildDesktopForYouFeedForTesting({
  required String tabId,
  ValueChanged<GroupEventCardModel>? onOpenTournament,
}) {
  return _ForYouFeed(
    tabId: tabId,
    onOpenTournament: onOpenTournament ?? (_) {},
  );
}

class _ForYouFeed extends ConsumerStatefulWidget {
  const _ForYouFeed({
    super.key,
    required this.tabId,
    required this.onOpenTournament,
    this.todayCards,
    this.readOnlyPresentation = false,
    this.presentationData,
  });

  final String tabId;
  final bool readOnlyPresentation;
  final SignedOutEventsPresentationData? presentationData;
  final void Function(GroupEventCardModel) onOpenTournament;
  final Widget? todayCards;

  @override
  ConsumerState<_ForYouFeed> createState() => _ForYouFeedState();
}

class _ForYouFeedState extends ConsumerState<_ForYouFeed> {
  static const Duration _kScrollIdleDelay = Duration(milliseconds: 180);
  // Mode-aware cache extents. Board-grid rows pre-render real chessboards
  // off-screen; keep that window to about two rows so the cache doesn't
  // quietly own a dozen heavy cards, but wide enough that a row mounted
  // mid-scroll fills in its boards (a few per frame, see
  // DesktopForYouGamesPreview) before it reaches the edge. Compact rows are
  // cheap, so we can keep a wider cache for smoother scrolls.
  static const double _kCompactCacheExtent = 900;
  static const double _kBoardCacheExtent = 640;

  final FocusNode _focusNode = FocusNode(
    debugLabel: 'DesktopForYouEventGameCards',
  );
  late final ScrollController _scroll;
  final Set<String> _animatedEventIds = <String>{};
  final Map<String, GlobalKey> _eventKeys = <String, GlobalKey>{};
  final Map<String, GlobalKey> _selectionItemKeys = <String, GlobalKey>{};
  final Map<String, List<String>> _visibleGameIds = <String, List<String>>{};
  final Map<String, bool> _eventVisibility = <String, bool>{};
  late final ScrollIdleTimer _scrollIdleTimer = ScrollIdleTimer(
    _kScrollIdleDelay,
    _markLiveCardsIdle,
  );

  /// True while the feed scrolls. Game strips that mount then build their
  /// cards across frames instead of all in one.
  final ValueNotifier<bool> _scrollBusy = ValueNotifier<bool>(false);
  _ForYouCardSelection? _selection;

  /// Whether [_selection] is drawn. It always stands somewhere for the arrow
  /// keys to start from, but a reader who has not chosen anything sees no ring.
  bool _selectionShown = false;
  bool _liveCardsPausedForScroll = false;
  bool _keyboardScrollingActive = false;
  int? _middleDragPointer;
  double? _middleDragLastY;
  double _lastScrollOffset = 0;
  int _visibilityRequestSerial = 0;
  bool _restoreSelectionPending = false;
  int _eventColumns = 2;
  late final StateController<_ForYouNavigationBookmark>
  _navigationBookmarkController;
  late final StateController<Set<String>> _liveCardsPauseReasonsController;

  String get _liveCardsPauseReason => 'desktop_for_you_scroll_${widget.tabId}';

  @override
  void initState() {
    super.initState();
    if (widget.readOnlyPresentation) {
      _scroll = DesktopScrollController(keepScrollOffset: false);
      return;
    }
    _navigationBookmarkController = ref.read(
      _forYouNavigationBookmarkProvider(widget.tabId).notifier,
    );
    _liveCardsPauseReasonsController = ref.read(
      liveGameCardsPauseReasonsProvider.notifier,
    );
    final bookmark = ref.read(_forYouNavigationBookmarkProvider(widget.tabId));
    _selection = bookmark.selection;
    _selectionShown = bookmark.selection != null;
    _lastScrollOffset = bookmark.scrollOffset;
    _restoreSelectionPending = bookmark.selection != null;
    _scroll = DesktopScrollController(
      initialScrollOffset:
          bookmark.scrollOffset.clamp(0.0, double.infinity).toDouble(),
    );
    _scroll.addListener(_onScroll);
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyboardScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focusNode.requestFocus();
      _restoreSavedSelectionIfPossible();
    });
  }

  @override
  void dispose() {
    // Category switches unmount this feed during tree finalization. Publish
    // its saved position and resume live cards after that widget lifecycle.
    if (!widget.readOnlyPresentation) {
      scheduleMicrotask(() {
        if (_navigationBookmarkController.mounted) {
          _persistNavigationBookmark();
        }
        if (_liveCardsPauseReasonsController.mounted) {
          _setLiveCardsPausedForScroll(false);
        }
      });
    }
    releaseGameCardEvalScrollGate(this);
    _scrollIdleTimer.cancel();
    _scroll.removeListener(_onScroll);
    if (!widget.readOnlyPresentation) {
      HardwareKeyboard.instance.removeHandler(_handleGlobalKeyboardScroll);
    }
    _focusNode.dispose();
    _scroll.dispose();
    _scrollBusy.dispose();
    super.dispose();
  }

  void scrollToTop() {
    if (!_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOut,
      );
    }
  }

  void _onScroll() {
    if (widget.readOnlyPresentation || !mounted || !_scroll.hasClients) return;
    _lastScrollOffset = _scroll.position.pixels;
    _markScrolling();
    final max = _scroll.position.maxScrollExtent;
    final cur = _scroll.position.pixels;
    if (max - cur <= 300) {
      ref.read(forYouEventsProvider.notifier).loadMore();
    }
  }

  void _persistNavigationBookmark() {
    if (widget.readOnlyPresentation) return;
    _navigationBookmarkController.state = _ForYouNavigationBookmark(
      selection: _selectionShown ? _selection : null,
      scrollOffset: _lastScrollOffset,
    );
  }

  void _restoreSavedSelectionIfPossible() {
    final selection = _selection;
    if (!_restoreSelectionPending || selection == null) return;
    if (_selectionItemKeyFor(selection)?.currentContext == null) return;
    _restoreSelectionPending = false;
    _ensureSelectionVisible(selection);
  }

  void _markScrolling() {
    _scrollBusy.value = true;
    _setLiveCardsPausedForScroll(true);
    // WEB PARITY: cards that mount mid-fling read only the local eval cache;
    // a miss must not fan out to Gamebase while the feed is moving.
    holdGameCardEvalScrollGate(this);
    _scrollIdleTimer.ping();
  }

  void _markLiveCardsIdle() {
    if (!mounted) return;
    _scrollBusy.value = false;
    _setLiveCardsPausedForScroll(false);
    releaseGameCardEvalScrollGate(this);
  }

  void _setLiveCardsPausedForScroll(bool paused) {
    if (_liveCardsPausedForScroll == paused) return;
    _liveCardsPausedForScroll = paused;
    setLiveGameCardsPausedWithNotifier(
      _liveCardsPauseReasonsController,
      reason: _liveCardsPauseReason,
      paused: paused,
    );
  }

  double _cacheExtentFor(GamesListViewMode mode) {
    return mode == GamesListViewMode.gamesCard
        ? _kCompactCacheExtent
        : _kBoardCacheExtent;
  }

  GlobalKey _eventKey(String eventId) {
    return _eventKeys.putIfAbsent(
      eventId,
      () => GlobalKey(debugLabel: 'desktop-for-you-event-$eventId'),
    );
  }

  GlobalKey _selectionItemKey(String eventId, [String? gameId]) {
    final identity =
        gameId == null
            ? 'event\u0000$eventId'
            : 'game\u0000$eventId\u0000$gameId';
    return _selectionItemKeys.putIfAbsent(
      identity,
      () => GlobalKey(
        debugLabel:
            gameId == null
                ? 'desktop-for-you-event-selection-$eventId'
                : 'desktop-for-you-game-selection-$eventId-$gameId',
      ),
    );
  }

  GlobalKey? _selectionItemKeyFor(_ForYouCardSelection selection) {
    if (selection.isEvent) return _selectionItemKey(selection.eventId);
    var gameId = selection.gameId;
    if (gameId == null) {
      final gameIds = _gameIdsForEventId(selection.eventId);
      if (gameIds.isEmpty) return null;
      gameId =
          gameIds[selection.gameIndex.clamp(0, gameIds.length - 1).toInt()];
    }
    return _selectionItemKey(selection.eventId, gameId);
  }

  List<String> _gameIdsForEventId(String eventId) {
    final events = ref.read(_desktopForYouEventsProvider).events;
    for (final event in events) {
      if (event.id == eventId) return _gameIdsFor(event);
    }
    return const <String>[];
  }

  List<GroupEventCardModel> _visibleEvents(List<GroupEventCardModel> events) {
    return [
      for (final event in events)
        if (_eventVisibility[event.id] ?? true) event,
    ];
  }

  void _setEventVisibility(String eventId, bool visible) {
    if (!mounted) return;
    if (_eventVisibility[eventId] == visible) return;
    // Every row reports after its first frame. An unknown event already
    // counts as visible, so recording that first "visible" report changes
    // nothing the feed draws; rebuilding the whole list for it re-ran every
    // mounted row each time a new row scrolled in.
    if ((_eventVisibility[eventId] ?? true) == visible) {
      _eventVisibility[eventId] = visible;
      return;
    }
    setState(() {
      _eventVisibility[eventId] = visible;
      if (!visible && _selection?.eventId == eventId) {
        _selection = null;
      }
    });
    if (!visible) {
      _syncSelectionWithEvents(ref.read(_desktopForYouEventsProvider).events);
      _persistNavigationBookmark();
    }
  }

  void _setVisibleGameIds(String eventId, List<String> gameIds) {
    if (!mounted) return;
    final previous = _visibleGameIds[eventId] ?? const <String>[];
    if (previous.length == gameIds.length) {
      var unchanged = true;
      for (var i = 0; i < previous.length; i++) {
        if (previous[i] != gameIds[i]) {
          unchanged = false;
          break;
        }
      }
      if (unchanged) return;
    }
    // The reported ids feed keyboard navigation only; the list does not draw
    // them. Rebuild the feed only when they move the selection, otherwise
    // every row that scrolls in would rebuild every mounted row and card.
    _visibleGameIds[eventId] = List<String>.unmodifiable(gameIds);
    final selection = _selection;
    _ForYouCardSelection? resolved;
    if (selection?.eventId == eventId && selection!.isGame) {
      if (gameIds.isEmpty) {
        resolved = _ForYouCardSelection(
          eventId: eventId,
          column: EventGameCardFocusColumn.event,
        );
      } else {
        final savedIndex =
            selection.gameId == null ? -1 : gameIds.indexOf(selection.gameId!);
        final resolvedIndex =
            savedIndex >= 0
                ? savedIndex
                : selection.gameIndex.clamp(0, gameIds.length - 1).toInt();
        resolved = _ForYouCardSelection(
          eventId: eventId,
          column: EventGameCardFocusColumn.game,
          gameIndex: resolvedIndex,
          gameId: gameIds[resolvedIndex],
        );
      }
    }
    if (resolved != null && !resolved.matches(selection!)) {
      setState(() => _selection = resolved);
    }
    _persistNavigationBookmark();
    if (_restoreSelectionPending && _selection?.eventId == eventId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restoreSavedSelectionIfPossible();
      });
    }
  }

  List<String> _gameIdsFor(GroupEventCardModel event) {
    final reported = _visibleGameIds[event.id];
    final snapshot = _snapshotFor(event.id);
    final snapshotIds =
        snapshot == null
            ? const <String>[]
            : selectDesktopForYouPreviewRoundGames(
              snapshot.visibleGames,
            ).map((game) => game.gameId).toList();
    if (reported == null) return snapshotIds;
    // The rendered strip reports exactly which game cards fit after layout,
    // but that callback can briefly lag behind provider updates or keep a stale
    // empty pass. If a snapshot already has games, let Right Arrow enter the
    // first board card instead of appearing dead.
    return reported.isNotEmpty ? reported : snapshotIds;
  }

  ForYouEventGamesSnapshot? _snapshotFor(String eventId) {
    // The visible strip can render immediately from the prefetched cache while
    // the auto-disposed snapshot provider is being re-established after
    // returning from an event/game tab. Keyboard navigation and activation
    // must use the same snapshot the user can already see.
    if (ref.read(_visitorForYouFallbackProvider)) {
      return ref.read(visitorLiveFeedProvider).valueOrNull?.snapshots[eventId];
    }
    return ref.read(forYouEventSnapshotProvider(eventId)).valueOrNull ??
        ref.read(forYouTopGamesSnapshotCacheProvider)[eventId];
  }

  int _gameCountFor(GroupEventCardModel event) {
    return _gameIdsFor(event).length;
  }

  int _eventPageStrideFor(DesktopCardLayout layout) {
    final viewport =
        _scroll.hasClients ? _scroll.position.viewportDimension : 0.0;
    final rowExtent =
        DesktopForYouStripLayout.heightFor(layout, available: _gameAreaWidth) +
        2 * _ForYouEventField.padding +
        _ForYouEventSection.rowGap;
    return eventGameCardPageStrideForViewport(
      viewportExtent: viewport,
      rowExtent: rowExtent,
      fallback: 1,
      maxStride: 4,
    );
  }

  /// Width of the games beside an event card. Read at key time. Passing the
  /// pane width in as a widget field rebuilt the whole feed on every resize
  /// frame just for keyboard navigation.
  double get _gameAreaWidth => math.max(
    0,
    (context.size?.width ?? MediaQuery.sizeOf(context).width) -
        2 * kTournamentEventGridPadding -
        _ForYouEventSection.besideGames,
  );

  int _gameColumnCountFor(DesktopCardLayout layout, GroupEventCardModel event) {
    return DesktopForYouStripLayout.compute(
      available: _gameAreaWidth,
      gameCount: _gameCountFor(event),
      layout: layout,
    ).columns;
  }

  bool _hasNavigationModifier() {
    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    return pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight) ||
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
  }

  bool _handleGlobalKeyboardScroll(KeyEvent event) {
    if (widget.readOnlyPresentation ||
        !mounted ||
        !_focusNode.canRequestFocus ||
        !_keyboardScrollingActive ||
        _hasNavigationModifier()) {
      return false;
    }
    // When the For You focus host (or one of its descendants) owns focus,
    // `Focus.onKeyEvent` below will receive this same physical key. Handling
    // it here as well advances the structured cursor twice: event -> board ->
    // next event, or board -> board two places away. The hardware hook is only
    // the fallback for focus parked on sibling shell chrome after navigation.
    if (_focusNode.hasFocus) return false;
    final key = event.logicalKey;
    final isNavigationKey =
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end;
    final isActivationKey =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if ((!isNavigationKey && !isActivationKey) || _hasEditableTextFocus()) {
      return false;
    }
    // Own repeat events without advancing the structured selection again.
    // Otherwise they bubble to PaneKeyboardScroll and move the viewport away
    // from the highlighted event or board.
    if (event is KeyRepeatEvent) return true;
    if (event is! KeyDownEvent) return false;
    final events = ref.read(_desktopForYouEventsProvider).events;
    final result = _handleKeyboard(event, events);
    if (result == KeyEventResult.handled) return true;
    // A selection host must never fall back to raw pixel scrolling. That can
    // move the viewport while leaving the highlight behind. Consume the
    // navigation key and wait for a valid event/game target instead.
    return isNavigationKey;
  }

  bool _hasEditableTextFocus() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _startMiddleDrag(PointerDownEvent event) {
    if (event.kind != PointerDeviceKind.mouse ||
        event.buttons & kMiddleMouseButton == 0) {
      return;
    }
    _focusNode.requestFocus();
    setState(() {
      _middleDragPointer = event.pointer;
      _middleDragLastY = event.position.dy;
    });
  }

  void _updateMiddleDrag(PointerMoveEvent event) {
    if (event.pointer != _middleDragPointer || !_scroll.hasClients) return;
    final previousY = _middleDragLastY;
    _middleDragLastY = event.position.dy;
    if (previousY == null) return;
    final position = _scroll.position;
    final target =
        (position.pixels + previousY - event.position.dy)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
    if ((target - position.pixels).abs() > 0.1) {
      position.jumpTo(target);
    }
  }

  void _stopMiddleDrag(PointerEvent event) {
    if (event.pointer != _middleDragPointer) return;
    setState(() {
      _middleDragPointer = null;
      _middleDragLastY = null;
    });
  }

  void _syncSelectionWithEvents(List<GroupEventCardModel> events) {
    final visibleEvents = _visibleEvents(events);
    if (visibleEvents.isEmpty) {
      _selection = null;
      return;
    }
    final selection = _selection;
    final selectedStillVisible =
        selection != null &&
        visibleEvents.any((event) => event.id == selection.eventId);
    if (!selectedStillVisible) {
      final firstEvent = visibleEvents.first;
      _selection = _ForYouCardSelection(
        eventId: firstEvent.id,
        column: EventGameCardFocusColumn.event,
      );
    }
  }

  KeyEventResult _handleKeyboard(
    KeyEvent event,
    List<GroupEventCardModel> events,
  ) {
    if (_hasNavigationModifier()) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final isActivationKey =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    final isMoveKey =
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end;
    if (!isActivationKey && !isMoveKey) return KeyEventResult.ignored;
    if (event is KeyRepeatEvent) return KeyEventResult.handled;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    if (isActivationKey) {
      if (!_selectionShown) return KeyEventResult.ignored;
      _activateSelection(events);
      return KeyEventResult.handled;
    }

    final visibleEvents = _visibleEvents(events);
    if (visibleEvents.isEmpty) return KeyEventResult.ignored;

    // The first key shows where the reader stands; the next one moves.
    if (!_selectionShown) {
      _syncSelectionWithEvents(events);
      final start = _selection;
      if (start == null) return KeyEventResult.ignored;
      setState(() => _selectionShown = true);
      _persistNavigationBookmark();
      if (!_focusNode.hasFocus) _focusNode.requestFocus();
      _ensureSelectionVisible(start, navigationKey: key);
      return KeyEventResult.handled;
    }

    final selected = _selection;
    final selectedIndex =
        selected == null
            ? -1
            : visibleEvents.indexWhere((event) => event.id == selected.eventId);
    final currentFocus =
        selectedIndex < 0
            ? null
            : EventGameCardFocus(
              eventIndex: selectedIndex,
              column: selected!.column,
              gameIndex: selected.gameIndex,
            );
    final layout = ref.read(gamesListViewModeProvider).desktopLayout;
    final nextFocus = moveEventGameCardFocus(
      current: currentFocus,
      key: key,
      eventCount: visibleEvents.length,
      eventPageStride: _eventPageStrideFor(layout),
      gameCountForEvent: (index) => _gameCountFor(visibleEvents[index]),
      gameLayout: EventGameCardNavigationLayout.grid,
      gameColumnCountForEvent:
          (index) => _gameColumnCountFor(layout, visibleEvents[index]),
      eventColumnCount: _eventColumns,
      hierarchicalGroups: true,
    );
    if (nextFocus == null) return KeyEventResult.ignored;

    final nextEvent = visibleEvents[nextFocus.eventIndex];
    final nextGameIds = _gameIdsFor(nextEvent);
    final nextGameId =
        nextFocus.isGame &&
                nextFocus.gameIndex >= 0 &&
                nextFocus.gameIndex < nextGameIds.length
            ? nextGameIds[nextFocus.gameIndex]
            : null;
    final nextSelection = _ForYouCardSelection(
      eventId: nextEvent.id,
      column: nextFocus.column,
      gameIndex: nextFocus.gameIndex,
      gameId: nextGameId,
    );
    setState(() {
      _selection = nextSelection;
    });
    _persistNavigationBookmark();
    if (!_focusNode.hasFocus) _focusNode.requestFocus();
    if (nextFocus.eventIndex >= visibleEvents.length - 2) {
      ref.read(forYouEventsProvider.notifier).loadMore();
    }
    _ensureSelectionVisible(nextSelection, navigationKey: key);
    return KeyEventResult.handled;
  }

  void _activateSelection(List<GroupEventCardModel> events) {
    final selection = _selection;
    if (selection == null) return;

    GroupEventCardModel? event;
    for (final candidate in events) {
      if (candidate.id == selection.eventId) {
        event = candidate;
        break;
      }
    }
    if (event == null) return;

    final activationTarget = eventGameCardActivationTarget(
      EventGameCardFocus(
        eventIndex: 0,
        column: selection.column,
        gameIndex: selection.gameIndex,
      ),
    );
    switch (activationTarget) {
      case EventGameCardActivationTarget.eventGameList:
        // For You is event-first: Enter on the event opens that event's
        // tournament Games tab / game list view.
        _openEvent(event);
        return;
      case EventGameCardActivationTarget.inGameView:
        // Right Arrow moves For You focus onto a game; Enter there opens the
        // selected game into the board + notation in-game view.
        break;
    }

    final snapshot = _snapshotFor(event.id);
    if (snapshot == null) return;
    final gameContext = _forYouGameContext(snapshot);
    final gameIds = _gameIdsFor(event);
    if (gameIds.isEmpty) return;
    final gamesById = {
      for (final game in gameContext.stripGames) game.gameId: game,
    };
    final games = [
      for (final gameId in gameIds)
        if (gamesById[gameId] != null) gamesById[gameId]!,
    ];
    if (games.isEmpty) return;
    final savedGameIndex =
        selection.gameId == null
            ? -1
            : games.indexWhere((game) => game.gameId == selection.gameId);
    final gameIndex =
        savedGameIndex >= 0
            ? savedGameIndex
            : _clampIndex(selection.gameIndex, 0, games.length - 1);
    _persistNavigationBookmark();
    openTournamentGameTab(
      ref,
      games[gameIndex],
      event.title,
      eventGames: gameContext.boardGames,
      viewSource: ChessboardView.forYou,
      eventBroadcastId: event.id,
    );
  }

  void _openEvent(GroupEventCardModel event) {
    if (widget.readOnlyPresentation) return;
    _persistNavigationBookmark();
    widget.onOpenTournament(event);
  }

  void _selectGame(GroupEventCardModel event, String gameId) {
    if (widget.readOnlyPresentation) return;
    final gameIds = _gameIdsFor(event);
    final gameIndex = gameIds.indexOf(gameId);
    if (gameIndex < 0) return;
    final selection = _ForYouCardSelection(
      eventId: event.id,
      column: EventGameCardFocusColumn.game,
      gameIndex: gameIndex,
      gameId: gameId,
    );
    if (!_selectionShown || _selection?.matches(selection) != true) {
      setState(() {
        _selection = selection;
        _selectionShown = true;
      });
    }
    _persistNavigationBookmark();
    if (!_focusNode.hasFocus) _focusNode.requestFocus();
  }

  int _clampIndex(int value, int min, int max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }

  void _ensureSelectionVisible(
    _ForYouCardSelection expected, {
    LogicalKeyboardKey? navigationKey,
    int attempt = 0,
    int? requestSerial,
  }) {
    final serial = requestSerial ?? ++_visibilityRequestSerial;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || serial != _visibilityRequestSerial) return;
      final current = _selection;
      if (current == null || !current.matches(expected)) return;
      final selectedContext = _selectionItemKeyFor(expected)?.currentContext;
      if (selectedContext != null) {
        Scrollable.ensureVisible(
          selectedContext,
          duration: Duration.zero,
          alignmentPolicy:
              _isBackwardNavigationKey(navigationKey)
                  ? ScrollPositionAlignmentPolicy.keepVisibleAtStart
                  : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
        if (_restoreSelectionPending) _restoreSelectionPending = false;
        return;
      }
      if (navigationKey == null ||
          attempt >= 2 ||
          !_scroll.hasClients ||
          navigationKey == LogicalKeyboardKey.arrowLeft ||
          navigationKey == LogicalKeyboardKey.arrowRight) {
        return;
      }

      final position = _scroll.position;
      final isBackward = _isBackwardNavigationKey(navigationKey);
      final target = switch (navigationKey) {
        LogicalKeyboardKey.home => position.minScrollExtent,
        LogicalKeyboardKey.end => position.maxScrollExtent,
        _ =>
          (position.pixels +
                  (isBackward ? -1 : 1) *
                      position.viewportDimension *
                      (navigationKey == LogicalKeyboardKey.pageUp ||
                              navigationKey == LogicalKeyboardKey.pageDown
                          ? 0.9
                          : 0.45))
              .clamp(position.minScrollExtent, position.maxScrollExtent)
              .toDouble(),
      };
      if ((target - position.pixels).abs() < 0.5) return;
      _scroll.jumpTo(target);
      _ensureSelectionVisible(
        expected,
        navigationKey: navigationKey,
        attempt: attempt + 1,
        requestSerial: serial,
      );
    });
  }

  bool _isBackwardNavigationKey(LogicalKeyboardKey? key) {
    return key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.pageUp ||
        key == LogicalKeyboardKey.home;
  }

  @override
  Widget build(BuildContext context) {
    // Sync the selection cursor off-frame so we never mutate state during
    // build. ref.listen's callback fires after the state change, outside
    // the build phase. Without this, calling `_syncSelectionWithEvents`
    // inside `build()` would assert if any downstream codepath ever
    // triggered `setState`.
    if (!widget.readOnlyPresentation) {
      ref.listen<ForYouState>(_desktopForYouEventsProvider, (prev, next) {
        _syncSelectionWithEvents(next.events);
      });
    }
    final compact = isCompactWebLayout(context);
    final fallback =
        !widget.readOnlyPresentation &&
        ref.watch(_visitorForYouFallbackProvider);
    final state =
        widget.readOnlyPresentation
            ? widget.presentationData?.forYouState ??
                const ForYouState(isLoading: true, hasMore: false)
            : ref.watch(_desktopForYouEventsProvider);
    final viewMode =
        widget.readOnlyPresentation
            ? widget.presentationData?.viewMode ??
                GamesListViewMode.chessBoardGrid
            : ref.watch(gamesListViewModeProvider);
    final streamingEnabled =
        !widget.readOnlyPresentation &&
        (!compact || TickerMode.valuesOf(context).enabled) &&
        ref.watch(
          desktopTabsProvider.select((state) => state.activeId == widget.tabId),
        );
    _keyboardScrollingActive = streamingEnabled;
    // A new match in an event already live (a match-play stage, an arena)
    // changes no live id the feed listens to; this check fetches its row
    // again. Watched only while this tab is the one on screen.
    if (streamingEnabled) {
      ref.watch(forYouLiveBoardCheckProvider);
    }

    final cards = widget.todayCards;
    Widget? status;
    final waiting = state.isLoading && state.events.isEmpty;
    if (waiting) {
      status = const _LoadingState(feed: true);
    } else if (state.error != null && state.events.isEmpty) {
      status = _ErrorState(
        message: state.error!,
        onRetry: () {
          if (!widget.readOnlyPresentation) {
            if (ref.read(_visitorForYouFallbackProvider)) {
              ref.invalidate(visitorLiveFeedProvider);
            }
            ref.read(forYouEventsProvider.notifier).refresh();
          }
        },
      );
    } else if (fallback && state.events.isEmpty) {
      status = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No current games are available',
            style: TextStyle(color: context.chessColors.secondary),
          ),
        ),
      );
    }

    if (status != null && cards == null && (waiting || !fallback)) {
      return status;
    }
    final events = state.events;
    // Initial sync for first build: ref.listen only fires on subsequent
    // state changes, so we still need to seed the selection on mount.
    // _syncSelectionWithEvents is idempotent — calling it again when the
    // selection is already valid is a no-op.
    if (!widget.readOnlyPresentation &&
        _selection == null &&
        events.isNotEmpty) {
      _syncSelectionWithEvents(events);
    }
    final showTrailingSpinner =
        status == null && state.hasMore && !state.isLoading;
    _eventColumns = 1;
    final visibleEvents = _visibleEvents(events);
    // Every event keeps a row in the list, including the ones currently
    // collapsed to zero height by an empty snapshot. Dropping a collapsed
    // event from `itemCount` would unmount the only widget that can ever
    // report it visible again, so a single transient empty fetch would hide
    // the event for the rest of the session — surviving pull-to-refresh and
    // provider invalidation. `_eventVisibility` still drives selection and
    // keyboard navigation through `visibleEvents`.
    // +1 for the For You smart-event shelf, +1 for the trailing spinner.
    final itemCount = 1 + events.length + (showTrailingSpinner ? 1 : 0);
    final firstVisibleEventId =
        visibleEvents.isNotEmpty
            ? visibleEvents.first.id
            : (events.isNotEmpty ? events.first.id : null);

    return Focus(
      focusNode: _focusNode,
      autofocus: !widget.readOnlyPresentation,
      canRequestFocus: !widget.readOnlyPresentation,
      onKeyEvent:
          widget.readOnlyPresentation
              ? null
              : (_, event) => _handleKeyboard(event, events),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: (_) {
          if (!_focusNode.hasFocus) _focusNode.requestFocus();
        },
        child: MouseRegion(
          cursor:
              _middleDragPointer == null
                  ? MouseCursor.defer
                  : SystemMouseCursors.grabbing,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _startMiddleDrag,
            onPointerMove: _updateMiddleDrag,
            onPointerUp: _stopMiddleDrag,
            onPointerCancel: _stopMiddleDrag,
            child: RefreshIndicator(
              onRefresh: () async {
                if (!widget.readOnlyPresentation) {
                  if (ref.read(_visitorForYouFallbackProvider)) {
                    ref.invalidate(visitorLiveFeedProvider);
                  }
                  await ref.read(forYouEventsProvider.notifier).refresh();
                }
              },
              color: context.chessColors.accent,
              backgroundColor: context.chessColors.panel,
              child: ListView.builder(
                key: PageStorageKey<String>(
                  'desktop_for_you_feed_${widget.tabId}',
                ),
                controller: _scroll,
                physics: const DesktopScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  compact ? 12 : kTournamentEventGridPadding,
                  compact ? 16 : 18,
                  compact ? 12 : kTournamentEventGridPadding,
                  cards != null
                      ? PhoneWebHome.todayBottomPadding
                      : compact
                      ? 88
                      : 24,
                ),
                itemCount: itemCount,
                // ignore: deprecated_member_use
                cacheExtent: _cacheExtentFor(viewMode),
                // Each For You row owns real chessboard previews plus a bounded
                // live batch for the cards that fit the row. AutomaticKeepAlive
                // forces those subscriptions to stay live for off-screen rows the
                // viewport has already left behind. Disable it so the cache window
                // is the only thing keeping nearby rows hot.
                addAutomaticKeepAlives: false,
                // Each row below supplies its own RepaintBoundary; the
                // builder's default one would stack a second compositing
                // layer per row, and every layer is a separate picture the
                // web renderer composites on each scroll frame.
                addRepaintBoundaries: false,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    const shelf = RepaintBoundary(
                      child: DesktopSmartEventShelf(),
                    );
                    const setup = WebSetupCard(
                      padding: EdgeInsets.only(bottom: 20),
                    );
                    if (cards == null) {
                      if (widget.readOnlyPresentation) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          setup,
                          if (!fallback) shelf else if (status != null) status,
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 20),
                          child: cards,
                        ),
                        if (!widget.readOnlyPresentation) setup,
                        if (status != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: status,
                          )
                        else if (!widget.readOnlyPresentation && !fallback)
                          shelf,
                      ],
                    );
                  }
                  final eventIndex = index - 1;
                  if (eventIndex >= events.length) {
                    return Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: DesktopSpinner(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(
                              context.chessColors.accent,
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                  final event = events[eventIndex];
                  // _buildEventRow's RepaintBoundary isolates each row's
                  // repaints from the scrolling list, so live clock ticks and
                  // PV/board updates don't repaint the whole viewport.
                  return _buildEventRow(
                    event,
                    streamingEnabled,
                    // Collapsed rows render nothing at all, so the top gap has
                    // to belong to the first row that actually paints.
                    isFirst: event.id == firstVisibleEventId,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEventRow(
    GroupEventCardModel event,
    bool streamingEnabled, {
    required bool isFirst,
  }) {
    return RepaintBoundary(
      child: _ForYouEventSection(
        key: _eventKey(event.id),
        event: event,
        readOnlyPresentation: widget.readOnlyPresentation,
        presentationData: widget.presentationData,
        isFirst: isFirst,
        selection:
            _selectionShown && _selection?.eventId == event.id
                ? _selection
                : null,
        eventItemKey: _selectionItemKey(event.id),
        gameItemKeyFor: (gameId) => _selectionItemKey(event.id, gameId),
        animatedEventIds: _animatedEventIds,
        streamingEnabled: streamingEnabled,
        scrollBusy: _scrollBusy,
        onOpen: () => _openEvent(event),
        onSelectGame: (gameId) => _selectGame(event, gameId),
        onVisibilityChanged: (visible) {
          if (!widget.readOnlyPresentation) {
            _setEventVisibility(event.id, visible);
          }
        },
        onVisibleGameIdsChanged: (gameIds) {
          if (!widget.readOnlyPresentation) {
            _setVisibleGameIds(event.id, gameIds);
          }
        },
      ),
    );
  }
}

/// Slides a For You row in the first time its event is shown.
///
/// The choice is made once per mount and the wrapper never changes type, so
/// the row (summary card, games strip, live cards and their boards) keeps
/// its elements across rebuilds. Returning the bare row on the second build,
/// as before, changed the subtree's type under the AnimatedSize and
/// remounted every card the moment the first live tick or selection landed.
class _ForYouRowEntrance extends StatefulWidget {
  const _ForYouRowEntrance({
    required this.eventId,
    required this.readOnlyPresentation,
    required this.animatedEventIds,
    required this.child,
  });

  final String eventId;
  final bool readOnlyPresentation;
  final Set<String> animatedEventIds;
  final Widget child;

  @override
  State<_ForYouRowEntrance> createState() => _ForYouRowEntranceState();
}

class _ForYouRowEntranceState extends State<_ForYouRowEntrance> {
  bool? _animate;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_animate != null) return;
    final firstShow =
        !widget.readOnlyPresentation &&
        !widget.animatedEventIds.contains(widget.eventId);
    if (firstShow) widget.animatedEventIds.add(widget.eventId);
    _animate = firstShow && !MediaQuery.disableAnimationsOf(context);
  }

  @override
  Widget build(BuildContext context) {
    // Rows a fling reveals render in place; only the opening screen
    // slides in.
    return ScrollSettledEntrance(
      entrance:
          _animate!
              ? (child) =>
                  child.animate().slideY(begin: 0.02, end: 0, duration: 220.ms)
              : _noEntrance,
      child: widget.child,
    );
  }

  static Widget _noEntrance(Widget child) => child;
}

/// One event in the For You feed.
///
/// Layout: one event summary on the left followed by one responsive row of
/// real chessboard previews. The section keeps the familiar desktop hierarchy
/// while retaining the denser board cards and keyboard behavior.
/// The preview count follows the available board area so cards do not become
/// cramped on narrower laptops. Pinned events keep their summary visible
/// before their first preview is available.
class _ForYouEventSection extends ConsumerWidget {
  const _ForYouEventSection({
    super.key,
    required this.event,
    this.readOnlyPresentation = false,
    this.presentationData,
    required this.isFirst,
    required this.selection,
    required this.eventItemKey,
    required this.gameItemKeyFor,
    required this.animatedEventIds,
    required this.streamingEnabled,
    this.scrollBusy,
    required this.onOpen,
    required this.onSelectGame,
    required this.onVisibilityChanged,
    required this.onVisibleGameIdsChanged,
  });

  static const double eventCardWidth = 256;
  static const double eventToGamesGap = 18;

  /// The row of an event without games: its picture, as wide as beside games.
  static const double lowRowHeight = eventCardWidth / kEventCardCoverAspect;

  /// Space between one event's field and the next.
  static const double rowGap = 16;

  /// Everything beside the boards, for a caller that sizes them.
  static const double besideGames =
      2 * _ForYouEventField.padding + eventCardWidth + eventToGamesGap;

  final GroupEventCardModel event;
  final bool readOnlyPresentation;
  final SignedOutEventsPresentationData? presentationData;
  final bool isFirst;
  final _ForYouCardSelection? selection;
  final Key eventItemKey;
  final Key Function(String gameId) gameItemKeyFor;
  final Set<String> animatedEventIds;
  final bool streamingEnabled;
  final ValueListenable<bool>? scrollBusy;
  final VoidCallback onOpen;
  final ValueChanged<String> onSelectGame;
  final ValueChanged<bool> onVisibilityChanged;
  final ValueChanged<List<String>> onVisibleGameIdsChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback =
        !readOnlyPresentation && ref.watch(_visitorForYouFallbackProvider);
    final cachedSnapshot =
        readOnlyPresentation || fallback
            ? null
            : ref.watch(
              forYouTopGamesSnapshotCacheProvider.select(
                (cache) => cache[event.id],
              ),
            );
    final watchedSnapshotAsync =
        readOnlyPresentation
            ? presentationData?.snapshotFor(event.id) ??
                const AsyncValue<ForYouEventGamesSnapshot>.loading()
            : fallback
            ? ref
                    .watch(visitorLiveFeedProvider)
                    .valueOrNull
                    ?.snapshotFor(event.id) ??
                const AsyncValue<ForYouEventGamesSnapshot>.loading()
            : ref.watch(
              streamingEnabled
                  ? forYouEventGamesWithAutoRefreshProvider(event.id)
                  : forYouEventSnapshotProvider(event.id),
            );
    // RPC-selected membership is authoritative. Realtime only updates the
    // bounded rendered rows and requests a targeted RPC refresh on finish.
    final AsyncValue<ForYouEventGamesSnapshot> snapshotAsync =
        watchedSnapshotAsync.when<AsyncValue<ForYouEventGamesSnapshot>>(
          data: AsyncValue.data,
          loading:
              () =>
                  cachedSnapshot != null
                      ? AsyncValue.data(cachedSnapshot)
                      : const AsyncValue.loading(),
          error:
              (error, stack) =>
                  cachedSnapshot != null
                      ? AsyncValue.data(cachedSnapshot)
                      : AsyncValue.error(error, stack),
        );
    final viewMode =
        readOnlyPresentation
            ? presentationData?.viewMode ?? GamesListViewMode.chessBoardGrid
            : ref.watch(gamesListViewModeProvider);

    final shouldHide =
        event.pinnedAt == null &&
        snapshotAsync.maybeWhen(data: (s) => !s.hasGames, orElse: () => false);
    if (!readOnlyPresentation) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onVisibilityChanged(!shouldHide);
      });
    }

    return AnimatedSize(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child:
          shouldHide
              ? const SizedBox.shrink()
              : _buildContent(context, ref, snapshotAsync, viewMode),
    );
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<ForYouEventGamesSnapshot> snapshotAsync,
    GamesListViewMode viewMode,
  ) {
    final compact = isCompactWebLayout(context);
    final layout = compact ? viewMode.phoneLayout : viewMode.desktopLayout;
    final games = _GamesStrip(
      eventId: event.id,
      tournamentTitle: event.title,
      snapshotAsync: snapshotAsync,
      layout: layout,
      streamingEnabled: streamingEnabled,
      scrollBusy: scrollBusy,
      selectedGameIndex:
          !compact && selection?.isGame == true ? selection!.gameIndex : null,
      gameItemKeyFor: gameItemKeyFor,
      onSelectGame: onSelectGame,
      onVisibleGameIdsChanged: onVisibleGameIdsChanged,
      phoneMode: compact ? viewMode : null,
    );
    if (compact) {
      return Padding(
        padding: EdgeInsets.only(top: isFirst ? 0 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: eventItemKey,
              child: _TournamentRowTile(
                tournament: event,
                selected: false,
                loading: false,
                onTap: onOpen,
              ),
            ),
            Padding(padding: const EdgeInsets.only(top: 12), child: games),
          ],
        ),
      );
    }

    // Without games there is no strip to stand beside: the row is as tall as
    // the picture and its text takes the width. A pinned event that has not
    // started opens this way too, so the rows below do not move once its
    // empty list arrives.
    final low = snapshotAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: (snapshot) => !snapshot.hasGames,
      loading:
          () =>
              event.pinnedAt != null &&
              event.tourEventCategory == TourEventCategory.upcoming,
      error: (_, _) => false,
    );
    final row = Padding(
      padding: EdgeInsets.only(top: isFirst ? 0 : rowGap),
      child: _ForYouEventField(
        event: event,
        onOpen: onOpen,
        child:
            low
                ? SizedBox(
                  height: lowRowHeight,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: KeyedSubtree(
                          key: eventItemKey,
                          child: _ForYouEventSummary(
                            event: event,
                            selected: selection?.isEvent ?? false,
                            low: true,
                          ),
                        ),
                      ),
                      // Draws nothing, and reports that no game is in view.
                      if (snapshotAsync.hasValue) games,
                    ],
                  ),
                )
                : LayoutBuilder(
                  builder:
                      (context, constraints) => SizedBox(
                        height: DesktopForYouStripLayout.heightFor(
                          layout,
                          available:
                              constraints.maxWidth -
                              eventCardWidth -
                              eventToGamesGap,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            KeyedSubtree(
                              key: eventItemKey,
                              child: SizedBox(
                                width: eventCardWidth,
                                child: _ForYouEventSummary(
                                  event: event,
                                  selected: selection?.isEvent ?? false,
                                ),
                              ),
                            ),
                            const SizedBox(width: eventToGamesGap),
                            Expanded(child: games),
                          ],
                        ),
                      ),
                ),
      ),
    );

    return _ForYouRowEntrance(
      eventId: event.id,
      readOnlyPresentation: readOnlyPresentation,
      animatedEventIds: animatedEventIds,
      child: row,
    );
  }
}

/// Whether the mouse lights an event's field. Over one of its boards it does
/// not: a click there opens that game, not the event.
class _ForYouFieldHover extends ValueNotifier<bool> {
  _ForYouFieldHover() : super(false);

  bool _inside = false;
  Object? _board;

  void setInside(bool inside) {
    _inside = inside;
    _update();
  }

  void enterBoard(Object board) {
    _board = board;
    _update();
  }

  void leaveBoard(Object board) {
    if (_board != board) return;
    _board = null;
    _update();
  }

  /// A board removed under a resting mouse never reports the exit. The next
  /// mouse move over the field lights it again.
  void forgetBoard(Object board) {
    if (_board == board) _board = null;
  }

  void _update() => value = _inside && _board == null;
}

class _ForYouFieldHoverScope extends InheritedNotifier<_ForYouFieldHover> {
  const _ForYouFieldHoverScope({
    required _ForYouFieldHover hover,
    required super.child,
  }) : super(notifier: hover);

  static bool litOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ForYouFieldHoverScope>()
          ?.notifier
          ?.value ??
      false;

  /// The hover itself, without rebuilding on it. Null on a phone, where the
  /// boards stand under the event's card instead of on its field.
  static _ForYouFieldHover? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ForYouFieldHoverScope>()?.notifier;
}

/// The field one event's row stands on, lit by the colour of its picture: the
/// feed reads as events, each with its own boards, before a word is read. The
/// open event's page starts from the same light.
///
/// The whole field is the event's button. Boards and the star lie on top and
/// win their own clicks.
class _ForYouEventField extends StatefulWidget {
  const _ForYouEventField({
    required this.event,
    required this.onOpen,
    required this.child,
  });

  static const double padding = 14;

  final GroupEventCardModel event;
  final VoidCallback onOpen;
  final Widget child;

  @override
  State<_ForYouEventField> createState() => _ForYouEventFieldState();
}

class _ForYouEventFieldState extends State<_ForYouEventField> {
  final _hover = _ForYouFieldHover();

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return DesktopEventContextMenu(
      event: widget.event,
      onOpen: widget.onOpen,
      child: ClickCursor(
        child: MouseRegion(
          // Rows sliding under a resting cursor stay quiet.
          onEnter: (_) {
            if (!scrollHoverSuppressed) _hover.setInside(true);
          },
          onHover: (_) {
            if (!scrollHoverSuppressed) _hover.setInside(true);
          },
          onExit: (_) => _hover.setInside(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpen,
            child: ValueListenableBuilder<bool>(
              valueListenable: _hover,
              builder:
                  (context, lit, child) => AnimatedContainer(
                    duration:
                        MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : _kCardHoverFade,
                    foregroundDecoration: BoxDecoration(
                      borderRadius: radius,
                      border: Border.all(
                        color: context.chessColors.foreground.withValues(
                          alpha: lit ? .2 : 0,
                        ),
                      ),
                    ),
                    child: child,
                  ),
              child: _HomeEventTint(
                event: widget.event,
                width: _ForYouEventSection.eventCardWidth,
                builder: (context, tint) {
                  final colors = context.chessColors;
                  final surface = tint?.surface(colors) ?? colors.panel;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      gradient: LinearGradient(
                        colors: [
                          tint?.glow(colors) ?? colors.panel,
                          surface,
                          Color.lerp(surface, colors.background, .5)!,
                        ],
                        stops: const [0, .34, 1],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(_ForYouEventField.padding),
                      child: _ForYouFieldHoverScope(
                        hover: _hover,
                        child: widget.child,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One board on an event's field. While the mouse is over it, the field does
/// not look like the thing a click would open.
class _ForYouBoard extends StatefulWidget {
  const _ForYouBoard({super.key, required this.child});

  final Widget child;

  @override
  State<_ForYouBoard> createState() => _ForYouBoardState();
}

class _ForYouBoardState extends State<_ForYouBoard> {
  _ForYouFieldHover? _hover;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hover = _ForYouFieldHoverScope.maybeOf(context);
  }

  @override
  void dispose() {
    _hover?.forgetBoard(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    opaque: false,
    onEnter: (_) => _hover?.enterBoard(this),
    onExit: (_) => _hover?.leaveBoard(this),
    child: widget.child,
  );
}

/// The event at the head of its row: picture, name and facts. The field
/// around it takes the clicks.
class _ForYouEventSummary extends StatelessWidget {
  const _ForYouEventSummary({
    required this.event,
    required this.selected,
    this.low = false,
  });

  final GroupEventCardModel event;
  final bool selected;

  /// The text beside the picture, over the whole row: an event without games.
  final bool low;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // Beside two rows of cards or a list there is no height for the picture
      // over the text.
      final tall = low || constraints.maxHeight >= 250;
      final title = Text(
        event.title,
        maxLines: tall ? 2 : 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: tall ? 18 : 15,
          fontWeight: FontWeight.w700,
          letterSpacing: tall ? -.2 : 0,
          height: 1.24,
        ),
      );
      if (low) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _picture(context, _ForYouEventSection.eventCardWidth),
            const SizedBox(width: _ForYouEventSection.eventToGamesGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const Spacer(), _facts()],
              ),
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (tall) ...[
            _picture(context, constraints.maxWidth),
            const SizedBox(height: 14),
            title,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _picture(context, 120),
                const SizedBox(width: 12),
                Expanded(child: title),
              ],
            ),
          const Spacer(),
          _facts(),
        ],
      );
    },
  );

  Widget _picture(BuildContext context, double width) {
    final colors = context.chessColors;
    final radius = BorderRadius.circular(10);
    final lit = _ForYouFieldHoverScope.litOf(context);
    return AnimatedContainer(
      duration:
          MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : _kCardHoverFade,
      width: width,
      height: width / kEventCardCoverAspect,
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(
          color:
              selected
                  ? colors.accent
                  : colors.foreground.withValues(alpha: lit ? .34 : .1),
          width: selected ? 2 : 1,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _DesktopEventVisual(event: event, borderRadius: radius),
          if (width >= 200)
            Positioned(
              right: 8,
              top: 8,
              child: DesktopEventFavoriteIconButton(
                event: event,
                compact: true,
              ),
            ),
        ],
      ),
    );
  }

  Widget _facts() => Consumer(
    builder: (context, ref, _) {
      final speed = watchEventCardSpeed(ref, event).timeControl.trim();
      final tempo = _eventTimeControlAsset(speed);
      final colors = context.chessColors;
      final style = TextStyle(
        color: colors.secondary,
        fontSize: 13,
        height: 1.35,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      final pixels = (17 * MediaQuery.devicePixelRatioOf(context)).round();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          _EventCardStatus(event: event, showCompleted: true),
          Text(
            _eventMetaLine(event),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
          Row(
            children: [
              if (speed.isNotEmpty) ...[
                Image.asset(
                  tempo,
                  color: colors.tempoAssetTint(tempo),
                  excludeFromSemantics: true,
                  width: 17,
                  height: 17,
                  cacheWidth: pixels,
                  cacheHeight: pixels,
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Text(
                  [
                    if (speed.isNotEmpty) _tempoCaption(speed),
                    if (event.maxAvgElo > 0) 'Avg ${event.maxAvgElo}',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
}

/// Horizontal strip of square grid-style game cards next to the event card.
/// Adaptive: chooses card count + width based on available space, with a
/// `Spacer()` mopping up leftover room so cards never stretch.
class _GamesStrip extends ConsumerWidget {
  const _GamesStrip({
    required this.eventId,
    required this.tournamentTitle,
    required this.snapshotAsync,
    required this.layout,
    required this.streamingEnabled,
    this.scrollBusy,
    required this.selectedGameIndex,
    required this.gameItemKeyFor,
    required this.onSelectGame,
    required this.onVisibleGameIdsChanged,
    this.phoneMode,
  });

  final String eventId;
  final String tournamentTitle;
  final AsyncValue<ForYouEventGamesSnapshot> snapshotAsync;
  final DesktopCardLayout layout;
  final bool streamingEnabled;
  final ValueListenable<bool>? scrollBusy;
  final int? selectedGameIndex;
  final Key Function(String gameId) gameItemKeyFor;
  final ValueChanged<String> onSelectGame;
  final ValueChanged<List<String>> onVisibleGameIdsChanged;
  final GamesListViewMode? phoneMode;

  /// The empty card slot: the loading state, and a card a strip has not
  /// built yet.
  static Widget _cardPlaceholder(BuildContext context, int _) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      borderRadius: BorderRadius.all(Radius.circular(10)),
      border: Border.fromBorderSide(
        BorderSide(color: context.chessColors.divider),
      ),
    ),
  );

  Widget _selectionTarget(String gameId, Widget child) {
    return _ForYouBoard(key: gameItemKeyFor(gameId), child: child);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => EventPlayerMarks(
    onFire: const {},
    unbeaten: const {},
    pool: 'standard',
    online: watchRatingsOfGames(
      ref,
      snapshotAsync.valueOrNull?.visibleGames ?? const [],
    ),
    child: _strip(context),
  );

  Widget _strip(BuildContext context) {
    final cardStreamingEnabled = streamingEnabled;

    return snapshotAsync.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: (snapshot) {
        if (snapshot.visibleGames.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            onVisibleGameIdsChanged(const <String>[]);
          });
          return const SizedBox.shrink();
        }
        final gameContext = _forYouGameContext(snapshot);
        if (phoneMode == null && layout != DesktopCardLayout.grid) {
          if (snapshot.isGroupEvent &&
              desktopRoundHasTeamPairings(snapshot.visibleGames)) {
            return _TeamGamesStrip(
              eventId: eventId,
              tournamentTitle: tournamentTitle,
              snapshot: snapshot,
              boardGames: gameContext.boardGames,
              layout: layout,
              streamingEnabled: cardStreamingEnabled,
              selectedGameIndex: selectedGameIndex,
              gameItemKeyFor: gameItemKeyFor,
              onSelectGame: onSelectGame,
              onVisibleGameIdsChanged: onVisibleGameIdsChanged,
            );
          }
          if (snapshot.isKnockoutTournament) {
            return _KnockoutGamesStrip(
              eventId: eventId,
              tournamentTitle: tournamentTitle,
              snapshot: snapshot,
              boardGames: gameContext.boardGames,
              layout: layout,
              streamingEnabled: cardStreamingEnabled,
              selectedGameIndex: selectedGameIndex,
              gameItemKeyFor: gameItemKeyFor,
              onSelectGame: onSelectGame,
              onVisibleGameIdsChanged: onVisibleGameIdsChanged,
            );
          }
        }

        final games = gameContext.stripGames;
        final liveBatchKey = _desktopForYouLiveBatchKey(
          eventId: eventId,
          tourId: snapshot.tourId,
          games: snapshot.visibleGames,
        );
        return DesktopForYouGamesPreview(
          // Its own state, apart from the loading strip's, so a strip whose
          // games arrive mid-scroll fills in across frames.
          key: const ValueKey<String>('for-you-games'),
          layout: layout,
          itemCount: games.length,
          phoneMode: phoneMode,
          pinnedIds: snapshot.pinnedIds,
          deferBuildWhile: scrollBusy,
          placeholderBuilder: _cardPlaceholder,
          priorityIndex: selectedGameIndex,
          onLayoutResolved: (strip) {
            final visibleIds = games
                .take(strip.visibleCount)
                .map((game) => game.gameId)
                .toList(growable: false);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              onVisibleGameIdsChanged(visibleIds);
            });
          },
          itemBuilder:
              (context, i) => _selectionTarget(
                games[i].gameId,
                LiveDesktopGameCard(
                  readOnlyPresentation:
                      SignedOutEventsPresentationScope.maybeOf(context) != null,
                  game: games[i],
                  eventGames: gameContext.boardGames,
                  tournamentTitle: tournamentTitle,
                  layout: layout,
                  selected: selectedGameIndex == i,
                  onSelect: () => onSelectGame(games[i].gameId),
                  openOnSingleClick: true,
                  viewSource: ChessboardView.forYou,
                  liveBatchKey: liveBatchKey,
                  streamingEnabled: cardStreamingEnabled,
                  allowStockfishFallback: true,
                ),
              ),
        );
      },
      loading:
          () => DesktopForYouGamesPreview(
            layout: layout,
            itemCount: kDesktopForYouGamesPerEvent,
            phoneMode: phoneMode,
            itemBuilder: _cardPlaceholder,
          ),
      error:
          (_, __) => Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Text(
                'Could not load games',
                style: TextStyle(
                  color: context.chessColors.metadata,
                  fontSize: 12,
                ),
              ),
            ),
          ),
    );
  }
}

const double _kForYouGroupGap = 10;
const double _kForYouGroupMinWidth = 284;
const double _kForYouGroupMaxWidth = 420;
const double _kForYouGroupHeaderHeight = 54;
const double _kForYouGroupHeaderGap = 8;

int _forYouGroupPanelCount(double maxWidth, int groupCount) {
  if (groupCount <= 0) return 0;
  if (!maxWidth.isFinite || maxWidth <= 0) return 1;
  return ((maxWidth + _kForYouGroupGap) /
          (_kForYouGroupMinWidth + _kForYouGroupGap))
      .floor()
      .clamp(1, groupCount)
      .toInt();
}

double _forYouGroupPanelWidth(double maxWidth, int panelCount) {
  if (!maxWidth.isFinite || maxWidth <= 0 || panelCount <= 0) {
    return _kForYouGroupMinWidth;
  }
  final available = maxWidth - (_kForYouGroupGap * (panelCount - 1));
  return (available / panelCount).clamp(
    _kForYouGroupMinWidth,
    _kForYouGroupMaxWidth,
  );
}

int _forYouGamesPerGroupPanel(double maxHeight, DesktopCardLayout layout) {
  final rowHeight =
      maxHeight.isFinite
          ? maxHeight
          : DesktopForYouStripLayout.heightFor(layout);
  final metrics = DesktopGameCardsFlow.metricsFor(DesktopCardLayout.compact);
  final available =
      rowHeight - _kForYouGroupHeaderHeight - _kForYouGroupHeaderGap;
  return ((available + metrics.spacing) /
          (metrics.tileHeight + metrics.spacing))
      .floor()
      .clamp(1, 3)
      .toInt();
}

class _TeamGamesStrip extends StatelessWidget {
  const _TeamGamesStrip({
    required this.eventId,
    required this.tournamentTitle,
    required this.snapshot,
    required this.boardGames,
    required this.layout,
    required this.streamingEnabled,
    required this.selectedGameIndex,
    required this.gameItemKeyFor,
    required this.onSelectGame,
    required this.onVisibleGameIdsChanged,
  });

  final String eventId;
  final String tournamentTitle;
  final ForYouEventGamesSnapshot snapshot;
  final List<GamesTourModel> boardGames;
  final DesktopCardLayout layout;
  final bool streamingEnabled;
  final int? selectedGameIndex;
  final Key Function(String gameId) gameItemKeyFor;
  final ValueChanged<String> onSelectGame;
  final ValueChanged<List<String>> onVisibleGameIdsChanged;

  @override
  Widget build(BuildContext context) {
    final groups = buildDesktopTeamMatchGroups(snapshot.visibleGames);
    if (groups.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onVisibleGameIdsChanged(const <String>[]);
      });
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final panelCount = _forYouGroupPanelCount(
          constraints.maxWidth,
          groups.length,
        );
        final gamesPerPanel = _forYouGamesPerGroupPanel(
          constraints.maxHeight,
          layout,
        );
        final displayedGroups = groups.take(panelCount).toList(growable: false);
        final displayedGameIds = <String>[];
        final panelGames = <DesktopTeamMatchGroup, List<GamesTourModel>>{};
        for (final group in displayedGroups) {
          final games = group.gameModels
              .take(gamesPerPanel)
              .toList(growable: false);
          panelGames[group] = games;
          displayedGameIds.addAll(games.map((game) => game.gameId));
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          onVisibleGameIdsChanged(List<String>.unmodifiable(displayedGameIds));
        });
        final selectedGameId =
            selectedGameIndex != null &&
                    selectedGameIndex! >= 0 &&
                    selectedGameIndex! < displayedGameIds.length
                ? displayedGameIds[selectedGameIndex!]
                : null;
        final liveBatchKey = _desktopForYouLiveBatchKey(
          eventId: eventId,
          tourId: snapshot.tourId,
          games: snapshot.visibleGames,
        );
        final panelWidth = _forYouGroupPanelWidth(
          constraints.maxWidth,
          displayedGroups.length,
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < displayedGroups.length; i++) ...[
              if (i > 0) const SizedBox(width: _kForYouGroupGap),
              SizedBox(
                width: panelWidth,
                child: _ForYouTeamMatchPanel(
                  group: displayedGroups[i],
                  games: panelGames[displayedGroups[i]] ?? const [],
                  selectedGameId: selectedGameId,
                  gameItemKeyFor: gameItemKeyFor,
                  onSelectGame: onSelectGame,
                  tournamentTitle: tournamentTitle,
                  eventGames: boardGames,
                  liveBatchKey: liveBatchKey,
                  streamingEnabled: streamingEnabled,
                ),
              ),
            ],
            const Spacer(),
          ],
        );
      },
    );
  }
}

class _KnockoutGamesStrip extends StatelessWidget {
  const _KnockoutGamesStrip({
    required this.eventId,
    required this.tournamentTitle,
    required this.snapshot,
    required this.boardGames,
    required this.layout,
    required this.streamingEnabled,
    required this.selectedGameIndex,
    required this.gameItemKeyFor,
    required this.onSelectGame,
    required this.onVisibleGameIdsChanged,
  });

  final String eventId;
  final String tournamentTitle;
  final ForYouEventGamesSnapshot snapshot;
  final List<GamesTourModel> boardGames;
  final DesktopCardLayout layout;
  final bool streamingEnabled;
  final int? selectedGameIndex;
  final Key Function(String gameId) gameItemKeyFor;
  final ValueChanged<String> onSelectGame;
  final ValueChanged<List<String>> onVisibleGameIdsChanged;

  @override
  Widget build(BuildContext context) {
    final groupedByMatch = KnockoutMatchDetector.groupByMatches(
      snapshot.visibleGames,
    );
    final headers = [
      for (final entry in groupedByMatch.entries)
        KnockoutMatchDetector.createMatchHeader(entry.key, entry.value),
    ];
    if (headers.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onVisibleGameIdsChanged(const <String>[]);
      });
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final panelCount = _forYouGroupPanelCount(
          constraints.maxWidth,
          headers.length,
        );
        final gamesPerPanel = _forYouGamesPerGroupPanel(
          constraints.maxHeight,
          layout,
        );
        final displayedHeaders = headers
            .take(panelCount)
            .toList(growable: false);
        final displayedGameIds = <String>[];
        final panelGames = <MatchHeaderModel, List<GamesTourModel>>{};
        for (final header in displayedHeaders) {
          final games = header.games
              .take(gamesPerPanel)
              .toList(growable: false);
          panelGames[header] = games;
          displayedGameIds.addAll(games.map((game) => game.gameId));
        }
        WidgetsBinding.instance.addPostFrameCallback((_) {
          onVisibleGameIdsChanged(List<String>.unmodifiable(displayedGameIds));
        });
        final selectedGameId =
            selectedGameIndex != null &&
                    selectedGameIndex! >= 0 &&
                    selectedGameIndex! < displayedGameIds.length
                ? displayedGameIds[selectedGameIndex!]
                : null;
        final liveBatchKey = _desktopForYouLiveBatchKey(
          eventId: eventId,
          tourId: snapshot.tourId,
          games: snapshot.visibleGames,
        );
        final panelWidth = _forYouGroupPanelWidth(
          constraints.maxWidth,
          displayedHeaders.length,
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < displayedHeaders.length; i++) ...[
              if (i > 0) const SizedBox(width: _kForYouGroupGap),
              SizedBox(
                width: panelWidth,
                child: _ForYouKnockoutMatchPanel(
                  header: displayedHeaders[i],
                  games: panelGames[displayedHeaders[i]] ?? const [],
                  selectedGameId: selectedGameId,
                  gameItemKeyFor: gameItemKeyFor,
                  onSelectGame: onSelectGame,
                  tournamentTitle: tournamentTitle,
                  eventGames: boardGames,
                  liveBatchKey: liveBatchKey,
                  streamingEnabled: streamingEnabled,
                ),
              ),
            ],
            const Spacer(),
          ],
        );
      },
    );
  }
}

class _ForYouTeamMatchPanel extends StatelessWidget {
  const _ForYouTeamMatchPanel({
    required this.group,
    required this.games,
    required this.selectedGameId,
    required this.gameItemKeyFor,
    required this.onSelectGame,
    required this.tournamentTitle,
    required this.eventGames,
    required this.liveBatchKey,
    required this.streamingEnabled,
  });

  final DesktopTeamMatchGroup group;
  final List<GamesTourModel> games;
  final String? selectedGameId;
  final Key Function(String gameId) gameItemKeyFor;
  final ValueChanged<String> onSelectGame;
  final String tournamentTitle;
  final List<GamesTourModel> eventGames;
  final LiveGamesBatchKey liveBatchKey;
  final bool streamingEnabled;

  @override
  Widget build(BuildContext context) {
    return _ForYouGroupedPanelFrame(
      header: _ForYouTeamMatchHeader(group: group),
      games: games,
      selectedGameId: selectedGameId,
      gameItemKeyFor: gameItemKeyFor,
      onSelectGame: onSelectGame,
      tournamentTitle: tournamentTitle,
      eventGames: eventGames,
      liveBatchKey: liveBatchKey,
      streamingEnabled: streamingEnabled,
    );
  }
}

class _ForYouKnockoutMatchPanel extends StatelessWidget {
  const _ForYouKnockoutMatchPanel({
    required this.header,
    required this.games,
    required this.selectedGameId,
    required this.gameItemKeyFor,
    required this.onSelectGame,
    required this.tournamentTitle,
    required this.eventGames,
    required this.liveBatchKey,
    required this.streamingEnabled,
  });

  final MatchHeaderModel header;
  final List<GamesTourModel> games;
  final String? selectedGameId;
  final Key Function(String gameId) gameItemKeyFor;
  final ValueChanged<String> onSelectGame;
  final String tournamentTitle;
  final List<GamesTourModel> eventGames;
  final LiveGamesBatchKey liveBatchKey;
  final bool streamingEnabled;

  @override
  Widget build(BuildContext context) {
    return _ForYouGroupedPanelFrame(
      header: _ForYouKnockoutMatchHeader(header: header),
      games: games,
      selectedGameId: selectedGameId,
      gameItemKeyFor: gameItemKeyFor,
      onSelectGame: onSelectGame,
      tournamentTitle: tournamentTitle,
      eventGames: eventGames,
      liveBatchKey: liveBatchKey,
      streamingEnabled: streamingEnabled,
    );
  }
}

class _ForYouGroupedPanelFrame extends StatelessWidget {
  const _ForYouGroupedPanelFrame({
    required this.header,
    required this.games,
    required this.selectedGameId,
    required this.gameItemKeyFor,
    required this.onSelectGame,
    required this.tournamentTitle,
    required this.eventGames,
    required this.liveBatchKey,
    required this.streamingEnabled,
  });

  final Widget header;
  final List<GamesTourModel> games;
  final String? selectedGameId;
  final Key Function(String gameId) gameItemKeyFor;
  final ValueChanged<String> onSelectGame;
  final String tournamentTitle;
  final List<GamesTourModel> eventGames;
  final LiveGamesBatchKey liveBatchKey;
  final bool streamingEnabled;

  @override
  Widget build(BuildContext context) {
    final metrics = DesktopGameCardsFlow.metricsFor(DesktopCardLayout.compact);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: _kForYouGroupHeaderHeight, child: header),
            const SizedBox(height: _kForYouGroupHeaderGap),
            for (var i = 0; i < games.length; i++) ...[
              if (i > 0) SizedBox(height: metrics.spacing),
              SizedBox(
                height: metrics.tileHeight,
                child: _ForYouBoard(
                  key: gameItemKeyFor(games[i].gameId),
                  child: LiveDesktopGameCard(
                    readOnlyPresentation:
                        SignedOutEventsPresentationScope.maybeOf(context) !=
                        null,
                    game: games[i],
                    eventGames: eventGames,
                    tournamentTitle: tournamentTitle,
                    layout: DesktopCardLayout.compact,
                    selected: selectedGameId == games[i].gameId,
                    onSelect: () => onSelectGame(games[i].gameId),
                    openOnSingleClick: true,
                    viewSource: ChessboardView.forYou,
                    liveBatchKey: liveBatchKey,
                    streamingEnabled: streamingEnabled,
                    allowStockfishFallback: true,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ForYouTeamMatchHeader extends StatelessWidget {
  const _ForYouTeamMatchHeader({required this.group});

  final DesktopTeamMatchGroup group;

  @override
  Widget build(BuildContext context) {
    final score = group.score;
    final leftColor =
        score.isDraw
            ? context.chessColors.foreground
            : score.left > score.right
            ? context.chessColors.accent
            : context.chessColors.error;
    final rightColor =
        score.isDraw
            ? context.chessColors.foreground
            : score.right > score.left
            ? context.chessColors.accent
            : context.chessColors.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: context.chessColors.background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        children: [
          Expanded(child: _ForYouTeamName(group.leftTeam, TextAlign.start)),
          _ForYouScorePill(
            label: formatDesktopTeamMatchScore(score.left),
            color: leftColor,
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 7),
            child: Text(
              'VS',
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
          ),
          _ForYouScorePill(
            label: formatDesktopTeamMatchScore(score.right),
            color: rightColor,
          ),
          Expanded(child: _ForYouTeamName(group.rightTeam, TextAlign.end)),
        ],
      ),
    );
  }
}

class _ForYouKnockoutMatchHeader extends StatelessWidget {
  const _ForYouKnockoutMatchHeader({required this.header});

  final MatchHeaderModel header;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: context.chessColors.background,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: context.chessColors.divider),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: context.chessColors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: context.chessColors.accent.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              'MATCH',
              style: TextStyle(
                color: context.chessColors.accent,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              header.matchTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            header.scoreDisplay,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ForYouTeamName extends StatelessWidget {
  const _ForYouTeamName(this.name, this.textAlign);

  final String name;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    return Text(
      name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: TextStyle(
        color: context.chessColors.foreground,
        fontSize: 11,
        fontWeight: FontWeight.w700,
        height: 1.1,
      ),
    );
  }
}

class _ForYouScorePill extends StatelessWidget {
  const _ForYouScorePill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 26,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

/// Whether Home's Discovery grid should be folded into the toolbar dock
/// after the list below scrolls to [pixels] (Home v3).
///
/// It folds once the list has moved past a small threshold, but only when
/// the list would still scroll after gaining the grid's [foldRoom]: a short
/// list would otherwise fold, fit, and have no way to scroll back up. It
/// unfolds when the list returns to its top.
@visibleForTesting
bool nextDiscoveryFolded({
  required bool folded,
  required double pixels,
  required double minScrollExtent,
  required double maxScrollExtent,
  required double foldRoom,
}) => CollapsingHeaderPolicy.nextCollapsed(
  collapsed: folded,
  pixels: pixels,
  minScrollExtent: minScrollExtent,
  maxScrollExtent: maxScrollExtent,
  foldRoom: foldRoom,
);
