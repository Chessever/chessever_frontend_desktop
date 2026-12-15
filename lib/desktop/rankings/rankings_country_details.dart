part of '../panes/players_pane.dart';

class _CountryRankingFilters extends StatelessWidget {
  const _CountryRankingFilters({
    required this.search,
    required this.list,
    required this.all,
    required this.select,
  });

  final RankingList list;
  final Widget search;
  final bool all;
  final void Function(RankingList, bool) select;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 16,
      runSpacing: 12,
      children: [
        _CountryFilterGroup('Rating list', [
          for (final option in RankingList.values)
            _Action(
              option.label,
              () {
                if (list != option) select(option, all);
              },
              selected: list == option,
              mark: TempoIcon(category: option.name, size: 16),
              square: true,
            ),
        ]),
        search,
        _CountryFilterGroup('Player status', [
          _Action(
            'Active',
            () {
              if (all) select(list, false);
            },
            selected: !all,
            square: true,
          ),
          _Action(
            'All players',
            () {
              if (!all) select(list, true);
            },
            selected: all,
            square: true,
          ),
        ]),
      ],
    ),
  );
}

class _CountryFilterGroup extends StatelessWidget {
  const _CountryFilterGroup(this.label, this.options);

  final String label;
  final List<Widget> options;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Eyebrow(label, muted: true),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, children: options),
    ],
  );
}

class _CountryRankingDetails extends StatelessWidget {
  const _CountryRankingDetails({
    required this.countryName,
    required this.list,
    required this.all,
    required this.overview,
    required this.leader,
  });

  final String countryName;
  final RankingList list;
  final bool all;
  final FederationOverview? overview;
  final RankedPlayer? leader;

  @override
  Widget build(BuildContext context) {
    final topName = overview?.topPlayerName ?? leader?.name;
    final topRating = overview?.topRating ?? leader?.rating(list);
    final active = all ? '' : 'active ';
    final answers = <(String, String)>[
      if (topName != null && topRating != null)
        (
          'Who is the highest-rated chess player representing $countryName?',
          '${_presentPlayerName(topName)} leads the ${list.name} list at $topRating.',
        ),
      if (overview?.ratedPlayers case final count?)
        (
          'How many ${active}rated chess players represent $countryName?',
          '${NumberFormat.decimalPattern('en').format(count)} ${active}players '
              'representing $countryName have a current FIDE ${list.name} rating '
              'in this ChessEver snapshot.',
        ),
      (
        'How are the $countryName chess rankings ordered?',
        'Players are ordered by FIDE ${list.name} rating, highest first. '
            '${all ? 'This view includes players marked inactive by FIDE.' : 'The default ranking excludes players marked inactive by FIDE.'} '
            'Ties are sorted by games played, then name and FIDE ID. '
            'Federation does not necessarily indicate citizenship.',
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (question, answer) in answers)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  question,
                  style: const TextStyle(
                    color: kWhiteColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 4),
                _BodyCopy(answer),
              ],
            ),
          ),
      ],
    );
  }
}
