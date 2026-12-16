import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creator_portraits.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creators_data.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_controls.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart'
    show getPlayerInitials;
import 'package:chessever/desktop/services/desktop_env.dart';

// Commentary cohorts offered by the public creator directory.
const _languages = [
  'All languages',
  'Arabic',
  'Croatian',
  'Czech',
  'English',
  'French',
  'German',
  'Hebrew',
  'Hindi',
  'Italian',
  'Japanese',
  'Language unknown',
  'Persian',
  'Polish',
  'Portuguese',
  'Russian',
  'Spanish',
  'Tagalog',
  'Turkish',
  'Ukrainian',
];

const _caption = TextStyle(color: kWhiteColor70, fontSize: 12, height: 1.55);
const _label = TextStyle(
  color: kWhiteColor70,
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: .45,
);
const _tableNumber = TextStyle(
  fontFeatures: [FontFeature.tabularFigures()],
  fontSize: 13,
  fontWeight: FontWeight.w600,
);

class SiteCreatorsDirectory extends HookConsumerWidget {
  const SiteCreatorsDirectory({
    super.key,
    required this.onLink,
    required this.onOpenWebsite,
    this.location,
  });

  final Uri? location;
  final SiteHrefHandler onLink;
  final VoidCallback onOpenWebsite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final params = location?.queryParameters ?? const <String, String>{};
    final segments = location?.pathSegments ?? const <String>[];
    final slug = segments.elementAtOrNull(3);
    final initialLanguage =
        slug == null || slug.isEmpty
            ? 'All languages'
            : _languages.firstWhere(
              (value) => value.toLowerCase().replaceAll(' ', '-') == slug,
              orElse:
                  () => slug
                      .split('-')
                      .map((part) => part[0].toUpperCase() + part.substring(1))
                      .join(' '),
            );
    final language = useState(initialLanguage);
    final genderParam = params['gender'];
    final gender = useState(
      genderParam == 'women' || genderParam == 'men' ? genderParam! : 'all',
    );
    final all = useState(params['activity'] == 'all');
    final liveFirst = useState(params['live'] != '0');
    final sort = useState((
      metric:
          CreatorMetric.values.asNameMap()[params['metric']] ??
          CreatorMetric.average,
      ascending: params['asc'] == '1',
    ));
    final initialQuery = (params['q'] ?? '').characters.take(160).toString();
    final query = useState(initialQuery);
    final serverQuery = useState(initialQuery);
    final expanded = useState(<String>{});
    final limit = useState(40);
    final filter = (
      language: language.value,
      gender: gender.value,
      all: all.value,
    );
    useEffect(() {
      final timer = Timer(const Duration(milliseconds: 350), () {
        serverQuery.value = query.value.characters.take(160).toString();
        limit.value = 40;
      });
      return timer.cancel;
    }, [query.value]);
    final provider = siteCreatorsData((
      filter: filter,
      query: serverQuery.value,
    ));
    final result = ref.watch(provider);
    final rows = [...?result.valueOrNull?.rows]..sort((a, b) {
      if (liveFirst.value && a.live.isNotEmpty != b.live.isNotEmpty) {
        return a.live.isNotEmpty ? -1 : 1;
      }
      final key = sort.value.metric;
      final left = a.metrics[key]?.value;
      final right = b.metrics[key]?.value;
      if (left == null || right == null) {
        if (left != right) return left == null ? 1 : -1;
      } else {
        final order = left.compareTo(right);
        if (order != 0) return sort.value.ascending ? order : -order;
      }
      return a.name.compareTo(b.name);
    });
    final openRows = expanded.value;
    void changeSort(CreatorMetric metric) {
      sort.value = (
        metric: metric,
        ascending: metric == sort.value.metric && !sort.value.ascending,
      );
    }

