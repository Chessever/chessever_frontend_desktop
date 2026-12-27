part of 'player_stats_dashboard.dart';

/// A phone layout for the same request and filters as the desktop dashboard.
/// About can read a single source at a time. A tap through to Games names
/// that exact database even for two accounts on the same platform.
class _PhonePrepAbout extends StatelessWidget {
  const _PhonePrepAbout({
    required this.sources,
    required this.index,
    required this.onSource,
    required this.onManage,
    required this.request,
    required this.stats,
    required this.comparison,
    required this.window,
    required this.onWindow,
    required this.onTempo,
    required this.onOutcome,
    required this.onSide,
    required this.onReset,
    required this.onFilter,
  });

  final List<PlayerStatsSource> sources;
  final int index;
  final ValueChanged<int> onSource;
  final VoidCallback? onManage;
  final PlayerStatsRequest request;
  final AsyncValue<PlayerStatsSnapshot> stats;
  final PlayerStatsSnapshot? comparison;
  final PlayerStatsWindow window;
  final ValueChanged<PlayerStatsWindow> onWindow;
  final ValueChanged<String?> onTempo;
  final ValueChanged<PlayerStatsOutcomeFilter> onOutcome;
  final ValueChanged<String?> onSide;
  final VoidCallback onReset;
  final ValueChanged<PlayerOverviewFilterRequest>? onFilter;

  static TextStyle _title(BuildContext context) => TextStyle(
    color: context.chessColors.foreground,
    fontSize: 14,
    fontWeight: FontWeight.w700,
  );
  static TextStyle _caption(BuildContext context) => TextStyle(
    color: context.chessColors.secondary,
    fontSize: 12,
    fontFeatures: [FontFeature.tabularFigures()],
  );
  static BoxDecoration _card(BuildContext context) => BoxDecoration(
    color: context.chessColors.panel,
    borderRadius: BorderRadius.all(Radius.circular(12)),
  );

  List<String> get _labels => [
    if (window != PlayerStatsWindow.all) window.label,
    if (request.timeControlCategory case final tempo?) _tempoChipLabel(tempo),
    if (request.playerOutcome != PlayerStatsOutcomeFilter.all)
      _outcomeLabel(request.playerOutcome),
    if (request.playerColor != null)
      request.playerColor == 'w' ? 'As White' : 'As Black',
  ];

  void _filters(BuildContext context) {
    final categories = _overviewTimeControlChips(
      stats.valueOrNull?.timeControls ?? const [],
    );
    showPhoneEventSheet(context, [
      _sectionHeading(context, 'Date range'),
      for (final value in PlayerStatsWindow.values)
        PhoneEventAction(
          label: value.description ?? value.label,
          selected: window == value,
          onPress: () {
            if (context.mounted) onWindow(value);
          },
        ),
      _sectionHeading(context, 'Time control'),
      PhoneEventAction(
        label: 'All time controls',
        selected: request.timeControlCategory == null,
        onPress: () {
          if (context.mounted) onTempo(null);
        },
      ),
      for (final tc in categories)
        PhoneEventAction(
          label: tc.label,
          selected: request.timeControlCategory == tc.key,
          onPress: () {
            if (context.mounted) onTempo(tc.key);
          },
        ),
    ]);
  }

  void _chooseSource(BuildContext context) {
    showPhoneEventSheet(context, [
      _sectionHeading(context, 'Game source'),
      for (final (i, source) in sources.indexed)
        PhoneEventAction(
          label: playerSourceSummary(source),
          selected: index == i,
          onPress: () {
            if (context.mounted && index != i) onSource(i);
          },
        ),
      if (onManage != null)
        PhoneEventAction(
          label: 'Manage sources',
          icon: FIcons.settings2,
          onPress: () {
            if (context.mounted) onManage!();
          },
        ),
    ]);
  }

