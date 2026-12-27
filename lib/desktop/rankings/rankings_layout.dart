part of '../panes/players_pane.dart';

// Keep the last scrollable action clear of the shell's floating Search.
const _rankingSearchClearance = SizedBox(height: 80);

/// The page title below names the current destination. Only its ancestors
/// belong in the phone bar, even while the ranking data is still loading.
class _PhoneRankingBar extends StatelessWidget {
  const _PhoneRankingBar({
    required this.page,
    required this.navigate,
    required this.onBack,
  });

  final RankingsPage page;
  final _Navigate navigate;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final parent = switch (page) {
      RankingsPage.category => ('Players', RankingsPage.players),
      RankingsPage.country ||
      RankingsPage.countryNews ||
      RankingsPage.countryGames => ('Countries', RankingsPage.federations),
      _ => null,
    };
    return SizedBox(
      height: 48,
      child: Row(
        children: [
          PhoneEventButton(
            label: 'Back',
            icon: const Icon(FIcons.chevronLeft, size: 26),
            onPress: onBack,
          ),
          if (page == RankingsPage.hub)
            const Expanded(child: _Title('Rankings'))
          else if (page.isHistory)
            Expanded(child: _HistoryBreadcrumbs(page: page, navigate: navigate))
          else ...[
            Flexible(
              child: _Action(
                'Rankings',
                () => navigate(rankingsHome),
                link: true,
              ),
            ),
            if (parent != null) ...[
              Icon(
                FIcons.chevronRight,
                size: 14,
                color: context.chessColors.secondary,
              ),
              Flexible(
                child: _Action(
                  parent.$1,
                  () => navigate(rankingsLocation(parent.$2)),
                  link: true,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _HistoryBreadcrumbs extends StatelessWidget {
  const _HistoryBreadcrumbs({required this.page, required this.navigate});

  final RankingsPage page;
  final _Navigate navigate;

  @override
  Widget build(BuildContext context) {
    final game = page == RankingsPage.game;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (label, action) in _trail(
          navigate,
          game ? ('Time Machine', RankingsPage.timeMachine) : null,
        )) ...[
          Flexible(
            child: _Action(
              label,
              action,
              link: true,
              compact: true,
              crumb: true,
            ),
          ),
          Icon(
            FIcons.chevronRight,
            size: 13,
            color: context.chessColors.secondary,
          ),
        ],
        const SizedBox(width: 6),
        Text(
          game ? 'Game' : 'Time Machine',
          style: TextStyle(
            color: context.chessColors.foreground,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/// Ancestors of a rankings page, nearest last, shown under its title.
typedef _Trail = List<(String, VoidCallback)>;

/// The ancestors' links of a page, from Rankings down to [parent].
_Trail _trail(_Navigate navigate, [(String, RankingsPage)? parent]) => [
  ('Rankings', () => navigate(rankingsHome)),
  if (parent case (final label, final page))
    (label, () => navigate(rankingsLocation(page))),
];

/// What a rankings page puts on the app's title row.
typedef _RankingHeader =
    ({
      String title,
      String? subtitle,
      Widget? leading,
      _Trail trail,
      WidgetBuilder? tabs,
    });

/// Every rankings page on the app's page grid ([PageScaffold]): the title
/// and subtitle, the ancestors under them, one toolbar row (tabs, controls,
/// search), and a body that spans the pane and pads itself with
/// [PageInset.of].
///
/// Phones keep their own header ([_PhoneRankingBar] and the page's own
/// heading in the body), on the phone gutter.
class _RankingPageFrame extends StatelessWidget {
  const _RankingPageFrame({
    required this.header,
    required this.child,
    this.controls = const [],
    this.search,
  });

  final _RankingHeader header;

  /// Controls after the page's tabs on its one toolbar row.
  final List<Widget> controls;

  /// The search field ending the toolbar row.
  final Widget? search;

  /// The page's scroll view. It reads its inset from [PageInset.of].
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (isCompactWebLayout(context)) {
      return PageInset(
        value: PageGrid.compactGutter,
        child: Padding(padding: const EdgeInsets.only(top: 4), child: child),
      );
    }
    return PageScaffold(
      title: header.title,
      subtitle: header.subtitle,
      leading: header.leading,
      // The page's tabs, its controls and search on one toolbar row.
      controls: [
        if (header.tabs case final tabs?) Builder(builder: tabs),
        ...controls,
      ],
      search: search,
      collapsedNavigation: header.tabs,
      toolbar:
          header.trail.isEmpty
              ? null
              : (_) => _Breadcrumbs(trail: header.trail),
      padBody: false,
      body: child,
    );
  }
}

/// The page's first content block: the grid test finds the content edge
/// by it.
class _PageContent extends StatelessWidget {
  const _PageContent({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: const ValueKey('rankings-page-content'), child: child);
}

/// Horizontal padding that keeps a pane-wide scroll view on the page grid.
EdgeInsets _pageInsets(BuildContext context, {double bottom = 0}) =>
    EdgeInsets.fromLTRB(
      PageInset.of(context),
      0,
      PageInset.of(context),
      bottom,
    );

/// The content width inside a pane-wide scroll view of [paneWidth].
double _contentWidth(BuildContext context, double paneWidth) =>
    paneWidth - 2 * PageInset.of(context);

class _RankingGrid extends StatelessWidget {
  const _RankingGrid({
    required this.columns,
    required this.breakpoint,
    required this.children,
    this.gap = 0,
    this.narrowColumns = 1,
    this.narrowBreakpoint = 440,
  });

  final int columns;
  final double breakpoint;
  final double gap;
  final int narrowColumns;
  final double narrowBreakpoint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count =
          constraints.maxWidth >= breakpoint
              ? columns
              : constraints.maxWidth >= narrowBreakpoint
              ? math.min(narrowColumns, columns)
              : 1;
      final width = (constraints.maxWidth - (count - 1) * gap) / count;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

/// The page's ancestors as links, under its title (wide pages only: the
/// phone bar carries them on phones).
class _Breadcrumbs extends StatelessWidget {
  const _Breadcrumbs({required this.trail});

  final _Trail trail;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Breadcrumbs',
    // The links' hover fill reaches past the text; the text itself sits on
    // the title's edge.
    child: Transform.translate(
      offset: const Offset(-6, 0),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (i, (label, onPress)) in trail.indexed) ...[
            if (i > 0)
              Icon(
                FIcons.chevronRight,
                size: 13,
                color: context.chessColors.secondary,
              ),
            _Action(label, onPress, link: true, compact: true, crumb: true),
          ],
        ],
      ),
    ),
  );
}

/// The facts about a ranking under its title. Wide pages carry the title,
/// the list and the artwork on the title row; phones show a heading row
/// here, with the details behind its info button.
class _RankingHero extends HookWidget {
  const _RankingHero({
    required this.title,
    required this.eyebrow,
    required this.description,
    required this.players,
    required this.list,
    this.note,
    this.federation,
    this.federationOverview,
    this.showCountryFacts = false,
    this.useCountrySummary = false,
    this.allCountryPlayers = false,
    this.officialAverage = false,
  });

  final String title;
  final String eyebrow;
  final String description;
  final String? note;
  final List<RankedPlayer> players;
  final RankingList list;
  final RankedFederation? federation;
  final FederationOverview? federationOverview;
  final bool showCountryFacts;
  final bool useCountrySummary;
  final bool allCountryPlayers;
  final bool officialAverage;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    final expanded = useState(false);
    final header = Row(
      children: [
        if (federation != null) ...[
          FederationFlag(federation: federation!.code, width: 34, height: 24),
          const SizedBox(width: 10),
        ],
        Expanded(child: _Title(federation?.name ?? title)),
        PhoneEventButton(
          label:
              expanded.value ? 'Hide ranking details' : 'Show ranking details',
          icon: Icon(
            expanded.value ? FIcons.chevronUp : FIcons.info,
            size: 20,
            color: context.chessColors.secondary,
          ),
          onPress: () => expanded.value = !expanded.value,
        ),
      ],
    );
    if (phone && !expanded.value) {
      if (!useCountrySummary) return header;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, const SizedBox(height: 6), _BodyCopy(description)],
      );
    }
    final ratings =
        players.take(10).map((p) => p.rating(list)).whereType<int>().toList();
    final leader =
        federationOverview?.topPlayerName ?? players.firstOrNull?.name;
    final int? top;
    final int? average;
    if (useCountrySummary) {
      // The overview can be older than the rows. Use the summary's own
      // batch and never label a partial average as a top-ten statistic.
      final first = players.firstOrNull?.rating(list);
      top = first != null && first > 0 ? first : null;
      average =
          ratings.length == 10 && ratings.every((rating) => rating > 0)
              ? (ratings.reduce((a, b) => a + b) / 10).round()
              : null;
    } else {
      top = federationOverview?.topRating ?? ratings.firstOrNull;
      average =
          federationOverview?.topTenAverage ??
          (officialAverage ? federation?.average : null) ??
          (officialAverage || ratings.isEmpty
              ? null
              : (ratings.reduce((a, b) => a + b) / ratings.length).round());
    }
    final facts = <(String, int?)>[
      if (showCountryFacts)
        (
          allCountryPlayers ? 'Rated players' : 'Active rated players',
          federationOverview?.ratedPlayers,
        ),
      if (top != null) ('Top rating', top),
      if (average != null)
        (
          switch (list) {
            _ when !showCountryFacts => 'Top 10 average',
            RankingList.classical when officialAverage => 'FIDE top 10 average',
            RankingList.classical => 'All-player top 10 average',
            _ => '${list.label} top 10 average',
          },
          average,
        ),
      if (showCountryFacts) ...[
        ('Grandmasters', federationOverview?.grandmasters),
        ('Women players', federationOverview?.women),
        ('Under 20', federationOverview?.juniors),
      ],
    ];
    final details = _Panel(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (phone) ...[
                  Text(
                    eyebrow,
                    style: TextStyle(
                      color: context.chessColors.accent,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                _BodyCopy(description),
                if (note != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    note!,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
            if (facts.isNotEmpty) ...[
              const SizedBox(height: 20),
              _RankingGrid(
                columns:
                    showCountryFacts
                        ? (facts.length == 6 ? 6 : 3)
                        : facts.length,
                narrowColumns: 2,
                narrowBreakpoint: phone ? 236 : 440,
                breakpoint: showCountryFacts ? 950 : 450,
                gap: 8,
                children: [
                  for (final (label, value) in facts)
                    _Panel(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              value == null
                                  ? '—'
                                  : NumberFormat.decimalPattern(
                                    'en',
                                  ).format(value),
                              style: TextStyle(
                                color: context.chessColors.foreground,
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            _Eyebrow(label, muted: true),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
            if (!useCountrySummary && top != null && leader != null) ...[
              const SizedBox(height: 16),
              _BodyCopy(
                showCountryFacts
                    ? [
                      '${_presentPlayerName(leader, players.firstOrNull?.federation)} is the highest-rated player '
                          'representing ${federation!.name} on this ${list.name} list '
                          'with a rating of $top.',
                      if (average != null)
                        officialAverage
                            ? 'FIDE’s federation ranking uses the top 10 '
                                'active-player average of $average.'
                            : 'The top 10 average for this view is $average.',
                    ].join(' ')
                    : '${_presentPlayerName(leader, players.firstOrNull?.federation)} leads this '
                        '${list.name} ranking with a rating of $top.',
              ),
            ],
          ],
        ),
      ),
    );
    return phone
        ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, details],
        )
        : details;
  }
}

String _labelWithCount(String label, int? count) =>
    count == null
        ? label
        : '$label (${NumberFormat.decimalPattern('en').format(count)})';

class _FederationEvents extends StatelessWidget {
  const _FederationEvents({required this.country, required this.overview});

  final RankedFederation country;
  final FederationOverview overview;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: _Panel(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Title(
              'Upcoming chess tournaments in ${country.name}',
              small: true,
            ),
            for (final event in overview.events) ...[
              const _RankingDivider(),
              _Action(
                event.title,
                () => _openRankingAttachment(context, event.path),
                link: true,
              ),
              _BodyCopy(
                [
                  if (DateTime.tryParse(event.date) case final date?)
                    DateFormat.yMMMd().format(date),
                  if (event.location case final location?
                      when location.isNotEmpty)
                    location,
                ].join(' · '),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.title,
    required this.description,
    required this.list,
    required this.onTap,
  });

  final String title;
  final String description;
  final RankingList list;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Panel(
    child: DesktopRankingsButton(
      onPress: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            _RatingIcon(list),
            const SizedBox(width: 10),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 76),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.foreground,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _RatingIcon extends StatelessWidget {
  const _RatingIcon(this.list);

  final RankingList list;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: context.chessColors.background,
      border: Border.all(color: context.chessColors.divider),
      borderRadius: BorderRadius.circular(8),
    ),
    // The adjacent heading already names the time control.
    child: ExcludeSemantics(
      child: Center(child: TempoIcon(category: list.name, size: 22)),
    ),
  );
}

class _MissingRanking extends StatelessWidget {
  const _MissingRanking({required this.message, required this.back});
  final String message;
  final Widget back;

  @override
  Widget build(BuildContext context) =>
      Center(child: _Message(message, action: back));
}

class _RankingFilters extends StatelessWidget {
  const _RankingFilters(this.groups, {required this.search});
  final List<Widget> groups;
  final Widget search;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    return Padding(
      padding: EdgeInsets.only(bottom: phone ? 10 : 18),
      child:
          phone
              ? _RankingGrid(
                columns: 2,
                breakpoint: 580,
                gap: 6,
                children: [
                  Row(
                    children: [
                      Expanded(child: groups.first),
                      const SizedBox(width: 5),
                      search,
                    ],
                  ),
                  ...groups.skip(1),
                ],
              )
              : Wrap(
                spacing: 18,
                runSpacing: 14,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [groups.first, search, ...groups.skip(1)],
              ),
    );
  }
}

class _FilterGroup<T> extends StatelessWidget {
  const _FilterGroup({
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.wrap = false,
  });

  final String label;
  final List<DesktopSegmentedTab<T>> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    if (phone && !wrap) {
      return Semantics(
        container: true,
        label: label,
        child: Row(
          children: [
            for (final (i, option) in options.indexed) ...[
              if (i > 0) const SizedBox(width: 5),
              Expanded(
                flex: switch (option.value) {
                  RankingList.classical => 12,
                  RankingList.rapid => 10,
                  RankingList.blitz => 9,
                  _ => 1,
                },
                child: _Action(
                  option.label,
                  () {
                    if (selected != option.value) onChanged(option.value);
                  },
                  selected: selected == option.value,
                  mark: option.mark,
                  segment: true,
                ),
              ),
            ],
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder:
              (context, constraints) => DesktopSegmentedTabs(
                tabs: options,
                selected: selected,
                onChanged: (value) {
                  if (value != selected) onChanged(value);
                },
                wrap:
                    wrap ||
                    constraints.maxWidth <
                        MediaQuery.textScalerOf(
                          context,
                        ).scale(options.any((o) => o.mark != null) ? 330 : 280),
              ),
        ),
      ],
    );
  }
}

class _RatingListOptions extends StatelessWidget {
  const _RatingListOptions(this.list, this.select);

  final RankingList list;
  final ValueChanged<RankingList> select;

  @override
  Widget build(BuildContext context) => _FilterGroup(
    label: 'Rating list',
    options: [
      for (final option in RankingList.values)
        DesktopSegmentedTab(
          value: option,
          label: option.label,
          mark: ExcludeSemantics(
            child: TempoIcon(category: option.name, size: 16),
          ),
        ),
    ],
    selected: list,
    onChanged: select,
  );
}

class _ScopeOptions extends StatelessWidget {
  const _ScopeOptions(this.all, this.select);
  final bool all;
  final ValueChanged<bool> select;

  @override
  Widget build(BuildContext context) => _FilterGroup(
    label: 'Player status',
    options: const [
      DesktopSegmentedTab(value: false, label: 'Active'),
      DesktopSegmentedTab(value: true, label: 'All players'),
    ],
    selected: all,
    onChanged: select,
  );
}

/// A heading inside a rankings page: the app's section style. The page
/// title itself is the scaffold's; phones, whose shell bar names the page,
/// use the larger size for their own heading.
class _Title extends StatelessWidget {
  const _Title(this.label, {this.small = false});
  final String label;
  final bool small;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      label,
      style:
          small
              ? PageTitleRow.sectionStyle.copyWith(
                color: context.chessColors.foreground,
              )
              : PageTitleRow.sectionStyle
                  .copyWith(color: context.chessColors.foreground)
                  .copyWith(fontSize: 22, height: 1.12),
    ),
  );
}

class _Eyebrow extends StatelessWidget {
  const _Eyebrow(this.label, {this.muted = false});
  final String label;
  final bool muted;

  @override
  Widget build(BuildContext context) => Text(
    label.toUpperCase(),
    style: TextStyle(
      color: muted ? context.chessColors.secondary : context.chessColors.accent,
      fontSize: muted ? 10 : 11,
      letterSpacing: muted ? .8 : 1.6,
      fontWeight: FontWeight.w700,
    ),
  );
}

class _BodyCopy extends StatelessWidget {
  const _BodyCopy(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 720),
    child: Text(
      label,
      style: TextStyle(
        color: context.chessColors.secondary,
        fontSize: 13,
        height: 1.45,
      ),
    ),
  );
}

class _PaneHeading extends StatelessWidget {
  const _PaneHeading({
    required this.title,
    required this.description,
    required this.icon,
  });

  final String title;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Icon(icon, size: 20, color: context.chessColors.accent),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Title(title),
            const SizedBox(height: 4),
            _BodyCopy(description),
          ],
        ),
      ),
    ],
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.action, super.key});

