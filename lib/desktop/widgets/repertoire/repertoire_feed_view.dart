import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/events/phone_games.dart' show isPhoneLiveGame;
import 'package:chessever/desktop/panes/desktop_smart_event_pane.dart'
    show formatSmartEventDayLabel;
import 'package:chessever/desktop/repertoire/repertoire_actions.dart';
import 'package:chessever/desktop/repertoire/repertoire_entry.dart';
import 'package:chessever/desktop/repertoire/repertoire_feed.dart';
import 'package:chessever/desktop/repertoire/repertoire_match.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_scroll_actions.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart'
    show PhoneGlassButton;
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_dialog.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_game_card.dart'
    show DesktopGameCardsSliverFlow, GamesListViewModeDesktopX;
import 'package:chessever/desktop/widgets/desktop_position_games_table.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/live_cards_scroll_pause.dart';
import 'package:chessever/desktop/widgets/phone_discovery.dart';
import 'package:chessever/desktop/widgets/repertoire/repertoire_ui.dart';
import 'package:chessever/desktop/widgets/round_header_card.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_app_bar_view_model.dart';
import 'package:chessever/desktop/widgets/tournament_games_view.dart'
    show LiveDesktopGameCard, openTournamentGameTab;
import 'package:chessever/repository/gamebase/search/gamebase_search_models.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/games_tour/providers/games_list_view_mode_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/utils/eco_openings.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart';

part 'phone_repertoire_feed.dart';

/// How often a feed on screen reads its newest day again (the phone's
/// "about every 30 seconds").
const Duration kRepertoireRefreshInterval = Duration(seconds: 30);

/// Search the fetched card fields and any saved lines the game reached.
/// A combined feed can contain games from several lines with the same ECO.
/// Position matches therefore use FEN or replay when a PGN is available.
bool Function(GamesTourModel) _gameSearch(
  String query,
  List<RepertoireEntry> entries,
) {
  final search = RepertoireSearch(query);
  final saved = entries.where(search.matchesEntry).toList();
  // Even a card without notation belongs to the line of a single-line feed.
  if (saved.isNotEmpty && saved.length == entries.length) return (_) => true;
  final match = RepertoireMatch.union(saved.map((entry) => entry.match));
  final positions = match.positionKeys.toSet();
  return (game) {
    if (search.matchesText([
      game.whitePlayer.displayName,
      game.blackPlayer.displayName,
      game.tourName,
      game.eventName,
      game.openingName ?? EcoOpenings.getOpeningName(game.eco),
      game.eco,
    ])) {
      return true;
    }
    if (match.ecoCodes.contains(game.eco?.toUpperCase())) return true;
    if (positions.isEmpty) return false;
    final fen = game.fen;
    if (fen != null && positions.contains(repertoirePositionKey(fen))) {
      return true;
    }
    return repertoireReplayFenForPgn(
          game.pgn,
          candidates: match.positionKeys,
        ) !=
        null;
  };
}

/// One feed of Repertoire games: the whole repertoire's, or one entry's
/// under its board.
class RepertoireFeedView extends ConsumerStatefulWidget {
  const RepertoireFeedView.whole({
    super.key,
    required this.account,
    required List<RepertoireEntry> this.entries,
    required this.filters,
    required this.open,
    required this.onOpenSaved,
    this.active = true,
    this.search = '',
  }) : entry = null,
       onRemove = null;

  const RepertoireFeedView.entry({
    super.key,
    required this.account,
    required RepertoireEntry this.entry,
    required this.filters,
    required this.open,
    required VoidCallback this.onRemove,
    this.search = '',
    this.active = true,
  }) : entries = null,
       onOpenSaved = null;

  final String? account;

  /// The one entry on show, or null for the whole repertoire.
  final RepertoireEntry? entry;

  /// Every saved entry, for the whole repertoire.
  final List<RepertoireEntry>? entries;

  /// The reader's pace, band and sort, shared by every feed.
  final GameFilter filters;

  /// Whether the games may be shown ([repertoireUnionGamesOpen],
  /// [repertoireEntryGamesOpen]).
  final bool open;

  /// Offscreen pages can keep their scroll offset without refreshing boards.
  final bool active;

  final VoidCallback? onRemove;

  /// Desktop filters only the fetched games. Phone filtering stays in its feed.
  final String search;

  /// Shows the saved list, where the pane is one column.
  final VoidCallback? onOpenSaved;

  @override
  ConsumerState<RepertoireFeedView> createState() => _RepertoireFeedViewState();
}