  Widget _heading(BuildContext context) {
    final source = sources[index];
    final inline =
        sources.length > 1 &&
        sources.length <= 3 &&
        sources.map((s) => s.kind).toSet().length == sources.length;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Overall Performance', style: _title(context)),
              if (sources.length > 1)
                Text(
                  source.description,
                  style: _caption(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
        if (inline)
          DecoratedBox(
            decoration: _card(context),
            child: Row(
              children: [
                for (final (i, choice) in sources.indexed)
                  Semantics(
                    selected: i == index,
                    child: DesktopTappable(
                      semanticsLabel: playerSourceSummary(choice),
                      key: ValueKey('player-source-${choice.path}'),
                      onPress: () {
                        if (i != index) onSource(i);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          decoration: BoxDecoration(
                            color:
                                i == index
                                    ? context.chessColors.divider
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          width: 36,
                          height: 36,
                          alignment: Alignment.center,
                          child: Opacity(
                            opacity: i == index ? 1 : .6,
                            child: PlayerSourceBrandMark(
                              kind: choice.kind,
                              box: 19,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          )
        else if (sources.length > 1 || onManage != null)
          DesktopTappable(
            semanticsLabel:
                sources.length > 1 ? 'Choose game source' : 'Manage sources',
            onPress:
                sources.length > 1 ? () => _chooseSource(context) : onManage,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  PlayerSourceBrandMark(kind: source.kind, box: 21),
                  if (sources.length > 1)
                    Icon(
                      FIcons.chevronDown,
                      size: 16,
                      color: context.chessColors.secondary,
                    ),
                ],
              ),
            ),
          ),
        PhoneEventButton(
          label: 'Filter statistics',
          icon: Icon(
            FIcons.slidersHorizontal,
            size: 19,
            color:
                _labels.isEmpty
                    ? context.chessColors.secondary
                    : context.chessColors.accent,
          ),
          onPress: () => _filters(context),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = _labels;
    final value = stats.valueOrNull;
    final base = comparison ?? value;
    return SingleChildScrollView(
      key: const ValueKey('phone-prep-about'),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (base == null || base.isEmpty) _heading(context),
          if (labels.isNotEmpty)
            DesktopTappable(
              semanticsLabel: 'Clear statistics filters',
              onPress: onReset,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                constraints: const BoxConstraints(minHeight: 44),
                decoration: _card(context).copyWith(
                  color: context.chessColors.accent.withValues(alpha: .1),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        labels.join(' · '),
                        style: _caption(
                          context,
                        ).copyWith(color: context.chessColors.accent),
                      ),
                    ),
                    Icon(FIcons.x, size: 18, color: context.chessColors.accent),
                  ],
                ),
              ),
            ),
          if (base != null && !base.isEmpty) _performance(context, base),
          const SizedBox(height: 10),
          if (stats.hasError)
            _StatsMessage(
              icon: Icons.error_outline_rounded,
              title: 'Could not compute statistics',
              subtitle: '${stats.error}',
            )
          else if (value == null)
            const Padding(
              padding: EdgeInsets.all(40),
              child: _StatsMessage(spinner: true),
            )
          else if (value.isEmpty)
            _StatsMessage(
              icon: Icons.filter_alt_off_outlined,
              title: 'No games in this view',
              subtitle:
                  labels.isEmpty
                      ? 'Try another source.'
                      : 'Clear the filters to see all games from this source.',
            )
          else ...[
            if (value.openings.isNotEmpty)
              _details(context, 'Opening repertoire', [
                for (final opening in value.openings)
                  _line(
                    context,
                    opening.name ?? opening.eco,
                    opening.tally,
                    meta: opening.name == null ? null : opening.eco,
                    filter:
                        opening.eco.isEmpty
                            ? null
                            : PlayerOverviewFilterRequest(
                              facet: PlayerOverviewFilterFacet.eco,
                              ecoCode: opening.eco,
                              sourcePath: request.databasePath,
                            ),
                  ),
              ]),
            if (value.timeControls.isNotEmpty)
              _details(
                context,
                'Time controls',
                _clocks(context, value.timeControls),
              ),
            if (value.ratingSeries.length >= 2)
              _details(
                context,
                [
                  'Rating history',
                  if (value.ratingTimeControlCategory case final tc?)
                    _tempoChipLabel(tc),
                ].join(' · '),
                [
                  PlayRatingChart(
                    points: _RatingSection._toPoints(value.ratingSeries),
                    accent: context.chessColors.accent,
                    range: PlayRatingChartRange.allTime,
                    axisFontFamily: 'Geist',
                    height: 172,
                  ),
                ],
              ),
            _details(context, 'More statistics', _more(context, value)),
          ],
        ],
      ),
    );
  }

  Widget _details(
    BuildContext context,
    String title,
    List<Widget> rows, {
    bool expanded = false,
  }) => Container(
    key: ValueKey(title),
    margin: const EdgeInsets.only(top: 12),
    decoration: _card(context),
    child: FTheme(
      data: context.chessColors.forui,
      child: FAccordion(
        style:
            (style) => style.copyWith(
              dividerStyle:
                  (divider) => divider.copyWith(color: Colors.transparent),
              titlePadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 17,
              ),
              childPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            ),
        children: [
          FAccordionItem(
            initiallyExpanded: expanded,
            title: Text(
              title,
              style: _title(context).copyWith(fontWeight: FontWeight.w500),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: rows,
            ),
          ),
        ],
      ),
    ),
  );
  Widget _sectionHeading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Text(text, style: _title(context)),
  );