  final String title;
  final Widget action;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 4,
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [_Title(title, small: true), action],
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: context.chessColors.divider),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

class _RankingDivider extends StatelessWidget {
  const _RankingDivider();

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 1,
    width: double.infinity,
    child: ColoredBox(color: context.chessColors.divider),
  );
}

class _Action extends StatelessWidget {
  const _Action(
    this.label,
    this.onPress, {
    this.selected = false,
    this.link = false,
    this.compact = false,
    this.mark,
    this.segment = false,
    this.crumb = false,
  });
  final String label;
  final VoidCallback onPress;
  final bool selected;
  final bool link;
  final bool compact;
  final Widget? mark;
  final bool segment;

  /// A breadcrumb link: tight padding, so the text lines up with the title.
  final bool crumb;

  @override
  Widget build(BuildContext context) => DesktopRankingsButton(
    onPress: onPress,
    selected: selected,
    outlined: !link,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minHeight:
            isCompactWebLayout(context)
                ? 44
                : compact
                ? 28
                : desktopToolbarControlHeight,
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal:
              segment
                  ? 2
                  : crumb
                  ? 6
                  : (compact ? 9 : 12),
          vertical:
              segment || crumb
                  ? 4
                  : compact
                  ? 7
                  : 9,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (mark != null) ...[mark!, const SizedBox(width: 6)],
            Flexible(
              child: Text(
                label,
                textAlign: segment ? TextAlign.center : null,
                style: TextStyle(
                  color:
                      link || (segment && selected)
                          ? context.chessColors.accent
                          : selected
                          ? context.chessColors.foreground
                          : context.chessColors.secondary,
                  fontSize: compact ? 12 : 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
