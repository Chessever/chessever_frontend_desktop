part of '../panes/players_pane.dart';

class _CountryRankingDetails extends StatelessWidget {
  const _CountryRankingDetails({
    required this.countryName,
    required this.list,
    required this.all,
    required this.overview,
    required this.leader,
    required this.useSummary,
  });

  final String countryName;
  final RankingList list;
  final bool all;
  final FederationOverview? overview;
  final RankedPlayer? leader;
  final bool useSummary;

  @override
  Widget build(BuildContext context) {
    final topName = overview?.topPlayerName ?? leader?.name;
    final topRating = overview?.topRating ?? leader?.rating(list);
    final active = all ? '' : 'active ';
    final current = useSummary ? '' : 'current ';
    final answers = <(String, String)>[
      if (!useSummary && topName != null && topRating != null)
        (
          'Who is the highest-rated chess player representing $countryName?',
          '${_presentPlayerName(topName, leader?.federation)} leads the ${list.name} list at $topRating.',
        ),
      if (overview?.ratedPlayers case final count?)
        (
          'How many ${active}rated chess players represent $countryName?',
          '${NumberFormat.decimalPattern('en').format(count)} ${active}players '
              'representing $countryName have a ${current}FIDE ${list.name} rating '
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
                  style: TextStyle(
                    color: context.chessColors.foreground,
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
