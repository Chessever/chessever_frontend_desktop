import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart' show FIcons;
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_blocks.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_pill_button.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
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

/// The Learn page's feature guides: the app's search field and segmented
/// tabs over a list of cards, on the page's reading column.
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
      loading: () => Text('Loading…', style: kSiteBodyStyle(context)),
      error:
          (_, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: PageGrid.space3,
            children: [
              Text(
                'This directory is temporarily unavailable.',
                style: kSiteBodyStyle(context),
              ),
              _DirectoryPill(
                label: 'Retry',
                icon: FIcons.refreshCw,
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
            const SizedBox(height: PageGrid.space8),
            const SiteHeadingText(
              text: 'Learn one feature at a time.',
              level: 2,
            ),
            const SizedBox(height: PageGrid.space3),
            Text(
              'Follow the written steps, then open the video when you want to see them in action.',
              style: kSiteBodyStyle(context),
            ),
            const SizedBox(height: PageGrid.space5),
            Semantics(
              label: 'Search features',
              textField: true,
              child: DesktopSearchField(
                controller: search,
                hintText: 'Try Favorites, openings, PGN…',
                onChanged: (value) {
                  query.value = value.trim().toLowerCase();
                  limit.value = 20;
                },
                onClear: () {
                  search.clear();
                  query.value = '';
                  limit.value = 20;
                },
              ),
            ),
            if (categories.isNotEmpty) ...[
              const SizedBox(height: PageGrid.space3),
              LayoutBuilder(
                builder:
                    (context, constraints) => Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: DesktopSegmentedTabs<String?>(
                        // Narrow columns flow the categories onto a second
                        // line instead of squeezing them.
                        wrap: constraints.maxWidth < 560,
                        tabs: [
                          for (final choice in [null, ...categories])
                            DesktopSegmentedTab(
                              value: choice,
                              label: choice ?? 'All',
                            ),
                        ],
                        selected: category.value,
                        onChanged: (choice) {
                          category.value = choice;
                          limit.value = 20;
                        },
                      ),
                    ),
              ),
            ],
            const SizedBox(height: PageGrid.space5),
            Text(
              '${filtered.length} ${filtered.length == 1 ? 'feature' : 'features'}',
              style: PageTitleRow.subtitleStyle.copyWith(
                color: context.chessColors.secondary,
              ),
            ),
            const SizedBox(height: PageGrid.space3),
            if (filtered.isEmpty)
              Text(
                'No features match your search.',
                style: kSiteBodyStyle(context),
              ),
            for (final (index, row) in filtered.take(limit.value).indexed) ...[
              if (index > 0) const SizedBox(height: PageGrid.space3),
              _GuideCard(row: row, onLink: onLink),
            ],
            if (filtered.length > limit.value) ...[
              const SizedBox(height: PageGrid.space4),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _DirectoryPill(
                  label: 'Show more',
                  icon: FIcons.chevronDown,
                  onPress: () => limit.value += 20,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// One feature guide on the app's card: its name, what it does, the video,
/// and the written steps folded underneath.
class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.row, required this.onLink});

  final _DirectoryRow row;
  final SiteHrefHandler onLink;

  /// The text's inset inside the card. The steps' own row pads its title
  /// by 14, so it takes the rest to start on the same edge.
  static const double _pad = PageGrid.space4;
  static const double _stepsPad = _pad - 14;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.chessColors.panel,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: context.chessColors.divider),
    ),
    child: Padding(
      padding: EdgeInsets.only(
        top: PageGrid.space4,
        bottom: row.details.isEmpty ? PageGrid.space3 : PageGrid.space1,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: PageGrid.space1,
              children: [
                SiteHeadingText(text: row.title, level: 3),
                if (row.summary.isNotEmpty)
                  Text(
                    row.summary,
                    style: kSiteBodyStyle(
                      context,
                    ).copyWith(color: context.chessColors.secondary),
                  ),
                SiteInlineLinks(
                  links: row.links,
                  resolve: SitePage.learn.websiteUri.resolve,
                  onLink: onLink,
                ),
              ],
            ),
          ),
          if (row.details.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _stepsPad),
              child: SiteFaqItem(
                faq: SiteFaq('Written steps', [
                  SiteSpan(row.details.join('\n')),
                ]),
                onLink: onLink,
              ),
            ),
        ],
      ),
    ),
  );
}

/// The app's toolbar pill, pressable from the keyboard and screen readers.
class _DirectoryPill extends StatelessWidget {
  const _DirectoryPill({
    required this.label,
    required this.icon,
    required this.onPress,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: label,
    onTap: onPress,
    excludeSemantics: true,
    child: DesktopKeyboardAction(
      focusRingRadius: 8,
      onPress: onPress,
      child: DesktopToolbarPillButton(
        label: label,
        icon: icon,
        height: 38,
        onPress: onPress,
      ),
    ),
  );
}