class _RepertoireFeedViewState extends ConsumerState<RepertoireFeedView>
    with LiveCardsScrollPause<RepertoireFeedView> {
  final _scroll = DesktopScrollController();
  Timer? _refresh;
  final _folded = <String>{};

  @override
  void didUpdateWidget(RepertoireFeedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.search != widget.search ||
        oldWidget.filters != widget.filters) {
      _folded.clear();
      if (_scroll.hasClients && _scroll.offset != 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
        });
      }
    }
  }

  @override
  late final String liveCardsPauseReason =
      'desktop_repertoire_scroll_${widget.entry?.id ?? 'whole'}';

  RepertoireMatch get _match =>
      widget.entry?.match ??
      RepertoireMatch.union([
        for (final entry in widget.entries ?? const <RepertoireEntry>[])
          entry.match,
      ]);

  RepertoireFeedKey get _key =>
      RepertoireFeedKey(_match, RepertoireFeedFilter.of(widget.filters));

  /// The positions a game opens on, best first (the phone's `replayFens`).
  List<String> get _replay {
    final entry = widget.entry;
    if (entry != null) {
      return [if (entry.boardFen case final fen?) fen];
    }
    final entries = widget.entries ?? const <RepertoireEntry>[];
    return repertoireReplayFens(
      openings: [
        for (final entry in entries)
          if (entry.opening case final opening?) opening,
      ],
      positions: [
        for (final entry in entries)
          if (entry.position case final position?) position,
      ],
    );
  }

  @override
  void initState() {
    super.initState();
    _refresh = Timer.periodic(kRepertoireRefreshInterval, (_) {
      // Only a feed the reader can see reads again.
      if (!mounted ||
          !widget.active ||
          !widget.open ||
          !TickerMode.valuesOf(context).enabled) {
        return;
      }
      unawaited(ref.read(repertoireFeedProvider(_key).notifier).refresh());
    });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  void _openGame(GamesTourModel game, List<GamesTourModel> route) {
    unawaited(
      openTournamentGameTab(
        ref,
        game,
        game.tourName ?? game.eventName ?? 'Repertoire',
        routeTitle: widget.entry?.title ?? 'Repertoire',
        routeGames: route,
        initialFenCandidates: _replay,
      ),
    );
  }

  void _openOlderGames(String fen, String title) {
    if (isCompactWebLayout(context)) {
      unawaited(
        showDesktopDialog<void>(context, child: _PhoneHistory(fen: fen)),
      );
      return;
    }
    unawaited(
      showDesktopDialog<void>(
        context,
        builder:
            (dialogContext) => RepertoireDialogFrame(
              width: 1080,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              child: SizedBox(
                height: 620,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Every game that reached this position',
                                style: RepertoireType.heading(context),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: RepertoireType.meta(context),
                              ),
                            ],
                          ),
                        ),
                        DesktopDialogButton(
                          label: 'Close',
                          onPress: () => Navigator.of(dialogContext).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Expanded(
                      child: DesktopPositionGamesTable(
                        fen: fen,
                        exactFenSearch: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = RepertoireFeedFilter.of(widget.filters);
    final entry = widget.entry;
    final phone = isCompactWebLayout(context);
    if (!widget.open) {
      return ListView(
        physics: const DesktopScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          if (phone && entry != null)
            _PhoneEntryStrip(entry: entry, onRemove: widget.onRemove!),
          const SizedBox(height: 24),
          _LockedGames(
            whole: entry == null,
            onPlans: () => askRepertoireGamesPremium(context, ref),
            onOpenSaved: widget.onOpenSaved,
          ),
        ],
      );
    }
    final key = _key;
    final state = ref.watch(repertoireFeedProvider(key));
    final active = widget.active && TickerMode.valuesOf(context).enabled;
    final layout =
        phone ? null : ref.watch(gamesListViewModeProvider).desktopLayout;
    final query = widget.search.trim();
    final matches =
        query.isEmpty
            ? null
            : _gameSearch(query, entry == null ? widget.entries! : [entry]);
    final canLoadOlder =
        active &&
        state.hasMore &&
        state.error == null &&
        !state.loadingOlder &&
        !state.loading;
    // Don't page through the entire archive trying to fill a filtered or
    // folded viewport. Search can explicitly reach back one more day.
    final autoPage = canLoadOlder && query.isEmpty && _folded.isEmpty;
    return NotificationListener<ScrollUpdateNotification>(
      onNotification: (notification) {
        if (!active || notification.depth != 0) return false;
        markLiveCardsScrolling();
        if (autoPage && notification.metrics.extentAfter < 600) {
          unawaited(ref.read(repertoireFeedProvider(key).notifier).loadOlder());
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (phone) {
            return _PhoneRepertoireFeed(
              key: ValueKey((widget.account, entry?.id, key)),
              feed: widget,
              feedKey: key,
              data: state,
              active: active,
              scroll: _scroll,
              onOpen: _openGame,
              onHistory: _openOlderGames,
            );
          }
          // A sparse day can fit entirely below the header. Until the grid
          // scrolls there is no scroll update to request the next day.
          if (autoPage) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted ||
                  !widget.active ||
                  !widget.open ||
                  !_scroll.hasClients ||
                  !TickerMode.valuesOf(context).enabled ||
                  isCompactWebLayout(context) ||
                  widget.search.trim().isNotEmpty ||
                  _folded.isNotEmpty ||
                  key != _key ||
                  !identical(ref.read(repertoireFeedProvider(key)), state)) {
                return;
              }
              final position = _scroll.position;
              if (position.hasContentDimensions &&
                  position.viewportDimension > 0 &&
                  position.maxScrollExtent <= 0) {
                unawaited(
                  ref.read(repertoireFeedProvider(key).notifier).loadOlder(),
                );
              }
            });
          }
          const gutter = EdgeInsets.symmetric(horizontal: 24);
          final live = <GamesTourModel>[];
          final finished = <GamesTourModel>[];
          final groups = <({String label, List<GamesTourModel> games})>[];
          for (final day in state.days) {
            final dated = <GamesTourModel>[];
            for (final game in day.games) {
              if (matches != null && !matches(game)) continue;
              if (_inPlay(game)) {
                live.add(game);
              } else {
                (view.sort == null ? dated : finished).add(game);
              }
            }
            if (dated.isNotEmpty) {
              groups.add((
                label: formatSmartEventDayLabel(day.day),
                games: dated,
              ));
            }
          }
          if (live.isNotEmpty) {
            groups.insert(0, (
              label: 'Live',
              games: sortRepertoireGames(live, view),
            ));
          }
          if (finished.isNotEmpty) {
            groups.add((
              label: RepertoireSortChoice.of(view.sort).label,
              games: sortRepertoireGames(finished, view),
            ));
          }
          // Board navigation follows the visible cards, including promoted games.
          final route = [
            for (final group in groups)
              if (!_folded.contains(group.label)) ...group.games,
          ];
          Widget card(GamesTourModel game) => LiveDesktopGameCard(
            key: ValueKey<String>('repertoire:${game.gameId}'),
            game: game,
            tournamentTitle: game.tourName ?? game.eventName ?? 'Repertoire',
            routeTitle: widget.entry?.title ?? 'Repertoire',
            routeGames: route,
            layout: layout!,
            streamingEnabled: active && _inPlay(game),
            onTap: () => _openGame(game, route),
          );
          final history = entry?.historyFen;
          return CustomScrollView(
            controller: _scroll,
            physics: const DesktopScrollPhysics(),
            slivers: [
              if (state.loading && state.days.isEmpty)
                const SliverToBoxAdapter(child: _FeedSpinner())
              else if (state.error != null && state.days.isEmpty)
                SliverToBoxAdapter(
                  child: _FeedNote(
                    text: state.error!,
                    action: DesktopToolbarPillButton(
                      label: 'Try again',
                      icon: Icons.refresh_rounded,
                      onPress:
                          () => unawaited(
                            ref
                                .read(repertoireFeedProvider(key).notifier)
                                .reload(),
                          ),
                    ),
                  ),
                )
              else if (groups.isEmpty)
                SliverToBoxAdapter(
                  child: _FeedNote(
                    text:
                        query.isNotEmpty
                            ? 'No matches in the loaded games.'
                            : view.narrowed
                            ? 'No recent games in this pace and rating band.'
                            : entry == null
                            ? 'No recent games in your repertoire yet.'
                            : history == null
                            ? 'No recent games in this opening yet.'
                            : 'No recent games here yet.',
                  ),
                ),
              for (final group in groups)
                SliverPadding(
                  key: ValueKey(group.label),
                  padding: gutter,
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: RoundHeaderCard(
                          round: GamesAppBarModel(
                            id: group.label,
                            name: group.label,
                            startsAt: null,
                            roundStatus:
                                _inPlay(group.games.first)
                                    ? RoundStatus.live
                                    : RoundStatus.completed,
                          ),
                          gameCount: group.games.length,
                          expanded: !_folded.contains(group.label),
                          onToggle:
                              () => setState(() {
                                if (!_folded.remove(group.label)) {
                                  _folded.add(group.label);
                                }
                              }),
                        ),
                      ),
                      if (!_folded.contains(group.label)) ...[
                        const SliverToBoxAdapter(child: SizedBox(height: 8)),
                        DesktopGameCardsSliverFlow(
                          layout: layout!,
                          itemCount: group.games.length,
                          itemBuilder: (_, index) => card(group.games[index]),
                        ),
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 12)),
                    ],
                  ),
                ),
              if (state.loadingOlder)
                const SliverToBoxAdapter(child: _FeedSpinner())
              else if (state.error != null && state.days.isNotEmpty)
                SliverToBoxAdapter(
                  child: _FeedNote(
                    text: state.error!,
                    action: DesktopToolbarPillButton(
                      label: 'Load older games',
                      icon: Icons.history_rounded,
                      onPress:
                          () => unawaited(
                            ref
                                .read(repertoireFeedProvider(key).notifier)
                                .loadOlder(),
                          ),
                    ),
                  ),
                )
              else if (canLoadOlder && !autoPage)
                SliverToBoxAdapter(
                  child: _OlderGames(
                    label:
                        query.isEmpty
                            ? 'More games are available.'
                            : 'Search includes loaded games.',
                    action: 'Load older games',
                    onPress:
                        () => unawaited(
                          ref
                              .read(repertoireFeedProvider(key).notifier)
                              .loadOlder(),
                        ),
                  ),
                ),
              // The feed reaches back only as far as the server indexed a
              // position's games; a position's own way on is every game
              // Gamebase holds for it.
              if (!state.loading &&
                  !state.hasMore &&
                  state.loaded &&
                  query.isEmpty) ...[
                if (history != null)
                  SliverToBoxAdapter(
                    child: _OlderGames(
                      label: 'Every game that reached this position',
                      action: 'All games',
                      onPress: () => _openOlderGames(history, entry!.title),
                    ),
                  ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: 32)),
            ],
          );
        },
      ),
    );
  }
}

