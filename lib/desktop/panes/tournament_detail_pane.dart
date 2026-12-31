import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:motor/motor.dart';

import 'package:chessever/utils/event_dates.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/chat/chat_api.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_event_swipe.dart';
import 'package:chessever/desktop/events/phone_standings.dart';
import 'package:chessever/desktop/services/desktop_share_actions.dart';
import 'package:chessever/desktop/share/standings_share_button.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/state/botvinnik_dock.dart';
import 'package:chessever/desktop/widgets/botvinnik/botvinnik_launch_button.dart';
import 'package:chessever/desktop/widgets/desktop_team_standings_view.dart';
import 'package:chessever/desktop/state/active_tournament.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/collapsed_header_bar.dart';
import 'package:chessever/desktop/widgets/collapsing_header.dart';
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/keep_event_sections_current.dart';
import 'package:chessever/desktop/widgets/spring_tokens.dart';
import 'package:chessever/desktop/widgets/tournament_about_view.dart';
import 'package:chessever/desktop/widgets/tournament_bracket_view.dart';
import 'package:chessever/desktop/widgets/tournament_category_switcher.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart';
import 'package:chessever/desktop/widgets/tournament_standings_view.dart';
import 'package:chessever/repository/supabase/game/games.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/tour_detail/bracket/models/knockout_bracket.dart';
import 'package:chessever/screens/tour_detail/bracket/providers/knockout_bracket_provider.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/knockout_tournament_state_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_screen_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/desktop/widgets/motion_translate.dart';
import 'package:chessever/desktop/widgets/on_screen_tours.dart';

class TournamentDetailContextOwner extends HookConsumerWidget {
  const TournamentDetailContextOwner({super.key, required this.tabId});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tournament = ref.watch(tournamentForTabProvider(tabId));
    final activeTabId = ref.watch(
      desktopTabsProvider.select((state) => state.activeId),
    );

    useEffect(() {
      final next = tournament;
      if (next == null || activeTabId != tabId) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (ref.read(desktopTabsProvider).activeId != tabId) return;
        if (ref.read(tournamentForTabProvider(tabId))?.id != next.id) return;
        final selected = ref.read(selectedBroadcastModelProvider);
        if (selected?.id == next.id) return;
        ref
            .read(selectedBroadcastModelProvider.notifier)
            .state = GroupBroadcast(
          id: next.id,
          createdAt: DateTime.now(),
          name: next.title,
          search: const <String>[],
        );
      });
      return null;
    }, [tournament?.id, activeTabId]);

    return const SizedBox.shrink();
  }
}

/// Single-tournament detail view, mirroring mobile's tour_detail screen.
///
/// About / Games / Standings, plus Bracket for proven individual knockouts,
/// shown via a desktop segmented switcher. Reads the focused tournament from
/// `activeTournamentProvider`; the Tournaments list pane writes there when
/// the user activates a row.
class TournamentDetailPane extends ConsumerWidget {
  const TournamentDetailPane({
    super.key,
    required this.tabId,
    this.embedded = false,
    this.embeddedHeaderBuilder,
    this.embeddedSegment,
    this.initialRoundId,
  });

  final bool embedded;

  /// The catalog already knows the requested tab while the shared segment
  /// provider is catching up at the end of the frame.
  final TournamentDetailSegment? embeddedSegment;
  final Widget Function(
    Widget? gamesControls,
    Widget? search,
    Widget? roundActions,
  )?
  embeddedHeaderBuilder;
  final String? initialRoundId;

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _TournamentDetailContent(
      tabId: tabId,
      embedded: embedded,
      embeddedHeaderBuilder: embeddedHeaderBuilder,
      embeddedSegment: embeddedSegment,
      initialRoundId: initialRoundId,
    );
  }
}

