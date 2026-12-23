import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/site_pages/site_page_model.dart';
import 'package:chessever/desktop/site_pages/widgets/site_creators_data.dart';
import 'package:chessever/desktop/site_pages/widgets/site_page_frame.dart';
import 'package:chessever/desktop/site_pages/widgets/site_rich_text.dart';
import 'package:chessever/desktop/site_pages/widgets/site_watch_controls.dart';
import 'package:chessever/desktop/widgets/credited_player_portrait.dart';
import 'package:chessever/desktop/widgets/creator_channel_avatar.dart';
import 'package:chessever/desktop/widgets/desktop_dialog_button.dart';
import 'package:chessever/desktop/widgets/desktop_keyboard_action.dart';
import 'package:chessever/desktop/widgets/desktop_quick_list_toggles.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/desktop_tooltip.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/raster_country_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart'
    show getPlayerInitials;
import 'package:chessever/desktop/services/desktop_env.dart';

// Commentary cohorts offered by the public creator directory, until its list
// (which names every language it has) arrives.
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

TextStyle _caption(BuildContext context) =>
    TextStyle(color: context.chessColors.secondary, fontSize: 12, height: 1.55);
TextStyle _label(BuildContext context) => TextStyle(
  color: context.chessColors.secondary,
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
    this.tabs,
    this.scroll,
  });

  final Uri? location;
  final SiteHrefHandler onLink;
  final VoidCallback onOpenWebsite;

  /// The Watch tabs, on the title row.
  final WidgetBuilder? tabs;
  final ScrollController? scroll;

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
    // The header folds away while the list scrolls, so what it holds (the
    // typed search, the open filters) lives here.
    final searchText = useTextEditingController(text: initialQuery);
    final searchFocus = useFocusNode(debugLabel: 'creators-search');
    final details = useState(false);
    final query = useState(initialQuery);
    final expanded = useState(<String>{});
    final limit = useState(_kRowsPerPage);
    final filter = (
      language: language.value,
      gender: gender.value,
      all: all.value,
    );
    final provider = siteCreatorsData(filter);
    final result = ref.watch(provider);
    void retry() {
      ref.invalidate(siteCreatorsCatalog);
      ref.invalidate(siteCreatorsPage(filter));
    }

    // A new filter keeps the rows on screen, dimmed, until its own arrive.
    final shown = useRef<CreatorDirectoryData?>(null);
    if (result.valueOrNull case final loaded?) shown.value = loaded;
    // A failed refresh behind loaded rows keeps them; only a list that never
    // arrived shows the error.
    final directory =
        result.valueOrNull ?? (result.hasError ? null : shown.value);
    final failed = result.hasError && result.valueOrNull == null;
    final updating = result.valueOrNull == null && directory != null;
    final rows = [...searchCreators(directory?.rows ?? const [], query.value)]
      ..sort((a, b) {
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
      limit.value = _kRowsPerPage;
      expanded.value = <String>{};
    }

    final heading =
        language.value == 'All languages' ||
                language.value == 'Language unknown'
            ? 'Chess Creators'
            : '${language.value}-speaking Chess Creators';

    final filters = _CreatorFilters(
      search: searchText,
      searchFocus: searchFocus,
      showDetails: details.value,
      onToggleDetails: () => details.value = !details.value,
      sort: sort.value,
      onSort: changeSort,
      language: language.value,
      gender: gender.value,
      all: all.value,
      liveFirst: liveFirst.value,
      languages: [
        'All languages',
        ...?directory?.languages,
        if (directory?.languages == null) ..._languages.skip(1),
      ],
      onSearch: (value) {
        query.value = value.trim().characters.take(160).toString();
        limit.value = _kRowsPerPage;
      },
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
    );

    return SitePageFrame(
      title: heading,
      tabs: tabs,
      scroll: scroll,
      searchFocus: searchFocus,
      searchTooltip: 'Search creators',
      revealLabel: 'Show creator filters',
      controls: filters.controls(context),
      search: filters.searchField,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (details.value)
            Padding(
              padding: const EdgeInsets.only(bottom: PageGrid.space4),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 710),
                  child: Text(
                    'Creators have a verified YouTube or Twitch account linked to a player profile. The active list excludes only confirmed inactive creators. Languages describe recorded commentary.\n\n'
                    'Audience totals and averages use YouTube subscribers and Twitch followers. People can follow both. A missing count leaves the total and average unavailable. Shared channels count once in the directory total. Classical ratings come from FIDE.',
                    style: _caption(context),
                  ),
                ),
              ),
            ),
          if (failed)
            SiteWatchUnavailable(
              message: 'Creator profiles are temporarily unavailable.',
              onRetry: retry,
              onOpenWebsite: onOpenWebsite,
            )
          else if (directory == null)
            // The table's own layout, so nothing moves when the rows land.
            _CreatorTable(
              rows: const [],
              placeholders: 10,
              filter: filter,
              sort: sort.value,
              expanded: const {},
              onSort: changeSort,
              onExpand: (_) {},
              onLink: onLink,
            )
          else ...[
            AnimatedOpacity(
              opacity: updating ? .5 : 1,
              duration: const Duration(milliseconds: 150),
              child: _CreatorTable(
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
            ),
            if (rows.length > limit.value)
              Padding(
                padding: const EdgeInsets.only(top: PageGrid.space3),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: sitePagePill(
                    label: 'Show more',
                    icon: FIcons.chevronDown,
                    onPress: () => limit.value += _kRowsPerPage,
                  ),
                ),
              ),
            const SizedBox(height: PageGrid.space4),
            if (directory.partial)
              Text(
                'Some event coverage could not be loaded. Languages, audience counts and live actions may be unavailable.',
                style: _caption(context),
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
              style: _caption(context),
            ),
          ],
        ],
      ),
    );
  }
}