  String _score(PlayerResultTally tally) =>
      tally.games == 0 ? '–' : '${tally.scorePercent!.round()}%';

  Widget _figure(
    BuildContext context,
    String label,
    String value, {
    CrossAxisAlignment alignment = CrossAxisAlignment.center,
  }) => Expanded(
    child: Column(
      crossAxisAlignment: alignment,
      children: [
        Text(
          label,
          style: _caption(context),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: _title(context).copyWith(
            fontSize: alignment == CrossAxisAlignment.center ? 18 : 20,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  Widget _performance(BuildContext context, PlayerStatsSnapshot base) {
    PhonePerformanceRecord record(PlayerResultTally tally) =>
        PhonePerformanceRecord(tally.wins, tally.draws, tally.losses);
    return PhoneProfilePerformance(
      heading: _heading(context),
      localSource: true,
      total: record(base.overall),
      white: record(base.asWhite),
      black: record(base.asBlack),
      averageOpponent: base.averageOpponentRating,
      selectedOutcome:
          request.playerOutcome == PlayerStatsOutcomeFilter.all
              ? null
              : request.playerOutcome.name,
      selectedWhite:
          request.playerColor == null ? null : request.playerColor == 'w',
      onOutcome: (name) {
        final next = PlayerStatsOutcomeFilter.values.byName(name);
        onOutcome(
          request.playerOutcome == next ? PlayerStatsOutcomeFilter.all : next,
        );
      },
      onSide: (white) {
        final next = white ? 'w' : 'b';
        onSide(request.playerColor == next ? null : next);
      },
    );
  }

  VoidCallback? _open(PlayerOverviewFilterRequest? filter) =>
      filter == null || onFilter == null ? null : () => onFilter!(filter);

  Widget _line(
    BuildContext context,
    String name,
    PlayerResultTally tally, {
    required PlayerOverviewFilterRequest? filter,
    String? meta,
  }) => DesktopTappable(
    onPress: _open(filter),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: _title(context).copyWith(fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (meta != null) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 78),
                  child: Text(
                    meta,
                    style: _caption(context),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              Text(
                '   ${_formatInt(tally.games)} · ${_score(tally)}',
                style: _caption(context),
              ),
            ],
          ),
          const SizedBox(height: 6),
          PlayerScoreBar(tally: tally, height: 4),
        ],
      ),
    ),
  );

  List<Widget> _clocks(
    BuildContext context,
    List<PlayerTimeControlStat> clocks,
  ) {
    final total = clocks.fold<int>(0, (sum, c) => sum + c.count);
    return clocks.map((c) {
      final category = _canonicalTimeControlKey(c.category);
      final share = total == 0 ? 0 : (c.count * 100 / total).round();
      return DesktopTappable(
        onPress: _open(
          category == null
              ? null
              : PlayerOverviewFilterRequest(
                facet: PlayerOverviewFilterFacet.timeControl,
                sourcePath: request.databasePath,
                timeControlCategory: category,
              ),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              if (category != null) ...[
                TempoIcon(category: category, size: 17),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  category == null ? 'Unknown' : _tempoChipLabel(category),
                  style: _title(context).copyWith(fontWeight: FontWeight.w500),
                ),
              ),
              Text(
                '${_formatInt(c.count)} · $share%',
                style: _caption(context),
              ),
            ],
          ),
        ),
      );
    }).toList();
  }

  List<Widget> _more(BuildContext context, PlayerStatsSnapshot s) => [
    Row(
      children: [
        _figure(context, 'Peak rating', s.peakRating?.toString() ?? '–'),
        _figure(context, 'Rating now', s.latestRating?.toString() ?? '–'),
        _figure(context, 'Performance', s.performanceRating?.toString() ?? '–'),
      ],
    ),
    const SizedBox(height: 12),
    Text(
      '${_formatInt(s.decisiveGames)} decisive games · ${s.decisiveRate?.round()}% decisive',
      style: _caption(context),
    ),
    if (s.averageOpponentRating != null)
      Text(
        'Average opponent rating ${s.averageOpponentRating}',
        style: _caption(context),
      ),
    if (s.opponents.isNotEmpty) ...[
      _sectionHeading(context, 'Most played opponents'),
      for (final o in s.opponents)
        _line(
          context,
          o.name,
          o.tally,
          meta: o.averageRating == null ? null : 'avg ${o.averageRating}',
          filter: PlayerOverviewFilterRequest(
            facet: PlayerOverviewFilterFacet.opponent,
            sourcePath: request.databasePath,
            opponentName: o.name,
          ),
        ),
    ],
    if (s.years.length >= 2) ...[
      _sectionHeading(context, 'Games by year'),
      _years(s.years),
    ],
    if (_StatsBody._hasLengths(s.lengthBuckets)) ...[
      _sectionHeading(context, 'Game length'),
      SizedBox(
        height: 102,
        child: Row(
          children: [
            for (final bucket in s.lengthBuckets)
              Expanded(
                child: _HistogramBar(
                  bucket: bucket,
                  maxCount: s.lengthBuckets
                      .map((b) => b.count)
                      .reduce(math.max),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      Text('Moves per game', style: _caption(context)),
    ],
  ];

  Widget _years(List<PlayerYearStat> years) {
    final series = playerYearChartSeries(years);
    final peak = playerYearChartMaxGames(series);
    return LayoutBuilder(
      builder:
          (context, constraints) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final year in series)
                  DesktopTappable(
                    semanticsLabel: 'Show games in ${year.year}',
                    onPress: _open(
                      PlayerOverviewFilterRequest(
                        facet: PlayerOverviewFilterFacet.year,
                        sourcePath: request.databasePath,
                        year: year.year,
                      ),
                    ),
                    child: SizedBox(
                      width: math.max(44, constraints.maxWidth / years.length),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _formatInt(year.games),
                              style: _caption(context),
                            ),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: SizedBox(
                              width: 20,
                              height: 80 * year.games / peak,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (year.wins > 0)
                                    Expanded(
                                      flex: year.wins,
                                      child: const ColoredBox(color: _kWin),
                                    ),
                                  if (year.draws > 0)
                                    Expanded(
                                      flex: year.draws,
                                      child: const ColoredBox(color: _kDraw),
                                    ),
                                  if (year.losses > 0)
                                    Expanded(
                                      flex: year.losses,
                                      child: const ColoredBox(color: _kLoss),
                                    ),
                                  if (year.unclassified > 0)
                                    Expanded(
                                      flex: year.unclassified,
                                      child: const ColoredBox(
                                        color: _kUnclassified,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            "'${(year.year % 100).toString().padLeft(2, '0')}",
                            style: _caption(context),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
    );
  }
}