class _TournamentDetailContent extends HookConsumerWidget {
  const _TournamentDetailContent({
    required this.tabId,
    required this.embedded,
    required this.embeddedHeaderBuilder,
    required this.embeddedSegment,
    this.initialRoundId,
  });
  final bool embedded;
  final TournamentDetailSegment? embeddedSegment;
  final Widget Function(
    Widget? gamesControls,
    Widget? search,
    Widget? roundActions,
  )?
  embeddedHeaderBuilder;
  final String? initialRoundId;
  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tournament = ref.watch(tournamentForTabProvider(tabId));
    final tabSegment = ref.watch(tournamentDetailSegmentByTabIdProvider(tabId));
    final segment = embeddedSegment ?? tabSegment;
    final compact = isCompactWebLayout(context);
    final selectedBroadcast = ref.watch(selectedBroadcastModelProvider);
    final selectedBroadcastId = selectedBroadcast?.id;
    final detailState = ref.watch(tourDetailScreenProvider);
    final bodyFocusNode = useFocusNode(debugLabel: 'tournament-detail-body');
    final bodyKey = useMemoized(
      () => GlobalKey(debugLabel: 'tournament-detail-body-root'),
    );
    final layoutTracker = useMemoized(TournamentDetailLayoutTracker.new, [
      tabId,
    ]);
    final standingsFilter = useTextEditingController(
      text: ref.read(tournamentDetailStandingsSearchByTabIdProvider(tabId)),
    );
    final standingsFilterFocus = useFocusNode(debugLabel: 'standings-filter');

    final ownsSelectedContext =
        tournament != null && selectedBroadcastId == tournament.id;
    final selectedTourId =
        ownsSelectedContext ? detailState.valueOrNull?.aboutTourModel.id : null;
    final knockoutState = ref.watch(
      knockoutTournamentStateProvider(selectedTourId),
    );
    final detectionPending =
        selectedTourId == null || knockoutState.isDetectionPending;
    final layout = layoutTracker.resolve(
      // A pending host-event identity prevents a previous event in this shell
      // tab from lending its remembered Bracket layout to a newly opened one.
      tourId:
          selectedTourId ??
          (tournament == null ? null : 'pending:${tournament.id}'),
      isTeam: knockoutState.isTeamEvent,
      isKnockout: knockoutState.isKnockout,
      isDetectionPending: detectionPending,
      unresolvedLayout: provisionalTournamentDetailLayoutForSegment(segment),
    );
    final visibleSegments = tournamentDetailSegmentsForLayout(layout);
    final effectiveSegment =
        visibleSegments.contains(segment)
            ? segment
            : TournamentDetailSegment.games;