    void resetListing() {
      limit.value = 40;
      expanded.value = <String>{};
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        _DirectoryHeading(language: language.value, data: result.valueOrNull),
        const SizedBox(height: 16),
        _CreatorFilters(
          sort: sort.value,
          onSort: changeSort,
          language: language.value,
          gender: gender.value,
          all: all.value,
          liveFirst: liveFirst.value,
          initialQuery: initialQuery,
          onSearch: (value) => query.value = value.trim(),
          onLanguage: (value) {
            if (location != null) {
              final languagePath =
                  value == 'All languages'
                      ? ''
                      : '/language/${value.toLowerCase().replaceAll(' ', '-')}';
              final filters = {
                if (query.value.isNotEmpty) 'q': query.value,
                if (gender.value != 'all') 'gender': gender.value,
                if (all.value) 'activity': 'all',
                if (!liveFirst.value) 'live': '0',
                if (sort.value.metric != CreatorMetric.average)
                  'metric': sort.value.metric.name,
                if (sort.value.ascending) 'asc': '1',
              };
              onLink(
                Uri(
                  path: '${SitePage.creators.path}$languagePath',
                  queryParameters: filters.isEmpty ? null : filters,
                ).toString(),
              );
            } else {
              language.value = value;
              resetListing();
            }
          },
          onGender: (value) {
            gender.value = value;
            resetListing();
          },
          onActivity: (value) {
            all.value = value;
            resetListing();
          },
          onLiveFirst: (value) => liveFirst.value = value,
        ),
        const SizedBox(height: 12),
        if (result.hasError)
          SiteWatchUnavailable(
            message: 'Creator profiles are temporarily unavailable.',
            onRetry: () => ref.invalidate(provider),
            onOpenWebsite: onOpenWebsite,
          )
        else if (result.isLoading)
          const Text('Loading creator profiles…', style: kSiteBodyStyle)
        else ...[
          _CreatorTable(
            rows: rows.take(limit.value).toList(),
            filter: filter,
            sort: sort.value,
            expanded: openRows,
            onSort: changeSort,
            onExpand: (row) {
              final next = {...openRows};
              if (!next.remove(row.path)) next.add(row.path);
              expanded.value = next;
            },
            onLink: onLink,
          ),
          if (rows.length > limit.value)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Align(
                alignment: Alignment.centerLeft,
                child: DesktopDialogButton(
                  label: 'Show more',
                  onPress: () => limit.value += 40,
                ),
              ),
            ),
          const SizedBox(height: 14),
          if (result.valueOrNull?.partial ?? false)
            const Text(
              'Some event coverage could not be loaded. Languages, audience counts and live actions may be unavailable.',
              style: _caption,
            ),
          SiteRichText(
            spans: const [
              SiteSpan(
                'Counts use the latest stored channel observation, may be rounded, '
                'and are not live viewer counts. Only fresh verified live sessions '
                'get a Watch action. A dash does not mean offline. Organizer and '
                'company streams remain in ',
              ),
              SiteSpan('Streams', href: '/watch'),
              SiteSpan('.'),
            ],
            onLink: onLink,
            style: _caption,
          ),
        ],
      ],
    );
  }
}

class _DirectoryHeading extends HookWidget {
  const _DirectoryHeading({required this.language, required this.data});
  final String language;
  final CreatorDirectoryData? data;

  @override
  Widget build(BuildContext context) {
    final details = useState(false);
    final heading =
        language == 'All languages' || language == 'Language unknown'
            ? 'Chess Creators'
            : '$language-speaking Chess Creators';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  heading,
                  style: const TextStyle(
                    fontSize: 30,
                    height: 1.15,
                    letterSpacing: -.8,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            DesktopDialogIconButton(
              icon: details.value ? FIcons.chevronUp : FIcons.info,
              tooltip: 'About the rankings',
              onPress: () => details.value = !details.value,
            ),
          ],
        ),
        if (data case final directory?) ...[
          const SizedBox(height: 6),
          Wrap(
            spacing: 18,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${directory.rows.length} ${directory.rows.length == 1 ? 'creator' : 'creators'}',
                style: _caption,
              ),
              if (directory.linkedChannels case final count?)
                Text(
                  '$count ${count == '1' ? 'channel' : 'channels'}',
                  style: _caption,
                ),
              if (directory.liveCount case final count? when count != '0')
                Text(
                  '$count live now',
                  style: _caption.copyWith(
                    color: kPrimaryColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ],
        if (details.value)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 710),
              child: const Text(
                'Creators have a verified YouTube or Twitch account linked to a player profile. The active list excludes only confirmed inactive creators. Languages describe recorded commentary.\n\n'
                'Audience totals and averages use YouTube subscribers and Twitch followers. People can follow both. A missing count leaves the total and average unavailable. Shared channels count once in the directory total. Classical ratings come from FIDE.',
                style: _caption,
              ),
            ),
          ),
      ],
    );
  }
}

