import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_tappable.dart';
import 'package:chessever/desktop/models/player_source_label.dart'
    show playerSourceGameCountLabel;
import 'package:chessever/desktop/models/player_stats.dart';
import 'package:chessever/desktop/models/player_workspace_models.dart';
import 'package:chessever/desktop/services/local_chess_game_filter.dart';
import 'package:chessever/desktop/services/play/play_profile_repository.dart'
    show PlayRatingPoint;
import 'package:chessever/desktop/state/player_stats_provider.dart';
import 'package:chessever/desktop/state/prepare_location.dart'
    show PlayerStatsWindow;
import 'package:chessever/desktop/widgets/cursor_mode.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/desktop/widgets/play_rating_chart.dart';
import 'package:chessever/desktop/widgets/phone_profile_performance.dart';
import 'package:chessever/desktop/widgets/player_source_selector.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/game_filter/game_filter_model.dart'
    show GameColorFilter;
import 'package:chessever/desktop/widgets/desktop_spinner.dart';

part 'phone_prep_about.dart';

// Result palette — wins use brand primary (not green), draw slate, loss red.
const Color _kWin = kPrimaryColor;
const Color _kDraw = Color(0xFF8B93A7);
const Color _kLoss = kRedColor;
const Color _kUnclassified = Color(0xFF465160);

/// One selectable data source feeding the dashboard — a connected account's
/// local PGN database or the deduped combined set. Selecting one re-scopes the
/// entire dashboard to that local cache database (all queries are already indexed
/// on `database_id`).
@immutable
class PlayerStatsSource {
  const PlayerStatsSource({
    required this.label,
    required this.accent,
    required this.path,
    required this.gameCount,
    required this.kind,
    String? description,
    this.preferredTimeControl = 'classical',
    this.unclassifiedTimeControlCategory,
  }) : _description = description;

  /// The source's short name beside its mark (`@hikaru`, `ChessEver`,
  /// `sadler games`, `All`). Derived by `player_source_label.dart`.
  final String label;

  /// The source with its platform (`@hikaru on Chess.com`), for the
  /// selector's caption, tooltip and screen-reader label.
  String get description => _description ?? label;
  final String? _description;
  final Color accent;
  final String path;
  final int gameCount;

  /// Platform this chip represents — drives the brand mark (same assets as
  /// the player list on the left).
  final PlayerWorkspaceSource kind;

  /// Preferred rating ladder for this source when Overview includes All:
  /// `classical` for Combined/ChessEver, `blitz` for Lichess/Chess.com.
  final String preferredTimeControl;

  /// Source-level fallback for PGNs that omit `TimeControl`. ChessEver's
  /// FIDE/OTB export is classical unless an explicit tag/event says otherwise.
  final String? unclassifiedTimeControlCategory;
}

/// The filters the page owns: they travel with its address.
@immutable
class PlayerStatsScope {
  const PlayerStatsScope({
    this.sourcePath,
    this.window = PlayerStatsWindow.all,
    this.timeControl,
  });

  /// Null = the first source.
  final String? sourcePath;
  final PlayerStatsWindow window;

  /// Null = all time controls; otherwise a canonical category.
  final String? timeControl;
}

extension on PlayerStatsWindow {
  String get label => switch (this) {
    PlayerStatsWindow.all => 'All time',
    PlayerStatsWindow.year => '1Y',
    PlayerStatsWindow.sixMonths => '6M',
    PlayerStatsWindow.ninetyDays => '90D',
    PlayerStatsWindow.thirtyDays => '30D',
  };

  /// The abbreviated label spelled out, for its tooltip.
  String? get description => switch (this) {
    PlayerStatsWindow.all => null,
    PlayerStatsWindow.year => 'Last 12 months',
    PlayerStatsWindow.sixMonths => 'Last 6 months',
    PlayerStatsWindow.ninetyDays => 'Last 90 days',
    PlayerStatsWindow.thirtyDays => 'Last 30 days',
  };

  int? get days => switch (this) {
    PlayerStatsWindow.all => null,
    PlayerStatsWindow.year => 365,
    PlayerStatsWindow.sixMonths => 180,
    PlayerStatsWindow.ninetyDays => 90,
    PlayerStatsWindow.thirtyDays => 30,
  };
}

/// Locally computed statistics for one player. Source, date and time
/// control scope the record, the rating chart and the lists together.
class PlayerStatsDashboard extends ConsumerStatefulWidget {
  const PlayerStatsDashboard({
    super.key,
    required this.sources,
    required this.aliases,
    this.playerFideId,
    this.revision = 0,
    this.onDownloadGames,
    this.onOverviewFilter,
    this.phoneGames,
    this.scope = const PlayerStatsScope(),
    required this.onScope,
  });

  final PlayerStatsScope scope;
  final ValueChanged<PlayerStatsScope> onScope;
  final List<PlayerStatsSource> sources;
  final List<String> aliases;
  final String? playerFideId;
  final int revision;
  final VoidCallback? onDownloadGames;

  /// Local Prepare shares result and side with the retained Games tab.
  /// Changes in either tab should be reflected when swiping back.
  final ({
    LocalChessGameFilter filter,
    ValueChanged<LocalChessGameFilter> update,
  })?
  phoneGames;

  /// When a stats surface is tapped, seed Games-tab filters and navigate.
  final ValueChanged<PlayerOverviewFilterRequest>? onOverviewFilter;

  @override
  ConsumerState<PlayerStatsDashboard> createState() =>
      _PlayerStatsDashboardState();
}

class _PlayerStatsDashboardState extends ConsumerState<PlayerStatsDashboard> {
  PlayerStatsOutcomeFilter _outcome = PlayerStatsOutcomeFilter.all;
  String? _playerColor; // 'w' | 'b' | null

  /// The last numbers shown. They stay, dimmed, while a filter is counted, so
  /// the page keeps its height and scroll position instead of blinking out.
  PlayerStatsSnapshot? _shown;

  PlayerStatsWindow get _window => widget.scope.window;