    useEffect(() {
      if (tournament == null || effectiveSegment == segment) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        ref.read(tournamentDetailSegmentByTabIdProvider(tabId).notifier).state =
            effectiveSegment;
      });
      return null;
    }, [tournament?.id, segment, effectiveSegment, selectedTourId]);

    // Refocus the body when the segment switches so keyboard scroll keeps
    // working after the user clicks Games / About / Standings (each segment
    // tear-down would otherwise leave focus on a now-disposed descendant).
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (bodyFocusNode.canRequestFocus) {
          bodyFocusNode.requestFocus();
        }
      });
      return null;
    }, [effectiveSegment]);

    if (tournament == null) {
      if (compact && !embedded) {
        return const Column(
          children: [
            PhoneEventHeader(title: 'Events'),
            Expanded(child: _EmptyState()),
          ],
        );
      }
      return const _EmptyState();
    }

    // Broadcast deep links and events without a directory entry arrive
    // here directly. Give them the same shell as catalog-backed Games.
    final link =
        compact && !embedded
            ? ref.watch(
              desktopWebRoundByTabIdProvider.select((links) => links[tabId]),
            )
            : null;
    final writerLabel =
        !embedded && ownsSelectedContext
            ? ref.watch(selectedBroadcastWriterAttributionProvider)
            : 'Powered by Lichess';
    final phoneTabs = <PhoneEventTab>[
      if (compact && !embedded)
        for (final tab in const [
          TournamentDetailSegment.about,
          TournamentDetailSegment.games,
          TournamentDetailSegment.standings,
          TournamentDetailSegment.bracket,
        ])
          if (visibleSegments.contains(tab))
            PhoneEventTab(
              label: tab.label,
              selected: effectiveSegment == tab,
              preview:
                  (_) => PhoneBroadcastPreview(
                    tabId: tabId,
                    segment: tab,
                    tourId: selectedTourId,
                    roundId:
                        link?.eventId == tournament.id ? link?.roundId : null,
                  ),
              open: () {
                ref
                    .read(
                      tournamentDetailSegmentByTabIdProvider(tabId).notifier,
                    )
                    .state = tab;
              },
            ),
    ];
    Widget broadcastHeader(Widget? controls, Widget? search, Widget? actions) =>
        TournamentCategorySwitcher(
          headerBuilder:
              (label, choices) => PhoneEventHeader(
                title: tournament.title,
                event: tournament,
                subtitle: label,
                onChoicesOpen: () => lookForSectionsOnOpen(ref, selectedTourId),
                choices: [
                  for (final choice in choices)
                    PhoneEventAction(
                      label: choice.label,
                      selected: choice.selected,
                      onPress: choice.select,
                    ),
                ],
                controls: controls,
                tabs: phoneTabs,
                menuHeading: _DetailHeader(
                  title: tournament.title,
                  dates: groupEventDatesLabel(tournament),
                  compact: true,
                  writerLabel: writerLabel,
                  botvinnikContext: botvinnikTournamentScreenContext(
                    eventId: tournament.id,
                    eventName: tournament.title,
                    tournamentId: selectedTourId,
                    tournamentName:
                        detailState.valueOrNull?.aboutTourModel.name,
                  ),
                ),
                actions: [
                  if (actions != null) actions,
                  PhoneEventAction(
                    label: 'Share event',
                    icon: FIcons.share2,
                    onPress:
                        () => unawaited(
                          shareDesktopEvent(
                            context: context,
                            ref: ref,
                            event: tournament,
                          ),
                        ),
                  ),
                  if (effectiveSegment == TournamentDetailSegment.standings)
                    PhoneEventAction(
                      label: 'Save standings image',
                      icon: FIcons.image,
                      onPress:
                          () => unawaited(
                            StandingsShareButton.saveImage(
                              context,
                              ref,
                              layout != TournamentDetailLayout.team
                                  ? StandingsTable.players
                                  : ref.read(
                                        teamStandingsModeByTabIdProvider(tabId),
                                      ) ==
                                      DesktopTeamStandingsMode.teams
                                  ? StandingsTable.teams
                                  : StandingsTable.teamPlayers,
                            ),
                          ),
                    ),
                ],
              ),
        );

    final gamesControls =
        effectiveSegment == TournamentDetailSegment.games
            ? TournamentGamesHeaderControls(
              tabId: tabId,
              compact: compact && embeddedHeaderBuilder == null,
              showKnockoutPresentation:
                  layout == TournamentDetailLayout.individualKnockout,
            )
            : null;
    final buildEmbeddedHeader =
        embedded
            ? embeddedHeaderBuilder
            : compact
            ? broadcastHeader
            : null;

    final phoneStandings =
        compact &&
        effectiveSegment == TournamentDetailSegment.standings &&
        buildEmbeddedHeader != null;
    // A team event picks teams or players first, under the header.
    final filtersInHeader =
        embedded &&
        !compact &&
        buildEmbeddedHeader != null &&
        effectiveSegment == TournamentDetailSegment.standings &&
        layout != TournamentDetailLayout.team;
    final segmentContent = _segmentBody(
      tabId,
      effectiveSegment,
      tournament.id,
      tournament.title,
      selectedTourId,
      roundId:
          initialRoundId ??
          (link?.eventId == tournament.id ? link?.roundId : null),
      isTeamEvent: layout == TournamentDetailLayout.team,
      filtersStandings: !filtersInHeader,
      standingsHeaderBuilder:
          phoneStandings
              ? (action) => buildEmbeddedHeader(null, null, action)
              : null,
      gamesHeaderBuilder:
          buildEmbeddedHeader == null
              ? null
              : (search, roundActions) => buildEmbeddedHeader(
                compact ? const PhoneGameViewButton() : gamesControls,
                search,
                roundActions,
              ),
    );

    // The desktop tab's own header: event, dates and Botvinnik above the
    // segment tabs. It folds into the tabs while a segment scrolls, the
    // same fold Home uses, so the list gets the pane.
    Widget? desktopHeader() {
      if (embedded || compact) return null;
      _SegmentBar segmentBar({bool bordered = true}) => _SegmentBar(
        bordered: bordered,
        segments: visibleSegments,
        selected: effectiveSegment,
        compact: compact,
        info:
            !compact && effectiveSegment == TournamentDetailSegment.games
                ? const TournamentGamesCountLabel()
                : null,
        trailing: gamesControls,
        onSelect:
            (next) =>
                ref
                    .read(
                      tournamentDetailSegmentByTabIdProvider(tabId).notifier,
                    )
                    .state = next,
      );
      return CollapsibleHeader(
        collapsed: _DetailCollapsedBar(
          title: tournament.title,
          tabs: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in visibleSegments)
                _SegmentTab(
                  label: s.label,
                  selected: s == effectiveSegment,
                  compact: false,
                  onTap:
                      () =>
                          ref
                              .read(
                                tournamentDetailSegmentByTabIdProvider(
                                  tabId,
                                ).notifier,
                              )
                              .state = s,
                ),
            ],
          ),
          controls: gamesControls,
        ),
        expanded: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _DetailHeader(
              title: tournament.title,
              dates: groupEventDatesLabel(tournament),
              compact: compact,
              writerLabel: writerLabel,
              botvinnikContext: botvinnikTournamentScreenContext(
                eventId: tournament.id,
                eventName: tournament.title,
                tournamentId: selectedTourId,
                // An event with no tours carries a placeholder
                // tour ("No Tournament") with an empty id; that
                // name is not a subject.
                tournamentName:
                    (selectedTourId?.isNotEmpty ?? false)
                        ? detailState.valueOrNull?.aboutTourModel.name
                        : null,
              ),
            ),
            segmentBar(),
          ],
        ),
      );
    }

    final embeddedHeader =
        buildEmbeddedHeader != null && gamesControls == null && !phoneStandings
            ? buildEmbeddedHeader(
              null,
              filtersInHeader
                  ? standingsFilterField(
                    ref,
                    tabId,
                    standingsFilter,
                    focusNode: standingsFilterFocus,
                  )
                  : null,
              null,
            )
            : null;
    final content = Container(
      color: context.chessColors.background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TournamentDetailContextOwner(tabId: tabId),
          // Every segment shows this event's tours: they refresh while this
          // tab is on screen, never behind another tab.
          OnScreenTours(
            consumerId: 'event:$tabId',
            includeSelectedEvent: true,
            onScreen: ownsSelectedContext,
            child: const SizedBox.shrink(),
          ),
          KeepEventSectionsCurrent(onScreen: ownsSelectedContext),
          if (embedded && buildEmbeddedHeader == null && gamesControls != null)
            gamesControls,
          Expanded(
            child: CollapsingHeaderLayout.wrap(
              phone:
                  compact &&
                  effectiveSegment != TournamentDetailSegment.bracket,
              resetKey: effectiveSegment,
              header: desktopHeader() ?? embeddedHeader,
              body: Focus(
                focusNode: bodyFocusNode,
                autofocus: true,
                canRequestFocus: true,
                onKeyEvent: (node, event) {
                  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                    return KeyEventResult.ignored;
                  }
                  final key = event.logicalKey;
                  final isPageDown = key == LogicalKeyboardKey.pageDown;
                  final isPageUp = key == LogicalKeyboardKey.pageUp;
                  final isHome = key == LogicalKeyboardKey.home;
                  final isEnd = key == LogicalKeyboardKey.end;
                  final isArrowDown = key == LogicalKeyboardKey.arrowDown;
                  final isArrowUp = key == LogicalKeyboardKey.arrowUp;
                  if (!isPageDown &&
                      !isPageUp &&
                      !isHome &&
                      !isEnd &&
                      !isArrowDown &&
                      !isArrowUp) {
                    return KeyEventResult.ignored;
                  }
                  final scrollable = _findFirstScrollable(
                    bodyKey.currentContext,
                  );
                  if (scrollable == null) {
                    return KeyEventResult.ignored;
                  }
                  final pos = scrollable.position;
                  final viewport = pos.viewportDimension;
                  double target;
                  if (isHome) {
                    target = pos.minScrollExtent;
                  } else if (isEnd) {
                    target = pos.maxScrollExtent;
                  } else if (isArrowDown) {
                    target = pos.pixels + 60;
                  } else if (isArrowUp) {
                    target = pos.pixels - 60;
                  } else {
                    final delta = viewport * 0.9;
                    target =
                        isPageDown ? pos.pixels + delta : pos.pixels - delta;
                  }
                  target = target.clamp(
                    pos.minScrollExtent,
                    pos.maxScrollExtent,
                  );
                  pos.animateTo(
                    target,
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                  );
                  return KeyEventResult.handled;
                },
                child: Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) {
                    // Body owns keyboard scroll. After any pointer-down inside
                    // the segment body, hand focus back to bodyFocusNode so the
                    // next ArrowDown / PageDown reaches the key handler above.
                    // TextField taps still claim focus on pointer-up after this,
                    // so search / inputs keep working.
                    if (bodyFocusNode.canRequestFocus &&
                        FocusManager.instance.primaryFocus != bodyFocusNode) {
                      bodyFocusNode.requestFocus();
                    }
                  },
                  child: KeyedSubtree(
                    key: bodyKey,
                    child:
                        compact
                            ? effectiveSegment ==
                                        TournamentDetailSegment.games ||
                                    phoneStandings
                                ? segmentContent
                                : PhoneEventBody(child: segmentContent)
                            : AnimatedSwitcher(
                              duration: const Duration(milliseconds: 120),
                              child: KeyedSubtree(
                                key: ValueKey(effectiveSegment),
                                child: segmentContent,
                              ),
                            ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return compact && !embedded
        ? PhoneEventSwipe(tabs: phoneTabs, child: content)
        : content;
  }
}

/// A drag can reveal the next table or the current list of boards without
/// claiming the active tournament, changing a round or starting a video.
class PhoneBroadcastPreview extends ConsumerWidget {
  const PhoneBroadcastPreview({
    super.key,
    required this.tabId,
    required this.segment,
    this.tourId,
    this.roundId,
  });
  final String tabId;
  final TournamentDetailSegment segment;
  final String? tourId;
  final String? roundId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tournament = ref.watch(tournamentForTabProvider(tabId));
    final selected = ref.watch(selectedBroadcastModelProvider)?.id;
    final currentTour =
        ref.watch(tourDetailScreenProvider).valueOrNull?.aboutTourModel.id;
    if (tournament == null ||
        tournament.id != selected ||
        currentTour == null ||
        (tourId != null && currentTour != tourId)) {
      return const Center(child: DesktopSpinner());
    }
    return _segmentBody(
      tabId,
      segment,
      tournament.id,
      tournament.title,
      currentTour,
      roundId: roundId,
      isTeamEvent:
          ref.watch(knockoutTournamentStateProvider(currentTour)).isTeamEvent,
      previewStandingsQuery:
          segment == TournamentDetailSegment.standings
              ? ref.watch(tournamentDetailStandingsSearchByTabIdProvider(tabId))
              : null,
      preview: true,
    );
  }
}

Widget _segmentBody(
  String tabId,
  TournamentDetailSegment segment,
  String tournamentId,
  String tournamentTitle,
  String? selectedTourId, {
  String? roundId,
  bool preview = false,
  ValueChanged<bool>? onHeaderCollapsed,
  bool isTeamEvent = false,
  bool filtersStandings = true,
  Widget Function(Widget action)? standingsHeaderBuilder,
  String? previewStandingsQuery,
  Widget Function(Widget search, Widget? roundActions)? gamesHeaderBuilder,
}) {
  switch (segment) {
    case TournamentDetailSegment.about:
      return TournamentAboutView(tabId: tabId, tournamentId: tournamentId);
    case TournamentDetailSegment.games:
      return TournamentGamesView(
        tabId: tabId,
        tournamentId: tournamentId,
        selectedRoundId: roundId,
        preview: preview,
        headerBuilder: gamesHeaderBuilder,
        onHeaderCollapsedChanged: onHeaderCollapsed,
      );
    case TournamentDetailSegment.bracket:
      return _TournamentBracketSegment(
        tabId: tabId,
        eventId: tournamentId,
        eventTitle: tournamentTitle,
        selectedTourId: selectedTourId,
      );
    case TournamentDetailSegment.standings:
      Widget standings(String? phoneQuery) {
        final playersView = TournamentStandingsView(
          tabId: tabId,
          tournamentId: tournamentId,
          tournamentTitle: tournamentTitle,
          phoneQuery: phoneQuery,
          showFilter: filtersStandings,
          teamEvent: isTeamEvent,
        );
        if (!isTeamEvent) return playersView;
        return DesktopTeamStandingsSection(
          tabId: tabId,
          playersView: playersView,
          phoneQuery: phoneQuery,
        );
      }

      if (standingsHeaderBuilder == null) {
        return standings(previewStandingsQuery);
      }
      return PhoneStandings(
        key: ValueKey((tabId, tournamentId, selectedTourId)),
        tabId: tabId,
        isTeamEvent: isTeamEvent,
        headerBuilder: standingsHeaderBuilder,
        bodyBuilder: standings,
      );
  }
}

class _TournamentBracketSegment extends ConsumerWidget {
  const _TournamentBracketSegment({
    required this.tabId,
    required this.eventId,
    required this.eventTitle,
    required this.selectedTourId,
  });

  final String tabId;
  final String eventId;
  final String eventTitle;
  final String? selectedTourId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedBroadcastId = ref.watch(
      selectedBroadcastModelProvider.select((value) => value?.id),
    );
    final resolvedTourId = ref.watch(
      tourDetailScreenProvider.select(
        (state) => state.valueOrNull?.aboutTourModel.id,
      ),
    );
    final ownsContext =
        selectedBroadcastId == eventId &&
        selectedTourId != null &&
        selectedTourId == resolvedTourId;
    final bracketState =
        ownsContext
            ? ref.watch(knockoutBracketProvider)
            : const AsyncValue<KnockoutBracket>.loading();
    final bracket = bracketState.valueOrNull;
    final allModels = _displayModelsForGames(
      bracket?.stages
              .expand((stage) => stage.matches)
              .expand((match) => match.games) ??
          const <Games>[],
    );

    return DesktopTournamentBracketContent(
      state: bracketState,
      cameraKey: '$tabId::${selectedTourId ?? eventId}',
      onRetry: () => retryKnockoutBracket(ref),
      onOpenGame: (game) {
        if (!ownsContext) return;
        final selectedModel = _displayModelForGame(game);
        if (selectedModel == null) return;
        final stage =
            bracket?.stages
                .where(
                  (candidate) => candidate.matches.any(
                    (match) => match.games.any((leg) => leg.id == game.id),
                  ),
                )
                .firstOrNull;
        final stageModels = _displayModelsForGames(
          stage?.matches.expand((match) => match.games) ?? const <Games>[],
        );
        final expectedTourId = selectedTourId!;
        final epochNotifier = ref.read(
          tournamentBracketOpenEpochByTabIdProvider(tabId).notifier,
        );
        final previousEpoch = epochNotifier.state;
        final canStart = canCommitTournamentBracketOpen(
          tabs: ref.read(desktopTabsProvider),
          originTabId: tabId,
          originEventId: ref.read(tournamentForTabProvider(tabId))?.id,
          expectedEventId: eventId,
          expectedTourId: expectedTourId,
          selectedBroadcastId: ref.read(selectedBroadcastModelProvider)?.id,
          resolvedTourId:
              ref.read(tourDetailScreenProvider).valueOrNull?.aboutTourModel.id,
          currentSegment: ref.read(
            tournamentDetailSegmentByTabIdProvider(tabId),
          ),
          expectedEpoch: previousEpoch,
          currentEpoch: previousEpoch,
        );
        if (!canStart) return;
        final commandEpoch = previousEpoch + 1;
        epochNotifier.state = commandEpoch;
        unawaited(
          openTournamentGameTab(
            ref,
            selectedModel,
            eventTitle,
            eventGames: allModels,
            routeTitle: stage?.label ?? 'Bracket',
            routeGames: stageModels,
            eventBroadcastId: eventId,
            canCommitOpen:
                (container) => canCommitTournamentBracketOpen(
                  tabs: container.read(desktopTabsProvider),
                  originTabId: tabId,
                  originEventId:
                      container.read(tournamentForTabProvider(tabId))?.id,
                  expectedEventId: eventId,
                  expectedTourId: expectedTourId,
                  selectedBroadcastId:
                      container.read(selectedBroadcastModelProvider)?.id,
                  resolvedTourId:
                      container
                          .read(tourDetailScreenProvider)
                          .valueOrNull
                          ?.aboutTourModel
                          .id,
                  currentSegment: container.read(
                    tournamentDetailSegmentByTabIdProvider(tabId),
                  ),
                  expectedEpoch: commandEpoch,
                  currentEpoch: container.read(
                    tournamentBracketOpenEpochByTabIdProvider(tabId),
                  ),
                ),
          ),
        );
      },
    );
  }
}

