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
  });

  final String title;
  final String summary;
  final List<SiteLink> links;
  final List<String> details;
  final String detailsLabel;
  final String? category;
}

final _directoryProvider = FutureProvider.autoDispose
    .family<List<_DirectoryRow>, SitePage>(
      (ref, page) => switch (page) {
        SitePage.chesscomEvents => _loadChesscomEvents(),
        SitePage.learn => _loadLearnGuides(),
        _ => Future.value(const []),
      },
    );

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
  return [
    for (final edition in editions)
      _DirectoryRow(
        edition['name'] as String,
        "${edition['date']}  ·  ${edition['series'].toString().replaceAll('-', ' ')}",
        [
          SiteLink(
            label: 'Sources and event details',
            href: '/events/chesscom/editions/${edition['id']}',
          ),
        ],
        details: [
          if (edition['coverageNote'] case final String note) note,
          for (final award
              in (edition['awards'] as List).cast<Map<String, dynamic>>())
            "${award['name']} · ${NumberFormat.simpleCurrency(name: award['currency'] as String, decimalDigits: 0).format(award['amount'])}",
        ],
        category: edition['series'].toString().replaceAll('-', ' '),
      ),
  ];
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
        final categories =
            rows.map((row) => row.category).whereType<String>().toSet();
        final filtered =
            rows
                .where(
                  (row) =>
                      (category.value == null ||
                          row.category == category.value) &&
                      '${row.title} ${row.summary}'.toLowerCase().contains(
                        query.value,
                      ),
                )
                .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 18,
          children: [
            if (page == SitePage.learn)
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
            FTheme(
              data: FThemes.zinc.dark,
              child: FTextField(
                hint: 'Search ${page.label}',
                onChange: (value) {
                  query.value = value.trim().toLowerCase();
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
                      label: choice ?? 'All',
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
            if (filtered.isEmpty)
              const Text('No results found.', style: kSiteBodyStyle),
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
          ],
        );
      },
    );
  }
}
