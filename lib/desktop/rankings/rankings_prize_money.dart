part of '../panes/players_pane.dart';

enum _PrizeMetric {
  money('Prize money'),
  wins('Wins'),
  podiums('Podiums');

  const _PrizeMetric(this.label);
  final String label;

  int of(ChesscomEarnings row) => switch (this) {
    money => row.cents,
    wins => row.wins.length,
    podiums => row.podiums.length,
  };
}

final _wholeDollars = NumberFormat.currency(
  locale: 'en_US',
  symbol: r'$',
  decimalDigits: 0,
);
final _dollarsAndCents = NumberFormat.currency(locale: 'en_US', symbol: r'$');
String _prizeMoney(int cents) =>
    (cents % 100 == 0 ? _wholeDollars : _dollarsAndCents).format(cents / 100);

/// Below this content width wins and podiums go under the name.
const _widePrizeTable = 560.0;
const _prizeRowsPerPage = 50;

/// The Events page's Chess.com leaderboard: who won the most prize money,
/// events and podium places, on the Rankings pages' own list.
class ChesscomLeaderboard extends HookConsumerWidget {
  const ChesscomLeaderboard({
    super.key,
    required this.series,
    required this.year,
    required this.query,
    required this.onYear,
  });

  final String? series;
  final String? year;
  final String query;
  final ValueChanged<String?> onYear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archive = ref.watch(chesscomArchiveProvider);
    final metric = useState(_PrizeMetric.money);
    final shown = useState(_prizeRowsPerPage);
    final scroll = useDesktopScrollController();
    final phone = isCompactWebLayout(context);
    final editions = archive.valueOrNull?.editions;
    final years = useMemoized(
      () =>
          {
            for (final edition in editions ?? const <ChesscomEdition>[])
              '${edition.date.year}',
          }.toList(),
      [editions],
    );
    final selectedYear = years.contains(year) ? year : null;
    // Ranks come from the whole list, so a searched player keeps their own.
    final ranked = useMemoized(
      () =>
          chesscomEarnings([
              for (final edition in editions ?? const <ChesscomEdition>[])
                if ((series == null || edition.series == series) &&
                    (selectedYear == null ||
                        '${edition.date.year}' == selectedYear))
                  edition,
            ]).values.toList()
            ..sort((a, b) {
              final order = metric.value.of(b).compareTo(metric.value.of(a));
              if (order != 0) return order;
              final money = b.cents.compareTo(a.cents);
              return money != 0
                  ? money
                  : a.player.name.compareTo(b.player.name);
            }),
      [editions, series, selectedYear, metric.value],
    );
    final term = query.toLowerCase();
    final rows = [
      for (final (index, row) in ranked.indexed)
        if (term.isEmpty || row.player.name.toLowerCase().contains(term))
          (index + 1, row),
    ];
    void retry() => ref.invalidate(chesscomArchiveProvider);