  @override
  void didUpdateWidget(PlayerStatsDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scope.sourcePath != widget.scope.sourcePath) {
      _outcome = PlayerStatsOutcomeFilter.all;
      _playerColor = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final sources = widget.sources;
    if (sources.isEmpty) {
      return _StatsMessage(
        icon: Icons.query_stats_outlined,
        title: 'No games to analyze yet',
        subtitle:
            'Download this player\'s games from a connected source, then the '
            'full statistics appear here, computed on this device.',
        actionLabel: widget.onDownloadGames == null ? null : 'Go to Accounts',
        onAction: widget.onDownloadGames,
      );
    }
    final index = math.max(
      0,
      sources.indexWhere((s) => s.path == widget.scope.sourcePath),
    );
    final source = sources[index];
    // The source preference selects the rating ladder, not game scope.
    final timeControl = widget.scope.timeControl;
    void scope({
      String? path,
      PlayerStatsWindow? window,
      required String? timeControl,
    }) => widget.onScope(
      PlayerStatsScope(
        sourcePath: path ?? widget.scope.sourcePath,
        window: window ?? _window,
        timeControl: timeControl,
      ),
    );
    final shared = widget.phoneGames;
    final outcome =
        shared == null
            ? _outcome
            : PlayerStatsOutcomeFilter.values.byName(
              shared.filter.playerOutcome.name,
            );
    final side = switch (shared?.filter.base.color) {
      null => _playerColor,
      GameColorFilter.all => null,
      GameColorFilter.white => 'w',
      GameColorFilter.black => 'b',
    };
    PlayerStatsRequest makeRequest({bool results = true}) => PlayerStatsRequest(
      databasePath: source.path,
      aliases: widget.aliases,
      playerFideId: widget.playerFideId,
      revision: widget.revision,
      windowDays: _window.days,
      timeControlCategory: timeControl,
      preferredRatingTimeControl: source.preferredTimeControl,
      unclassifiedTimeControlCategory: source.unclassifiedTimeControlCategory,
      playerOutcome: results ? outcome : PlayerStatsOutcomeFilter.all,
      playerColor: results ? side : null,
    );
    final request = makeRequest();
    final async = ref.watch(playerStatsProvider(request));

    final snapshot = async.valueOrNull ?? (async.hasError ? null : _shown);
    if (async.hasValue) _shown = async.value;

    // The filters scroll with the page: they are its first row.
    final toolbar = _PrepToolbar(
      sources: sources,
      selectedIndex: index,
      window: _window,
      timeControl: timeControl,
      timeControls: snapshot?.timeControls ?? const [],
      loading: async.isLoading,
      onSource: (i) => scope(path: sources[i].path, timeControl: null),
      onWindow: (w) => scope(window: w, timeControl: timeControl),
      onTimeControl: (tc) => scope(timeControl: tc),
    );

    if (isCompactWebLayout(context)) {
      void select(PlayerStatsOutcomeFilter result, String? color) {
        if (shared == null) {
          setState(() {
            _outcome = result;
            _playerColor = color;
          });
          return;
        }
        shared.update(
          shared.filter.copyWith(
            playerOutcome: LocalPlayerOutcomeFilter.values.byName(result.name),
            base: shared.filter.base.copyWith(
              color: switch (color) {
                'w' => GameColorFilter.white,
                'b' => GameColorFilter.black,
                _ => GameColorFilter.all,
              },
            ),
          ),
        );
      }

      return _PhonePrepAbout(
        sources: sources,
        index: index,
        onSource: toolbar.onSource,
        onManage: widget.onDownloadGames,
        request: request,
        stats: async,
        // Keep the comparison and tap targets stable as the details below
        // are filtered. This reuses the original provider subscription.
        comparison:
            outcome == PlayerStatsOutcomeFilter.all && side == null
                ? async.valueOrNull
                : ref
                    .watch(playerStatsProvider(makeRequest(results: false)))
                    .valueOrNull,
        window: _window,
        onWindow: toolbar.onWindow,
        onTempo: toolbar.onTimeControl,
        onOutcome: (value) => select(value, side),
        onSide: (value) => select(outcome, value),
        onReset: () {
          scope(window: PlayerStatsWindow.all, timeControl: null);
          select(PlayerStatsOutcomeFilter.all, null);
        },
        onFilter: widget.onOverviewFilter,
      );
    }

    if (async.hasError) {
      return _scrollableWithToolbar(
        toolbar: toolbar,
        body: _StatsMessage(
          icon: Icons.error_outline_rounded,
          title: 'Could not compute statistics',
          subtitle: '${async.error}',
        ),
      );
    }
    if (snapshot == null) {
      return _scrollableWithToolbar(
        toolbar: toolbar,
        body: const _StatsMessage(spinner: true),
      );
    }
    if (snapshot.isEmpty) {
      final hasScopedChips =
          _outcome != PlayerStatsOutcomeFilter.all || _playerColor != null;
      return _scrollableWithToolbar(
        toolbar: toolbar,
        body: _StatsMessage(
          icon: Icons.filter_alt_off_outlined,
          title: 'No games in this view',
          subtitle:
              'No games match ${source.description}'
              '${timeControl == null ? '' : ' · ${_titleCase(timeControl)}'}'
              '${_outcome == PlayerStatsOutcomeFilter.all ? '' : ' · ${_outcomeLabel(_outcome)}'}'
              '${_playerColor == null ? '' : (_playerColor == 'w' ? ' · As White' : ' · As Black')}'
              ' in the ${_window.label} window.',
          actionLabel: hasScopedChips ? 'Clear result & colour filters' : null,
          onAction:
              hasScopedChips
                  ? () => setState(() {
                    _outcome = PlayerStatsOutcomeFilter.all;
                    _playerColor = null;
                  })
                  : null,
          secondaryActionLabel:
              timeControl != null || _window != PlayerStatsWindow.all
                  ? 'Reset time control & range'
                  : null,
          onSecondaryAction:
              timeControl != null || _window != PlayerStatsWindow.all
                  ? () {
                    setState(() {
                      _outcome = PlayerStatsOutcomeFilter.all;
                      _playerColor = null;
                    });
                    scope(window: PlayerStatsWindow.all, timeControl: null);
                  }
                  : null,
        ),
      );
    }
    return _StatsBody(
      toolbar: toolbar,
      snapshot: snapshot,
      loading: async.isLoading,
      sourceGameCount: source.gameCount,
      sourcePath: source.path,
      outcome: _outcome,
      playerColor: _playerColor,
      onOutcome: (next) => setState(() => _outcome = next),
      onPlayerColor: (next) => setState(() => _playerColor = next),
      onOverviewFilter: widget.onOverviewFilter,
    );
  }
}

/// Toolbar + short body (loading / error / empty) in one scroll view so the
/// filter strip is not pinned above the viewport.
Widget _scrollableWithToolbar({required Widget toolbar, required Widget body}) {
  return DesktopScrollHost(
    child: CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: toolbar),
        // Fills leftover height when content is short; still scrolls away with
        // the toolbar when the viewport is tight.
        SliverFillRemaining(hasScrollBody: false, child: body),
      ],
    ),
  );
}

String _outcomeLabel(PlayerStatsOutcomeFilter o) => switch (o) {
  PlayerStatsOutcomeFilter.all => 'All',
  PlayerStatsOutcomeFilter.win => 'Wins',
  PlayerStatsOutcomeFilter.draw => 'Draws',
  PlayerStatsOutcomeFilter.loss => 'Losses',
};

/// Source + date-window + time-control selector strip above the metrics.
/// Time-control chips re-scope every overview metric (not just the rating chart).
class _PrepToolbar extends StatelessWidget {
  const _PrepToolbar({
    required this.sources,
    required this.selectedIndex,
    required this.window,
    required this.timeControl,
    required this.timeControls,
    required this.loading,
    required this.onSource,
    required this.onWindow,
    required this.onTimeControl,
  });

  final List<PlayerStatsSource> sources;
  final int selectedIndex;
  final PlayerStatsWindow window;

  /// null = All.
  final String? timeControl;
  final List<PlayerTimeControlStat> timeControls;
  final bool loading;
  final ValueChanged<int> onSource;
  final ValueChanged<PlayerStatsWindow> onWindow;
  final ValueChanged<String?> onTimeControl;