/// The phone's single-key sorts, as the feed offers them.
enum RepertoireSortChoice {
  newest('Newest first', null),
  oldest(
    'Oldest first',
    GameSortCriterion(
      field: GamebaseSortField.date,
      direction: GamebaseSortDirection.asc,
    ),
  ),
  strongest(
    'Strongest first',
    GameSortCriterion(
      field: GamebaseSortField.avgElo,
      direction: GamebaseSortDirection.desc,
    ),
  );

  const RepertoireSortChoice(this.label, this.criterion);

  final String label;
  final GameSortCriterion? criterion;

  bool matches(GameSortCriterion? sort) =>
      sort?.field == criterion?.field &&
      sort?.direction == criterion?.direction;

  static RepertoireSortChoice of(GameSortCriterion? sort) =>
      values.where((choice) => choice.matches(sort)).firstOrNull ??
      (sort == null ? newest : strongest);
}

class _LockedGames extends StatelessWidget {
  const _LockedGames({
    required this.whole,
    required this.onPlans,
    this.onOpenSaved,
  });

  final bool whole;
  final VoidCallback onPlans;
  final VoidCallback? onOpenSaved;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Opening games in Repertoire are Premium',
            style: RepertoireType.heading(context),
          ),
          const SizedBox(height: 8),
          Text(
            whole
                ? 'Your openings stay saved. Each saved position shows its '
                    'games for free.'
                : 'This opening stays saved. Saved positions show their games '
                    'for free.',
            style: RepertoireType.note(context),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DesktopToolbarPillButton(
                label: 'View plans',
                icon: Icons.workspace_premium_outlined,
                tone: DesktopToolbarPillTone.primary,
                onPress: onPlans,
              ),
              if (onOpenSaved case final open?)
                DesktopToolbarPillButton(
                  label: 'Saved',
                  icon: Icons.view_list_rounded,
                  onPress: open,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _OlderGames extends StatelessWidget {
  const _OlderGames({required this.label, this.action, this.onPress});

  final String label;
  final String? action;
  final VoidCallback? onPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('repertoire_older_games'),
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
      child: Wrap(
        spacing: 14,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(label, style: RepertoireType.note(context)),
          if (action case final label? when onPress != null)
            DesktopToolbarPillButton(
              label: label,
              icon: Icons.north_east_rounded,
              onPress: onPress,
            ),
        ],
      ),
    );
  }
}

class _FeedNote extends StatelessWidget {
  const _FeedNote({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    // On the header's left edge, like everything above it.
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: RepertoireType.note(context)),
          if (action case final action?) ...[
            const SizedBox(height: 14),
            action,
          ],
        ],
      ),
    );
  }
}

class _FeedSpinner extends StatelessWidget {
  const _FeedSpinner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 40),
      child: Center(
        child: SizedBox.square(
          dimension: 18,
          child: DesktopSpinner(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation(context.chessColors.accent),
          ),
        ),
      ),
    );
  }
}