/// The directory's filters as controls of the page's one toolbar row:
/// language, gender, activity, Live first, the sort (when the table has no
/// sortable header) and the rankings' method, then search.
class _CreatorFilters {
  const _CreatorFilters({
    required this.search,
    required this.searchFocus,
    required this.showDetails,
    required this.onToggleDetails,
    required this.sort,
    required this.onSort,
    required this.language,
    required this.gender,
    required this.all,
    required this.liveFirst,
    required this.languages,
    required this.onSearch,
    required this.onLanguage,
    required this.onGender,
    required this.onActivity,
    required this.onLiveFirst,
  });

  final TextEditingController search;
  final FocusNode searchFocus;

  /// The rankings' method, shown above the list.
  final bool showDetails;
  final VoidCallback onToggleDetails;
  final ({CreatorMetric metric, bool ascending}) sort;
  final ValueChanged<CreatorMetric> onSort;
  final String language, gender;
  final bool all, liveFirst;

  /// The picker's languages, 'All languages' first.
  final List<String> languages;
  final ValueChanged<String> onSearch, onLanguage, onGender;
  final ValueChanged<bool> onActivity, onLiveFirst;

  Widget get searchField => Semantics(
    container: true,
    label: 'Search creators',
    child: DesktopSearchField(
      controller: search,
      focusNode: searchFocus,
      hintText: 'Search creators',
      inputFormatters: [LengthLimitingTextInputFormatter(160)],
      onChanged: onSearch,
      onClear: () => onSearch(''),
    ),
  );