GamesTourModel? _displayModelForGame(Games game) {
  try {
    return GamesTourModel.fromGame(game);
  } catch (_) {
    return null;
  }
}

List<GamesTourModel> _displayModelsForGames(Iterable<Games> games) {
  final byId = <String, GamesTourModel>{};
  for (final game in games) {
    final model = _displayModelForGame(game);
    if (model != null) byId[model.gameId] = model;
  }
  return byId.values.toList(growable: false);
}

/// Search text per tournament-detail tab. Survives the tab.kind flip when
/// the user opens a game from this tab (which disposes the entire detail
/// subtree) so the search field is restored on goBack.
final tournamentDetailGamesSearchByTabIdProvider =
    StateProvider.family<String, String>((ref, _) => '');

final tournamentDetailStandingsSearchByTabIdProvider =
    StateProvider.family<String, String>((ref, _) => '');

final tournamentBracketOpenEpochByTabIdProvider =
    StateProvider.family<int, String>((ref, _) => 0);

/// Scroll offset for the About segment, keyed by tab id. Games and
/// Standings restore their offsets via PageStorage; the About panel uses a
/// SingleChildScrollView which does not participate in PageStorage, so we
/// persist it explicitly.
final tournamentDetailAboutScrollByTabIdProvider =
    StateProvider.family<double, String>((ref, _) => 0.0);

