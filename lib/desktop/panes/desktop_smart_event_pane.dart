import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/auth/desktop_guest_upgrade_dialog.dart';
import 'package:chessever/desktop/auth/web_account.dart';
import 'package:chessever/screens/premium_games/providers/premium_games_provider.dart'
    show PremiumGamesType;
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/panes/desktop_smart_games_pane.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_smart_games.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/state/smart_collection_access.dart';
import 'package:chessever/desktop/state/smart_event_keep.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_event_favorite_button.dart';
import 'package:chessever/desktop/widgets/desktop_game_section_heading.dart';
import 'package:chessever/desktop/widgets/desktop_linear_progress.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart'
    show DesktopBoardCardGridDelegate, DesktopCardLayout;
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toast.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/smart_event/desktop_smart_event_card.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_card_face.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_criteria_bar.dart';
import 'package:chessever/desktop/widgets/smart_event/smart_event_plate.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;
import 'package:chessever/screens/chessboard/provider/chess_board_screen_provider_new.dart'
    show ChessboardView;
import 'package:chessever/screens/group_event/model/tour_event_card_model.dart';
import 'package:chessever/screens/group_event/smart_event/smart_aggregate_event_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/persistent_tab_state.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

/// `TabKind.smartGames` router: a tab carrying a criteria-driven smart event
/// renders [DesktopSmartEventPane]; every other smart-games tab keeps the
/// fixed collection pane.
class DesktopSmartGamesTabContent extends ConsumerWidget {
  const DesktopSmartGamesTabContent({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final event = ref.watch(
      desktopSmartEventTabStateByTabIdProvider.select(
        (states) => states[tabId],
      ),
    );
    if (event != null) {
      final pane = DesktopSmartEventPane(tabId: tabId);
      if (event.savedCriteriaKey != null && ref.watch(webVisitorProvider)) {
        return WebAccountSignInPane(
          action: 'view your saved event',
          child: pane,
        );
      }
      return pane;
    }
    final favorites = ref.watch(
      desktopSmartGamesTypeByTabIdProvider.select(
        (types) => types[tabId] == PremiumGamesType.favorites,
      ),
    );
    final pane = DesktopSmartGamesPane(tabId: tabId);
    return favorites
        ? WebAccountSignInPane(action: 'view your favorites', child: pane)
        : pane;
  }
}

/// A criteria-driven smart event as a desktop pane.
///
/// About, Games and Events are three readings of ONE query, watched once at
/// the pane: switching views never refetches, and the last loaded event is
/// retained while a re-keyed query loads, so editing criteria never flashes a
/// spinner or a false empty state. Search and the criteria editor live here at
/// the container level, not per view.
class DesktopSmartEventPane extends ConsumerStatefulWidget {
  const DesktopSmartEventPane({super.key, required this.tabId});

  final String tabId;

  @override
  ConsumerState<DesktopSmartEventPane> createState() =>
      _DesktopSmartEventPaneState();
}

class _DesktopSmartEventPaneState extends ConsumerState<DesktopSmartEventPane>
    with LiveCardsScrollPause<DesktopSmartEventPane> {
  static const Duration _searchDebounceDuration = Duration(milliseconds: 350);

  @override
  late final String liveCardsPauseReason =
      'desktop_smart_event_scroll_${widget.tabId}';

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode(debugLabel: 'smart-event-search');
  final ScrollController _gamesScroll = DesktopScrollController();
  final ScrollController _eventsScroll = DesktopScrollController();
  final ScrollController _aboutScroll = DesktopScrollController();

  Timer? _searchDebounce;
  String _search = '';

  SmartAggregateEvent? _lastLoaded;
  bool _saving = false;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _gamesScroll.dispose();
    _eventsScroll.dispose();
    _aboutScroll.dispose();
    super.dispose();
  }

  DesktopSmartEventTabState? _readTabState() =>
      ref.read(desktopSmartEventTabStateByTabIdProvider)[widget.tabId];

  void _writeTabState(DesktopSmartEventTabState next) {
    ref
        .read(desktopSmartEventTabStateByTabIdProvider.notifier)
        .update((states) => {...states, widget.tabId: next});
  }

