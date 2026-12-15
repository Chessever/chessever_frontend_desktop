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
      final maximum = rows.fold<num>(
        0,
        (total, row) => math.max(total, row.metrics[sort.metric]?.value ?? 0),
      );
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
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${key.label}${key == sort.metric ? (sort.ascending ? ' ↑' : ' ↓') : ''}',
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
                final value = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      cell?.label ?? '–',
                      textAlign: TextAlign.end,
                      style: _tableNumber.copyWith(
                        color: active ? kPrimaryColor : kWhiteColor70,
                        fontSize: compact ? 13 : 14,
                      ),
                    ),
                    if (active &&
                        key != CreatorMetric.rating &&
                        maximum > 0 &&
                        cell?.value != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: FractionallySizedBox(
                          alignment: Alignment.centerRight,
                          widthFactor: (cell!.value! / maximum).clamp(0.0, 1.0),
                          child: Container(
                            height: 2,
                            color: kPrimaryColor.withValues(alpha: .65),
                          ),
                        ),
                      ),
                  ],
                );
                return cell?.description == null
                    ? value
                    : DesktopTooltip(message: cell!.description!, child: value);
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
        SizedBox(width: compact ? 22 : 32, child: rank),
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
        return Row(
          spacing: compact ? 8 : 12,
          children: [
            if (bounds.maxWidth >= 175)
              _Portrait(row: row, size: compact ? 34 : 40),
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
  const _Portrait({required this.row, required this.size});
  final CreatorRow row;
  final double size;

  @override
  Widget build(BuildContext context) {
    final id = row.path.split('/').last;
    final base = DesktopEnv.maybeGet('SUPABASE_URL') ?? '';
    final initials = Center(
      child: Text(getPlayerInitials(row.name), style: _label),
    );
    return ExcludeSemantics(
      child: ClipOval(
        child: Container(
          width: size,
          height: size,
          color: kBlack3Color,
          child:
              base.isEmpty || !RegExp(r'^\d{4,12}$').hasMatch(id)
                  ? initials
                  : Image.network(
                    '$base/storage/v1/render/image/public/player-photos/fide/$id.jpg?width=88&height=88&resize=cover&quality=80',
                    fit: BoxFit.cover,
                    frameBuilder:
                        (_, image, frame, _) =>
                            frame == null ? initials : image,
                    errorBuilder: (_, _, _) => initials,
                  ),
        ),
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
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
      decoration: BoxDecoration(
        color: kBlack2Color.withValues(alpha: .55),
        border: const Border(bottom: BorderSide(color: kDividerColor)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (compact)
            Wrap(
              spacing: 20,
              runSpacing: 10,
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
