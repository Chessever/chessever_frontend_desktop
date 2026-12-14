import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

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
    this.category,
  });

  final String title;
  final String summary;
  final List<SiteLink> links;
  final List<String> details;
  final String? category;
}

final _directoryProvider = FutureProvider.autoDispose<List<_DirectoryRow>>(
  (ref) => _loadLearnGuides(),
);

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
  const SitePublicDirectory({super.key, required this.onLink});

  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(_directoryProvider);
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
                onPress: () => ref.invalidate(_directoryProvider),
              ),
            ],
          ),
      data: (rows) {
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
            FTheme(
              data: FThemes.zinc.dark,
              child: FTextField(
                controller: search,
                label: const Text('Search features'),
                hint: 'Try Favorites, openings, PGN…',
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
                  label: 'Clear feature search',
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
            Text(
              '${filtered.length} ${filtered.length == 1 ? 'feature' : 'features'}',
              style: kSiteBodyStyle,
            ),
            if (filtered.isEmpty)
              const Text(
                'No features match your search.',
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
                        resolve: SitePage.learn.websiteUri.resolve,
                        onLink: onLink,
                      ),
                      if (row.details.isNotEmpty)
                        SiteFaqItem(
                          faq: SiteFaq('Written steps', [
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
