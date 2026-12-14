import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/theme/app_theme.dart';

bool hasPublicSiteDirectory(SitePage page) => switch (page) {
  SitePage.chesscomEvents || SitePage.learn => true,
  _ => false,
};

class _DirectoryRow {
  const _DirectoryRow(
    this.title,
    this.summary,
    this.links, {
    this.details = const [],
    this.detailsLabel = 'Reported awards',
    this.category,
    this.awards = const [],
    this.partialAwards = false,
  });

  final String title;
  final String summary;
  final List<SiteLink> links;
  final List<String> details;
  final String detailsLabel;
  final String? category;
  final List<({String id, String name, num amount})> awards;
  final bool partialAwards;
}

final _directoryProvider = FutureProvider.autoDispose
    .family<List<_DirectoryRow>, SitePage>(
      (ref, page) => switch (page) {
        SitePage.chesscomEvents => _loadChesscomEvents(),
        SitePage.learn => _loadLearnGuides(),
        _ => Future.value(const []),
      },
    );

String _competitionName(String series) => switch (series) {
  'titled-tuesday' => 'Titled Tuesday',
  'thursday' => '3+0 Thursday',
  'freestyle-friday' => 'Freestyle Friday',
  'bullet-brawl' => 'Bullet Brawl',
  'chesscom-open' => 'Chess.com Open',
  _ => series.replaceAll('-', ' '),
};

Future<List<_DirectoryRow>> _loadChesscomEvents() async {
  final data =
      jsonDecode(
            await rootBundle.loadString(
              'assets/site_pages/chesscom_events.json',
            ),
          )
          as Map<String, dynamic>;
  final editions =
      (data['editions'] as List).cast<Map<String, dynamic>>()
        ..sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
  final dollars = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
  return editions.map((edition) {
    final category = _competitionName(edition['series'] as String);
    final awards = (edition['awards'] as List).cast<Map<String, dynamic>>();
    final winner =
        awards
            .where(
              (award) => award['place'] == 1 && award['category'] == 'placing',
            )
            .firstOrNull ??
        edition['resultWinner'] as Map<String, dynamic>?;
    final date = DateFormat.yMMMd().format(
      DateTime.parse(edition['date'] as String),
    );
    return _DirectoryRow(
      edition['name'] as String,
      [
        date,
        if (edition['dateVerified'] == false) 'Date under review',
        category,
        if (winner != null)
          'Winner: ${winner['name']}${winner['score'] == null ? '' : ' · ${winner['score']}'}'
        else if (awards.isEmpty)
          'Official report · cash unverified'
        else
          'Prize recipients documented',
      ].join(' · '),
      [
        SiteLink(
          label: 'Sources and event details',
          href: '/events/chesscom/editions/${edition['id']}',
        ),
      ],
      details: [
        if (edition['coverageNote'] case final String note) note,
        for (final award in awards)
          [
            award['name'],
            if (award['place'] case final int place)
              'Place $place'
            else if (award['category'] case final String kind)
              kind.replaceAll('-', ' '),
            dollars.format(award['amount']),
            if (award['awardBasis'] == 'schedule_derived_from_official_results')
              'Calculated from official results',
          ].join(' · '),
      ],
      category: category,
      awards: [
        for (final award in awards)
          (
            id: award['playerId'] as String,
            name: award['name'] as String,
            amount: award['amount'] as num,
          ),
      ],
      partialAwards: edition['coverage'] == 'partial-awards',
    );
  }).toList();
}

Future<List<_DirectoryRow>> _loadLearnGuides() async {
  final guides =
      (jsonDecode(
                await rootBundle.loadString(
                  'assets/site_pages/learn_guides.json',
                ),
              )
              as List)
          .cast<Map<String, dynamic>>();
  List<String> steps(List<dynamic> items) => [
    for (final (index, item) in items.indexed) '${index + 1}. $item',
  ];
  return [
    for (final guide in guides)
      _DirectoryRow(
        guide['title'] as String,
        guide['description'] as String,
        [SiteLink(label: 'Watch how it works', href: guide['video'] as String)],
        category: guide['category'] as String,
        detailsLabel: 'Written steps',
        details: [
          if (guide['stepGroups'] case final List groups)
            for (final group in groups.cast<Map<String, dynamic>>()) ...[
              group['title'] as String,
              ...steps(group['steps'] as List),
            ]
          else if (guide['routes'] case final List routes)
            for (final route in routes) '• $route'
          else
            ...steps(guide['steps'] as List),
          if (guide['note'] case final String note) note,
        ],
      ),
  ];
}

