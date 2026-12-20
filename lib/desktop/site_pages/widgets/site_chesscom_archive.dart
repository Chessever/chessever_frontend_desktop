import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/chesscom_archive_feed.dart';
import 'package:chessever/desktop/services/desktop_web_location.dart';
import 'package:chessever/desktop/site_pages/content/directories.dart';
import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_page_frame.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/theme/app_theme.dart';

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

/// chessever.com/events/chesscom as an app page: "Chess.com Events" with
/// Overview, All results and Player earnings as the app's tabs, search and
/// the Competition and Year selects on the toolbar, and the archive on the
/// page grid.
class SiteChesscomArchive extends ConsumerWidget {
  const SiteChesscomArchive({
    super.key,
    required this.uri,
    required this.onLink,
    this.scroll,
  });
  final Uri uri;
  final SiteHrefHandler onLink;

  /// The site page's scroll controller.
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context, WidgetRef ref) => _ArchivePage(
    // A new address is a new page: its search, year and list length start
    // from the address.
    key: ValueKey(uri),
    uri: uri,
    location: chesscomArchiveLocation(uri)!,
    data: ref.watch(_archive),
    onRetry: () => ref.invalidate(_archive),
    onLink: onLink,
    scroll: scroll,
  );
}

class _ArchivePage extends HookWidget {
  const _ArchivePage({
    super.key,
    required this.uri,
    required this.location,
    required this.data,
    required this.onRetry,
    required this.onLink,
    required this.scroll,
  });

  final Uri uri;
  final ChesscomArchiveLocation location;
  final AsyncValue<ChesscomArchiveData> data;
  final VoidCallback onRetry;
  final SiteHrefHandler onLink;
  final ScrollController? scroll;

  static const _lists = {
    ChesscomArchiveView.overview,
    ChesscomArchiveView.results,
    ChesscomArchiveView.earnings,
  };