ScrollableState? _findFirstScrollable(BuildContext? root) {
  if (root == null) return null;
  ScrollableState? found;
  void visit(Element el) {
    if (found != null) return;
    if (el is StatefulElement && el.state is ScrollableState) {
      final state = el.state as ScrollableState;
      if (state.position.axis == Axis.vertical) {
        found = state;
        return;
      }
    }
    el.visitChildren(visit);
  }

  (root as Element).visitChildren(visit);
  return found;
}

class _DetailHeader extends StatelessWidget {
  const _DetailHeader({
    required this.title,
    required this.dates,
    required this.writerLabel,
    required this.botvinnikContext,
    required this.compact,
  });
  final String title;
  final String dates;
  final String writerLabel;
  final ChatScreenContext botvinnikContext;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.foreground,
                          fontSize: 19,
                          height: 1.16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        dates.isEmpty ? writerLabel : '$dates · $writerLabel',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: context.chessColors.secondary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                BotvinnikLaunchButton(
                  screenContext: botvinnikContext,
                  variant: BotvinnikLaunchVariant.icon,
                  toolbarHeight: 44,
                  leadingGap: 4,
                  tooltip: 'Ask Botvinnik about this event',
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: PageGrid.sides(context, top: 18, bottom: 14),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: context.chessColors.foreground,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  writerLabel,
                  style: TextStyle(
                    color: context.chessColors.metadata,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (dates.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    dates,
                    style: TextStyle(
                      color: context.chessColors.metadata,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          BotvinnikLaunchButton(
            screenContext: botvinnikContext,
            leadingGap: 12,
            tooltip: 'Ask Botvinnik about this event',
          ),
          const SizedBox(width: 12),
          // Switcher hides itself when only one tour exists, so the
          // header stays clean for single-category broadcasts.
          const TournamentCategorySwitcher(),
        ],
      ),
    );
  }
}

