import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creators_data.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_controls.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/raster_country_flag.dart';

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
    final expanded = useState<Set<String>?>(null);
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
    final top = rows.fold<CreatorRow?>(null, (best, row) {
      final value = row.metrics[sort.value.metric]?.value;
      final bestValue = best?.metrics[sort.value.metric]?.value;
      return value != null && (bestValue == null || value > bestValue)
          ? row
          : best;
    });
    final topValue = top?.metrics[sort.value.metric]?.value;
    final tied =
        topValue == null
            ? 0
            : rows
                    .where(
                      (row) =>
                          row.metrics[sort.value.metric]?.value == topValue,
                    )
                    .length -
                1;
    final openRows = expanded.value ?? {if (rows.isNotEmpty) rows.first.path};
    void resetListing() {
      limit.value = 40;
      expanded.value = null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        _CreatorsHero(
          all: all.value,
          language: language.value,
          rows: result.hasValue ? rows.length : null,
          channels: result.valueOrNull?.linkedChannels,
          live: result.valueOrNull?.liveCount,
          top: top,
          tied: tied,
          metric: sort.value.metric,
        ),
        const SizedBox(height: 20),
        _CreatorFilters(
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
        if (!all.value) ...[
          const SizedBox(height: 8),
          const Text(
            'Active view excludes confirmed inactive creators. Creators with unknown activity remain visible.',
            style: _caption,
          ),
        ],
        const SizedBox(height: 14),
        const Text(
          'Avg. and Total audience use recorded YouTube subscribers and Twitch followers only. '
          'If a recorded primary account has no count, both derived figures stay unavailable. '
          'Select a numeric heading to sort and select it again to reverse. '
          'All columns remain available in the scrollable table on narrow screens.',
          style: _caption,
        ),
        const SizedBox(height: 16),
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
            onSort:
                (metric) =>
                    sort.value = (
                      metric: metric,
                      ascending:
                          metric == sort.value.metric && !sort.value.ascending,
                    ),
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

class _CreatorsHero extends HookWidget {
  const _CreatorsHero({
    required this.all,
    required this.language,
    required this.rows,
    required this.channels,
    required this.live,
    required this.top,
    required this.tied,
    required this.metric,
  });

  final bool all;
  final String language;
  final int? rows;
  final String? channels, live;
  final CreatorRow? top;
  final int tied;
  final CreatorMetric metric;

  @override
  Widget build(BuildContext context) {
    final details = useState(false);
    return LayoutBuilder(
      builder: (context, bounds) {
        final compact = bounds.maxWidth < 600;
        final heading =
            language == 'All languages' || language == 'Language unknown'
                ? 'Chess Creators'
                : '$language-speaking Chess Creators';
        return Container(
          padding: EdgeInsets.all(compact ? 16 : 28),
          decoration: BoxDecoration(
            border: Border.all(color: kDividerColor),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [kBackgroundColor, kBlack2Color],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: compact ? 10 : 16,
                children: [
                  Container(
                    width: compact ? 36 : 44,
                    height: compact ? 36 : 44,
                    decoration: BoxDecoration(
                      color: kPrimaryColor.withValues(alpha: .08),
                      border: Border.all(
                        color: kPrimaryColor.withValues(alpha: .32),
                      ),
                    ),
                    child: const Icon(
                      FIcons.video,
                      color: kPrimaryColor,
                      size: 26,
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CHESS VIDEOS & CHANNELS · ${all ? 'ALL CREATORS' : 'ACTIVE CREATORS'}',
                          style: const TextStyle(
                            color: kPrimaryColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Semantics(
                          header: true,
                          child: Text(
                            heading,
                            style: TextStyle(
                              color: kWhiteColor,
                              fontWeight: FontWeight.w700,
                              fontSize: (bounds.maxWidth * .04).clamp(
                                30.0,
                                48.0,
                              ),
                              height: 1.05,
                              letterSpacing: -1.2,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Explore chess creators and their verified channels. Compare available '
                          'YouTube subscribers, Twitch followers and FIDE classical ratings. '
                          'Browse recorded commentary languages where available; not every creator streams live.',
                          style: TextStyle(
                            fontSize: 16,
                            color: kWhiteColor70,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Creators appear here if they have a verified YouTube or Twitch channel linked to their ChessEver player profile.',
                          style: _caption,
                        ),
                        Semantics(
                          expanded: details.value,
                          child: DesktopKeyboardAction(
                            label: 'Methodology',
                            focusRingRadius: 0,
                            onPress: () => details.value = !details.value,
                            child: SizedBox(
                              height: 32,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                spacing: 6,
                                children: [
                                  const Text('Methodology', style: _caption),
                                  Icon(
                                    details.value ? FIcons.minus : FIcons.plus,
                                    size: 14,
                                    color: kWhiteColor70,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (details.value)
                          const Text(
                            'This is a selected directory, not a worldwide list. Languages describe recorded '
                            'commentary when available, not nationality. Audiences may overlap across channels and platforms.',
                            style: _caption,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if (rows != null) ...[
                const SizedBox(height: 18),
                Row(
                  spacing: 8,
                  children: [
                    Expanded(child: _Stat('Creators in this view', '$rows')),
                    Expanded(child: _Stat('Linked channels', channels ?? '–')),
                    Expanded(child: _Stat('Live now', live ?? '–')),
                  ],
                ),
              ],
              if (top case final leader?) ...[
                const SizedBox(height: 16),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: leader.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: kWhiteColor,
                        ),
                      ),
                      TextSpan(
                        text:
                            tied == 0
                                ? ' leads this view on ${metric.label} with '
                                : ' and $tied tied creator${tied == 1 ? '' : 's'} lead this view on ${metric.label} with ',
                      ),
                      TextSpan(
                        text: leader.metrics[metric]?.label,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: kWhiteColor,
                        ),
                      ),
                      const TextSpan(text: '.'),
                    ],
                  ),
                  style: const TextStyle(
                    fontSize: 14,
                    color: kWhiteColor70,
                    height: 1.5,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 64),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: kPopUpColor.withValues(alpha: .3),
      border: Border.all(color: kDividerColor),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(label.toUpperCase(), style: _label.copyWith(fontSize: 10)),
        Text(
          value,
          style: _tableNumber.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _CreatorFilters extends StatelessWidget {
  const _CreatorFilters({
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      const gap = 12.0;
      const activityWidth = 216.0;
      const liveWidth = 152.0;
      final width = bounds.maxWidth;
      final wide = width >= 1000;
      final pairFields = width >= 340;
      final languageWidth =
          wide
              ? 228.0
              : pairFields
              ? ((width - gap) * .58).floorToDouble()
              : width;
      final genderWidth =
          wide
              ? 132.0
              : pairFields
              ? width - gap - languageWidth
              : width;
      final searchWidth =
          wide
              ? width -
                  languageWidth -
                  genderWidth -
                  activityWidth -
                  liveWidth -
                  4 * gap
              : width;

      return Wrap(
        spacing: gap,
        runSpacing: gap,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          SizedBox(
            width: searchWidth,
            child: SiteWatchField(
              label: 'Search creators',
              child: FTextField(
                initialText: initialQuery,
                hint: 'Creator name',
                onChange: onSearch,
              ),
            ),
          ),
          SizedBox(
            width: languageWidth,
            child: SiteWatchField(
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
            ),
          ),
          SizedBox(
            width: genderWidth,
            child: SiteWatchField(
              label: 'Gender',
              child: FSelect<String>(
                initialValue: gender,
                items: const {
                  'All genders': 'all',
                  'Women': 'women',
                  'Men': 'men',
                },
                onChange: (value) {
                  if (value != null) onGender(value);
                },
              ),
            ),
          ),
          Container(
            width: activityWidth,
            height: 44,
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
          ),
          Container(
            width: liveWidth,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            height: 44,
            decoration: BoxDecoration(
              color:
                  liveFirst
                      ? kPrimaryColor.withValues(alpha: .1)
                      : kBlack2Color,
              border: Border.all(
                color: liveFirst ? kPrimaryColor : kDividerColor,
              ),
            ),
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
          ),
        ],
      );
    },
  );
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

class _CreatorTable extends HookWidget {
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
  Widget build(BuildContext context) {
    final controller = useScrollController();
    return LayoutBuilder(
      builder: (context, bounds) {
        const minimum = 1072.0;
        final width = math.max(bounds.maxWidth, minimum);
        final table = SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: kBlack3Color.withValues(alpha: .62),
                child: _tableLine(
                  rank: const Text('RANK', style: _label),
                  identity: const Text('CREATOR', style: _label),
                  metric:
                      (metric) => DesktopKeyboardAction(
                        onPress: () => onSort(metric),
                        focusRingRadius: 0,
                        label: 'Sort by ${metric.label}',
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            '${metric.label.toUpperCase()}${sort.metric == metric ? (sort.ascending ? ' ↑' : ' ↓') : ''}',
                            style: _label.copyWith(
                              color:
                                  sort.metric == metric
                                      ? kPrimaryColor
                                      : kWhiteColor70,
                            ),
                          ),
                        ),
                      ),
                  end: const Center(child: Text('EXPAND', style: _label)),
                  height: 58,
                ),
              ),
              for (final (index, row) in rows.indexed) ...[
                _tableLine(
                  rank: Text(
                    '${index + 1}',
                    style: _tableNumber.copyWith(color: kWhiteColor70),
                  ),
                  identity: _CreatorIdentity(row: row, onLink: onLink),
                  metric: (metric) {
                    final cell = row.metrics[metric];
                    final value = Text(
                      cell?.label ?? '–',
                      textAlign: TextAlign.end,
                      style: _tableNumber.copyWith(
                        color:
                            sort.metric == metric
                                ? kPrimaryColor
                                : kWhiteColor70,
                        fontSize: metric == CreatorMetric.rating ? 16 : 13,
                      ),
                    );
                    final description = cell?.description;
                    return description == null
                        ? value
                        : DesktopTooltip(message: description, child: value);
                  },
                  end: Center(
                    child: DesktopDialogIconButton(
                      icon:
                          expanded.contains(row.path)
                              ? FIcons.chevronUp
                              : FIcons.chevronDown,
                      onPress: () => onExpand(row),
                      tooltip:
                          '${expanded.contains(row.path) ? 'Collapse' : 'Expand'} accounts for ${row.name}',
                    ),
                  ),
                ),
                if (expanded.contains(row.path))
                  _AccountsPanel(row: row, filter: filter, onLink: onLink),
              ],
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No creators match these filters.',
                    style: _caption,
                  ),
                ),
            ],
          ),
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: kBackgroundColor,
            border: Border.all(color: kDividerColor),
          ),
          child: RawScrollbar(
            controller: controller,
            thumbVisibility: bounds.maxWidth < minimum,
            child: SingleChildScrollView(
              controller: controller,
              scrollDirection: Axis.horizontal,
              primary: false,
              child: table,
            ),
          ),
        );
      },
    );
  }

  Widget _tableLine({
    required Widget rank,
    required Widget identity,
    required Widget Function(CreatorMetric) metric,
    required Widget end,
    double height = 60,
  }) => Container(
    height: height,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: kDividerColor)),
    ),
    child: Row(
      spacing: 12,
      children: [
        SizedBox(
          width: 48,
          child: Align(alignment: Alignment.centerRight, child: rank),
        ),
        Expanded(child: identity),
        for (final key in CreatorMetric.values)
          SizedBox(width: key.width, child: metric(key)),
        SizedBox(width: 65, child: end),
      ],
    ),
  );
}

class _CreatorIdentity extends StatelessWidget {
  const _CreatorIdentity({required this.row, required this.onLink});
  final CreatorRow row;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 6,
    children: [
      if (row.country case final country?)
        if (row.countryRanking case final ranking?)
          DesktopTooltip(
            message: ranking.label,
            child: DesktopKeyboardAction(
              label: ranking.label,
              onPress: () => onLink(ranking.href),
              child: RasterCountryFlag(country, width: 20, height: 14),
            ),
          )
        else
          RasterCountryFlag(country, width: 20, height: 14),
      Flexible(
        child: DesktopKeyboardAction(
          label: 'View player profile for ${row.name}',
          focusRingRadius: 0,
          onPress: () => onLink(row.path),
          child: Text.rich(
            TextSpan(
              children: [
                if (row.title.isNotEmpty)
                  TextSpan(
                    text: '${row.title} ',
                    style: const TextStyle(color: kPrimaryColor),
                  ),
                TextSpan(text: row.name),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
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
              child: Text('*', style: TextStyle(color: kPrimaryColor)),
            ),
          ),
        ),
      for (final link in row.live.take(2))
        if (const {
          'youtube.com',
          'www.youtube.com',
          'youtu.be',
        }.contains(Uri.parse(link.href).host))
          DesktopDialogButton(
            label: 'YouTube',
            onPress: () => onLink(link.href),
            tooltip: link.label,
          )
        else
          DesktopDialogIconButton(
            icon: FIcons.tvMinimalPlay,
            onPress: () => onLink(link.href),
            tooltip: link.label,
            tone: DesktopDialogButtonTone.danger,
          ),
    ],
  );
}

class _AccountsPanel extends ConsumerWidget {
  const _AccountsPanel({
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
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      decoration: BoxDecoration(
        color: kBlack2Color.withValues(alpha: .55),
        border: const Border(bottom: BorderSide(color: kDividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          const Text('ACCOUNTS', style: _label),
          if (row.sharedNote case final note?) Text(note, style: _caption),
          if (result?.isLoading == true)
            const Text('Loading accounts…', style: _caption)
          else if (result?.hasError == true)
            DesktopDialogButton(
              label: 'Retry accounts',
              onPress: () => ref.invalidate(provider),
            )
          else if (accounts != null && accounts.links.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in accounts.links)
                  _CreatorAccountTile(account: item, onLink: onLink),
              ],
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

class _CreatorAccountTile extends StatelessWidget {
  const _CreatorAccountTile({required this.account, required this.onLink});

  final CreatorAccount account;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => DesktopTooltip(
    message: account.audience ?? '',
    maxWidth: 320,
    child: DesktopKeyboardAction(
      label: account.link.label,
      onPress: () => onLink(account.link.href),
      focusRingRadius: 0,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(border: Border.all(color: kDividerColor)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 3,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 5,
              children: [
                Flexible(
                  child: Text(
                    account.link.label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(FIcons.arrowUpRight, size: 13),
              ],
            ),
            if (account.observed case final observed?)
              Text(observed, style: _caption),
            if (account.shared case final shared?)
              Text(shared, style: _caption),
          ],
        ),
      ),
    ),
  );
}