  List<Widget> controls(BuildContext context) => [
    SizedBox(
      width: 190,
      child: FTheme(
        data: sitePageControlsTheme(context),
        child: Semantics(
          label: 'Commentary language',
          child: FSelect<String>.search(
            initialValue: language,
            items: {
              for (final item in {...languages, language}) item: item,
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
    ),
    SizedBox(
      width: 150,
      child: FTheme(
        data: sitePageControlsTheme(context),
        child: Semantics(
          label: 'Gender',
          child: FSelect<String>(
            initialValue: gender,
            items: const {'All genders': 'all', 'Women': 'women', 'Men': 'men'},
            onChange: (value) {
              if (value != null) onGender(value);
            },
          ),
        ),
      ),
    ),
    // Scrolls sideways on a row narrower than it (a phone).
    SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DesktopSegmentedTabs<bool>(
        tabs: const [
          DesktopSegmentedTab(value: false, label: 'Active creators'),
          DesktopSegmentedTab(value: true, label: 'All creators'),
        ],
        selected: all,
        onChanged: onActivity,
      ),
    ),
    DesktopLiveFirstButton(
      segment: true,
      pressed: liveFirst,
      onPress: () => onLiveFirst(!liveFirst),
      subject: 'creators',
      height: PageGrid.controlHeight,
    ),
    // The table sorts from its header on wide pages; narrower ones list
    // cards and sort here. The row is as wide as the table.
    Builder(
      builder:
          (context) =>
              PageToolbar.widthOf(context) >= _kCreatorTableMinWidth
                  ? const SizedBox.shrink()
                  : Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: PageGrid.space2,
                    children: [
                      SizedBox(
                        width: 170,
                        child: FTheme(
                          data: sitePageControlsTheme(context),
                          child: Semantics(
                            label: 'Sort by',
                            child: FSelect<CreatorMetric>(
                              initialValue: sort.metric,
                              items: {
                                for (final metric in CreatorMetric.values)
                                  metric.label: metric,
                              },
                              onChange: (key) {
                                if (key != null && key != sort.metric) {
                                  onSort(key);
                                }
                              },
                            ),
                          ),
                        ),
                      ),
                      DesktopSegmentIconButton(
                        icon:
                            sort.ascending ? FIcons.arrowUp : FIcons.arrowDown,
                        label:
                            sort.ascending
                                ? 'Sort descending'
                                : 'Sort ascending',
                        onPress: () => onSort(sort.metric),
                      ),
                    ],
                  ),
    ),
    DesktopSegmentIconButton(
      icon: showDetails ? FIcons.chevronUp : FIcons.info,
      label: 'About the rankings',
      toggle: true,
      selected: showDetails,
      onPress: onToggleDetails,
    ),
  ];
}

/// Below this width the table lists cards without a sortable header.
const double _kCreatorTableMinWidth = 980;

/// The table opens with the rows that fill a window and adds the others over
/// the next frames. All forty at once made one long frame.
const int _kRowsPerPage = 40;
const int _kRowsAtOnce = 12;
const int _kRowsPerFrame = 7;
const double _kRowHeight = 70;

/// Keeps [height] free and builds its content [frames] frames after it first
/// appears. Once built it stays built.
class _BuiltLater extends StatefulWidget {
  const _BuiltLater({
    super.key,
    required this.frames,
    required this.height,
    required this.builder,
  });

  final int frames;
  final double height;
  final WidgetBuilder builder;

  @override
  State<_BuiltLater> createState() => _BuiltLaterState();
}

class _BuiltLaterState extends State<_BuiltLater> {
  late int _left = widget.frames;

  @override
  void initState() {
    super.initState();
    if (_left > 0) _wait();
  }

  void _wait() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (--_left > 0) {
        WidgetsBinding.instance.scheduleFrame();
        _wait();
      } else {
        setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) =>
      _left > 0 ? SizedBox(height: widget.height) : widget.builder(context);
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
    this.placeholders = 0,
  });

  final List<CreatorRow> rows;