    final Widget? status = switch (archive) {
      AsyncValue(hasValue: true) when rows.isEmpty => _Message(
        term.isEmpty
            ? 'No prize results are recorded yet.'
            : 'No matching players.',
      ),
      AsyncValue(hasValue: true) when rows.length > shown.value => _Message(
        null,
        action: _Action('Load more', () => shown.value += _prizeRowsPerPage),
      ),
      AsyncValue(hasValue: true) => null,
      AsyncValue(hasError: true, isLoading: false) => _Message(
        'Could not load the leaderboard.',
        action: _Action('Retry', retry),
      ),
      _ => const _Loading(),
    };

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Title(
          '${series == null ? 'Chess.com' : chesscomCompetitions[series]} leaderboard',
          small: true,
        ),
        const SizedBox(height: PageGrid.space1),
        Text(
          '${selectedYear == null ? 'Since January 2026' : 'In $selectedYear'}. '
          'Reported prizes, not confirmed as paid.',
          style: TextStyle(color: context.chessColors.secondary, fontSize: 12),
        ),
      ],
    );
    final controls = [
      if (years.length > 1)
        DesktopSegmentedTabs<String?>(
          tabs: [
            const DesktopSegmentedTab(value: null, label: 'All years'),
            for (final item in years)
              DesktopSegmentedTab(value: item, label: item),
          ],
          selected: selectedYear,
          onChanged: onYear,
        ),
      DesktopSegmentedTabs<_PrizeMetric>(
        tabs: [
          for (final item in _PrizeMetric.values)
            DesktopSegmentedTab(value: item, label: item.label),
        ],
        selected: metric.value,
        expand: phone,
        onChanged: (value) => metric.value = value,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            _contentWidth(context, constraints.maxWidth) >= _widePrizeTable;
        return CustomScrollView(
          key: ValueKey((series, selectedYear, metric.value)),
          controller: scroll,
          physics: const DesktopScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: _pageInsets(context, bottom: PageGrid.space6),
              sliver: SliverMainAxisGroup(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: phone ? 7 : PageGrid.space2,
                        bottom: PageGrid.space3,
                      ),
                      child:
                          phone
                              ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                spacing: PageGrid.space3,
                                children: [heading, ...controls],
                              )
                              : Wrap(
                                spacing: PageGrid.space4,
                                runSpacing: PageGrid.space3,
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.end,
                                children: [
                                  heading,
                                  Wrap(
                                    spacing: PageGrid.space2,
                                    runSpacing: PageGrid.space2,
                                    children: controls,
                                  ),
                                ],
                              ),
                    ),
                  ),
                  if (archive.valueOrNull?.fallback ?? false)
                    SliverToBoxAdapter(
                      child: _Message(
                        'The newest results could not be loaded.',
                        action: _Action('Retry', retry),
                      ),
                    ),
                  DecoratedSliver(
                    decoration: BoxDecoration(
                      color: context.chessColors.panel,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: context.chessColors.divider),
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: _Row(
                            rank: '#',
                            label: 'Player',
                            value: 'Prize money',
                            valueWidth: 112,
                            extra: wide ? const ['Wins', 'Podiums'] : null,
                            header: true,
                          ),
                        ),
                        SliverList.builder(
                          itemCount: math.min(rows.length, shown.value),
                          itemBuilder: (_, index) {
                            final (rank, row) = rows[index];
                            return _PrizeMoneyRow(row, rank: rank, wide: wide);
                          },
                        ),
                        if (status != null) SliverToBoxAdapter(child: status),
                      ],
                    ),
                  ),
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: PageGrid.space8,
                        bottom: PageGrid.space4,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Title('About this leaderboard', small: true),
                          SizedBox(height: 10),
                          _BodyCopy(
                            'Prizes come from published results and prize '
                            'rules, in US dollars before tax. Special prizes '
                            'count as money, while wins and podiums count '
                            'final places only. Some events have incomplete '
                            'prize records. Independent coverage by '
                            'ChessEver, not affiliated with Chess.com.',
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (phone)
                    const SliverToBoxAdapter(child: _rankingSearchClearance),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _PrizeMoneyRow extends StatelessWidget {
  const _PrizeMoneyRow(this.entry, {required this.rank, required this.wide});

  final ChesscomEarnings entry;
  final int rank;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final player = entry.player;
    final id = int.tryParse(player.fideId ?? '');
    final wins = entry.wins.length, podiums = entry.podiums.length;
    final row = _Row(
      rank: desktopPlayerRankLabel(rank),
      leading: _RankingPhoto(name: player.name, fideId: player.fideId),
      flag: player.federation,
      title: player.title,
      label: player.name,
      value: _prizeMoney(entry.cents),
      valueWidth: 112,
      extra: wide ? ['$wins', '$podiums'] : null,
      subtitle:
          wide
              ? null
              : '$wins ${wins == 1 ? 'win' : 'wins'} · '
                  '$podiums ${podiums == 1 ? 'podium' : 'podiums'}',
    );
    if (id == null) return row;
    return _PlayerRow(
      RankedPlayer.fromJson({
        'fideid': id,
        'name': player.name,
        'title': player.title,
        'country': player.federation,
      }),
      RankingList.classical,
      row: row,
    );
  }
}

/// A player's FIDE photo, or their initials where FIDE has none.
class _RankingPhoto extends HookWidget {
  const _RankingPhoto({required this.name, required this.fideId});

  static const _size = 30.0;
  final String name;
  final String? fideId;

  @override
  Widget build(BuildContext context) {
    final photo = useFuture(
      useMemoized(
        () =>
            fideId == null ? null : FidePhotoService.getPhotoUrlOrNull(fideId),
        [fideId],
      ),
      preserveState: false,
    );
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: PlayerInitialsAvatar(
          photoUrl: fidePhotoRendition(
            photo.data,
            (_size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          ),
          initials: getPlayerInitials(name),
          size: _size,
          borderRadius: 7,
        ),
      ),
    );
  }
}