  void _applyRequest(SmartEventRequest next) {
    final current = _readTabState();
    if (current == null || current.request == next) return;
    _writeTabState(current.withRequest(next));
    ref
        .read(desktopTabsProvider.notifier)
        .rename(widget.tabId, title: next.displayName);
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(_searchDebounceDuration, () {
      if (!mounted) return;
      setState(() => _search = value.trim());
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() => _search = '');
  }

  /// Follows what the reader keeps of [request]: a tab on kept criteria is
  /// attached to them, so a later criteria edit re-keys that smart event
  /// instead of making a second one.
  void _syncAttachment(SmartEventRequest request) {
    final current = _readTabState();
    if (current == null) return;
    final key = request.criteriaKey;
    final attachedKey = current.savedCriteriaKey;
    // Edits pending on a smart event that is still kept: Save changes owns
    // the attachment.
    if (attachedKey != null &&
        attachedKey != key &&
        ref.read(keptSmartEventProvider(attachedKey)) != null) {
      return;
    }
    final attached = ref.read(keptSmartEventProvider(key)) != null ? key : null;
    if (attachedKey == attached) return;
    _writeTabState(current.attachedTo(attached));
  }

  Future<void> _toggleStar(SmartEventRequest request) async {
    await toggleSmartEventStar(context: context, request: request);
    if (mounted) _syncAttachment(request);
  }

  Future<void> _toggleSpace(SmartEventRequest request) async {
    await toggleSmartEventSpacePin(context: context, request: request);
    if (mounted) _syncAttachment(request);
  }

  /// Moves the kept smart event this tab is attached to onto the edited
  /// criteria: its star row and its My Space pin, whichever it has.
  Future<void> _saveChanges({
    required String previousKey,
    required SmartEventRequest request,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await persistKeptSmartEventCriteria(
        container: ProviderScope.containerOf(context, listen: false),
        previousKey: previousKey,
        updated: request,
      );
      // The saved baseline advances only now, after the write is confirmed.
      final current = _readTabState();
      if (current != null) {
        _writeTabState(current.attachedTo(request.criteriaKey));
      }
      if (mounted) showDesktopToast(context, 'Changes saved');
    } catch (error) {
      debugPrint('[SmartEventPane] save changes failed: $error');
      if (mounted) {
        showDesktopToast(
          context,
          "Couldn't save changes. Your smart event is unchanged.",
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _resetToSaved(SmartEventRequest saved) => _applyRequest(saved);

  Future<void> _openGame(
    GamesTourModel game,
    SmartAggregateEvent event,
    SmartEventRequest request,
  ) async {
    final provenance = SmartCollectionProvenance(
      criteriaKey: request.criteriaKey,
      displayName: request.displayName,
    );
    final allowed = await ref.read(smartCollectionContentGateProvider)(
      context,
      provenance,
      SmartCollectionContentAction.openGame,
    );
    if (!allowed || !mounted) return;
    await openTournamentGameTab(
      ref,
      game,
      event.gameEventNames[game.gameId] ?? request.displayName,
      routeTitle: request.displayName,
      routeGames: event.games,
      viewSource: ChessboardView.tour,
      accessContext: smartCollectionAccessContext(
        SmartCollectionContentAction.openGame,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(desktopSmartEventViewProvider(widget.tabId));
    final tabState = ref.watch(
      desktopSmartEventTabStateByTabIdProvider.select(
        (states) => states[widget.tabId],
      ),
    );
    if (tabState == null) return const SizedBox.shrink();

    final request = tabState.request;
    final query = SmartEventGamesQuery(request: request, searchQuery: _search);
    final async = ref.watch(smartAggregateEventRepositoryProvider(query));
    final loaded = async.valueOrNull;
    if (loaded != null) _lastLoaded = loaded;
    final shown = loaded ?? _lastLoaded;
    final isRefreshing = loaded == null && shown != null && async.isLoading;

    // What the reader keeps of this smart event: pinned in My Space (on any
    // device), starred, or both. A visitor keeps nothing.
    // A tab attached to a smart event that was since removed elsewhere reads
    // its own criteria again.
    final attachedKey = tabState.savedCriteriaKey;
    final attachedKept =
        attachedKey == null
            ? null
            : ref.watch(keptSmartEventProvider(attachedKey));
    final keptKey = attachedKept != null ? attachedKey! : request.criteriaKey;
    final kept =
        attachedKept ?? ref.watch(keptSmartEventProvider(request.criteriaKey));
    final starred = kept?.starred ?? false;
    final pinned = kept?.pinned ?? false;
    final hasUnsavedCriteria =
        attachedKept != null && tabState.hasUnsavedCriteria;
    final keepBusy = ref.watch(smartEventKeepBusyProvider);
    final face = watchSmartEventCardFace(ref, request);

    // The title, criteria and view tabs fold into a one-line bar (title,
    // About/Games/Events, search) while a view scrolls, as Home's Discovery
    // grid folds into its toolbar. The criteria editor and Save are one
    // click away in the full header.
    return ColoredBox(
      color: context.chessColors.background,
      child: CollapsingHeaderLayout(
        resetKey: view,
        collapsedBar: CollapsedHeaderBar(
          title: request.displayName,
          revealLabel: 'Show smart event details',
          navigation: _viewTabs(view),
          searchFocus: _searchFocus,
          searchTooltip: 'Search players, events, openings',
        ),
        header: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: PageGrid.sides(context, top: 22),
              child: _SmartEventHeader(
                request: request,
                face: face,
                actions: [
                  if (hasUnsavedCriteria)
                    DesktopToolbarPillButton(
                      label: 'Save changes',
                      icon: Icons.check_rounded,
                      tone: DesktopToolbarPillTone.primary,
                      busy: _saving,
                      tooltip: 'Save the edited criteria onto this smart event',
                      onPress:
                          _saving
                              ? null
                              : () => _saveChanges(
                                previousKey: keptKey,
                                request: request,
                              ),
                    )
                  else ...[
                    DesktopStarIconButton(
                      compact: false,
                      selected: starred,
                      tooltip:
                          starred ? 'Unstar smart event' : 'Star smart event',
                      semanticLabel:
                          '${starred ? 'Unstar' : 'Star'} ${request.displayName}',
                      onPress: keepBusy ? null : () => _toggleStar(request),
                    ),
                    const SizedBox(width: 8),
                    DesktopToolbarPillButton(
                      label: pinned ? 'In My Space' : 'Add to My Space',
                      icon:
                          pinned
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_add_outlined,
                      tone:
                          pinned
                              ? DesktopToolbarPillTone.primary
                              : DesktopToolbarPillTone.neutral,
                      tooltip:
                          pinned
                              ? 'Remove from My Space'
                              : 'Keep on Home and in My Space on your phone',
                      onPress: keepBusy ? null : () => _toggleSpace(request),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: PageGrid.sides(context, top: 16),
              child: SmartEventCriteriaBar(
                request: request,
                onChanged: _applyRequest,
                onResetToSaved:
                    hasUnsavedCriteria
                        ? () => _resetToSaved(attachedKept.request)
                        : null,
              ),
            ),
            Padding(
              padding: PageGrid.sides(context, top: 16, bottom: 10),
              child: Row(
                children: [
                  _viewTabs(view),
                  const SizedBox(width: PageGrid.space2),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: DesktopSearchField(
                        controller: _searchController,
                        focusNode: _searchFocus,
                        hintText: 'Search players, events, openings',
                        onChanged: _onSearchChanged,
                        onClear: _clearSearch,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 2,
              child:
                  isRefreshing
                      ? DesktopLinearProgress(
                        minHeight: 2,
                        color: context.chessColors.accent,
                        backgroundColor: Colors.transparent,
                      )
                      : null,
            ),
            Expanded(
              child:
                  shown == null
                      ? _buildFirstLoad(async, query)
                      // Hidden views keep their state but not their tickers:
                      // a plain IndexedStack left every hidden card animating
                      // and asking for engine evals.
                      : PersistentIndexedStack(
                        index: view.index,
                        children: [
                          _SmartEventAboutView(
                            request: request,
                            event: shown,
                            controller: _aboutScroll,
                          ),
                          _buildGames(shown, request, query),
                          _SmartEventEventsView(
                            event: shown,
                            controller: _eventsScroll,
                            onOpen:
                                (event) => setActiveTournament(
                                  ref,
                                  event,
                                  openInNewTab: true,
                                ),
                          ),
                        ],
                      ),
            ),
          ],
        ),
      ),
    );
  }

  /// The About / Games / Events switch. Built once for the full header and
  /// again, as a fresh instance, for the folded bar.
  Widget _viewTabs(
    DesktopSmartEventView view,
  ) => DesktopSegmentedTabs<DesktopSmartEventView>(
    tabs: const [
      DesktopSegmentedTab(value: DesktopSmartEventView.about, label: 'About'),
      DesktopSegmentedTab(value: DesktopSmartEventView.games, label: 'Games'),
      DesktopSegmentedTab(value: DesktopSmartEventView.events, label: 'Events'),
    ],
    selected: view,
    onChanged:
        (next) =>
            ref
                .read(desktopSmartEventViewProvider(widget.tabId).notifier)
                .state = next,
  );

  Widget _buildFirstLoad(
    AsyncValue<SmartAggregateEvent> async,
    SmartEventGamesQuery query,
  ) {
    if (async.hasError) {
      return _CenteredMessage(
        message: "Couldn't load this smart event.",
        action: DesktopToolbarPillButton(
          label: 'Retry',
          icon: Icons.refresh_rounded,
          onPress:
              () =>
                  ref.invalidate(smartAggregateEventRepositoryProvider(query)),
        ),
      );
    }
    return Center(
      child: SizedBox(
        width: 20,
        height: 20,
        child: DesktopSpinner(
          strokeWidth: 2,
          valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
        ),
      ),
    );
  }

  Widget _buildGames(
    SmartAggregateEvent event,
    SmartEventRequest request,
    SmartEventGamesQuery query,
  ) {
    if (event.games.isEmpty) {
      return _CenteredMessage(
        message:
            _search.isEmpty
                ? 'No games match these criteria yet.'
                : 'No games match "$_search".',
      );
    }

    final days = groupSmartEventGamesByDay(event.games);
    final provenance = SmartCollectionProvenance(
      criteriaKey: request.criteriaKey,
      displayName: request.displayName,
    );
    final contextMenuAllowed = ref.watch(
      smartCollectionContextMenuAllowedProvider(provenance),
    );

    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (notification.depth != 0) return false;
        markLiveCardsScrolling();
        if (notification.metrics.extentAfter < 900 &&
            event.hasMore &&
            !event.isLoadingMore) {
          ref
              .read(smartAggregateEventRepositoryProvider(query).notifier)
              .loadMore();
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final gutter = PageGrid.sides(context).left;
          const spacing = 8.0;
          const minTileWidth = 248.0;
          final columns = math.max(
            2,
            ((constraints.maxWidth - gutter * 2 + spacing) /
                    (minTileWidth + spacing))
                .floor(),
          );
          return CustomScrollView(
            key: PageStorageKey<String>('smart-event-games:${widget.tabId}'),
            controller: _gamesScroll,
            physics: const DesktopScrollPhysics(),
            slivers: [
              for (var i = 0; i < days.length; i++) ...[
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    i == 0 ? 8 : 20,
                    gutter,
                    10,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: DesktopGameSectionHeading(
                      label: formatSmartEventDayLabel(days[i].day),
                      gameCount: days[i].games.length,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  sliver: SliverGrid(
                    gridDelegate: DesktopBoardCardGridDelegate(
                      crossAxisCount: columns,
                      spacing: spacing,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final game = days[i].games[index];
                        return LiveDesktopGameCard(
                          key: ValueKey<String>('smart-event:${game.gameId}'),
                          game: game,
                          tournamentTitle:
                              event.gameEventNames[game.gameId] ??
                              request.displayName,
                          routeTitle: request.displayName,
                          routeGames: event.games,
                          layout: DesktopCardLayout.grid,
                          viewSource: ChessboardView.tour,
                          accessContext: smartCollectionAccessContext(
                            SmartCollectionContentAction.openGame,
                          ),
                          enableContextMenu: contextMenuAllowed,
                          onTap: () => _openGame(game, event, request),
                        );
                      },
                      childCount: days[i].games.length,
                      addAutomaticKeepAlives: false,
                    ),
                  ),
                ),
              ],
              if (event.isLoadingMore)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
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
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          );
        },
      ),
    );
  }
}

/// The pane's title block: the card's own plate (so the view opens on what
/// was clicked), the name, the criteria in a sentence, and the star and My
/// Space [actions]. Under 620 wide (a phone, a split pane) the plate goes
/// and the actions take their own line, so the name keeps its room.
class _SmartEventHeader extends StatelessWidget {
  const _SmartEventHeader({
    required this.request,
    required this.face,
    required this.actions,
  });

  final SmartEventRequest request;
  final SmartEventCardFace face;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          request.displayName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 24,
            fontWeight: FontWeight.w800,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          smartEventCriteriaSentence(request) ?? request.caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.chessColors.subduedText(darkAlpha: 0.62),
            fontSize: 13,
          ),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 620) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              words,
              const SizedBox(height: 12),
              Row(mainAxisSize: MainAxisSize.min, children: actions),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SmartEventPlate(
              width: 90,
              height: 72,
              minElo: request.minElo,
              formatsAndStates: request.formatsAndStates,
              events: face.deckEvents ?? face.count,
              opening: face.opening,
              seed: smartDeckSeed([
                request.tierLabel,
                request.titleSuffix,
                request.minElo,
                ...request.formatsAndStates.toList()..sort(),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(child: words),
            const SizedBox(width: 16),
            ...actions,
          ],
        );
      },
    );
  }
}

/// One whole `game_day` of a smart event, in the provider's order.
@immutable
class SmartEventDaySection {
  const SmartEventDaySection({required this.day, required this.games});

  final DateTime day;
  final List<GamesTourModel> games;

  String get key => DateFormat('yyyy-MM-dd').format(day);
}

/// Splits the already ordered games into day sections without re-sorting:
/// the provider's order (day, pinned, average Elo, top Elo, board, id) is the
/// only order, and it is not keyed on live status.
List<SmartEventDaySection> groupSmartEventGamesByDay(
  List<GamesTourModel> orderedGames,
) {
  final sections = <SmartEventDaySection>[];
  DateTime? currentDay;
  var current = <GamesTourModel>[];
  for (final game in orderedGames) {
    final raw =
        game.gameDay ?? game.bucketDate ?? game.lastMoveTime ?? DateTime(0);
    final day = DateTime(raw.year, raw.month, raw.day);
    if (currentDay != day) {
      if (currentDay != null) {
        sections.add(SmartEventDaySection(day: currentDay, games: current));
      }
      currentDay = day;
      current = <GamesTourModel>[];
    }
    current.add(game);
  }
  if (currentDay != null) {
    sections.add(SmartEventDaySection(day: currentDay, games: current));
  }
  return sections;
}

String formatSmartEventDayLabel(DateTime day, {DateTime? now}) {
  final clock = now ?? DateTime.now();
  final today = DateTime(clock.year, clock.month, clock.day);
  if (day == today) return 'Today';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
  return DateFormat('EEE d MMM yyyy').format(day);
}

class _SmartEventAboutView extends StatelessWidget {
  const _SmartEventAboutView({
    required this.request,
    required this.event,
    required this.controller,
  });

  final SmartEventRequest request;
  final SmartAggregateEvent event;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) {
    final explanation = request.openingExplanation;
    final days = groupSmartEventGamesByDay(event.games).length;
    final dateFormat = DateFormat('d MMM yyyy');
    final dateStart = event.dateStart;
    final dateEnd = event.dateEnd;
    return SingleChildScrollView(
      controller: controller,
      physics: const DesktopScrollPhysics(),
      padding: PageGrid.sides(context, top: 18, bottom: 32),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                describeSmartEventCriteria(request),
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 28),
              Wrap(
                spacing: 44,
                runSpacing: 20,
                children: [
                  _Figure(value: '${event.games.length}', label: 'games'),
                  _Figure(
                    value: '${event.tournamentCount}',
                    label: event.tournamentCount == 1 ? 'event' : 'events',
                  ),
                  _Figure(value: '${event.liveGameCount}', label: 'live now'),
                  if (event.avgElo > 0)
                    _Figure(
                      value: '${event.avgElo}',
                      label: 'average event rating',
                    ),
                ],
              ),
              if (dateStart != null && dateEnd != null) ...[
                const SizedBox(height: 20),
                Text(
                  '${dateFormat.format(dateStart)} to ${dateFormat.format(dateEnd)}',
                  style: TextStyle(
                    color: context.chessColors.subduedText(darkAlpha: 0.62),
                    fontSize: 13,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
              if (explanation != null) ...[
                const SizedBox(height: 32),
                Text(
                  '${explanation.codeLabel}  ${explanation.title}',
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  explanation.scope,
                  style: TextStyle(
                    color: context.chessColors.foreground.withValues(
                      alpha: 0.7,
                    ),
                    fontSize: 13,
                  ),
                ),
                if (explanation.moves != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    explanation.moves!,
                    style: TextStyle(
                      color: context.chessColors.foreground.withValues(
                        alpha: 0.7,
                      ),
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
              if (days > 0) ...[
                const SizedBox(height: 32),
                Text(
                  days == 1
                      ? 'Figures cover the most recent day loaded.'
                      : 'Figures cover the $days most recent days loaded.',
                  style: TextStyle(
                    color: context.chessColors.subduedText(darkAlpha: 0.45),
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Plain-language reading of a smart event's criteria for the About view.
String describeSmartEventCriteria(SmartEventRequest request) {
  final parts = <String>[];
  parts.add(
    request.hasEloRange && request.minElo > 0
        ? 'Games where the two players average ${request.minElo} or more'
        : 'Games at every rating level',
  );
  final hasLive = request.formatsAndStates.contains('live');
  final hasCompleted = request.formatsAndStates.contains('completed');
  if (hasLive && !hasCompleted) parts.add('being played right now');
  if (hasCompleted && !hasLive) parts.add('already finished');
  const controls = {
    'standard': 'classical',
    'rapid': 'rapid',
    'blitz': 'blitz',
  };
  final chosen = [
    for (final entry in controls.entries)
      if (request.formatsAndStates.contains(entry.key)) entry.value,
  ];
  if (chosen.isNotEmpty && chosen.length < controls.length) {
    parts.add('${chosen.join(' or ')} only');
  }
  final explanation = request.openingExplanation;
  if (explanation != null) parts.add('from the ${explanation.title}');
  return '${parts.join(', ')}.';
}

class _Figure extends StatelessWidget {
  const _Figure({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 26,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: context.chessColors.subduedText(darkAlpha: 0.6),
            fontSize: 12,
          ),
        ),
      ],
    );
  }
}

class _SmartEventEventsView extends StatelessWidget {
  const _SmartEventEventsView({
    required this.event,
    required this.controller,
    required this.onOpen,
  });

  final SmartAggregateEvent event;
  final ScrollController controller;
  final ValueChanged<GroupEventCardModel> onOpen;

  @override
  Widget build(BuildContext context) {
    if (event.events.isEmpty) {
      return const _CenteredMessage(message: 'No events in this smart event.');
    }
    final gamesByEvent = <String, int>{};
    for (final eventId in event.gameEventIds.values) {
      gamesByEvent[eventId] = (gamesByEvent[eventId] ?? 0) + 1;
    }
    return ListView.builder(
      controller: controller,
      physics: const DesktopScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      itemCount: event.events.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) return const _EventsHeaderRow();
        final item = event.events[index - 1];
        return _EventRow(
          event: item,
          gameCount: gamesByEvent[item.id] ?? 0,
          onOpen: () => onOpen(item),
        );
      },
    );
  }
}

const TextStyle _eventHeaderStyle = TextStyle(
  color: Color(0x80FFFFFF),
  fontSize: 12,
  fontWeight: FontWeight.w600,
);

class _EventsHeaderRow extends StatelessWidget {
  const _EventsHeaderRow();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Row(
        children: [
          Expanded(flex: 6, child: Text('Event', style: _eventHeaderStyle)),
          Expanded(flex: 3, child: Text('Dates', style: _eventHeaderStyle)),
          Expanded(flex: 2, child: Text('Control', style: _eventHeaderStyle)),
          Expanded(
            flex: 2,
            child: Text(
              'Avg rating',
              textAlign: TextAlign.right,
              style: _eventHeaderStyle,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              'Games here',
              textAlign: TextAlign.right,
              style: _eventHeaderStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class _EventRow extends StatefulWidget {
  const _EventRow({
    required this.event,
    required this.gameCount,
    required this.onOpen,
  });

  final GroupEventCardModel event;
  final int gameCount;
  final VoidCallback onOpen;

  @override
  State<_EventRow> createState() => _EventRowState();
}

class _EventRowState extends State<_EventRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final secondary = TextStyle(
      color: context.chessColors.subduedText(darkAlpha: 0.68),
      fontSize: 13,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setState(() => _hovered = true);
          }
        },
        onHover: (_) {
          if (!scrollHoverSuppressed && !_hovered) {
            setState(() => _hovered = true);
          }
        },
        onExit: (_) {
          if (_hovered) setState(() => _hovered = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onOpen,
          // Eases like the event rail's standings rows instead of snapping.
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: _hovered ? context.chessColors.hover : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 6,
                  child: Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: context.chessColors.foreground,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    groupEventDatesLabel(event),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: secondary,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    event.timeControl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: secondary,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    event.maxAvgElo > 0 ? '${event.maxAvgElo}' : '-',
                    textAlign: TextAlign.right,
                    style: secondary,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    '${widget.gameCount}',
                    textAlign: TextAlign.right,
                    style: secondary.copyWith(
                      color: context.chessColors.foreground,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({required this.message, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.chessColors.foreground.withValues(alpha: 0.7),
                fontSize: 14,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}