  @override
  Widget build(BuildContext context) {
    final search = useTextEditingController(text: uri.queryParameters['q']);
    final searchFocus = useFocusNode(debugLabel: 'chesscom-search');
    useListenable(search);
    final yearChoice = useState(uri.queryParameters['year']);
    final limit = useState(20);
    final metric = useState(_Metric.amount);
    final view = location.view;
    final series = location.series;
    final list = _lists.contains(view);
    final archive = data.valueOrNull;
    final editions = archive?.editions ?? const <ChesscomEdition>[];
    final years = {
      'all',
      '2026',
      for (final edition in editions) '${edition.date.year}',
    };
    final defaultYear =
        editions.isEmpty ? '2026' : '${editions.first.date.year}';
    final year =
        years.contains(yearChoice.value) ? yearChoice.value! : defaultYear;

    void navigate(ChesscomArchiveView next, String? competition) {
      final params = {
        if (list && year != defaultYear) 'year': year,
        if (list && search.text.trim().isNotEmpty) 'q': search.text.trim(),
      };
      onLink(
        Uri(
          path: chesscomArchivePath(next, competition),
          queryParameters: params.isEmpty ? null : params,
        ).toString(),
      );
    }

    final edition =
        view == ChesscomArchiveView.edition
            ? editions.where((item) => item.id == location.detail).firstOrNull
            : null;
    final subtitle = switch (view) {
      ChesscomArchiveView.edition => switch (edition) {
        final edition? => _series(edition.series),
        null => null,
      },
      ChesscomArchiveView.player => 'Player earnings',
      _ => switch (series) {
        final series? => _series(series),
        null => null,
      },
    };

    // The archive's views, competition, year and search on one toolbar
    // row; the views alone where there is no list to filter.
    final filtering = list && archive != null;
    final field = Semantics(
      container: true,
      label: 'Search players or editions',
      child: DesktopSearchField(
        controller: search,
        focusNode: searchFocus,
        hintText: 'Search players or editions',
        inputFormatters: [LengthLimitingTextInputFormatter(100)],
        onChanged: (_) => limit.value = 20,
        onClear: () => limit.value = 20,
      ),
    );
    final competition = SizedBox(
      width: 220,
      child: FTheme(
        data: sitePageControlsTheme(context),
        child: Semantics(
          container: true,
          label: 'Competition',
          child: FSelect<String>(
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
        ),
      ),
    );
    final yearSelect = SizedBox(
      width: 150,
      child: FTheme(
        data: sitePageControlsTheme(context),
        child: Semantics(
          container: true,
          label: 'Year',
          child: FSelect<String>(
            key: ValueKey(years.length),
            initialValue: year,
            items: {
              for (final item in years)
                (item == 'all' ? 'Since 2026' : item): item,
            },
            onChange: (value) {
              yearChoice.value = value ?? defaultYear;
              limit.value = 20;
            },
          ),
        ),
      ),
    );

    final Widget body = switch (data) {
      AsyncValue(:final value?) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: PageGrid.space3,
        children: [
          if (value.fallback)
            Wrap(
              spacing: PageGrid.space3,
              runSpacing: PageGrid.space2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Some updates are unavailable. Latest saved result: ${_date(value.editions.first.date)}.',
                  style: kSiteBodyStyle(context),
                ),
                sitePagePill(
                  label: 'Retry',
                  icon: FIcons.refreshCw,
                  onPress: onRetry,
                ),
              ],
            ),
          switch (view) {
            ChesscomArchiveView.edition => _editionPage(context, edition),
            ChesscomArchiveView.player => _playerPage(
              context,
              chesscomEarnings(value.editions)[location.detail],
            ),
            _ => _ArchiveList(
              view: view,
              series: series,
              editions: value.editions,
              year: year,
              query: search.text.trim().toLowerCase(),
              limit: limit,
              metric: metric,
              navigate: navigate,
              onLink: onLink,
            ),
          },
        ],
      ),
      AsyncValue(hasError: true) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: sitePagePill(
          label: 'Retry loading the archive',
          icon: FIcons.refreshCw,
          onPress: onRetry,
        ),
      ),
      _ => Text('Loading the archive…', style: kSiteBodyStyle(context)),
    };

    return SitePageFrame(
      // The website's heading, verbatim.
      title: kChesscomEventsPage.title,
      subtitle: subtitle,
      scroll: scroll,
      resetKey: uri,
      tabs:
          (_) => SitePageTabs<ChesscomArchiveView>(
            tabs: const [
              DesktopSegmentedTab(
                value: ChesscomArchiveView.overview,
                label: 'Overview',
              ),
              DesktopSegmentedTab(
                value: ChesscomArchiveView.results,
                label: 'All results',
              ),
              DesktopSegmentedTab(
                value: ChesscomArchiveView.earnings,
                label: 'Player earnings',
              ),
            ],
            selected: view,
            onChanged: (tab) {
              if (tab != view) navigate(tab, list ? series : null);
            },
          ),
      toolbarRow: true,
      controls: filtering ? [competition, yearSelect] : const [],
      search: filtering ? field : null,
      searchFocus: filtering ? searchFocus : null,
      searchTooltip: 'Search players or editions',
      revealLabel: 'Show archive filters',
      body: body,
    );
  }

  Widget _editionPage(BuildContext context, ChesscomEdition? edition) {
    if (edition == null) return _missing(context, 'Edition unavailable');
    final sources = edition.sources.where((source) {
      final uri = Uri.tryParse(source);
      return uri?.scheme == 'https' &&
          const {'chess.com', 'www.chess.com'}.contains(uri?.host);
    });
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PageGrid.space3,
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
        _heading(context, edition.name, lead: true),
        Text(
          '${_date(edition.date)}${edition.dateVerified ? '' : ' · Date under review'}',
          style: kSiteBodyStyle(context),
        ),
        if (edition.partialAwards)
          Text(
            'Partial award record. The recipient list may be incomplete.',
            style: kSiteBodyStyle(context),
          ),
        if (edition.coverage case final coverage?)
          Text(coverage, style: kSiteBodyStyle(context)),
        if (edition.winningAward?.name ?? edition.resultWinner
            case final winner?)
          Text('Winner: $winner', style: kSiteBodyStyle(context)),
        _heading(context, 'Prize recipients'),
        if (edition.awards.isEmpty)
          Text('No monetary awards verified.', style: kSiteBodyStyle(context))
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
          _heading(context, 'Games'),
          _links([
            for (final archive in edition.games)
              SiteLink(
                label:
                    '${archive.name ?? 'ChessEver game archive'} · ${archive.count} games',
                href: archive.url,
              ),
          ], onLink),
        ],
        _heading(context, 'Sources'),
        if (sources.isEmpty)
          Text(
            'No official source link is available for this historical record.',
            style: kSiteBodyStyle(context),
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

  Widget _playerPage(BuildContext context, ChesscomEarnings? entry) {
    if (entry == null) return _missing(context, 'Player unavailable');
    final player = entry.player;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PageGrid.space3,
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
        _heading(context, '${player.displayName} prize money', lead: true),
        Text(player.ratingDetails, style: kSiteBodyStyle(context)),
        Text(
          '${_money(entry.cents)} · ${entry.editions.length} prize editions · ${entry.wins.length} wins',
          style: kSiteBodyStyle(context),
        ),
        Text(
          'Recorded awards across covered competitions.',
          style: kSiteBodyStyle(context),
        ),
        _heading(context, 'Prize history'),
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

  Widget _missing(BuildContext context, String title) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: PageGrid.space3,
    children: [
      _heading(context, title, lead: true),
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

/// A heading in the archive's body: the app's section style, a little
/// larger for the record a detail page is about ([lead]).
Widget _heading(BuildContext context, String text, {bool lead = false}) =>
    Padding(
      padding: const EdgeInsets.only(top: PageGrid.space3),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style:
              lead
                  ? PageTitleRow.sectionStyle
                      .copyWith(color: context.chessColors.foreground)
                      .copyWith(fontSize: 20)
                  : PageTitleRow.sectionStyle.copyWith(
                    color: context.chessColors.foreground,
                  ),
        ),
      ),
    );

enum _Metric { amount, wins, podiums }

class _ArchiveList extends StatelessWidget {
  const _ArchiveList({
    required this.view,
    required this.series,
    required this.editions,
    required this.year,
    required this.query,
    required this.limit,
    required this.metric,
    required this.navigate,
    required this.onLink,
  });

  final ChesscomArchiveView view;
  final String? series;
  final List<ChesscomEdition> editions;
  final String year;
  final String query;
  final ValueNotifier<int> limit;
  final ValueNotifier<_Metric> metric;
  final void Function(ChesscomArchiveView view, String? series) navigate;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final selected = [
      for (final edition in editions)
        if ((series == null || edition.series == series) &&
            (year == 'all' || '${edition.date.year}' == year))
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
    final overview = view == ChesscomArchiveView.overview;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: PageGrid.space3,
      children: [
        // On every view: it carries the note that reported awards do not
        // confirm payment, next to the money it qualifies.
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Text(
            kChesscomEventsPage.description,
            style: kSiteBodyStyle(
              context,
            ).copyWith(color: context.chessColors.secondary),
          ),
        ),
        Text(
          '${selected.length} recorded editions · ${players.length} prize recipients · '
          '${_money(players.values.fold(0, (total, row) => total + row.cents))} USD in documented awards',
          style: kSiteBodyStyle(context),
        ),
        if (overview && query.isEmpty) ...[
          _heading(context, 'Explore competitions'),
          _links([
            for (final entry in chesscomCompetitions.entries)
              SiteLink(
                label: entry.value,
                href: chesscomArchivePath(
                  ChesscomArchiveView.overview,
                  entry.key,
                ),
              ),
            if (series == null)
              const SiteLink(label: 'All ChessEver events', href: '/events'),
          ], onLink),
        ],
        if (view != ChesscomArchiveView.results) ...[
          Padding(
            padding: const EdgeInsets.only(top: PageGrid.space3),
            child: Wrap(
              spacing: PageGrid.space4,
              runSpacing: PageGrid.space2,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Player earnings',
                    style: PageTitleRow.sectionStyle.copyWith(
                      color: context.chessColors.foreground,
                    ),
                  ),
                ),
                DesktopSegmentedTabs<_Metric>(
                  tabs: const [
                    DesktopSegmentedTab(
                      value: _Metric.amount,
                      label: 'Prize money',
                    ),
                    DesktopSegmentedTab(value: _Metric.wins, label: 'Wins'),
                    DesktopSegmentedTab(
                      value: _Metric.podiums,
                      label: 'Podiums',
                    ),
                  ],
                  selected: metric.value,
                  onChanged: (sort) {
                    metric.value = sort;
                    limit.value = 20;
                  },
                ),
              ],
            ),
          ),
          if (leaders.isEmpty)
            Text(
              'No prize recipients in this selection.',
              style: kSiteBodyStyle(context),
            )
          else
            _earningsTable(leaders.take(overview ? 7 : limit.value).toList()),
          if (overview)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: sitePagePill(
                label: 'Full earnings list',
                icon: FIcons.arrowRight,
                onPress: () => navigate(ChesscomArchiveView.earnings, series),
              ),
            ),
        ],
        if (view != ChesscomArchiveView.earnings) ...[
          _heading(context, overview ? 'Recent results' : 'All results'),
          if (results.isEmpty)
            Text(
              'No matching editions. Try another player or clear your search.',
              style: kSiteBodyStyle(context),
            ),
          for (final edition in results.take(overview ? 5 : limit.value))
            _EditionResult(edition: edition, onLink: onLink),
          if (overview)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: sitePagePill(
                label: 'Full results list',
                icon: FIcons.arrowRight,
                onPress: () => navigate(ChesscomArchiveView.results, series),
              ),
            ),
        ],
        if (!overview &&
            (view == ChesscomArchiveView.earnings
                    ? leaders.length
                    : results.length) >
                limit.value)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: sitePagePill(
              label: 'Show more',
              icon: FIcons.chevronDown,
              onPress: () => limit.value += 20,
            ),
          ),
        _heading(context, 'Coverage & sources'),
        Text(
          'The archive records reported awards and fixed prizes calculated from official results and prize rules. '
          'Coverage starts in 2026. Recorded amounts are gross USD figures.',
          style: kSiteBodyStyle(context),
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
          style: kSiteBodyStyle(context),
        ),
        Text(
          'Independent coverage by ChessEver. Not affiliated with Chess.com.',
          style: kSiteBodyStyle(context),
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

/// One edition in a results list: its name, date, competition and winner,
/// and the link to its sources.
class _EditionResult extends StatelessWidget {
  const _EditionResult({required this.edition, required this.onLink});

  final ChesscomEdition edition;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: context.chessColors.divider),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: PageGrid.space1,
      children: [
        Semantics(
          header: true,
          child: Text(
            edition.name,
            style: TextStyle(
              color: context.chessColors.foreground,
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
        ),
        Text(
          [
            _date(edition.date),
            if (!edition.dateVerified) 'Date under review',
            _series(edition.series),
            if (edition.winningAward?.name ?? edition.resultWinner
                case final winner?)
              'Winner: $winner',
          ].join(' · '),
          style: TextStyle(
            color: context.chessColors.secondary,
            fontSize: 13,
            height: 1.5,
          ),
        ),
        _links([
          SiteLink(
            label: 'Sources and event details',
            href: chesscomEditionPath(edition.id),
          ),
        ], onLink),
      ],
    ),
  );
}
