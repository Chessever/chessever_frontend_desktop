import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/chesscom_archive_feed.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';

final _archive = FutureProvider.autoDispose<ChesscomArchiveData>((ref) async {
  final refresh = Timer(
    const Duration(minutes: 30),
    () => ref.invalidateSelf(),
  );
  ref.onDispose(refresh.cancel);
  return loadChesscomArchive();
});

final _usd = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
String _money(int cents) => _usd.format(cents / 100);
String _date(DateTime date) => DateFormat.yMMMd().format(date);
String _series(String id) => chesscomCompetitions[id] ?? id;
String _awardText(ChesscomAward award) => [
  award.label,
  if (award.score case final score?) score,
  if (award.derived) 'Schedule-derived',
].join(' · ');

class SiteChesscomArchive extends HookConsumerWidget {
  const SiteChesscomArchive({
    super.key,
    required this.uri,
    required this.onLink,
  });
  final Uri uri;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location = chesscomArchiveLocation(uri)!;
    final data = ref.watch(_archive);
    return data.when(
      loading: () => const Text('Loading the archive…', style: kSiteBodyStyle),
      error:
          (_, _) => DesktopDialogButton(
            label: 'Retry loading the archive',
            onPress: () => ref.invalidate(_archive),
          ),
      data: (archive) {
        final editions = archive.editions;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            if (archive.fallback)
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Some updates are unavailable. Latest saved result: ${_date(editions.first.date)}.',
                    style: kSiteBodyStyle,
                  ),
                  DesktopDialogButton(
                    label: 'Retry',
                    onPress: () => ref.invalidate(_archive),
                  ),
                ],
              ),
            switch (location.view) {
              ChesscomArchiveView.edition => _editionPage(
                editions
                    .where((edition) => edition.id == location.detail)
                    .firstOrNull,
              ),
              ChesscomArchiveView.player => _playerPage(
                chesscomEarnings(editions)[location.detail],
              ),
              _ => _ArchiveList(
                key: ValueKey(uri),
                location: location,
                uri: uri,
                editions: editions,
                onLink: onLink,
              ),
            },
          ],
        );
      },
    );
  }

  Widget _editionPage(ChesscomEdition? edition) {
    if (edition == null) return _missing('Edition unavailable');
    final sources = edition.sources.where((source) {
      final uri = Uri.tryParse(source);
      return uri?.scheme == 'https' &&
          const {'chess.com', 'www.chess.com'}.contains(uri?.host);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _links([
          const SiteLink(label: 'Chess.com Events', href: chesscomArchiveRoot),
          SiteLink(
            label: _series(edition.series),
            href: chesscomArchivePath(
              ChesscomArchiveView.overview,
              edition.series,
            ),
          ),
        ], onLink),
        SiteHeadingText(text: edition.name),
        Text(
          '${_date(edition.date)}${edition.dateVerified ? '' : ' · Date under review'}',
          style: kSiteBodyStyle,
        ),
        if (edition.partialAwards)
          const Text(
            'Partial award record. The recipient list may be incomplete.',
            style: kSiteBodyStyle,
          ),
        if (edition.coverage case final coverage?)
          Text(coverage, style: kSiteBodyStyle),
        if (edition.winningAward?.name ?? edition.resultWinner
            case final winner?)
          Text('Winner: $winner', style: kSiteBodyStyle),
        const SiteHeadingText(text: 'Prize recipients'),
        if (edition.awards.isEmpty)
          const Text('No monetary awards verified.', style: kSiteBodyStyle)
        else
          SiteTableView(
            table: SiteTable(
              title:
                  '${_money(edition.awards.fold(0, (total, award) => total + award.cents))} in documented awards',
              columns: const ['Player', 'Award', 'Amount'],
              rows: [
                for (final award in edition.awards)
                  [award.ratingDetails, _awardText(award), _money(award.cents)],
              ],
              cellSpans: {
                for (final (i, award) in edition.awards.indexed)
                  (i, 0): [
                    SiteSpan(
                      award.ratingDetails,
                      href: chesscomPlayerPath(award.id),
                    ),
                  ],
              },
            ),
            onLink: onLink,
          ),
        if (edition.games.isNotEmpty) ...[
          const SiteHeadingText(text: 'Games'),
          _links([
            for (final archive in edition.games)
              SiteLink(
                label:
                    '${archive.name ?? 'ChessEver game archive'} · ${archive.count} games',
                href: archive.url,
              ),
          ], onLink),
        ],
        const SiteHeadingText(text: 'Sources'),
        if (sources.isEmpty)
          const Text(
            'No official source link is available for this historical record.',
            style: kSiteBodyStyle,
          )
        else
          _links([
            for (final source in sources)
              SiteLink(
                label: switch (source) {
                  _ when source.contains('/article/view/') =>
                    'Official prize rules',
                  _ when source.contains('/news/view/') =>
                    'Official event report',
                  _ => 'Official prize results',
                },
                href: source,
              ),
          ], onLink),
      ],
    );
  }

  Widget _playerPage(ChesscomEarnings? entry) {
    if (entry == null) return _missing('Player unavailable');
    final player = entry.player;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        _links([
          const SiteLink(
            label: 'Player earnings',
            href: '$chesscomArchiveRoot/earnings',
          ),
          if (player.fideId case final id?)
            SiteLink(
              label: 'ChessEver player profile',
              href: desktopWebPlayerPath(player.name, id),
            ),
        ], onLink),
        SiteHeadingText(text: '${player.displayName} prize money'),
        Text(player.ratingDetails, style: kSiteBodyStyle),
        Text(
          '${_money(entry.cents)} · ${entry.editions.length} prize editions · ${entry.wins.length} wins',
          style: kSiteBodyStyle,
        ),
        const Text(
          'Recorded awards across covered competitions.',
          style: kSiteBodyStyle,
        ),
        const SiteHeadingText(text: 'Prize history'),
        SiteTableView(
          table: SiteTable(
            columns: const ['Event', 'Award', 'Amount'],
            rows: [
              for (final item in entry.history)
                [
                  '${item.edition.name} · ${_date(item.edition.date)}',
                  _awardText(item.award),
                  _money(item.award.cents),
                ],
            ],
            cellSpans: {
              for (final (i, item) in entry.history.indexed)
                (i, 0): [
                  SiteSpan(
                    '${item.edition.name} · ${_date(item.edition.date)}',
                    href: chesscomEditionPath(item.edition.id),
                  ),
                ],
            },
          ),
          onLink: onLink,
        ),
      ],
    );
  }

  Widget _missing(String title) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      SiteHeadingText(text: title),
      _links([
        const SiteLink(
          label: 'Browse Chess.com Events',
          href: chesscomArchiveRoot,
        ),
      ], onLink),
    ],
  );
}