class _CreatorFilters extends HookWidget {
  final ({CreatorMetric metric, bool ascending}) sort;
  final ValueChanged<CreatorMetric> onSort;
  const _CreatorFilters({
    required this.sort,
    required this.onSort,
    required this.language,
    required this.gender,
    required this.all,
    required this.liveFirst,
    required this.initialQuery,
    required this.onSearch,
    required this.onLanguage,
    required this.onGender,
    required this.onActivity,
    required this.onLiveFirst,
  });

  final String language, gender;
  final bool all, liveFirst;
  final String initialQuery;
  final ValueChanged<String> onSearch, onLanguage, onGender;
  final ValueChanged<bool> onActivity, onLiveFirst;

  @override
  Widget build(BuildContext context) {
    final showFilters = useState(false);
    final count =
        [
          language != 'All languages',
          gender != 'all',
          all,
        ].where((active) => active).length;
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 980;
        final field = Semantics(
          label: 'Search creators',
          child: FTextField(
            initialText: initialQuery,
            hint: 'Search creators',
            onChange: onSearch,
          ),
        );
        final languages = Semantics(
          label: 'Commentary language',
          child: FSelect<String>.search(
            initialValue: language,
            items: {
              for (final item in {..._languages, language}) item: item,
            },
            searchFieldProperties: const FSelectSearchFieldProperties(
              hint: 'Search languages',
            ),
            onChange: (value) {
              if (value != null) onLanguage(value);
            },
          ),
        );
        final genders = Semantics(
          label: 'Gender',
          child: FSelect<String>(
            initialValue: gender,
            items: const {'All genders': 'all', 'Women': 'women', 'Men': 'men'},
            onChange: (value) {
              if (value != null) onGender(value);
            },
          ),
        );
        final activity = Container(
          height: 40,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: kBlack2Color,
            border: Border.all(color: kDividerColor),
          ),
          child: Row(
            children: [
              for (final (label, option) in [
                ('Active creators', false),
                ('All creators', true),
              ])
                Expanded(
                  child: _CreatorChoice(
                    label: label,
                    selected: all == option,
                    onPress: () => onActivity(option),
                  ),
                ),
            ],
          ),
        );
        final live = SizedBox(
          width: 152,
          child: FSwitch(
            label: const Text(
              'Live first',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13),
            ),
            value: liveFirst,
            onChange: onLiveFirst,
          ),
        );
        if (wide) {
          return Row(
            spacing: 12,
            children: [
              Expanded(child: field),
              SizedBox(width: 190, child: languages),
              SizedBox(width: 144, child: genders),
              SizedBox(width: 230, child: activity),
              live,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            Row(
              spacing: 8,
              children: [
                Expanded(child: field),
                DesktopDialogButton(
                  label: count == 0 ? 'Filters' : 'Filters ($count)',
                  onPress: () => showFilters.value = !showFilters.value,
                ),
              ],
            ),
            if (showFilters.value) ...[
              if (bounds.maxWidth < 340) ...[
                languages,
                genders,
              ] else
                Row(
                  spacing: 8,
                  children: [
                    Expanded(flex: 6, child: languages),
                    Expanded(flex: 5, child: genders),
                  ],
                ),
              activity,
            ],
            if (bounds.maxWidth < 350)
              Align(alignment: Alignment.centerLeft, child: live),
            Row(
              spacing: 4,
              children: [
                if (bounds.maxWidth >= 350)
                  live
                else
                  const Text('Sort by', style: _caption),
                Expanded(
                  child: Semantics(
                    label: 'Sort by',
                    child: FSelect<CreatorMetric>(
                      initialValue: sort.metric,
                      items: {
                        for (final metric in CreatorMetric.values)
                          metric.label: metric,
                      },
                      onChange: (key) {
                        if (key != null && key != sort.metric) onSort(key);
                      },
                    ),
                  ),
                ),
                DesktopDialogIconButton(
                  icon: sort.ascending ? FIcons.arrowUp : FIcons.arrowDown,
                  tooltip:
                      sort.ascending ? 'Sort descending' : 'Sort ascending',
                  onPress: () => onSort(sort.metric),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _CreatorChoice extends StatelessWidget {
  const _CreatorChoice({
    required this.label,
    required this.selected,
    required this.onPress,
  });

  final String label;
  final bool selected;
  final VoidCallback onPress;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: DesktopKeyboardAction(
      label: label,
      onPress: onPress,
      focusRingRadius: 0,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? kPrimaryColor.withValues(alpha: .15) : null,
          border:
              selected
                  ? Border.all(color: kPrimaryColor.withValues(alpha: .5))
                  : null,
        ),
        child: Text(
          label,
          style: _label.copyWith(
            color: selected ? kPrimaryColor : kWhiteColor70,
          ),
        ),
      ),
    ),
  );
}

class _CreatorTable extends StatelessWidget {
  const _CreatorTable({
    required this.rows,
    required this.filter,
    required this.sort,
    required this.expanded,
    required this.onSort,
    required this.onExpand,
    required this.onLink,
  });

  final List<CreatorRow> rows;
  final CreatorFilter filter;
  final ({CreatorMetric metric, bool ascending}) sort;
  final Set<String> expanded;
  final ValueChanged<CreatorMetric> onSort;
  final ValueChanged<CreatorRow> onExpand;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final compact = bounds.maxWidth < 980;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            ColoredBox(
              color: kBlack2Color,
              child: _line(
                compact: false,
                rank: const Text('#', style: _label),
                identity: const Text('Creator', style: _label),
                metric:
                    (key) => DesktopKeyboardAction(
                      label: 'Sort by ${key.label}',
                      onPress: () => onSort(key),
                      focusRingRadius: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        spacing: 4,
                        children: [
                          if (key == sort.metric)
                            Icon(
                              sort.ascending
                                  ? FIcons.arrowUp
                                  : FIcons.arrowDown,
                              size: 13,
                              color: kPrimaryColor,
                            ),
                          Flexible(
                            child: Text(
                              key.label,
                              textAlign: TextAlign.end,
                              style: _label.copyWith(
                                fontSize: 12,
                                letterSpacing: 0,
                                color:
                                    key == sort.metric
                                        ? kPrimaryColor
                                        : kWhiteColor70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                end: const SizedBox.shrink(),
                header: true,
              ),
            ),
          for (final (index, row) in rows.indexed) ...[
            _line(
              compact: compact,
              rank: Text(
                '${index + 1}',
                style: _tableNumber.copyWith(
                  color: kWhiteColor70,
                  fontSize: 12,
                ),
              ),
              identity: _CreatorIdentity(
                row: row,
                onLink: onLink,
                compact: compact,
              ),
              metric: (key) {
                final cell = row.metrics[key];
                final active = key == sort.metric;
                final value = Text(
                  cell?.label ?? '–',
                  textAlign: TextAlign.end,
                  style: _tableNumber.copyWith(
                    color: active ? kPrimaryColor : kWhiteColor70,
                    fontSize: compact ? 13 : 14,
                  ),
                );
                // Align the whole tooltip. Its child can shrink to the text width.
                return Align(
                  alignment: Alignment.centerRight,
                  child: DesktopTooltip(
                    message: cell?.description ?? '',
                    child: value,
                  ),
                );
              },
              end: DesktopDialogIconButton(
                icon:
                    expanded.contains(row.path)
                        ? FIcons.chevronUp
                        : FIcons.chevronDown,
                onPress: () => onExpand(row),
                tooltip:
                    '${expanded.contains(row.path) ? 'Collapse' : 'Expand'} accounts for ${row.name}',
              ),
            ),
            if (expanded.contains(row.path))
              _AccountsPanel(
                row: row,
                filter: filter,
                onLink: onLink,
                compact: compact,
              ),
          ],
          if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text('No creators match these filters.', style: _caption),
            ),
        ],
      );
    },
  );

  Widget _line({
    required bool compact,
    required Widget rank,
    required Widget identity,
    required Widget Function(CreatorMetric) metric,
    required Widget end,
    bool header = false,
  }) => Container(
    constraints: BoxConstraints(minHeight: header ? 44 : 70),
    padding: EdgeInsets.symmetric(
      horizontal: compact ? 0 : 12,
      vertical: header ? 0 : 10,
    ),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: kDividerColor)),
    ),
    child: Row(
      spacing: compact ? 5 : 14,
      children: [
        SizedBox(width: compact ? 22 : 32, child: Center(child: rank)),
        Expanded(child: identity),
        if (compact)
          SizedBox(width: 70, child: metric(sort.metric))
        else
          for (final key in CreatorMetric.values)
            SizedBox(width: key.width, child: metric(key)),
        SizedBox(width: 36, child: end),
      ],
    ),
  );
}