  /// Rows of grey bars shown in place of [rows] while the list loads.
  final int placeholders;
  final CreatorFilter filter;
  final ({CreatorMetric metric, bool ascending}) sort;
  final Set<String> expanded;
  final ValueChanged<CreatorMetric> onSort;
  final ValueChanged<CreatorRow> onExpand;
  final SiteHrefHandler onLink;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final compact = bounds.maxWidth < _kCreatorTableMinWidth;
      final growth = PageGrid.columnGrowth(
        bounds.maxWidth,
        CreatorMetric.values.fold(0, (sum, key) => sum + key.width),
        // The row's padding, rank, chevron and gaps.
        fixedWidth: 24 + 32 + 36 + 14.0 * (CreatorMetric.values.length + 2),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            DecoratedBox(
              decoration: BoxDecoration(
                color: context.chessColors.panel,
                borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
              ),
              child: _line(
                context,
                compact: false,
                growth: growth,
                rank: Text('#', style: _label(context)),
                identity: Text('Creator', style: _label(context)),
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
                              color: context.chessColors.accent,
                            ),
                          Flexible(
                            child: Text(
                              key.label,
                              textAlign: TextAlign.end,
                              style: _label(context).copyWith(
                                fontSize: 12,
                                letterSpacing: 0,
                                color:
                                    key == sort.metric
                                        ? context.chessColors.accent
                                        : context.chessColors.secondary,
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
          for (final (index, row) in rows.take(_kRowsAtOnce).indexed)
            ..._row(context, index, row, compact: compact, growth: growth),
          for (
            var start = _kRowsAtOnce;
            start < rows.length;
            start += _kRowsPerFrame
          )
            _BuiltLater(
              key: ValueKey(start),
              // Counted within each page: the first rows Show more adds are
              // there in the same frame, where the button was.
              frames: (start % _kRowsPerPage) ~/ _kRowsPerFrame,
              height:
                  _kRowHeight * math.min(_kRowsPerFrame, rows.length - start),
              builder:
                  (context) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (
                        var index = start;
                        index < math.min(start + _kRowsPerFrame, rows.length);
                        index++
                      )
                        ..._row(
                          context,
                          index,
                          rows[index],
                          compact: compact,
                          growth: growth,
                        ),
                    ],
                  ),
            ),
          for (var index = 0; index < placeholders; index++)
            _line(
              context,
              compact: compact,
              growth: growth,
              rank: const _Bar(width: 12, height: 10),
              identity: _IdentityPlaceholder(compact: compact, seed: index),
              metric:
                  (_) => const Align(
                    alignment: Alignment.centerRight,
                    child: _Bar(width: 52, height: 12),
                  ),
              end: const SizedBox.shrink(),
            ),
          if (rows.isEmpty && placeholders == 0)
            Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'No creators match these filters.',
                style: _caption(context),
              ),
            ),
        ],
      );
    },
  );

  List<Widget> _row(
    BuildContext context,
    int index,
    CreatorRow row, {
    required bool compact,
    required double growth,
  }) => [
    // The whole row opens the profile, as a Rankings row does; the
    // chevron, live and country links inside it keep their own.
    DesktopRankingsButton(
      onPress: () => onLink(row.path),
      borderRadius: BorderRadius.zero,
      child: _line(
        context,
        compact: compact,
        growth: growth,
        rank: Text(
          '${index + 1}',
          style: _tableNumber.copyWith(
            color: context.chessColors.secondary,
            fontSize: 12,
          ),
        ),
        identity: _CreatorIdentity(row: row, onLink: onLink, compact: compact),
        metric: (key) {
          final cell = row.metrics[key];
          final active = key == sort.metric;
          final value = Text(
            cell?.label ?? '–',
            textAlign: TextAlign.end,
            style: _tableNumber.copyWith(
              color:
                  active
                      ? context.chessColors.accent
                      : context.chessColors.secondary,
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
    ),
    if (expanded.contains(row.path))
      _AccountsPanel(
        row: row,
        filter: filter,
        onLink: onLink,
        compact: compact,
      ),
  ];

  Widget _line(
    BuildContext context, {
    required bool compact,
    required Widget rank,
    required Widget identity,
    required Widget Function(CreatorMetric) metric,
    required Widget end,
    bool header = false,
    required double growth,
  }) => Container(
    constraints: BoxConstraints(minHeight: header ? 44 : 70),
    padding: EdgeInsets.symmetric(
      horizontal: compact ? 0 : 12,
      vertical: header ? 0 : 10,
    ),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.chessColors.divider)),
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
            SizedBox(width: key.width * growth, child: metric(key)),
        SizedBox(width: 36, child: end),
      ],
    ),
  );
}

/// A grey block standing in for text, as the News list's placeholders.
class _Bar extends StatelessWidget {
  const _Bar({required this.width, required this.height});

  final double width, height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        borderRadius: BorderRadius.all(Radius.circular(3)),
      ),
    ),
  );
}

/// The identity cell's shape (portrait, name, title line) while loading.
class _IdentityPlaceholder extends StatelessWidget {
  const _IdentityPlaceholder({required this.compact, required this.seed});

  final bool compact;