class _SegmentBar extends StatelessWidget {
  const _SegmentBar({
    required this.segments,
    required this.selected,
    required this.onSelect,
    required this.compact,
    this.info,
    this.trailing,
    this.bordered = true,
  });

  /// False inside the folded bar, which draws the page edge itself.
  final bool bordered;
  final List<TournamentDetailSegment> segments;
  final TournamentDetailSegment selected;
  final ValueChanged<TournamentDetailSegment> onSelect;
  final bool compact;

  /// Inline info widget rendered right after the tabs, before the spacer.
  /// Use for things like a game count that should sit near the active tab
  /// rather than ride along with the right-edge controllers.
  final Widget? info;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    // Browser-style tab bar — bottom underline marks the active section
    // and the inactive segments stay legible (not low-contrast). The
    // older flat pill style was easy to mistake for empty header chrome,
    // which is why About / Standings looked "missing" (#461 feedback).
    return Container(
      decoration: BoxDecoration(
        color: context.chessColors.background,
        border:
            bordered
                ? Border(bottom: BorderSide(color: context.chessColors.divider))
                : null,
      ),
      child: TournamentSegmentBarLayout(
        compact: compact,
        navigation: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in segments)
              _SegmentTab(
                label: s.label,
                selected: s == selected,
                compact: compact,
                onTap: () => onSelect(s),
              ),
          ],
        ),
        info: info,
        trailing: trailing,
      ),
    );
  }
}