  @override
  Widget build(BuildContext context) {
    // The page's inset is applied here: the scroll view spans the pane.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        PageInset.of(context),
        0,
        PageInset.of(context),
        PageGrid.space5,
      ),
      child: Wrap(
        key: const ValueKey('player-overview-filters'),
        spacing: PageGrid.space3,
        runSpacing: PageGrid.space2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (sources.length > 1)
            PlayerSourceTabs(
              sources: sources,
              selectedIndex: selectedIndex,
              onSelected: onSource,
            ),
          _FilterGroup(
            label: 'Date range',
            child: DesktopSegmentedTabs<PlayerStatsWindow>(
              selected: window,
              onChanged: onWindow,
              tabs: [
                for (final w in PlayerStatsWindow.values)
                  DesktopSegmentedTab(value: w, label: w.label),
              ],
            ),
          ),
          _FilterGroup(
            label: 'Time control',
            child: DesktopSegmentedTabs<String?>(
              selected: timeControl,
              onChanged: onTimeControl,
              tabs: [
                const DesktopSegmentedTab(value: null, label: 'All'),
                for (final chip in _overviewTimeControlChips(timeControls))
                  DesktopSegmentedTab(value: chip.key, label: chip.label),
              ],
            ),
          ),
          SizedBox.square(
            dimension: 14,
            child:
                loading
                    ? DesktopSpinner(
                      strokeWidth: 1.6,
                      color: context.chessColors.accent,
                    )
                    : null,
          ),
        ],
      ),
    );
  }
}

/// Names a row of choices for screen readers; on screen the choices say what
/// they are. A row wider than the pane scrolls sideways instead of clipping.
class _FilterGroup extends StatelessWidget {
  const _FilterGroup({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: label,
    child: FocusTraversalGroup(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: child,
      ),
    ),
  );
}

/// Standard overview TC chips always present; extras from the database follow.
List<({String key, String label})> _overviewTimeControlChips(
  List<PlayerTimeControlStat> counts,
) {
  const primary = <String>['classical', 'rapid', 'blitz', 'bullet'];
  final seen = <String>{...primary};
  final extras = <String>[];
  for (final tc in counts) {
    final key = _canonicalTimeControlKey(tc.category);
    if (key == null || seen.contains(key)) continue;
    seen.add(key);
    extras.add(key);
  }
  extras.sort();
  return [
    for (final key in primary) (key: key, label: _tempoChipLabel(key)),
    for (final key in extras) (key: key, label: _tempoChipLabel(key)),
  ];
}

String _tempoChipLabel(String key) {
  switch (key) {
    case 'ultrabullet':
      return 'UltraBullet';
    case 'bullet':
      return 'Bullet';
    default:
      return _titleCase(key);
  }
}

String? _canonicalTimeControlKey(String raw) {
  switch (raw.trim().toLowerCase()) {
    case '':
    case 'unknown':
    case 'all':
      return null;
    case 'classical':
    case 'standard':
      return 'classical';
    case 'rapid':
      return 'rapid';
    case 'blitz':
      return 'blitz';
    case 'bullet':
      return 'bullet';
    case 'ultrabullet':
    case 'ultra_bullet':
    case 'ultra-bullet':
    case 'ultra bullet':
      return 'ultrabullet';
    default:
      return raw.trim().toLowerCase();
  }
}

class _StatsBody extends StatelessWidget {
  const _StatsBody({
    required this.toolbar,
    required this.snapshot,
    required this.loading,
    required this.sourceGameCount,
    required this.sourcePath,
    required this.outcome,
    required this.playerColor,
    required this.onOutcome,
    required this.onPlayerColor,
    this.onOverviewFilter,
  });

  /// Source / date / time-control strip — first child of the same scroll view
  /// as the metrics so it scrolls away instead of sticking.
  final Widget toolbar;
  final PlayerStatsSnapshot snapshot;

  /// [snapshot] is still the previous filter's.
  final bool loading;
  final int sourceGameCount;
  final String sourcePath;
  final PlayerStatsOutcomeFilter outcome;
  final String? playerColor;
  final ValueChanged<PlayerStatsOutcomeFilter> onOutcome;
  final ValueChanged<String?> onPlayerColor;
  final ValueChanged<PlayerOverviewFilterRequest>? onOverviewFilter;

  void _emitGames(
    PlayerOverviewFilterFacet facet, {
    String? eco,
    int? year,
    String? tc,
    String? opponent,
  }) {
    final cb = onOverviewFilter;
    if (cb == null) return;
    cb(
      PlayerOverviewFilterRequest(
        facet: facet,
        ecoCode: eco,
        year: year,
        timeControlCategory: tc,
        opponentName: opponent,
        sourcePath: sourcePath,
      ),
    );
  }

  void _toggleOutcome(PlayerStatsOutcomeFilter next) {
    onOutcome(outcome == next ? PlayerStatsOutcomeFilter.all : next);
  }

  void _toggleColor(String side) {
    onPlayerColor(playerColor == side ? null : side);
  }

  @override
  Widget build(BuildContext context) {
    final sections = [
      _ScoreSummary(
        snapshot: snapshot,
        sourceGameCount: sourceGameCount,
        outcome: outcome,
        onOutcome: _toggleOutcome,
      ),
      _SectionPair(
        first:
            snapshot.ratingSeries.length >= 2
                ? _RatingSection(
                  spots: snapshot.ratingSeries,
                  timeControlCategory: snapshot.ratingTimeControlCategory,
                )
                : null,
        second: _ColorComparison(
          snapshot: snapshot,
          selectedColor: playerColor,
          onColor: _toggleColor,
        ),
        firstFlex: 2,
      ),
      if (snapshot.openings.isNotEmpty || snapshot.opponents.isNotEmpty)
        _SectionPair(
          first:
              snapshot.openings.isEmpty
                  ? null
                  : _RankedResults(
                    title: 'Top openings',
                    rows:
                        (wide) => [
                          for (final opening in snapshot.openings)
                            _ResultsRow(
                              wide: wide,
                              code: opening.eco.trim(),
                              title:
                                  opening.name?.trim().isNotEmpty == true
                                      ? opening.name!.trim()
                                      : 'Unknown opening',
                              tally: opening.tally,
                              tooltip: 'Show games with ${opening.eco}',
                              onTap:
                                  onOverviewFilter == null
                                      ? null
                                      : () => _emitGames(
                                        PlayerOverviewFilterFacet.eco,
                                        eco: opening.eco,
                                      ),
                            ),
                        ],
                  ),
          second:
              snapshot.opponents.isEmpty
                  ? null
                  : _RankedResults(
                    title: 'Most-played opponents',
                    rows:
                        (wide) => [
                          for (final opponent in snapshot.opponents)
                            _ResultsRow(
                              wide: wide,
                              title: _shortName(opponent.name),
                              tally: opponent.tally,
                              averageRating: opponent.averageRating,
                              tooltip:
                                  'Show games vs ${_shortName(opponent.name)}',
                              onTap:
                                  onOverviewFilter == null
                                      ? null
                                      : () => _emitGames(
                                        PlayerOverviewFilterFacet.opponent,
                                        opponent: opponent.name,
                                      ),
                            ),
                        ],
                  ),
        ),
      if (snapshot.years.length >= 2 || _hasLengths(snapshot.lengthBuckets))
        _SectionPair(
          first:
              snapshot.years.length < 2
                  ? null
                  : _YearsPanel(
                    years: snapshot.years,
                    timeControls: snapshot.timeControls,
                    onYear:
                        (y) =>
                            _emitGames(PlayerOverviewFilterFacet.year, year: y),
                    onTimeControl:
                        (cat) => _emitGames(
                          PlayerOverviewFilterFacet.timeControl,
                          tc: cat,
                        ),
                  ),
          second:
              _hasLengths(snapshot.lengthBuckets)
                  ? _LengthPanel(buckets: snapshot.lengthBuckets)
                  : null,
          firstFlex: 2,
          // The years keep the whole width until all of a long career fits.
          stackBelow: 1100,
        ),
    ];
    final inset = PageInset.of(context);
    return DesktopScrollHost(
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: PageGrid.space8),
        itemCount: sections.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return toolbar;
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: context.chessColors.divider),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: PageGrid.space6),
                child: AnimatedOpacity(
                  opacity: loading ? 0.55 : 1,
                  duration: const Duration(milliseconds: 160),
                  child: sections[index - 1],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static bool _hasLengths(List<PlayerLengthBucket> buckets) =>
      buckets.any((b) => b.count > 0);
}