  /// Varies the name widths, so the column does not read as one block.
  final int seed;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final size = compact ? 34.0 : 40.0;
      return ExcludeSemantics(
        child: Row(
          spacing: compact ? 8 : 12,
          children: [
            if (bounds.maxWidth >= (compact ? 140 : 175))
              SizedBox.square(
                dimension: size,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: context.chessColors.hover,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  FractionallySizedBox(
                    widthFactor: const [.42, .3, .5, .36, .26][seed % 5],
                    child: const _Bar(width: double.infinity, height: 13),
                  ),
                  const _Bar(width: 64, height: 10),
                ],
              ),
            ),
          ],
        ),
      );
    },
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
                        child: Semantics(
                          label: 'View player profile for ${row.name}',
                          child: ExcludeSemantics(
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
                      ),
                      if (row.sharedNote case final note?)
                        DesktopTooltip(
                          message: note,
                          maxWidth: 320,
                          child: Semantics(
                            label: note,
                            child: ExcludeSemantics(
                              child: Text('*', style: _caption(context)),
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
                            Text(row.title, style: _label(context)),
                          if (!narrow && ranking != null)
                            Text(
                              ranking.label
                                  .replaceFirst('Browse ', '')
                                  .replaceFirst(RegExp(r' players$'), ''),
                              style: _caption(context),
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
                                    Icon(
                                      FIcons.tvMinimalPlay,
                                      size: 14,
                                      color: context.chessColors.accent,
                                    ),
                                    Flexible(
                                      child: Text(
                                        Uri.parse(
                                              link.href,
                                            ).host.contains('twitch')
                                            ? 'Live on Twitch'
                                            : 'Live on YouTube',
                                        style: _caption(context).copyWith(
                                          color: context.chessColors.accent,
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

  @override
  Widget build(BuildContext context) {
    final id = row.path.split('/').last;
    final base = DesktopEnv.maybeGet('SUPABASE_URL') ?? '';
    final initials = ExcludeSemantics(
      child: Center(
        child: Text(getPlayerInitials(row.name), style: _label(context)),
      ),
    );

    final url =
        base.isEmpty || !RegExp(r'^\d{4,12}$').hasMatch(id)
            ? null
            : '$base/storage/v1/render/image/public/player-photos/fide/$id.jpg?width=88&height=88&resize=cover&quality=80';
    final photo = creatorPortraits[id];
    if (photo == null && reviewedYouTubePlayers.contains(id)) {
      return CreatorChannelAvatar(
        key: ValueKey(id),
        id: id,
        name: row.name,
        size: size,
        radius: size / 2,
        storageUrl: url,
        placeholder: DecoratedBox(
          decoration: BoxDecoration(
            color: context.chessColors.hover,
            shape: BoxShape.circle,
          ),
          child: initials,
        ),
        onLink: onLink,
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.chessColors.hover,
        shape: BoxShape.circle,
      ),
      child:
          photo != null
              ? CreditedPlayerPortrait(
                key: ValueKey(id),
                photo: photo,
                name: row.name,
                storageUrl: url,
                size: size,
                radius: size / 2,
                placeholder: initials,
                onLink: onLink,
              )
              : url == null
              ? initials
              : Image.network(
                url,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                frameBuilder:
                    (_, image, frame, _) =>
                        frame == null ? initials : ClipOval(child: image),
                errorBuilder: (_, _, _) => initials,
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
        color: context.chessColors.panel.withValues(alpha: .55),
        border: Border(bottom: BorderSide(color: context.chessColors.divider)),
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
                      Text(key.label, style: _caption(context)),
                      Text(row.metrics[key]?.label ?? '–', style: _tableNumber),
                    ],
                  ),
              ],
            ),
          if (row.sharedNote case final note?)
            Text(note, style: _caption(context)),
          if (result?.isLoading == true)
            Text('Loading accounts…', style: _caption(context))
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
            Text('Commentary languages · $languages', style: _caption(context)),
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
            Expanded(
              child: Text(
                'Linked accounts',
                style: TextStyle(
                  color: context.chessColors.secondary,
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
                    style: _caption(
                      context,
                    ).copyWith(color: context.chessColors.accent),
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
                            Icon(
                              FIcons.arrowUpRight,
                              size: 13,
                              color: context.chessColors.secondary,
                            ),
                          ],
                        ),
                        if (handle.isNotEmpty)
                          Text(
                            handle,
                            style: _caption(context),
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
            child: Text(account.observed!, style: _caption(context)),
          ),
        if (account.shared case final shared?)
          Text(shared, style: _caption(context)),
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