class _CreatorIdentity extends StatelessWidget {
  const _CreatorIdentity({
    required this.row,
    required this.onLink,
    required this.compact,
  });
  final CreatorRow row;
  final SiteHrefHandler onLink;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final country = row.country;
    final ranking = row.countryRanking;
    final flag =
        country == null
            ? null
            : RasterCountryFlag(country, width: 18, height: 12);
    return LayoutBuilder(
      builder: (context, bounds) {
        final narrow = bounds.maxWidth < 225;
        final smallPhone = compact && bounds.maxWidth < 175;
        return Row(
          spacing:
              smallPhone
                  ? 5
                  : compact
                  ? 8
                  : 12,
          children: [
            if (bounds.maxWidth >= (compact ? 140 : 175))
              _Portrait(
                row: row,
                size:
                    smallPhone
                        ? 28
                        : compact
                        ? 34
                        : 40,
                onLink: onLink,
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    spacing: 5,
                    children: [
                      Flexible(
                        child: DesktopKeyboardAction(
                          label: 'View player profile for ${row.name}',
                          focusRingRadius: 0,
                          onPress: () => onLink(row.path),
                          child: Text(
                            row.name,
                            maxLines: compact ? 2 : 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: compact ? 14 : 16,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                      ),
                      if (row.sharedNote case final note?)
                        DesktopTooltip(
                          message: note,
                          maxWidth: 320,
                          child: Semantics(
                            label: note,
                            child: const ExcludeSemantics(
                              child: Text('*', style: _caption),
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (flag != null ||
                      row.title.isNotEmpty ||
                      row.live.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (flag != null)
                            if (ranking == null)
                              flag
                            else
                              DesktopTooltip(
                                message: ranking.label,
                                child: DesktopKeyboardAction(
                                  label: ranking.label,
                                  onPress: () => onLink(ranking.href),
                                  child: flag,
                                ),
                              ),
                          if (row.title.isNotEmpty)
                            Text(row.title, style: _label),
                          if (!narrow && ranking != null)
                            Text(
                              ranking.label
                                  .replaceFirst('Browse ', '')
                                  .replaceFirst(RegExp(r' players$'), ''),
                              style: _caption,
                            ),
                          for (final link in row.live.take(2))
                            DesktopTooltip(
                              message: link.label,
                              child: DesktopKeyboardAction(
                                label: link.label,
                                onPress: () => onLink(link.href),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 4,
                                  children: [
                                    const Icon(
                                      FIcons.tvMinimalPlay,
                                      size: 14,
                                      color: kPrimaryColor,
                                    ),
                                    Flexible(
                                      child: Text(
                                        Uri.parse(
                                              link.href,
                                            ).host.contains('twitch')
                                            ? 'Live on Twitch'
                                            : 'Live on YouTube',
                                        style: _caption.copyWith(
                                          color: kPrimaryColor,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Portrait extends StatelessWidget {
  const _Portrait({
    required this.row,
    required this.size,
    required this.onLink,
  });

  final CreatorRow row;
  final double size;
  final SiteHrefHandler onLink;

  void _showCredit(BuildContext context, CreatorPortrait photo) {
    unawaited(
      showFDialog<void>(
        context: context,
        builder: (ctx, _, animation) {
          void open(String href) {
            Navigator.of(ctx).pop();
            onLink(href);
          }

          return FTheme(
            data: FThemes.zinc.dark,
            child: FDialog(
              animation: animation,
              constraints: const BoxConstraints(maxWidth: 360),
              title: Row(
                children: [
                  Expanded(child: Text(row.name, textAlign: TextAlign.start)),
                  DesktopDialogIconButton(
                    icon: FIcons.x,
                    tooltip: 'Close photo credit',
                    onPress: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              body: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text('Photo by ${photo.credit}', textAlign: TextAlign.start),
                  if (photo.attribution case final details?) ...[
                    Text(
                      details.title,
                      style: _caption,
                      textAlign: TextAlign.start,
                    ),
                    Text(
                      'Cropped for display under ${details.license.label}.',
                      textAlign: TextAlign.start,
                      style: _caption,
                    ),
                  ],
                ],
              ),
              actions: [
                DesktopDialogButton(
                  label: 'Original photo',
                  icon: FIcons.arrowUpRight,
                  fillWidth: true,
                  onPress: () => open(photo.source),
                ),
                if (photo.attribution case final details?)
                  DesktopDialogButton(
                    label: details.license.label,
                    icon: FIcons.arrowUpRight,
                    fillWidth: true,
                    tone: DesktopDialogButtonTone.ghost,
                    onPress: () => open(details.license.url),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = row.path.split('/').last;
    final base = DesktopEnv.maybeGet('SUPABASE_URL') ?? '';
    final initials = ExcludeSemantics(
      child: Center(child: Text(getPlayerInitials(row.name), style: _label)),
    );

    Widget fallback() {
      final photo = creatorPortraits[id];
      if (photo == null) return initials;
      return Image.network(
        photo.thumbnail,
        fit: BoxFit.cover,
        alignment: photo.alignment,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => initials,
        frameBuilder: (_, image, frame, _) {
          if (frame == null) return initials;
          return DesktopTooltip(
            message: 'Photo: ${photo.credit}',
            child: DesktopKeyboardAction(
              label:
                  'Photo of ${row.name} by ${photo.credit}. View photo credit',
              onPress: () => _showCredit(context, photo),
              focusRingRadius: size / 2,
              child: ClipOval(
                child: Transform.scale(
                  scale: photo.zoom,
                  alignment: photo.alignment,
                  child: SizedBox.square(dimension: size, child: image),
                ),
              ),
            ),
          );
        },
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        color: kBlack3Color,
        shape: BoxShape.circle,
      ),
      child:
          base.isEmpty || !RegExp(r'^\d{4,12}$').hasMatch(id)
              ? fallback()
              : Image.network(
                '$base/storage/v1/render/image/public/player-photos/fide/$id.jpg?width=88&height=88&resize=cover&quality=80',
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                frameBuilder:
                    (_, image, frame, _) =>
                        frame == null ? initials : ClipOval(child: image),
                errorBuilder: (_, _, _) => fallback(),
              ),
    );
  }
}

class _AccountsPanel extends ConsumerWidget {
  final bool compact;
  const _AccountsPanel({
    required this.compact,
    required this.row,
    required this.filter,
    required this.onLink,
  });
  final CreatorRow row;
  final CreatorFilter filter;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = siteCreatorAccounts((
      filter: filter,
      name: row.name,
      path: row.path,
    ));
    final result = row.accounts == null ? ref.watch(provider) : null;
    final accounts = row.accounts ?? result?.valueOrNull;
    return Container(
      width: double.infinity,
      padding:
          compact
              ? const EdgeInsets.fromLTRB(12, 12, 12, 16)
              : const EdgeInsets.fromLTRB(58, 8, 24, 16),
      decoration: BoxDecoration(
        color: kBlack2Color.withValues(alpha: .55),
        border: const Border(bottom: BorderSide(color: kDividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (compact)
            _DetailGrid(
              metrics: true,
              children: [
                for (final key in CreatorMetric.values)
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(key.label, style: _caption),
                      Text(row.metrics[key]?.label ?? '–', style: _tableNumber),
                    ],
                  ),
              ],
            ),
          if (row.sharedNote case final note?) Text(note, style: _caption),
          if (result?.isLoading == true)
            const Text('Loading accounts…', style: _caption)
          else if (result?.hasError == true)
            DesktopDialogButton(
              label: 'Retry accounts',
              onPress: () => ref.invalidate(provider),
            )
          else if (accounts != null && accounts.links.isNotEmpty)
            _AccountLinks(
              key: ValueKey(row.path),
              links: accounts.links,
              onLink: onLink,
            )
          else
            DesktopDialogButton(
              label: 'View player profile',
              onPress: () => onLink(row.path),
            ),
          if (accounts?.languages case final languages?)
            Text('Commentary languages · $languages', style: _caption),
          if (accounts?.watch case final link?)
            DesktopDialogButton(
              label: link.label,
              onPress: () => onLink(link.href),
            ),
        ],
      ),
    );
  }
}

class _AccountLinks extends HookWidget {
  const _AccountLinks({super.key, required this.links, required this.onLink});

  final List<CreatorAccount> links;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    final showDates = useState(false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Linked accounts',
                style: TextStyle(
                  color: kWhiteColor70,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (links.any((link) => link.observed != null))
              DesktopKeyboardAction(
                onPress: () => showDates.value = !showDates.value,
                label:
                    showDates.value
                        ? 'Hide observation dates'
                        : 'Show observation dates',
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    showDates.value ? 'Hide dates' : 'Show dates',
                    style: _caption.copyWith(color: kPrimaryColor),
                  ),
                ),
              ),
          ],
        ),

        _DetailGrid(
          children: [
            for (final account in links)
              _CreatorAccountLink(
                account: account,
                showDate: showDates.value,
                onLink: onLink,
              ),
          ],
        ),
      ],
    );
  }
}

// Balance the rows so six accounts wrap to 3 + 3 instead of 5 + 1.
class _DetailGrid extends StatelessWidget {
  const _DetailGrid({required this.children, this.metrics = false});

  final List<Widget> children;
  final bool metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      const gap = 16.0;
      final minWidth =
          metrics
              ? 94.0
              : width < 420
              ? 124.0
              : 185.0;
      final capacity = ((width + gap) / (minWidth + gap)).floor().clamp(
        1,
        children.length,
      );
      final rows = (children.length / capacity).ceil();
      final columns = (children.length / rows).ceil();
      final tileWidth = ((width - gap * (columns - 1)) / columns).clamp(
        0.0,
        280.0,
      );
      return Wrap(
        spacing: gap,
        runSpacing: 8,
        children: [
          for (final child in children)
            SizedBox(width: tileWidth, child: child),
        ],
      );
    },
  );
}

class _CreatorAccountLink extends StatelessWidget {
  const _CreatorAccountLink({
    required this.account,
    required this.showDate,
    required this.onLink,
  });

  final CreatorAccount account;
  final bool showDate;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) {
    // The directory labels each link "Platform handle". Keep spaces in display names.
    final label = account.link.label;
    final separator = label.indexOf(' ');
    final platform = separator > 0 ? label.substring(0, separator) : label;
    final handle = separator > 0 ? label.substring(separator + 1).trim() : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DesktopTooltip(
          message: [
            label,
            if (account.audience case final audience?) audience,
          ].join('\n'),
          maxWidth: 320,
          child: DesktopKeyboardAction(
            label: label,
            onPress: () => onLink(account.link.href),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 9,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: _PlatformMark(platform),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 2,
                      children: [
                        Row(
                          spacing: 4,
                          children: [
                            Flexible(
                              child: Text(
                                platform == 'X' ? 'X (Twitter)' : platform,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.4,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            const Icon(
                              FIcons.arrowUpRight,
                              size: 13,
                              color: kWhiteColor70,
                            ),
                          ],
                        ),
                        if (handle.isNotEmpty)
                          Text(
                            handle,
                            style: _caption,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (showDate && account.observed != null)
          Padding(
            padding: const EdgeInsets.only(left: 27),
            child: Text(account.observed!, style: _caption),
          ),
        if (account.shared case final shared?) Text(shared, style: _caption),
      ],
    );
  }
}

class _PlatformMark extends StatelessWidget {
  const _PlatformMark(this.platform);
  final String platform;

  // Compact platform icons adapted from the directory’s StreamerPlatformIcon.
  static const _marks = {
    'YouTube':
        '<path fill="#ff3333" d="M23.5 6.2a3 3 0 0 0-2.1-2.1C19.5 3.6 12 3.6 12 3.6s-7.5 0-9.4.5A3 3 0 0 0 .5 6.2C0 8.1 0 12 0 12s0 3.9.5 5.8a3 3 0 0 0 2.1 2.1c1.9.5 9.4.5 9.4.5s7.5 0 9.4-.5a3 3 0 0 0 2.1-2.1C24 15.9 24 12 24 12s0-3.9-.5-5.8Z"/><path fill="#fff" d="M9.6 15.6V8.4l6.3 3.6z"/>',
    'Twitch':
        '<path fill="#b18bff" fill-rule="evenodd" d="M4 2H23v14l-6 6h-5l-3 2v-2H2V7l2-5Zm2 2v14h5v3l3-3h4l3-3V4H6Zm5 3h2v7h-2V7Zm6 0h2v7h-2V7Z"/>',
    'Instagram':
        '<g fill="none" stroke="#f178a4" stroke-width="2"><rect x="3" y="3" width="18" height="18" rx="5"/><circle cx="12" cy="12" r="4"/><circle cx="17.5" cy="6.5" r=".5"/></g>',
    'Kick':
        '<path fill="#53fc18" d="M3 2h6v7h3V6h3V2h6v7h-3v3h-3v3h3v3h3v4h-6v-4h-3v-3H9v7H3Z"/>',
    'X':
        '<path fill="#eee" fill-rule="evenodd" d="M18.9 2H22l-6.8 7.8L23.2 22h-6.3L12 14.6 5.5 22H2.3l7.4-8.5L1.8 2h6.5l4.5 6.7L18.9 2ZM17.8 20h1.7L7.3 4H5.5l12.3 16Z"/>',
    'TikTok':
        '<path fill="#eee" d="M14 2h4c0 3 2 5 5 5v4c-2 0-4-.7-5-2v8a7 7 0 1 1-7-7v4a3 3 0 1 0 3 3V2Z"/>',
    'Facebook':
        '<path fill="#599bff" d="M14 22v-9h3l.5-4H14V7c0-1 .5-2 2-2h2V1h-3c-4 0-6 2-6 6v2H6v4h3v9Z"/>',
  };

  @override
  Widget build(BuildContext context) {
    final mark = _marks[platform];
    if (mark == null) return const Icon(FIcons.link, size: 18);
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">$mark</svg>',
      width: 18,
      height: 18,
      excludeFromSemantics: true,
    );
  }
}