/// Keep related data side by side on desktop, and let either section use the
/// full width when its counterpart has no data or the pane gets narrow.
class _SectionPair extends StatelessWidget {
  const _SectionPair({
    required this.first,
    required this.second,
    this.firstFlex = 1,
    this.stackBelow = 900,
  });

  final Widget? first;
  final Widget? second;
  final int firstFlex;
  final double stackBelow;

  @override
  Widget build(BuildContext context) {
    if (first == null) return second!;
    if (second == null) return first!;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < stackBelow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              first!,
              Divider(height: 40, color: context.chessColors.divider),
              second!,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: firstFlex, child: first!),
            const SizedBox(width: 32),
            Expanded(child: second!),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Record and ratings
// ---------------------------------------------------------------------------

class _ScoreSummary extends StatelessWidget {
  const _ScoreSummary({
    required this.snapshot,
    required this.sourceGameCount,
    required this.outcome,
    required this.onOutcome,
  });

  final PlayerStatsSnapshot snapshot;
  final int sourceGameCount;
  final PlayerStatsOutcomeFilter outcome;
  final ValueChanged<PlayerStatsOutcomeFilter> onOutcome;

  String get _gameCount {
    final total = playerSourceGameCountLabel(sourceGameCount);
    if (snapshot.games != sourceGameCount) {
      return '${_formatInt(snapshot.games)} of $total';
    }
    return sourceGameCount == 1 ? total : 'All $total';
  }

  @override
  Widget build(BuildContext context) {
    final tally = snapshot.overall;
    final ladder = snapshot.ratingTimeControlCategory;
    final ratings = [
      _Metric(
        label:
            ladder == null
                ? 'Latest rating'
                : '${_tempoChipLabel(ladder)} rating',
        value: snapshot.latestRating?.toString() ?? '—',
      ),
      _Metric(
        label: 'Peak rating',
        value: snapshot.peakRating?.toString() ?? '—',
      ),
      _Metric(
        label: 'Performance',
        value: snapshot.performanceRating?.toString() ?? '—',
      ),
      _Metric(
        label: 'Avg. opponent',
        value: snapshot.averageOpponentRating?.toString() ?? '—',
      ),
    ];
    // Every label sits on one line across the strip, with its value under it.
    final record = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Metric(label: 'Score', value: _percent(tally), prominent: true),
        const SizedBox(width: 28),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                children: [
                  Text(_gameCount, style: _captionStyle(context)),
                  if (snapshot.decisiveRate != null)
                    Text(
                      '${snapshot.decisiveRate!.round()}% decisive',
                      style: _captionStyle(context),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              PlayerScoreBar(tally: tally, height: 8),
              const SizedBox(height: 4),
              // The hover fill's own padding sits outside the bar's edge, so
              // the dots line up with where the bar starts.
              Transform.translate(
                offset: const Offset(-8, 0),
                child: Wrap(
                  spacing: 4,
                  children: [
                    for (final result in [
                      (PlayerStatsOutcomeFilter.win, tally.wins, _kWin),
                      (PlayerStatsOutcomeFilter.draw, tally.draws, _kDraw),
                      (PlayerStatsOutcomeFilter.loss, tally.losses, _kLoss),
                    ])
                      _ResultFilter(
                        count: result.$2,
                        label: _outcomeLabel(result.$1),
                        color: result.$3,
                        selected: outcome == result.$1,
                        onTap: () => onOutcome(result.$1),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 980;
        final ratingRow = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final rating in ratings) Expanded(child: rating)],
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: record),
              const SizedBox(width: 28),
              SizedBox(
                height: 60,
                child: VerticalDivider(
                  width: 1,
                  color: context.chessColors.divider,
                ),
              ),
              const SizedBox(width: 28),
              Expanded(child: ratingRow),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            record,
            const SizedBox(height: 12),
            if (constraints.maxWidth >= 440)
              ratingRow
            else
              Wrap(
                runSpacing: 12,
                children: [
                  for (final rating in ratings)
                    SizedBox(width: constraints.maxWidth / 2, child: rating),
                ],
              ),
          ],
        );
      },
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.prominent = false,
  });