Widget _links(List<SiteLink> links, SiteHrefHandler onLink) => SiteInlineLinks(
  links: links,
  resolve: Uri.https('chessever.com').resolve,
  onLink: onLink,
);

enum _Metric { amount, wins, podiums }

class _ArchiveList extends HookWidget {
  const _ArchiveList({
    super.key,
    required this.location,
    required this.uri,
    required this.editions,
    required this.onLink,
  });

  final ChesscomArchiveLocation location;
  final Uri uri;
  final List<ChesscomEdition> editions;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final years = {
      'all',
      '2026',
      for (final edition in editions) '${edition.date.year}',
    };
    final initialYear = uri.queryParameters['year'];
    final defaultYear = '${editions.first.date.year}';
    final year = useState(
      years.contains(initialYear) ? initialYear! : defaultYear,
    );
    final search = useTextEditingController(text: uri.queryParameters['q']);
    useListenable(search);
    final query = search.text.trim().toLowerCase();
    final limit = useState(20);
    final metric = useState(_Metric.amount);
    final view = location.view;
    final series = location.series;
    final selected = [
      for (final edition in editions)
        if ((series == null || edition.series == series) &&
            (year.value == 'all' || '${edition.date.year}' == year.value))
          edition,
    ];
    final players = chesscomEarnings(selected);
    final results =
        selected
            .where(
              (edition) =>
                  '${edition.name} ${edition.resultWinner ?? ''} ${edition.awards.map((award) => award.name).join(' ')}'
                      .toLowerCase()
                      .contains(query),
            )
            .toList();
    num units(ChesscomEarnings row) => switch (metric.value) {
      _Metric.amount => row.cents,
      _Metric.wins => row.wins.length,
      _Metric.podiums => row.podiums.length,
    };
    final leaders =
        players.values
            .where((row) => row.player.name.toLowerCase().contains(query))
            .toList()
          ..sort((a, b) {
            final rank = units(b).compareTo(units(a));
            if (rank != 0) return rank;
            final amount = b.cents.compareTo(a.cents);
            return amount != 0
                ? amount
                : a.player.name.compareTo(b.player.name);
          });
    void navigate(ChesscomArchiveView next, String? competition) {
      final params = {
        if (year.value != defaultYear) 'year': year.value,
        if (search.text.trim().isNotEmpty) 'q': search.text.trim(),
      };
      onLink(
        Uri(
          path: chesscomArchivePath(next, competition),
          queryParameters: params.isEmpty ? null : params,
        ).toString(),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (series != null) SiteHeadingText(text: _series(series)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (tab, label) in const [
              (ChesscomArchiveView.overview, 'Overview'),
              (ChesscomArchiveView.results, 'All results'),
              (ChesscomArchiveView.earnings, 'Player earnings'),
            ])
              DesktopDialogButton(
                label: label,
                tone:
                    view == tab
                        ? DesktopDialogButtonTone.primary
                        : DesktopDialogButtonTone.secondary,
                onPress: view == tab ? null : () => navigate(tab, series),
              ),
          ],
        ),
        Text(
          '${selected.length} recorded editions · ${players.length} prize recipients · '
          '${_money(players.values.fold(0, (total, row) => total + row.cents))} USD in documented awards',
          style: kSiteBodyStyle,
        ),
        FTheme(
          data: FThemes.zinc.dark,
          child: Column(
            spacing: 12,
            children: [
              FTextField(
                controller: search,
                label: const Text('Search players or editions'),
                onChange: (_) => limit.value = 20,
              ),
              FSelect<String>(
                label: const Text('Competition'),
                initialValue: series ?? 'all',
                items: {
                  'All competitions': 'all',
                  for (final entry in chesscomCompetitions.entries)
                    entry.value: entry.key,
                },
                onChange: (choice) {
                  if (choice != null) {
                    navigate(view, choice == 'all' ? null : choice);
                  }
                },
              ),
              FSelect<String>(
                label: const Text('Year'),
                initialValue: year.value,
                items: {
                  for (final item in years)
                    (item == 'all' ? 'Since 2026' : item): item,
                },
                onChange: (value) {
                  year.value = value ?? defaultYear;
                  limit.value = 20;
                },
              ),
            ],
          ),
        ),
        if (view == ChesscomArchiveView.overview && query.isEmpty) ...[
          const SiteHeadingText(text: 'Explore competitions'),
          _links([
            for (final entry in chesscomCompetitions.entries)
              SiteLink(
                label: entry.value,
                href: chesscomArchivePath(
                  ChesscomArchiveView.overview,
                  entry.key,
                ),
              ),
          ], onLink),
        ],
        if (view != ChesscomArchiveView.results) ...[
          const SiteHeadingText(text: 'Player earnings'),
          Wrap(
            spacing: 8,
            children: [
              for (final (sort, label) in const [
                (_Metric.amount, 'Prize money'),
                (_Metric.wins, 'Wins'),
                (_Metric.podiums, 'Podiums'),
              ])
                DesktopDialogButton(
                  label: label,
                  tone:
                      metric.value == sort
                          ? DesktopDialogButtonTone.primary
                          : DesktopDialogButtonTone.secondary,
                  onPress: () {
                    metric.value = sort;
                    limit.value = 20;
                  },
                ),
            ],
          ),
          if (leaders.isEmpty)
            const Text(
              'No prize recipients in this selection.',
              style: kSiteBodyStyle,
            )
          else
            _earningsTable(
              leaders
                  .take(view == ChesscomArchiveView.overview ? 7 : limit.value)
                  .toList(),
            ),
          if (view == ChesscomArchiveView.overview)
            DesktopDialogButton(
              label: 'Full earnings list',
              onPress: () => navigate(ChesscomArchiveView.earnings, series),
            ),
        ],
        if (view != ChesscomArchiveView.earnings) ...[
          SiteHeadingText(
            text:
                view == ChesscomArchiveView.overview
                    ? 'Recent results'
                    : 'All results',
          ),
          if (results.isEmpty)
            const Text(
              'No matching editions. Try another player or clear your search.',
              style: kSiteBodyStyle,
            ),
          for (final edition in results.take(
            view == ChesscomArchiveView.overview ? 5 : limit.value,
          )) ...[
            SiteHeadingText(text: edition.name, level: 3),
            Text(
              [
                _date(edition.date),
                if (!edition.dateVerified) 'Date under review',
                _series(edition.series),
                if (edition.winningAward?.name ?? edition.resultWinner
                    case final winner?)
                  'Winner: $winner',
              ].join(' · '),
              style: kSiteBodyStyle,
            ),
            _links([
              SiteLink(
                label: 'Sources and event details',
                href: chesscomEditionPath(edition.id),
              ),
            ], onLink),
          ],
          if (view == ChesscomArchiveView.overview)
            DesktopDialogButton(
              label: 'Full results list',
              onPress: () => navigate(ChesscomArchiveView.results, series),
            ),
        ],
        if (view != ChesscomArchiveView.overview &&
            (view == ChesscomArchiveView.earnings
                    ? leaders.length
                    : results.length) >
                limit.value)
          DesktopDialogButton(
            label: 'Show more',
            onPress: () => limit.value += 20,
          ),
        const SiteHeadingText(text: 'Coverage & sources'),
        const Text(
          'The archive records reported awards and fixed prizes calculated from official results and prize rules. '
          'Coverage starts in 2026. Recorded amounts are gross USD figures.',
          style: kSiteBodyStyle,
        ),
        SiteFaqItem(
          faq: const SiteFaq('How we count prizes', [
            SiteSpan(
              'Category awards count toward earnings. Wins and podiums count only placing awards. Missing editions and unreported awards are not recorded as zero.',
            ),
          ]),
          onLink: onLink,
        ),
        Text(
          '${selected.where((edition) => edition.partialAwards).length} selected editions have partial prize records.',
          style: kSiteBodyStyle,
        ),
        const Text(
          'Independent coverage by ChessEver. Not affiliated with Chess.com.',
          style: kSiteBodyStyle,
        ),
      ],
    );
  }

  Widget _earningsTable(List<ChesscomEarnings> rows) => SiteTableView(
    table: SiteTable(
      columns: const ['Rank', 'Player', 'Wins', 'Podiums', 'Prize money'],
      rows: [
        for (final (index, row) in rows.indexed)
          [
            '${index + 1}',
            row.player.ratingDetails,
            '${row.wins.length}',
            '${row.podiums.length}',
            _money(row.cents),
          ],
      ],
      cellSpans: {
        for (final (index, row) in rows.indexed)
          (index, 1): [
            SiteSpan(
              row.player.ratingDetails,
              href: chesscomPlayerPath(row.player.id),
            ),
          ],
      },
    ),
    onLink: onLink,
  );
}