@visibleForTesting
class TournamentSegmentBarLayout extends StatelessWidget {
  const TournamentSegmentBarLayout({
    super.key,
    required this.navigation,
    this.compact = false,
    this.info,
    this.trailing,
  });

  final Widget navigation;
  final bool compact;
  final Widget? info;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DesktopScrollHost(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                child: navigation,
              ),
            ),
            if (trailing case final actions?)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: actions,
              ),
          ],
        ),
      );
    }
    return Row(
      children: [
        const SizedBox(width: 16),
        navigation,
        if (info != null) ...[
          const SizedBox(width: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: info!,
          ),
        ],
        const Spacer(),
        if (trailing != null) ...[trailing!, const SizedBox(width: 24)],
      ],
    );
  }
}

class _SegmentTab extends StatefulWidget {
  const _SegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.compact,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  State<_SegmentTab> createState() => _SegmentTabState();
}

class _SegmentTabState extends State<_SegmentTab> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    return ClickCursor(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit:
            (_) => setState(() {
              _hovered = false;
              _pressed = false;
            }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: SingleMotionBuilder(
            value: _pressed ? 0.96 : (_hovered ? 1.01 : 1.0),
            motion: _pressed ? DesktopMotion.tap : DesktopMotion.hover,
            builder:
                (context, scale, child) =>
                    MotionScale(scale: scale, child: child),
            // Label colour and indicator ride the same hover spring as the
            // scale (dx = hover, dy = selected) instead of an instant label
            // swap beside a 140 ms indicator fade beside a spring.
            child: MotionBuilder<Offset>(
              value: Offset(_hovered ? 1.0 : 0.0, selected ? 1.0 : 0.0),
              motion: DesktopMotion.hover,
              converter: MotionConverter.offset,
              builder: (context, v, _) {
                final h = v.dx.clamp(0.0, 1.0);
                final s = v.dy.clamp(0.0, 1.0);
                final fg =
                    Color.lerp(
                      context.chessColors.secondary,
                      context.chessColors.foreground,
                      h > s ? h : s,
                    )!;
                final indicatorColor =
                    Color.lerp(
                      context.chessColors.accent.withValues(alpha: 0.35 * h),
                      context.chessColors.accent,
                      s,
                    )!;
                return _tabBody(selected, fg, indicatorColor);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabBody(bool selected, Color fg, Color indicatorColor) {
    return Stack(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 10 : 18,
            vertical: 14,
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: fg,
              fontSize: widget.compact ? 13 : 14,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              letterSpacing: 0.1,
            ),
          ),
        ),
        Positioned(
          left: widget.compact ? 6 : 12,
          right: widget.compact ? 6 : 12,
          bottom: 0,
          child: Container(
            height: 2.5,
            decoration: BoxDecoration(
              color: indicatorColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(2),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: context.chessColors.background,
      alignment: Alignment.center,
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.emoji_events_outlined,
              size: 36,
              color: context.chessColors.metadata,
            ),
            SizedBox(height: 16),
            Text(
              'No tournament selected',
              style: TextStyle(
                color: context.chessColors.foreground,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            SizedBox(height: 6),
            Text(
              'Open an event from the Events tab to see its '
              'about page, rounds, and standings here.',
              style: TextStyle(
                color: context.chessColors.metadata,
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// The desktop tab header folded while a segment scrolls: the event name,
/// the segment tabs and, where the bar has room, the Games controls.
class _DetailCollapsedBar extends StatelessWidget {
  const _DetailCollapsedBar({
    required this.title,
    required this.tabs,
    this.controls,
  });

  final String title;
  final Widget tabs;
  final Widget? controls;

  @override
  Widget build(BuildContext context) => CollapsedHeaderBar(
    title: title,
    revealLabel: 'Show event details',
    horizontalPadding: 20,
    titleMaxWidth: 280,
    navigation: tabs,
    trailing: [if (controls case final controls?) controls],
    trailingMinWidth: 1180,
  );
}