  final String label;
  final String value;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _captionStyle(context)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: prominent ? 34 : 26,
            height: 1.15,
            letterSpacing: -0.4,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _ResultFilter extends StatelessWidget {
  const _ResultFilter({
    required this.count,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final int count;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      child: DesktopTooltip(
        message:
            selected ? 'Show all results' : 'Show only ${label.toLowerCase()}',
        child: DesktopTappable(
          onPress: onTap,
          hoverColor: context.chessColors.hover,
          borderRadius: BorderRadius.circular(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.fromLTRB(5, 6, 8, 6),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.12) : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 14,
                  child: Icon(
                    selected ? Icons.close_rounded : Icons.circle,
                    size: selected ? 14 : 8,
                    color: color,
                  ),
                ),
                const SizedBox(width: 6),
                Text(_formatInt(count), style: _numberStyle(context)),
                const SizedBox(width: 4),
                Text(label, style: _captionStyle(context)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded stacked W/D/L bar.
class PlayerScoreBar extends StatelessWidget {
  const PlayerScoreBar({super.key, required this.tally, this.height = 10});

  final PlayerResultTally tally;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (tally.games == 0) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: Container(height: height, color: context.chessColors.divider),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Row(
          spacing: 1.5,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tally.wins > 0)
              Expanded(flex: tally.wins, child: ColoredBox(color: _kWin)),
            if (tally.draws > 0)
              Expanded(flex: tally.draws, child: ColoredBox(color: _kDraw)),
            if (tally.losses > 0)
              Expanded(flex: tally.losses, child: ColoredBox(color: _kLoss)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Rating progression (reuses the Play profile chart)
// ---------------------------------------------------------------------------

class _RatingSection extends StatelessWidget {
  const _RatingSection({required this.spots, this.timeControlCategory});

  final List<PlayerRatingSpot> spots;
  final String? timeControlCategory;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(
          timeControlCategory == null
              ? 'Rating history'
              : '${_tempoChipLabel(timeControlCategory!)} rating history',
        ),
        const SizedBox(height: 12),
        // The dashboard window is already applied to these points.
        PlayRatingChart(
          points: _toPoints(spots),
          axisFontFamily: DefaultTextStyle.of(context).style.fontFamily,
          accent: context.chessColors.accent,
          range: PlayRatingChartRange.allTime,
        ),
      ],
    );
  }

  static List<PlayRatingPoint> _toPoints(List<PlayerRatingSpot> spots) {
    final points = <PlayRatingPoint>[];
    int? prev;
    for (final spot in spots) {
      points.add(
        PlayRatingPoint(
          playedAt: spot.date,
          rating: spot.rating,
          delta: prev == null ? 0 : spot.rating - prev,
          opponentElo: null,
          score: 0,
          kFactor: 0,
        ),
      );
      prev = spot.rating;
    }
    return points;
  }
}

// ---------------------------------------------------------------------------
// Color split
// ---------------------------------------------------------------------------

class _ColorComparison extends StatelessWidget {
  const _ColorComparison({
    required this.snapshot,
    required this.selectedColor,
    required this.onColor,
  });

  final PlayerStatsSnapshot snapshot;
  final String? selectedColor;
  final ValueChanged<String> onColor;

  @override
  Widget build(BuildContext context) {
    final white = _ColorResult(
      white: true,
      tally: snapshot.asWhite,
      selected: selectedColor == 'w',
      onTap: () => onColor('w'),
    );
    final black = _ColorResult(
      white: false,
      tally: snapshot.asBlack,
      selected: selectedColor == 'b',
      onTap: () => onColor('b'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Results by colour'),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 600) {
              return Column(
                children: [
                  white,
                  Divider(height: 16, color: context.chessColors.divider),
                  black,
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: white),
                const SizedBox(width: 24),
                Expanded(child: black),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ColorResult extends StatelessWidget {
  const _ColorResult({
    required this.white,
    required this.tally,
    required this.selected,
    required this.onTap,
  });

  final bool white;
  final PlayerResultTally tally;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = white ? 'As White' : 'As Black';
    return LayoutBuilder(
      builder:
          (context, constraints) => _Bleed(
            width: constraints.maxWidth,
            child: DesktopTooltip(
              message:
                  selected
                      ? 'Show both colours'
                      : 'Show games ${label.toLowerCase()}',
              child: Semantics(
                selected: selected,
                child: DesktopTappable(
                  onPress: onTap,
                  borderRadius: BorderRadius.circular(8),
                  hoverColor: context.chessColors.hover,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.all(_Bleed.by),
                    decoration: BoxDecoration(
                      color:
                          selected
                              ? context.chessColors.accent.withValues(
                                alpha: 0.10,
                              )
                              : null,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 13,
                              height: 13,
                              decoration: BoxDecoration(
                                color: white ? kWhiteColor : kBlackColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: context.chessColors.secondary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                label,
                                style: _numberStyle(context),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (selected) ...[
                              Icon(
                                Icons.close_rounded,
                                color: context.chessColors.accent,
                                size: 16,
                              ),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              _percent(tally),
                              style: _numberStyle(
                                context,
                              ).copyWith(fontSize: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        PlayerScoreBar(tally: tally, height: 6),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            Text(
                              playerSourceGameCountLabel(tally.games),
                              style: _captionStyle(context),
                            ),
                            _ResultCounts(tally: tally),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
    );
  }
}

// ---------------------------------------------------------------------------
// Openings and opponents
// ---------------------------------------------------------------------------

class _RankedResults extends StatelessWidget {
  const _RankedResults({required this.title, required this.rows});

  final String title;

  /// Built with whether the list has room for the counts on the name's line:
  /// measured once here, not in every row.
  final List<Widget> Function(bool wide) rows;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;
        final children = rows(wide);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: _SectionTitle(title)),
                // Each row says its results in full to a screen reader.
                if (wide) const ExcludeSemantics(child: _ResultHeadings()),
              ],
            ),
            const SizedBox(height: 8),
            _Bleed(
              width: constraints.maxWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < children.length; i++) ...[
                    if (i > 0)
                      Divider(
                        height: 1,
                        indent: _Bleed.by,
                        endIndent: _Bleed.by,
                        color: context.chessColors.divider,
                      ),
                    children[i],
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Names the columns of [_ResultsRow] once, above the list.
class _ResultHeadings extends StatelessWidget {
  const _ResultHeadings();

  @override
  Widget build(BuildContext context) {
    final style = _captionStyle(
      context,
    ).copyWith(color: context.chessColors.hint);
    return Row(
      children: [
        for (final label in const ['Won', 'Drawn', 'Lost'])
          SizedBox(
            width: _grown(context, _ResultCounts.column),
            child: Text(label, textAlign: TextAlign.right, style: style),
          ),
        SizedBox(
          width: 16 + 72 + 48,
          child: Text('Score', textAlign: TextAlign.right, style: style),
        ),
      ],
    );
  }
}

class _ResultsRow extends StatelessWidget {
  const _ResultsRow({
    required this.wide,
    this.code,
    required this.title,
    required this.tally,
    required this.tooltip,
    this.averageRating,
    this.onTap,
  });

  final bool wide;

  /// An opening's ECO code, in a column of its own.
  final String? code;
  final String title;
  final PlayerResultTally tally;
  final String tooltip;
  final int? averageRating;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // In a narrower list the counts go under the name, so the name of an
    // opening keeps the width.
    final counts = _ResultCounts(tally: tally, columns: true, headed: wide);
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _Bleed.by, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (code case final code?)
            SizedBox(
              width: _grown(context, 44),
              child: Text(
                code,
                maxLines: 1,
                style: _numberStyle(
                  context,
                ).copyWith(color: context.chessColors.secondary),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _numberStyle(context),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        [
                          playerSourceGameCountLabel(tally.games),
                          if (averageRating != null) 'avg $averageRating',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _captionStyle(context),
                      ),
                    ),
                    if (!wide) counts,
                  ],
                ),
              ],
            ),
          ),
          if (wide) ...[const SizedBox(width: 12), counts],
          const SizedBox(width: 16),
          SizedBox(width: 72, child: PlayerScoreBar(tally: tally, height: 6)),
          SizedBox(
            width: 48,
            child: Text(
              _percent(tally),
              textAlign: TextAlign.right,
              style: _numberStyle(context),
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return row;
    return DesktopTooltip(
      message: tooltip,
      child: DesktopTappable(
        onPress: onTap,
        borderRadius: BorderRadius.circular(6),
        hoverColor: context.chessColors.hover,
        child: row,
      ),
    );
  }
}

class _ResultCounts extends StatelessWidget {
  const _ResultCounts({
    required this.tally,
    this.columns = false,
    this.headed = false,
  });

  static const double column = 52;

  final PlayerResultTally tally;

  /// Right-aligned in fixed columns, so the counts line up down a list.
  final bool columns;

  /// The columns are named above the list, so a row shows bare numbers.
  final bool headed;

  @override
  Widget build(BuildContext context) {
    if (columns) {
      return Semantics(
        label:
            '${tally.wins} wins, ${tally.draws} draws, ${tally.losses} losses',
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (label, count) in [
                ('W', tally.wins),
                ('D', tally.draws),
                ('L', tally.losses),
              ])
                SizedBox(
                  width: _grown(context, headed ? column : 42),
                  child: Text(
                    headed ? _formatInt(count) : '$label ${_formatInt(count)}',
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    softWrap: false,
                    style: _captionStyle(context),
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return Text(
      '${_formatInt(tally.wins)} won   ${_formatInt(tally.draws)} drawn   ${_formatInt(tally.losses)} lost',
      semanticsLabel:
          '${tally.wins} wins, ${tally.draws} draws, ${tally.losses} losses',
      style: _captionStyle(context),
    );
  }
}

// ---------------------------------------------------------------------------
// Games-by-year chart + time-control chips
// ---------------------------------------------------------------------------

/// Games-per-year chart: single CustomPainter (grid + stacked W/D/L bars +
/// labels) so axis scale and bar heights share one ceiling. Horizontally
/// scrollable when there are many years.
class _YearsPanel extends StatefulWidget {
  const _YearsPanel({
    required this.years,
    required this.timeControls,
    this.onYear,
    this.onTimeControl,
  });

  final List<PlayerYearStat> years;
  final List<PlayerTimeControlStat> timeControls;
  final ValueChanged<int>? onYear;
  final ValueChanged<String>? onTimeControl;

  @override
  State<_YearsPanel> createState() => _YearsPanelState();
}

class _YearsPanelState extends State<_YearsPanel> {
  static const double _kChartHeight = 200;
  static const double _kAxisWidth = 40;
  static const double _kLabelBand = 22;
  static const double _kMinSlot = 24;

  final ScrollController _chartScrollController = DesktopScrollController();
  int? _hoveredYear;

  /// Pointer x inside the chart viewport. Kept out of [setState] so the
  /// hover card tracks the cursor 1:1 by rebuilding only its own
  /// [Positioned]; the year (which repaints the bars) still goes through
  /// [setState], but only when the hovered slot changes.
  final ValueNotifier<double?> _hoverViewportX = ValueNotifier<double?>(null);

  @override
  void dispose() {
    _chartScrollController.dispose();
    _hoverViewportX.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final series = playerYearChartSeries(widget.years);
    final peak = playerYearChartMaxGames(series);
    final axisMax = playerYearChartAxisMax(peak);
    final ticks = playerYearChartAxisTicks(axisMax);
    final totalGames = series.fold<int>(0, (sum, p) => sum + p.games);
    PlayerYearChartPoint? hovered;
    final hoveredYear = _hoveredYear;
    if (hoveredYear != null) {
      for (final point in series) {
        if (point.year == hoveredYear) {
          hovered = point;
          break;
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 16,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const _SectionTitle('Games by year'),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${_formatInt(totalGames)} total',
                  style: _captionStyle(context),
                ),
                const SizedBox(width: 20),
                const _ResultLegend(),
              ],
            ),
          ],
        ),
        if (widget.timeControls.isNotEmpty) ...[
          const SizedBox(height: 12),
          // The hover fill's own padding sits outside the title's edge.
          Transform.translate(
            offset: const Offset(-8, 0),
            child: _TimeControlChips(
              timeControls: widget.timeControls,
              onTap: widget.onTimeControl,
            ),
          ),
        ],
        const SizedBox(height: 14),
        SizedBox(
          height: _kChartHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _kAxisWidth,
                child: _YearAxisLabels(
                  ticks: ticks,
                  axisMax: axisMax,
                  labelBand: _kLabelBand,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final n = series.isEmpty ? 1 : series.length;
                    final width = math.max(constraints.maxWidth, n * _kMinSlot);
                    final double overlayWidth =
                        math
                            .min(
                              280.0,
                              math.max(0.0, constraints.maxWidth - 16),
                            )
                            .toDouble();
                    double overlayLeftFor(double? viewportX) {
                      final double pointerX =
                          (viewportX ?? 8)
                              .clamp(
                                8.0,
                                math.max(8.0, constraints.maxWidth - 8),
                              )
                              .toDouble();
                      final fitsOnRight =
                          pointerX + 12 + overlayWidth <=
                          constraints.maxWidth - 8;
                      // Whole pixels keep the card's text crisp while it
                      // follows the cursor.
                      return (fitsOnRight
                              ? pointerX + 12
                              : math.max(8.0, pointerX - 12 - overlayWidth))
                          .roundToDouble();
                    }

                    return Stack(
                      key: const ValueKey<String>('player-games-by-year-chart'),
                      clipBehavior: Clip.hardEdge,
                      children: [
                        Positioned.fill(
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(
                              context,
                            ).copyWith(scrollbars: true),
                            child: SingleChildScrollView(
                              controller: _chartScrollController,
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                width: width,
                                height: constraints.maxHeight,
                                child: MouseRegion(
                                  onHover: (event) {
                                    final year = _yearAt(
                                      series,
                                      width,
                                      event.localPosition.dx,
                                    );
                                    final scrollOffset =
                                        _chartScrollController.hasClients
                                            ? _chartScrollController.offset
                                            : 0.0;
                                    final viewportX =
                                        event.localPosition.dx - scrollOffset;
                                    _hoverViewportX.value = viewportX;
                                    if (year != _hoveredYear) {
                                      setState(() => _hoveredYear = year);
                                    }
                                  },
                                  onExit: (_) {
                                    _hoverViewportX.value = null;
                                    if (_hoveredYear != null) {
                                      setState(() => _hoveredYear = null);
                                    }
                                  },
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTapUp: (details) {
                                      final year = _yearAt(
                                        series,
                                        width,
                                        details.localPosition.dx,
                                      );
                                      if (year != null) {
                                        widget.onYear?.call(year);
                                      }
                                    },
                                    child: CustomPaint(
                                      painter: _GamesByYearChartPainter(
                                        palette: context.chessColors,
                                        fontFamily:
                                            DefaultTextStyle.of(
                                              context,
                                            ).style.fontFamily,
                                        series: series,
                                        axisMax: axisMax,
                                        ticks: ticks,
                                        hoveredYear: _hoveredYear,
                                        labelBand: _kLabelBand,
                                        winColor: _kWin,
                                        drawColor: _kDraw,
                                        lossColor: _kLoss,
                                        unclassifiedColor: _kUnclassified,
                                        gridColor: context.chessColors.divider,
                                        labelColor: context.chessColors.hint,
                                        hoverLabelColor:
                                            context.chessColors.foreground,
                                      ),
                                      size: Size(width, constraints.maxHeight),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (hovered != null && overlayWidth >= 160)
                          ValueListenableBuilder<double?>(
                            valueListenable: _hoverViewportX,
                            builder:
                                (context, viewportX, child) => Positioned(
                                  left: overlayLeftFor(viewportX),
                                  top: 8,
                                  width: overlayWidth,
                                  child: child!,
                                ),
                            child: IgnorePointer(
                              child: _YearHoverOverlay(point: hovered),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  int? _yearAt(List<PlayerYearChartPoint> series, double width, double localX) {
    if (series.isEmpty || width <= 0) return null;
    final slot = width / series.length;
    final index = (localX / slot).floor().clamp(0, series.length - 1);
    return series[index].year;
  }
}

class _ResultLegend extends StatelessWidget {
  const _ResultLegend();

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _LegendDot(color: _kWin, label: 'Won'),
        SizedBox(width: 12),
        _LegendDot(color: _kDraw, label: 'Drawn'),
        SizedBox(width: 12),
        _LegendDot(color: _kLoss, label: 'Lost'),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: _captionStyle(context)),
      ],
    );
  }
}

class _TimeControlChips extends StatelessWidget {
  const _TimeControlChips({required this.timeControls, this.onTap});

  final List<PlayerTimeControlStat> timeControls;
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) {
    final total = timeControls.fold<int>(0, (sum, tc) => sum + tc.count);
    if (total <= 0) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final tc in timeControls)
          _TimeControlChip(
            category: tc.category,
            count: tc.count,
            share: tc.count / total,
            onTap: onTap == null ? null : () => onTap!(tc.category),
          ),
      ],
    );
  }
}

class _TimeControlChip extends StatelessWidget {
  const _TimeControlChip({
    required this.category,
    required this.count,
    required this.share,
    this.onTap,
  });

  final String category;
  final int count;
  final double share;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pct = (share * 100).round();
    final title = _tempoChipLabel(category);
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title, style: _captionStyle(context)),
          const SizedBox(width: 6),
          Text('$pct%', style: _numberStyle(context)),
        ],
      ),
    );
    return DesktopTooltip(
      message:
          onTap == null
              ? '$title · ${_formatInt(count)} games · $pct% of activity'
              : 'Show $title games · ${_formatInt(count)} · $pct%',
      child:
          onTap == null
              ? child
              : DesktopTappable(
                onPress: onTap,
                hoverColor: context.chessColors.hover,
                borderRadius: BorderRadius.circular(6),
                child: child,
              ),
    );
  }
}

class _YearAxisLabels extends StatelessWidget {
  const _YearAxisLabels({
    required this.ticks,
    required this.axisMax,
    required this.labelBand,
  });

  final List<int> ticks;
  final int axisMax;
  final double labelBand;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: labelBand),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          if (height <= 0 || axisMax <= 0) return const SizedBox.shrink();
          return Stack(
            clipBehavior: Clip.none,
            children: [
              for (final tick in ticks)
                Positioned(
                  left: 0,
                  right: 0,
                  // Align label center with grid line.
                  top: height - (tick / axisMax).clamp(0.0, 1.0) * height - 6,
                  child: Text(
                    _formatInt(tick),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: context.chessColors.subduedText(darkAlpha: 0.42),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Paints grid, stacked W/D/L bars, and year labels in one pass so geometry
/// cannot drift between separate layout widgets.
class _GamesByYearChartPainter extends CustomPainter {
  final ChessColors palette;
  _GamesByYearChartPainter({
    required this.palette,
    required this.fontFamily,
    required this.series,
    required this.axisMax,
    required this.ticks,
    required this.hoveredYear,
    required this.labelBand,
    required this.winColor,
    required this.drawColor,
    required this.lossColor,
    required this.unclassifiedColor,
    required this.gridColor,
    required this.labelColor,
    required this.hoverLabelColor,
  });

  /// A [TextPainter] has no inherited font of its own.
  final String? fontFamily;
  final List<PlayerYearChartPoint> series;
  final int axisMax;
  final List<int> ticks;
  final int? hoveredYear;
  final double labelBand;
  final Color winColor;
  final Color drawColor;
  final Color lossColor;
  final Color unclassifiedColor;
  final Color gridColor;
  final Color labelColor;
  final Color hoverLabelColor;

  @override
  void paint(Canvas canvas, Size size) {
    final plotHeight = size.height - labelBand;
    if (plotHeight <= 0 || axisMax <= 0) return;

    final gridPaint =
        Paint()
          ..color = gridColor.withValues(alpha: 0.55)
          ..strokeWidth = 1;
    final baselinePaint =
        Paint()
          ..color = gridColor.withValues(alpha: 0.95)
          ..strokeWidth = 1.25;

    for (final tick in ticks) {
      final y = plotHeight - (tick / axisMax).clamp(0.0, 1.0) * plotHeight;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    canvas.drawLine(
      Offset(0, plotHeight),
      Offset(size.width, plotHeight),
      baselinePaint,
    );

    if (series.isEmpty) return;

    final slot = size.width / series.length;
    final barWidth = (slot * 0.52).clamp(6.0, 32.0);
    final dense = slot < 44;

    for (var i = 0; i < series.length; i++) {
      final point = series[i];
      final cx = (i + 0.5) * slot;
      final left = cx - barWidth / 2;
      final hovered = point.year == hoveredYear;
      final games = point.games;

      // Stack from baseline upward: unclassified → L → D → W (W on top).
      final segments = <({int count, Color color})>[
        if (point.unclassified > 0)
          (count: point.unclassified, color: unclassifiedColor),
        if (point.losses > 0) (count: point.losses, color: lossColor),
        if (point.draws > 0) (count: point.draws, color: drawColor),
        if (point.wins > 0) (count: point.wins, color: winColor),
      ];
      // Fall back when tally is empty but total games is set.
      if (segments.isEmpty && games > 0) {
        segments.add((count: games, color: unclassifiedColor));
      }

      final totalSeg = segments.fold<int>(0, (s, e) => s + e.count);
      final scaleCount = totalSeg > 0 ? totalSeg : games;
      // Height from axis scale (games / axisMax), not inflated min height that
      // broke short bars against the grid.
      final fullBarH =
          games <= 0 ? 0.0 : (games / axisMax).clamp(0.0, 1.0) * plotHeight;
      final paintBarH = games <= 0 ? 0.0 : math.max(fullBarH, 2.0);

      if (paintBarH > 0 && scaleCount > 0) {
        // Distribute painted height proportionally to segment counts so the
        // bar tip matches the game count on the axis.
        final rrectRadius = Radius.circular(barWidth > 14 ? 3.5 : 2);
        // Draw bottom-up without clipping each segment separately so corners
        // only round the outer silhouette.
        final barRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(left, plotHeight - paintBarH, barWidth, paintBarH),
          rrectRadius,
        );
        canvas.save();
        canvas.clipRRect(barRect);
        var drawn = 0.0;
        for (final seg in segments) {
          final h = paintBarH * (seg.count / scaleCount);
          final top = plotHeight - drawn - h;
          final paint =
              Paint()
                ..color = seg.color.withValues(alpha: hovered ? 1 : 0.9)
                ..style = PaintingStyle.fill;
          // A sliver of page between results; one too thin for it keeps all
          // its height.
          final gap = drawn > 0 && h > 5 ? 1.5 : 0.0;
          canvas.drawRect(
            Rect.fromLTWH(left, top, barWidth, h - gap + (gap == 0 ? 0.5 : 0)),
            paint,
          );
          drawn += h;
        }
        canvas.restore();
        if (hovered) {
          canvas.drawRRect(
            barRect,
            Paint()
              ..color = palette.foreground.withValues(alpha: 0.22)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2,
          );
        }
      }

      // Year label under the plot.
      final label =
          dense
              ? "'${(point.year % 100).toString().padLeft(2, '0')}"
              : '${point.year}';
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: fontFamily,
            color:
                hovered ? hoverLabelColor : labelColor.withValues(alpha: 0.92),
            fontSize: dense ? 9 : 10,
            // Constant weight: the hovered year brightens instead of
            // emboldening, so the label never re-measures under the cursor.
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: slot);
      tp.paint(
        canvas,
        Offset(cx - tp.width / 2, plotHeight + (labelBand - tp.height) / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GamesByYearChartPainter oldDelegate) {
    if (oldDelegate.palette != palette ||
        oldDelegate.fontFamily != fontFamily) {
      return true;
    }
    return oldDelegate.axisMax != axisMax ||
        oldDelegate.hoveredYear != hoveredYear ||
        oldDelegate.labelBand != labelBand ||
        !listEquals(oldDelegate.ticks, ticks) ||
        !listEquals(oldDelegate.series, series);
  }
}

/// Pointer-transparent hover detail that paints inside the chart viewport.
/// It never participates in layout, so entering or leaving a bar cannot move
/// the dashboard or alter its scroll extent.
class _YearHoverOverlay extends StatelessWidget {
  const _YearHoverOverlay({required this.point});

  final PlayerYearChartPoint point;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey<String>('player-games-by-year-hover-overlay'),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: context.chessColors.panel.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: context.chessColors.foreground.withValues(alpha: 0.16),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '${point.year}',
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${_formatInt(point.games)} games',
                style: TextStyle(
                  color: context.chessColors.secondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              _HoverResultChip(
                label: 'W',
                value: point.wins,
                color: context.chessColors.accent,
              ),
              const SizedBox(width: 5),
              _HoverResultChip(
                label: 'D',
                value: point.draws,
                color: context.chessColors.draw,
              ),
              const SizedBox(width: 5),
              _HoverResultChip(
                label: 'L',
                value: point.losses,
                color: context.chessColors.error,
              ),
            ],
          ),
          if (point.sources.isNotEmpty) ...[
            const SizedBox(height: 7),
            _HoverDetailLine(
              label: 'Sources',
              value: point.sources
                  .map((src) => '${src.label} ${_formatInt(src.count)}')
                  .join(' · '),
            ),
          ],
          if (point.timeControls.isNotEmpty) ...[
            const SizedBox(height: 4),
            _HoverDetailLine(
              label: 'Tempo',
              value: point.timeControls
                  .map(
                    (tc) =>
                        '${_titleCase(tc.category)} ${_formatInt(tc.count)}',
                  )
                  .join(' · '),
            ),
          ],
        ],
      ),
    );
  }
}

class _HoverDetailLine extends StatelessWidget {
  const _HoverDetailLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: TextStyle(
              color: context.chessColors.hint,
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _HoverResultChip extends StatelessWidget {
  const _HoverResultChip({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        '$label ${_formatInt(value)}',
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Game-length histogram
// ---------------------------------------------------------------------------

class _LengthPanel extends StatelessWidget {
  const _LengthPanel({required this.buckets});

  final List<PlayerLengthBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final maxCount = buckets
        .map((b) => b.count)
        .fold<int>(1, (a, b) => a > b ? a : b);
    final total = buckets.fold<int>(0, (sum, bucket) => sum + bucket.count);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Game length in moves'),
        const SizedBox(height: 8),
        for (final bucket in buckets)
          _LengthRow(
            bucket: bucket,
            share: bucket.count / math.max(total, 1),
            fill: bucket.count / maxCount,
          ),
      ],
    );
  }
}

/// `21–30 ▇▇▇▇▇▇  781  18%`: read down like the lists above it.
class _LengthRow extends StatelessWidget {
  const _LengthRow({
    required this.bucket,
    required this.share,
    required this.fill,
  });

  final PlayerLengthBucket bucket;
  final double share;
  final double fill;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _grown(context, 36),
      child: Row(
        children: [
          SizedBox(
            width: _grown(context, 56),
            child: Text(bucket.label, style: _captionStyle(context)),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: bucket.count == 0 ? 0 : fill.clamp(0.01, 1.0),
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: context.chessColors.accent,
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: _grown(context, 52),
            child: Text(
              _formatInt(bucket.count),
              textAlign: TextAlign.right,
              style: _numberStyle(context),
            ),
          ),
          SizedBox(
            width: _grown(context, 44),
            child: Text(
              '${(share * 100).round()}%',
              textAlign: TextAlign.right,
              style: _captionStyle(context),
            ),
          ),
        ],
      ),
    );
  }
}

/// The phone page's column in its own game-length chart.
class _HistogramBar extends StatelessWidget {
  const _HistogramBar({required this.bucket, required this.maxCount});

  final PlayerLengthBucket bucket;
  final int maxCount;

  @override
  Widget build(BuildContext context) {
    final factor =
        bucket.count == 0 ? 0.0 : (bucket.count / maxCount).clamp(0.05, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Column(
        children: [
          Text(
            _formatInt(bucket.count),
            style: TextStyle(
              color: context.chessColors.secondary,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 5),
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: factor == 0 ? 0.01 : factor,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        context.chessColors.accent.withValues(alpha: 0.9),
                        context.chessColors.accent.withValues(alpha: 0.45),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            bucket.label,
            style: TextStyle(
              color: context.chessColors.hint,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared primitives
// ---------------------------------------------------------------------------

/// A column [width] that grows with the reader's text size, so its figures
/// stay whole when the browser enlarges text.
double _grown(BuildContext context, double width) =>
    width * math.max(1, MediaQuery.textScalerOf(context).scale(12) / 12);

TextStyle _captionStyle(BuildContext context) => TextStyle(
  color: context.chessColors.secondary,
  fontSize: 12,
  fontWeight: FontWeight.w500,
  fontFeatures: [FontFeature.tabularFigures()],
);

TextStyle _numberStyle(BuildContext context) => TextStyle(
  color: context.chessColors.foreground,
  fontSize: 13,
  fontWeight: FontWeight.w600,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// Lets a row's hover fill run [by] past the grid on both sides, so its text
/// still starts and ends on the same edges as the titles and dividers.
class _Bleed extends StatelessWidget {
  const _Bleed({required this.width, required this.child});

  static const double by = 10;

  /// The width on the grid, before the overhang.
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => OverflowBox(
    fit: OverflowBoxFit.deferToChild,
    minWidth: width + 2 * by,
    maxWidth: width + 2 * by,
    child: child,
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Text(
        text,
        style: TextStyle(
          color: context.chessColors.foreground,
          fontSize: PageTitleRow.sectionStyle.fontSize,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _StatsMessage extends StatelessWidget {
  const _StatsMessage({
    this.spinner = false,
    this.icon,
    this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });

  final bool spinner;
  final IconData? icon;
  final String? title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    if (spinner) {
      return Center(
        child: SizedBox(
          width: 22,
          height: 22,
          child: DesktopSpinner(
            strokeWidth: 2,
            color: context.chessColors.accent,
          ),
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: context.chessColors.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: context.chessColors.accent.withValues(alpha: 0.30),
                  ),
                ),
                child: Icon(icon, color: context.chessColors.accent, size: 24),
              ),
              const SizedBox(height: 14),
              Text(
                title ?? '',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: context.chessColors.foreground,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 8),
                Text(
                  subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 16),
                ClickCursor(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onAction,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: context.chessColors.accent.withValues(
                          alpha: 0.16,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: context.chessColors.accent.withValues(
                            alpha: 0.55,
                          ),
                        ),
                      ),
                      child: Text(
                        actionLabel!,
                        style: TextStyle(
                          color: context.chessColors.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              if (secondaryActionLabel != null &&
                  onSecondaryAction != null) ...[
                const SizedBox(height: 10),
                ClickCursor(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onSecondaryAction,
                    child: Text(
                      secondaryActionLabel!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: context.chessColors.foreground.withValues(
                          alpha: 0.72,
                        ),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        decorationColor: context.chessColors.foreground
                            .withValues(alpha: 0.35),
                      ),
                    ),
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

// ---------------------------------------------------------------------------
// Formatting
// ---------------------------------------------------------------------------

String _percent(PlayerResultTally tally) =>
    tally.games == 0 ? '—' : '${tally.scorePercent!.round()}%';

String _shortName(String name) {
  final trimmed = name.trim();
  final comma = trimmed.indexOf(',');
  if (comma > 0) {
    final last = trimmed.substring(0, comma).trim();
    final rest = trimmed.substring(comma + 1).trim();
    if (rest.isNotEmpty) return '${rest[0]}. $last';
    return last;
  }
  return trimmed;
}

String _titleCase(String value) {
  if (value.isEmpty) return value;
  return value[0].toUpperCase() + value.substring(1);
}

String _formatInt(int value) {
  final text = value.abs().toString();
  final buffer = StringBuffer(value < 0 ? '-' : '');
  for (var i = 0; i < text.length; i++) {
    final remaining = text.length - i;
    buffer.write(text[i]);
    if (remaining > 1 && remaining % 3 == 1) buffer.write(',');
  }
  return buffer.toString();
}