class SitePublicDirectory extends HookConsumerWidget {
  const SitePublicDirectory({
    super.key,
    required this.page,
    required this.onLink,
  });

  final SitePage page;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_directoryProvider(page));
    final query = useState('');
    final search = useTextEditingController();
    final category = useState<String?>(null);
    final limit = useState(20);
    return data.when(
      loading: () => const Text('Loading…', style: kSiteBodyStyle),
      error:
          (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              const Text(
                'This directory is temporarily unavailable.',
                style: kSiteBodyStyle,
              ),
              DesktopDialogButton(
                label: 'Retry',
                onPress: () => ref.invalidate(_directoryProvider(page)),
              ),
            ],
          ),
      data: (rows) {
        final learn = page == SitePage.learn;
        final categories =
            rows.map((row) => row.category).whereType<String>().toSet();
        final inCategory =
            rows
                .where(
                  (row) =>
                      category.value == null || row.category == category.value,
                )
                .toList();
        final filtered =
            query.value.isEmpty
                ? inCategory
                : inCategory.where((row) {
                  final searchable =
                      '${row.title} ${row.summary} ${row.details.join(' ')}';
                  return searchable.toLowerCase().contains(query.value);
                }).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (learn) ...[
              Center(
                child: Image.asset(
                  'assets/site_pages/learn-hero.jpg',
                  width: 180,
                  cacheWidth: 480,
                  cacheHeight: 958,
                  semanticLabel:
                      'ChessEver app with Favorites, Countrymen, events, and game boards',
                ),
              ),
              const SiteHeadingText(
                text: 'Learn one feature at a time.',
                level: 2,
              ),
              const Text(
                'Follow the written steps, then open the video when you want to see them in action.',
                style: kSiteBodyStyle,
              ),
            ],
            FTheme(
              data: FThemes.zinc.dark,
              child: FTextField(
                controller: search,
                label: Text(
                  learn ? 'Search features' : 'Search players or editions',
                ),
                hint:
                    learn
                        ? 'Try Favorites, openings, PGN…'
                        : 'Search players or editions…',
                onChange: (value) {
                  query.value = value.trim().toLowerCase();
                  limit.value = 20;
                },
              ),
            ),
            if (query.value.isNotEmpty)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: DesktopDialogButton(
                  label: learn ? 'Clear feature search' : 'Clear search',
                  onPress: () {
                    search.clear();
                    query.value = '';
                    limit.value = 20;
                  },
                ),
              ),
            if (categories.isNotEmpty)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final choice in [null, ...categories])
                    DesktopDialogButton(
                      label: choice ?? (learn ? 'All' : 'All competitions'),
                      tone:
                          choice == category.value
                              ? DesktopDialogButtonTone.primary
                              : DesktopDialogButtonTone.secondary,
                      onPress: () {
                        category.value = choice;
                        limit.value = 20;
                      },
                    ),
                ],
              ),
            if (learn)
              Text(
                '${filtered.length} ${filtered.length == 1 ? 'feature' : 'features'}',
                style: kSiteBodyStyle,
              )
            else ...[
              _ChesscomEarnings(
                editions: inCategory,
                query: query.value,
                onLink: onLink,
              ),
              const SiteHeadingText(text: 'All results', level: 2),
            ],
            if (filtered.isEmpty)
              Text(
                learn
                    ? 'No features match your search.'
                    : 'No matching editions. Try another player or clear your search.',
                style: kSiteBodyStyle,
              ),
            for (final row in filtered.take(limit.value))
              DecoratedBox(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: kDividerColor)),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 5,
                    children: [
                      SiteHeadingText(text: row.title, level: 3),
                      if (row.summary.isNotEmpty)
                        Text(row.summary, style: kSiteBodyStyle),
                      SiteInlineLinks(
                        links: row.links,
                        resolve: page.websiteUri.resolve,
                        onLink: onLink,
                      ),
                      if (row.details.isNotEmpty)
                        SiteFaqItem(
                          faq: SiteFaq(row.detailsLabel, [
                            SiteSpan(row.details.join('\n')),
                          ]),
                          onLink: onLink,
                        ),
                    ],
                  ),
                ),
              ),
            if (filtered.length > limit.value)
              DesktopDialogButton(
                label: 'Show more',
                onPress: () => limit.value += 20,
              ),
            if (!learn) ...[
              const SiteHeadingText(text: 'Coverage & sources', level: 2),
              const Text(
                'This archive includes reported awards and fixed prizes calculated from official results and the applicable prize rules. '
                'Historical collection starts in 2026 and the archive is still being filled in. Amounts are gross USD awards and do not confirm payment.',
                style: kSiteBodyStyle,
              ),
              SiteFaqItem(
                faq: const SiteFaq('How we count prizes', [
                  SiteSpan(
                    'Each monetary award is recorded against one player and edition. Category prizes contribute to earnings, but not event wins. '
                    'Wins and podiums refer to placing awards only. Participation is not inferred from prize recipients. '
                    'Missing editions and unreported awards are not treated as zero.',
                  ),
                ]),
                onLink: onLink,
              ),
              Text(
                '${inCategory.where((row) => row.partialAwards).length} selected editions have partial prize records. Official results and rules are linked where available.',
                style: kSiteBodyStyle,
              ),
              const Text(
                'Independent coverage by ChessEver. Not affiliated with Chess.com.',
                style: kSiteBodyStyle,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ChesscomEarnings extends StatelessWidget {
  const _ChesscomEarnings({
    required this.editions,
    required this.query,
    required this.onLink,
  });

  final List<_DirectoryRow> editions;
  final String query;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final recipients = <String, ({String name, num amount})>{};
    num total = 0;
    for (final award in editions.expand((row) => row.awards)) {
      total += award.amount;
      recipients.update(
        award.id,
        (entry) => (name: entry.name, amount: entry.amount + award.amount),
        ifAbsent: () => (name: award.name, amount: award.amount),
      );
    }
    final leaders =
        recipients.entries
            .where((entry) => entry.value.name.toLowerCase().contains(query))
            .toList()
          ..sort((a, b) {
            final order = b.value.amount.compareTo(a.value.amount);
            return order == 0 ? a.value.name.compareTo(b.value.name) : order;
          });
    final visible = leaders.take(7).toList();
    final dollars = NumberFormat.currency(symbol: '\$', decimalDigits: 2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Text(
          '${editions.length} recorded editions · ${recipients.length} prize recipients · '
          '${dollars.format(total)} USD in documented awards',
          style: kSiteBodyStyle,
        ),
        const SiteHeadingText(text: 'Player earnings'),
        if (visible.isEmpty)
          const Text(
            'No prize recipients in this selection.',
            style: kSiteBodyStyle,
          )
        else ...[
          SiteTableView(
            table: SiteTable(
              columns: const ['Rank', 'Player', 'Prize money'],
              rows: [
                for (final (i, entry) in visible.indexed)
                  [
                    '${i + 1}',
                    entry.value.name,
                    dollars.format(entry.value.amount),
                  ],
              ],
              cellSpans: {
                for (final (i, entry) in visible.indexed)
                  (i, 1): [
                    SiteSpan(
                      entry.value.name,
                      href:
                          '/events/chesscom/players/${Uri.encodeComponent(entry.key)}',
                    ),
                  ],
              },
            ),
            onLink: onLink,
          ),
          const Text(
            'Counts cover recorded prize editions only.',
            style: kSiteBodyStyle,
          ),
        ],
      ],
    );
  }
}
