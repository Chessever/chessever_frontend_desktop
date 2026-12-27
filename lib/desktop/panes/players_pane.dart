import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'package:chessever/desktop/services/desktop_web_link_launcher.dart';
import 'package:chessever/web/web_analytics.dart';
import 'package:chessever/desktop/events/phone_event_header.dart';
import 'package:chessever/desktop/news/news_cover.dart';
import 'package:chessever/desktop/news/news_links.dart';
import 'package:chessever/desktop/panes/countrymen_pane.dart';
import 'package:chessever/desktop/share/share_poster.dart' show sharePosterName;
import 'package:chessever/desktop/services/chesscom_archive.dart';
import 'package:chessever/desktop/services/chesscom_archive_feed.dart';
import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/shell/compact_web_layout.dart';
import 'package:chessever/desktop/shell/phone_web_home.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_scroll_controller.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_segmented_tabs.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/desktop_toolbar_metrics.dart';
import 'package:chessever/desktop/widgets/fide_photo_rendition.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/desktop/widgets/page_scaffold.dart';
import 'package:chessever/desktop/widgets/spring_scroll_physics.dart';
import 'package:chessever/desktop/widgets/tempo_icon.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/services/fide_photo_service.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:chessever/widgets/player_initials_avatar.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/rankings/rankings_frame_native.dart'
    if (dart.library.js_interop) 'package:chessever/desktop/rankings/rankings_frame_web.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';

part '../rankings/rankings_country_details.dart';
part '../rankings/rankings_country_news.dart';
part '../rankings/rankings_layout.dart';
part '../rankings/rankings_memorial.dart';
part '../rankings/rankings_prize_money.dart';

typedef _Navigate = void Function(RankingsLocation);

class RankingsPane extends ConsumerWidget {
  const RankingsPane({required this.tabId, super.key});

  final String tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final location =
        ref.watch(
          rankingsLocationByTabProvider.select((locations) => locations[tabId]),
        ) ??
        rankingsHome;
    final container = ProviderScope.containerOf(context, listen: false);
    void navigate(RankingsLocation next) {
      if (next != location && next.page != RankingsPage.countryGames) {
        WebEvent.rankingFilter.track(WebPlacement.player);
      }
      setRankingsLocation(container, tabId, next);
    }

    final phone = isCompactWebLayout(context);
    final focus = rankingsFocusProvider((tabId, location.page));
    final focused = phone && location.page.isHistory && ref.watch(focus);
    final content = switch (location.page) {
      RankingsPage.hub => _RankingsHub(
        anchor: location.anchor,
        navigate: navigate,
      ),
      RankingsPage.players => _CategoryDirectory(navigate: navigate),
      RankingsPage.category => _CategoryPage(
        location: location,
        navigate: navigate,
      ),
      RankingsPage.federations => _FederationDirectory(navigate: navigate),
      RankingsPage.timeMachine || RankingsPage.game => RankingsFrame(
        location: location,
        light: context.chessColors.isLight,
        navigate: navigate,
        onFocus: (on) {
          if (phone) ref.read(focus.notifier).state = on;
        },
      ),
      RankingsPage.memorial => _MemorialPage(navigate: navigate),
      RankingsPage.country ||
      RankingsPage.countryNews ||
      RankingsPage
          .countryGames => _CountryPage(location: location, navigate: navigate),
    };
    return ColoredBox(
      color: context.chessColors.background,
      child: Column(
        children: [
          if (phone && !focused)
            _PhoneRankingBar(
              page: location.page,
              navigate: navigate,
              onBack:
                  PhoneWebActions.maybeOf(context)?.onBack ??
                  () => ref.read(desktopTabsProvider.notifier).showHome(),
            )
          else if (!phone && location.page.isHistory)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: _HistoryBreadcrumbs(
                  page: location.page,
                  navigate: navigate,
                ),
              ),
            ),
          // Keep the loaded rows and search when the phone bar comes and goes.
          Expanded(key: const ValueKey('rankings-content'), child: content),
        ],
      ),
    );
  }
}

class _RankingsHub extends HookWidget {
  const _RankingsHub({required this.anchor, required this.navigate});

  final String? anchor;
  final _Navigate navigate;

  @override
  Widget build(BuildContext context) {
    final players = useMemoized(GlobalKey.new);
    final federations = useMemoized(GlobalKey.new);
    final scroll = useDesktopScrollController();

    void goTo(String section) {
      final target =
          (section == 'players' ? players : federations).currentContext;
      if (target != null) Scrollable.ensureVisible(target);
    }

    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (anchor != null) {
          goTo(anchor!);
        } else if (scroll.hasClients) {
          scroll.jumpTo(0);
        }
      });
      return null;
    }, [anchor]);

    final phone = isCompactWebLayout(context);
    final section = anchor ?? 'players';
    void showFederations() =>
        navigate(rankingsLocation(RankingsPage.federations));

    void choose(String next) {
      // The preview can already fit on screen. Open the full standings from
      // the desktop tab and keep section jumps for phone links and anchors.
      if (next == 'federations') {
        showFederations();
        return;
      }
      if (next == 'time-machine') {
        navigate(rankingsLocation(RankingsPage.timeMachine));
        return;
      }
      if (next == 'memorial') {
        navigate(rankingsLocation(RankingsPage.memorial));
        return;
      }
      navigate(rankingsLocation(RankingsPage.hub, anchor: next));
      goTo(next);
    }

    return _RankingPageFrame(
      header: (
        title: 'Rankings',
        subtitle: null,
        leading: null,
        trail: const [],
        tabs:
            (_) => DesktopSegmentedTabs<String>(
              tabs: const [
                DesktopSegmentedTab(value: 'players', label: 'Player rankings'),
                DesktopSegmentedTab(
                  value: 'federations',
                  label: 'Federation rankings',
                ),
                DesktopSegmentedTab(
                  value: 'time-machine',
                  label: 'Time Machine',
                ),
                DesktopSegmentedTab(value: 'memorial', label: 'Memorial'),
              ],
              selected: section,
              onChanged: choose,
            ),
      ),
      search: phone ? null : _RankingsSearch(navigate: navigate),
      child: Builder(
        // Under the page scaffold, so PageInset is the page's.
        builder:
            (context) => DesktopScrollHost(
              child: SingleChildScrollView(
                controller: scroll,
                physics: const DesktopScrollPhysics(),
                padding: _pageInsets(
                  context,
                  bottom: phone ? 0 : PageGrid.space6,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (phone) ...[
                      _RankingsSearch(navigate: navigate),
                      const SizedBox(height: 20),
                      Row(
                        spacing: 4,
                        children: [
                          for (final (next, label, flex) in const [
                            ('players', 'Players', 7),
                            ('federations', 'Countries', 9),
                            ('time-machine', 'Time Machine', 12),
                            ('memorial', 'Memorial', 9),
                          ])
                            Expanded(
                              flex: flex,
                              child: _Action(
                                label,
                                () {
                                  if (next == 'federations') {
                                    navigate(
                                      rankingsLocation(
                                        RankingsPage.hub,
                                        anchor: next,
                                      ),
                                    );
                                    goTo(next);
                                  } else {
                                    choose(next);
                                  }
                                },
                                selected: next == section,
                                compact: true,
                                segment: true,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 26),
                    ],
                    _PageContent(
                      child: _SectionHeading(
                        key: players,
                        title: 'Player rankings',
                        action: _Action(
                          'All player lists',
                          () =>
                              navigate(rankingsLocation(RankingsPage.players)),
                          link: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: PageGrid.space4),
                    _RankingGrid(
                      columns: 3,
                      breakpoint: 930,
                      narrowColumns: 2,
                      gap: PageGrid.space3,
                      children: [
                        for (final list in RankingList.values)
                          _RankingPreview(list: list, navigate: navigate),
                      ],
                    ),
                    const SizedBox(height: PageGrid.space8),
                    _SectionHeading(
                      key: federations,
                      title: 'Federation rankings',
                      action: _Action(
                        'All countries',
                        showFederations,
                        link: true,
                      ),
                    ),
                    const SizedBox(height: PageGrid.space4),
                    _FederationPreview(navigate: navigate),
                    const SizedBox(height: PageGrid.space3),
                    Wrap(
                      spacing: PageGrid.space2,
                      runSpacing: PageGrid.space2,
                      children: [
                        _Action('Browse every federation', showFederations),
                        _Action(
                          'Browse player rankings',
                          () =>
                              navigate(rankingsLocation(RankingsPage.players)),
                        ),
                      ],
                    ),
                    if (phone) _rankingSearchClearance,
                  ],
                ),
              ),
            ),
      ),
    );
  }
}

class _RankingsSearch extends HookConsumerWidget {
  const _RankingsSearch({
    required this.navigate,
    this.includeFederations = true,
  });

  final bool includeFederations;

  final _Navigate navigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
    final focus = useFocusNode(debugLabel: 'rankings-search');
    final input = useListenable(controller).text.trim();
    final debounced = useState('');
    final query = input == debounced.value ? input : '';
    useEffect(() {
      final timer = Timer(const Duration(milliseconds: 250), () {
        debounced.value = input;
      });
      return timer.cancel;
    }, [input]);
    final playerResults =
        query.length >= 3
            ? ref.watch(rankingSearchProvider(query))
            : const AsyncData(<RankedPlayer>[]);
    final federations =
        includeFederations && input.length >= 2
            ? ref.watch(rankedFederationsProvider).valueOrNull
            : null;
    final needle = input.toLowerCase();
    final matchingFederations =
        federations
            ?.where(
              (value) =>
                  value.name.toLowerCase().contains(needle) ||
                  value.code.toLowerCase().startsWith(needle),
            )
            .take(5) ??
        const <RankedFederation>[];

    final phone = isCompactWebLayout(context);
    final field = DesktopSearchField(
      controller: controller,
      focusNode: focus,
      onChanged: (_) {},
      hintText:
          includeFederations
              ? 'Player, FIDE ID or federation'
              : 'Search by player name or FIDE ID',
    );
    final open = matchingFederations.isNotEmpty || query.length >= 3;
    final results = _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final federation in matchingFederations)
            _FederationRow(federation, navigate, showRank: false),
          playerResults.when(
            data:
                (players) =>
                    players.isEmpty && matchingFederations.isEmpty
                        ? const _Message('No matching players or federations.')
                        : Column(
                          children: [
                            for (final player in players)
                              _PlayerRow(player, RankingList.classical),
                          ],
                        ),
            loading: () => const _Loading(),
            error:
                (_, _) => _Message(
                  'Could not search players.',
                  action: _Action(
                    'Retry',
                    () => ref.invalidate(rankingSearchProvider(query)),
                  ),
                ),
          ),
        ],
      ),
    );

    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [field, if (open) SizedBox(width: 420, child: results)],
      );
    }
    // On the toolbar row the matches float under the field, over the page.
    return _FloatingResults(
      open: open,
      input: input,
      field: field,
      fieldFocus: focus,
      results: results,
    );
  }
}

/// A toolbar search field whose results float below it, end-aligned with
/// the field (which ends on the page grid's end edge), until the reader
/// clicks elsewhere, moves keyboard focus out of the field and its results,
/// presses Escape in the results, or clears the field.
class _FloatingResults extends HookWidget {
  const _FloatingResults({
    required this.open,
    required this.input,
    required this.field,
    required this.fieldFocus,
    required this.results,
  });

  final bool open;
  final String input;
  final Widget field;
  final FocusNode fieldFocus;
  final Widget results;

  @override
  Widget build(BuildContext context) {
    final portal = useMemoized(OverlayPortalController.new);
    final link = useMemoized(LayerLink.new);
    final group = useMemoized(Object.new);
    final panelFocus = useFocusNode(
      debugLabel: 'rankings-search-results',
      canRequestFocus: false,
      skipTraversal: true,
    );
    // The term whose results were dismissed: typing brings them back.
    final dismissed = useState<String?>(null);
    final visible = open && dismissed.value != input;
    useEffect(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (visible) {
          portal.show();
        } else {
          portal.hide();
        }
      });
      return null;
    }, [visible]);
    // Keyboard focus leaving both the field and its results (Tab past the
    // last result) closes them, so they never cover the control that now
    // has focus.
    useEffect(() {
      void check() {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted) return;
          if (!fieldFocus.hasFocus &&
              !panelFocus.hasFocus &&
              open &&
              dismissed.value != input) {
            dismissed.value = input;
          }
        });
      }

      fieldFocus.addListener(check);
      panelFocus.addListener(check);
      return () {
        fieldFocus.removeListener(check);
        panelFocus.removeListener(check);
      };
    }, [fieldFocus, panelFocus, open, input]);
    void close() {
      dismissed.value = input;
      fieldFocus.requestFocus();
    }

    const width = 420.0;
    return OverlayPortal(
      controller: portal,
      overlayChildBuilder:
          (_) => Align(
            alignment: AlignmentDirectional.topStart,
            child: CompositedTransformFollower(
              link: link,
              showWhenUnlinked: false,
              targetAnchor: Alignment.bottomRight,
              followerAnchor: Alignment.topRight,
              offset: const Offset(0, PageGrid.space2),
              child: TapRegion(
                groupId: group,
                child: Focus(
                  focusNode: panelFocus,
                  child: CallbackShortcuts(
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape): close,
                    },
                    child: SizedBox(
                      width: width,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 440),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x4D000000),
                                blurRadius: 18,
                                offset: Offset(0, 6),
                              ),
                            ],
                          ),
                          child: SingleChildScrollView(child: results),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      child: CompositedTransformTarget(
        link: link,
        child: TapRegion(
          groupId: group,
          onTapOutside: (_) {
            if (visible) dismissed.value = input;
          },
          onTapInside: (_) => dismissed.value = null,
          child: field,
        ),
      ),
    );
  }
}

class _RankingPreview extends HookConsumerWidget {
  const _RankingPreview({required this.list, required this.navigate});

  final RankingList list;
  final _Navigate navigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = useState(RankingGroup.open);
    final category = rankingCategory(list, group.value);
    final reader = ref.watch(rankingsReaderProvider);
    final live = ref.watch(rankingPreviewProvider(category));
    // FutureProvider starts in loading state even for a completed future.
    // Use the exact group on the very first frame, including during a refresh.
    final saved = live.hasValue ? null : reader.previews.players(category);
    final results = saved == null ? live : AsyncData(saved);
    // Let the visible cards start first. Warm one hidden group per time
    // control at a time. A tap can immediately join or jump ahead of this.
    useEffect(() {
      var active = true;
      Future<void>.microtask(() async {
        for (final other in RankingGroup.values.skip(1)) {
          if (!active) return;
          try {
            await reader.preview(rankingCategory(list, other));
          } catch (_) {
            // A tap can retry this group. Keep warming the remaining groups.
          }
        }
      });
      return () => active = false;
    }, [reader, list]);
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
            child: Row(
              children: [
                _RatingIcon(list),
                const SizedBox(width: 12),
                Expanded(child: _Title(list.label, small: true)),
                _Action(
                  'Full list',
                  () => navigate(
                    rankingsLocation(
                      RankingsPage.category,
                      slug: category.slug,
                    ),
                  ),
                  link: true,
                ),
              ],
            ),
          ),
          const _RankingDivider(),
          ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: 48.0 * rankingPreviewSize,
            ),
            child: results.when(
              data:
                  (players) =>
                      players.isEmpty
                          ? const _Message('No rated players available.')
                          : Column(
                            children: [
                              for (final (index, player)
                                  in players.take(rankingPreviewSize).indexed)
                                _PlayerRow(
                                  player,
                                  list,
                                  rank: index + 1,
                                  compact: true,
                                ),
                            ],
                          ),
              loading: () => const _Loading(),
              error:
                  (_, _) => _Message(
                    'Could not load rankings.',
                    action: _Action(
                      'Retry',
                      () => ref.invalidate(rankingPreviewProvider(category)),
                    ),
                  ),
            ),
          ),
          const _RankingDivider(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final option in RankingGroup.values)
                  _Action(
                    option.label,
                    () => group.value = option,
                    selected: group.value == option,
                    compact: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryDirectory extends StatelessWidget {
  const _CategoryDirectory({required this.navigate});

  final _Navigate navigate;

  @override
  Widget build(BuildContext context) {
    final phone = isCompactWebLayout(context);
    final lists = [
      for (final list in RankingList.values)
        (
          list.label,
          [
            for (final group in RankingGroup.values)
              rankingCategory(list, group),
          ],
        ),
      ('Featured', featuredRankingCategories),
    ];
    return _RankingPageFrame(
      header: (
        title: 'Player rankings',
        subtitle: 'Browse FIDE rating lists by time control and player group.',
        leading: null,
        trail: _trail(navigate),
        tabs: null,
      ),
      search: _RankingsSearch(navigate: navigate, includeFederations: false),
      child: Builder(
        // Under the page scaffold, so PageInset is the page's.
        builder:
            (context) => ListView(
              padding: _pageInsets(context, bottom: PageGrid.space2),
              children: [
                if (phone) ...[
                  const _PaneHeading(
                    title: 'Player rankings',
                    description:
                        'Browse FIDE rating lists by time control and player group.',
                    icon: FIcons.users,
                  ),
                  const SizedBox(height: 16),
                  _RankingsSearch(
                    navigate: navigate,
                    includeFederations: false,
                  ),
                  const SizedBox(height: 24),
                ],
                for (final (i, (label, categories)) in lists.indexed) ...[
                  if (i == 0)
                    _PageContent(child: _Eyebrow(label, muted: true))
                  else
                    _Eyebrow(label, muted: true),
                  const SizedBox(height: PageGrid.space3),
                  _RankingGrid(
                    columns: 4,
                    breakpoint: 920,
                    narrowColumns: 2,
                    gap: 10,
                    children: [
                      for (final category in categories)
                        _CategoryCard(
                          title: category.label,
                          description: category.description,
                          list: category.list,
                          onTap:
                              () => navigate(
                                rankingsLocation(
                                  RankingsPage.category,
                                  slug: category.slug,
                                ),
                              ),
                        ),
                    ],
                  ),
                  const SizedBox(height: PageGrid.space6),
                ],
                if (phone) _rankingSearchClearance,
              ],
            ),
      ),
    );
  }
}

class _CategoryPage extends StatelessWidget {
  const _CategoryPage({required this.location, required this.navigate});

  final RankingsLocation location;
  final _Navigate navigate;

  @override
  Widget build(BuildContext context) {
    final category = rankingCategories[location.slug];
    if (category == null) {
      return _MissingRanking(
        message: 'This ranking list could not be found.',
        back: _Action(
          'All player lists',
          () => navigate(rankingsLocation(RankingsPage.players)),
          link: true,
        ),
      );
    }

    void select(RankingCategory next, bool all) => navigate(
      rankingsLocation(RankingsPage.category, slug: next.slug, all: all),
    );
    final options = [
      if (category.group case final group?) ...[
        _RatingListOptions(
          category.list,
          (list) => select(rankingCategory(list, group), location.all),
        ),
        _FilterGroup(
          label: 'Player group',
          options: [
            for (final option in RankingGroup.values)
              DesktopSegmentedTab(value: option, label: option.label),
          ],
          selected: group,
          onChanged:
              (option) =>
                  select(rankingCategory(category.list, option), location.all),
        ),
      ] else
        _FilterGroup(
          label: 'Featured ranking',
          options: [
            for (final option in featuredRankingCategories)
              DesktopSegmentedTab(value: option, label: option.label),
          ],
          selected: category,
          onChanged: (option) => select(option, location.all),
          wrap: true,
        ),
      _ScopeOptions(location.all, (all) => select(category, all)),
    ];

    final phone = isCompactWebLayout(context);
    return _RankingTable(
      query: (
        category: category.slug,
        country: null,
        list: category.list,
        all: location.all,
      ),
      header: (
        title: category.label,
        subtitle: _ratingLabel(category.list, location.all),
        leading: _RatingIcon(category.list),
        trail: _trail(navigate, ('Player rankings', RankingsPage.players)),
        tabs: null,
      ),
      heading:
          (rows, search) => [
            _RankingHero(
              title: category.label,
              eyebrow: _ratingLabel(category.list, location.all),
              description: category.description,
              players: rows.players,
              list: category.list,
            ),
            SizedBox(height: phone ? 8 : PageGrid.space5),
            _RankingFilters(options, search: search),
          ],
      about:
          (_) => _BodyCopy(
            'Players are ordered by FIDE ${category.list.name} rating, highest '
            'first. Ties are sorted by games played, then name and FIDE ID. '
            'Ratings come from FIDE’s monthly rating list.',
          ),
    );
  }
}

class _FederationDirectory extends HookConsumerWidget {
  const _FederationDirectory({required this.navigate});

  final _Navigate navigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final search = useTextEditingController();
    final query = useListenable(search).text.trim().toLowerCase();
    final state = ref.watch(federationPreviewProvider);

    final phone = isCompactWebLayout(context);
    final rows =
        state.valueOrNull
            ?.where(
              (entry) =>
                  entry.name.toLowerCase().contains(query) ||
                  entry.code.toLowerCase().contains(query),
            )
            .toList();
    final field = DesktopSearchField(
      controller: search,
      onChanged: (_) {},
      hintText: 'Search country or code',
    );
    final count =
        rows == null
            ? null
            : DesktopToolbarCountPill(
              label:
                  '${rows.length} ${rows.length == 1 ? 'federation' : 'federations'}',
            );
    const description =
        'Ranked by the average classical rating of each federation’s top 10 players.';
    return _RankingPageFrame(
      header: (
        title: 'Federation rankings',
        subtitle: description,
        leading: null,
        trail: _trail(navigate),
        tabs: null,
      ),
      controls: [if (count != null) count],
      search: field,
      child: Builder(
        // Under the page scaffold, so PageInset is the page's.
        builder:
            (context) => LayoutBuilder(
              builder: (context, constraints) {
                const gap = 8.0;
                final columns =
                    _contentWidth(context, constraints.maxWidth) >= 900
                        ? PageGrid.columnsFor(
                          _contentWidth(context, constraints.maxWidth),
                          2,
                        )
                        : 1;
                return CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: _pageInsets(context, bottom: PageGrid.space6),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          if (phone)
                            SliverToBoxAdapter(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const _PaneHeading(
                                    title: 'Federations',
                                    description: description,
                                    icon: FIcons.globe,
                                  ),
                                  const SizedBox(height: 16),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [field, if (count != null) count],
                                  ),
                                  const SizedBox(height: 20),
                                ],
                              ),
                            ),
                          if (rows == null)
                            SliverToBoxAdapter(
                              child: _PageContent(
                                child: state.when(
                                  data: (_) => const SizedBox.shrink(),
                                  loading: () => const _Loading(),
                                  error:
                                      (_, _) => _Message(
                                        'Could not load federation rankings.',
                                        action: _Action(
                                          'Retry',
                                          () => ref.invalidate(
                                            rankedFederationsProvider,
                                          ),
                                        ),
                                      ),
                                ),
                              ),
                            )
                          else if (rows.isEmpty)
                            const SliverToBoxAdapter(
                              child: _PageContent(
                                child: _Message('No matching federations.'),
                              ),
                            )
                          else
                            SliverGrid(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    mainAxisExtent: 70,
                                    mainAxisSpacing: gap,
                                    crossAxisSpacing: gap,
                                  ),
                              delegate: SliverChildBuilderDelegate((_, index) {
                                final row = _Panel(
                                  child: _FederationRow(
                                    rows[index],
                                    navigate,
                                    directory: true,
                                  ),
                                );
                                return index == 0
                                    ? _PageContent(child: row)
                                    : row;
                              }, childCount: rows.length),
                            ),
                          if (phone)
                            const SliverToBoxAdapter(
                              child: _rankingSearchClearance,
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
      ),
    );
  }
}

class _FederationPreview extends ConsumerWidget {
  const _FederationPreview({required this.navigate});

  final _Navigate navigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final directory = ref.watch(federationPreviewProvider);
    final topTen =
        directory.hasValue
            ? null
            : ref.watch(rankingsReaderProvider).previews.releaseTopTen();
    return (topTen == null ? directory : AsyncData(topTen)).when(
      loading: () => const _Loading(),
      error:
          (_, _) => _Message(
            'Could not load federation rankings.',
            action: _Action(
              'Retry',
              () => ref.invalidate(rankedFederationsProvider),
            ),
          ),
      data: (federations) {
        final rows =
            federations
                .where((entry) => entry.rank != null && entry.average != null)
                .take(10)
                .toList();
        if (rows.isEmpty) {
          return const _Message('No federation rankings available.');
        }
        return _Panel(
          child: LayoutBuilder(
            builder:
                (context, bounds) => Column(
                  children: [
                    const _Row(
                      rank: 'Rank',
                      label: 'Federation',
                      value: 'Top 10 avg.',
                      header: true,
                    ),
                    _RankingGrid(
                      // The ten fill whole rows at either count.
                      columns: bounds.maxWidth >= 1900 ? 5 : 2,
                      breakpoint: 690,
                      children: [
                        for (final entry in rows)
                          _FederationRow(entry, navigate),
                      ],
                    ),
                  ],
                ),
          ),
        );
      },
    );
  }
}

class _CountryPage extends ConsumerWidget {
  const _CountryPage({required this.location, required this.navigate});

  final RankingsLocation location;
  final _Navigate navigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(rankedCountryProvider(location.slug!))
      .when(
        loading: () => const _Loading(),
        error:
            (_, _) => _MissingRanking(
              message: 'Could not load the federation.',
              back: _Action(
                'Retry',
                () => ref.invalidate(rankedFederationsProvider),
              ),
            ),
        data: (country) {
          if (country == null) {
            return _MissingRanking(
              message: 'This federation could not be found.',
              back: _Action(
                'All countries',
                () => navigate(rankingsLocation(RankingsPage.federations)),
                link: true,
              ),
            );
          }

          void select(RankingList list, bool all) => navigate(
            rankingsLocation(
              RankingsPage.country,
              slug: country.slug,
              list: list,
              all: all,
            ),
          );

          final query = (
            category: null,
            country: country.code,
            list: location.list,
            all: location.all,
          );
          final overview = ref.watch(federationOverviewProvider(query));
          final details = overview.valueOrNull;
          final showingNews = location.page == RankingsPage.countryNews;
          final useSummary = location.page == RankingsPage.country;
          final description =
              useSummary
                  ? 'Explore FIDE ${location.list.name} ratings for '
                      '${location.all ? '' : 'active '}chess players representing '
                      '${rankingPlace(country.code, country.name)}.'
                  : 'Compare the highest-rated players representing ${country.name} '
                      'on FIDE’s ${location.list.name} rating list.';
          final newsQuery = (country: country.code, page: location.newsPage);
          final news =
              showingNews ? ref.watch(federationNewsProvider(newsQuery)) : null;

          void selectNews(int page) => navigate(
            rankingsLocation(
              RankingsPage.countryNews,
              slug: country.slug,
              list: location.list,
              all: location.all,
              newsPage: page,
            ),
          );

          final phone = isCompactWebLayout(context);
          final title =
              '${country.name} ${location.list == RankingList.classical ? '' : '${location.list.label} '}chess rankings';
          final playersLabel = _labelWithCount(
            'Players',
            details?.ratedPlayers,
          );
          final newsLabel = _labelWithCount(
            'News',
            news?.valueOrNull?.totalCount ?? details?.newsCount,
          );
          final tabs = [
            DesktopSegmentedTab(
              value: RankingsPage.country,
              label: playersLabel,
            ),
            DesktopSegmentedTab(
              value: RankingsPage.countryNews,
              label: newsLabel,
            ),
            const DesktopSegmentedTab(
              value: RankingsPage.countryGames,
              label: 'Games',
            ),
          ];

          void showTab(RankingsPage page) {
            if (page == location.page) return;
            if (page == RankingsPage.countryGames) {
              WebEvent.tabSelect.track(
                WebPlacement.countryRankings,
                federation: country.code,
              );
            }
            navigate(
              rankingsLocation(
                page,
                slug: country.slug,
                list: location.list,
                all: location.all,
              ),
            );
          }

          final _RankingHeader header = (
            title: title,
            subtitle: _ratingLabel(location.list, location.all),
            leading: FederationFlag(
              federation: country.code,
              width: 40,
              height: 28,
            ),
            trail: _trail(navigate, (
              'Federation rankings',
              RankingsPage.federations,
            )),
            tabs:
                (_) => DesktopSegmentedTabs<RankingsPage>(
                  tabs: tabs,
                  selected: location.page,
                  onChanged: showTab,
                ),
          );
          List<Widget> heading([_RankingRows? rows]) => [
            _RankingHero(
              title: title,
              eyebrow: _ratingLabel(location.list, location.all),
              description: rows?.summary ?? description,
              note: [
                if (details?.dataMonth case final month? when !useSummary)
                  'FIDE rating-list snapshot: $month.',
                if (country.rank case final rank?)
                  'Classical federation rank: $rank.',
                'Federation does not necessarily indicate citizenship.',
              ].join(' '),
              players: rows?.players ?? const [],
              list: location.list,
              federation: country,
              federationOverview: details,
              showCountryFacts: true,
              useCountrySummary: useSummary,
              allCountryPlayers: location.all,
              officialAverage:
                  location.list == RankingList.classical && !location.all,
            ),
            if (phone) ...[
              _FederationTabs(
                tabs: tabs,
                selected: location.page,
                onChanged: showTab,
              ),
              const SizedBox(height: 8),
            ] else
              const SizedBox(height: PageGrid.space5),
          ];

          if (location.page == RankingsPage.countryGames) {
            final games = RankingCountryGames(
              key: ValueKey(country.code),
              federation: country.code,
              countryName: country.name,
            );
            return _RankingPageFrame(
              header: header,
              child:
                  !phone
                      ? games
                      : LayoutBuilder(
                        builder:
                            (context, constraints) => Column(
                              children: [
                                // The phone's expandable facts can be taller than the
                                // viewport. Keep the game list usable while they are open.
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight: constraints.maxHeight * .45,
                                  ),
                                  child: SingleChildScrollView(
                                    padding: _pageInsets(context),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: heading(),
                                    ),
                                  ),
                                ),
                                Expanded(child: games),
                              ],
                            ),
                      ),
            );
          }

          if (news != null) {
            return _FederationNewsPage(
              key: ValueKey(location),
              header: header,
              heading: heading(),
              countryName: country.name,
              news: news,
              page: location.newsPage,
              onPage: selectNews,
              onRetry: () => ref.invalidate(federationNewsProvider(newsQuery)),
            );
          }

          return _RankingTable(
            key: ValueKey(country.code),
            query: query,
            countryName: country.name,
            header: header,
            heading:
                (rows, search) => [
                  ...heading(rows),
                  if (overview.hasError)
                    _Message(
                      'Could not load federation statistics.',
                      action: _Action(
                        'Retry',
                        () => ref.invalidate(federationOverviewProvider(query)),
                      ),
                    ),
                  _RankingFilters([
                    _RatingListOptions(
                      location.list,
                      (list) => select(list, location.all),
                    ),
                    _ScopeOptions(
                      location.all,
                      (all) => select(location.list, all),
                    ),
                  ], search: search),
                ],
            about:
                (players) => _CountryRankingDetails(
                  countryName: country.name,
                  list: location.list,
                  all: location.all,
                  overview: details,
                  useSummary: useSummary,
                  leader: players.firstOrNull,
                ),
            footer:
                details == null || details.events.isEmpty
                    ? null
                    : _FederationEvents(country: country, overview: details),
          );
        },
      );
}

String _ratingLabel(RankingList list, bool all) =>
    '${list.label} FIDE ratings · ${all ? 'All players' : 'Active players'}';

class _RankingTable extends ConsumerStatefulWidget {
  const _RankingTable({
    required this.query,
    required this.header,
    this.countryName,
    required this.heading,
    required this.about,
    this.footer,
    super.key,
  });

  final RankingQuery query;
  final _RankingHeader header;
  final String? countryName;
  final List<Widget> Function(_RankingRows, Widget) heading;
  final Widget Function(List<RankedPlayer>) about;
  final Widget? footer;

  @override
  ConsumerState<_RankingTable> createState() => _RankingTableState();
}

/// Keep the complete list and its pagination cursor while a filter is active.
/// The header and country statistics must always describe the full ranking.
class _RankingRows {
  _RankingRows([this.term = '']);
  final String term;
  final players = <RankedPlayer>[];
  final seenPlayers = <int>{};
  final usedCursors = <String>{};
  String? nextCursor;
  String? summary;
  bool loading = false;
  String? error;
}

class _RankingTableState extends ConsumerState<_RankingTable> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  bool _expanded = false;
  var _all = _RankingRows();
  _RankingRows? _matches;

  @override
  void initState() {
    super.initState();
    _openList();
  }

  // Paint the saved first page while checking its publication. Never use
  // its cursor for a different publication or combine two sets of ranks.
  void _openList() {
    final saved = ref.read(rankingsReaderProvider).previews.page(widget.query);
    if (saved != null) {
      _all.players.addAll(saved.players);
      _all.summary = saved.summary;
    }
    unawaited(_load(_all));
    if (saved != null) _warmCountryLists(_all);
  }

  // Wait for the visible rows to paint. The regular reader shares pending
  // requests with taps and checks saved pages against the FIDE publication.
  void _warmCountryLists(_RankingRows rows) {
    final query = widget.query;
    if (query.country == null) return;
    bool active() =>
        mounted &&
        rows == _all &&
        _matches == null &&
        TickerMode.getValuesNotifier(context).value.enabled;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!active()) return;
      final reader = ref.read(rankingsReaderProvider);
      Future<void> warm(RankingList list) async {
        final other = (
          category: null,
          country: query.country,
          list: list,
          all: query.all,
        );
        try {
          await reader.players(other);
          if (active()) await reader.federationOverview(other);
        } catch (_) {
          // A background failure must leave the selected list usable.
          // The reader drops failed requests so the next tap can retry.
        }
      }

      for (final list in RankingList.values) {
        if (list != query.list) unawaited(warm(list));
      }
    });
  }

  @override
  void didUpdateWidget(_RankingTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != oldWidget.query) {
      _all = _RankingRows();
      _openList();
      _search(_controller.text);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  String? _prompt(String term) {
    final length = term.runes.length;
    if (length < 2) return 'Enter at least 2 characters.';
    if (length > 80) return 'Enter up to 80 characters.';
    return null;
  }

  void _search(String value) {
    _debounce?.cancel();
    final term = value.trim();
    final matches = term.isEmpty ? null : _RankingRows(term);
    setState(() {
      _matches = matches;
      if (matches != null) _expanded = true;
    });
    if (matches == null || _prompt(term) != null) return;
    _debounce = Timer(const Duration(milliseconds: 320), () => _load(matches));
  }

  void _toggleSearch() {
    if (_expanded) {
      _focus.unfocus();
      _controller.clear();
      _search('');
    } else {
      _focus.requestFocus();
    }
    setState(() => _expanded = !_expanded);
  }

  Future<void> _load(_RankingRows rows) async {
    if (rows.loading) return;
    final cursor = rows.nextCursor;
    setState(() {
      rows.loading = true;
      rows.error = null;
    });
    try {
      final result = await ref
          .read(rankingsReaderProvider)
          .players(widget.query, cursor: cursor, search: rows.term);
      if (!mounted || (rows != _all && rows != _matches)) return;
      final firstPage = rows == _all && cursor == null && rows.players.isEmpty;
      setState(() {
        if (cursor == null) {
          rows.summary = result.summary;
          rows.players.clear();
          rows.seenPlayers.clear();
          rows.usedCursors.clear();
        }
        rows.players.addAll(
          result.players.where((p) => rows.seenPlayers.add(p.id)),
        );
        if (cursor != null) rows.usedCursors.add(cursor);
        final next = result.nextCursor;
        rows.nextCursor = rows.usedCursors.contains(next) ? null : next;
        rows.loading = false;
      });
      if (firstPage) _warmCountryLists(rows);
    } catch (error) {
      if (!mounted || (rows != _all && rows != _matches)) return;
      setState(() {
        rows.loading = false;
        rows.error =
            error is RankingSearchLimit
                ? 'Too many searches. Try again in a minute.'
                : rows.term.isEmpty
                ? 'Could not load rankings.'
                : 'Could not search this list.';
      });
    }
  }

  Widget? _status(_RankingRows rows) {
    final filtered = rows.term.isNotEmpty;
    if (filtered) {
      final hint = _prompt(rows.term);
      if (hint != null) return _Message(hint);
    }
    if (rows.loading && rows.players.isNotEmpty && rows.nextCursor == null) {
      return null;
    }
    if (rows.loading || (filtered && (_debounce?.isActive ?? false))) {
      return const _Loading();
    }
    if (rows.error case final message?) {
      return _Message(message, action: _Action('Retry', () => _load(rows)));
    }
    if (rows.players.isEmpty) {
      return _Message(
        filtered
            ? 'No matching players in this list.'
            : 'No rated players in this list.',
      );
    }
    if (rows.nextCursor != null) {
      return _Message(
        filtered || widget.query.country == null
            ? null
            : '${rows.players.length} players loaded',
        action: _Action('Load more', () => _load(rows)),
      );
    }
    if (filtered || widget.query.country == null) return null;
    return _Message(
      'All ${rows.players.length} ${widget.query.all ? '' : 'active '}rated players shown',
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _matches ?? _all;
    final status = _status(rows);
    final phone = isCompactWebLayout(context);
    final field = DesktopSearchField(
      key: const ValueKey('ranking-list-search'),
      controller: _controller,
      focusNode: _focus,
      hintText: 'Name or FIDE ID',
      onChanged: _search,
      onEditingComplete: _focus.unfocus,
    );
    final search =
        phone
            ? PhoneEventButton(
              key: const ValueKey('ranking-list-search-toggle'),
              label: _expanded ? 'Close list search' : 'Search this list',
              icon: Icon(
                _expanded ? FIcons.x : FIcons.search,
                size: 19,
                color:
                    _expanded
                        ? context.chessColors.accent
                        : context.chessColors.foreground,
              ),
              onPress: _toggleSearch,
            )
            : SizedBox(
              width: 250,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.countryName == null
                        ? 'Search this list'
                        : 'Search in ${widget.countryName}',
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  field,
                ],
              ),
            );
    return _RankingPageFrame(
      header: widget.header,
      child: Builder(
        // Under the page scaffold, so PageInset is the page's.
        builder:
            (context) => LayoutBuilder(
              builder: (context, constraints) {
                final wide =
                    _contentWidth(context, constraints.maxWidth) >=
                    _wideRankingTable;
                return CustomScrollView(
                  // A different list starts at the top, but keeps the search term.
                  key: ValueKey(widget.query),
                  slivers: [
                    SliverPadding(
                      padding: _pageInsets(context),
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          SliverToBoxAdapter(
                            child: _PageContent(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  ...widget.heading(_all, search),
                                  if (phone && _expanded)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 10,
                                      ),
                                      child: field,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          DecoratedSliver(
                            decoration: BoxDecoration(
                              color: context.chessColors.panel,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: context.chessColors.divider,
                              ),
                            ),
                            sliver: SliverMainAxisGroup(
                              slivers: [
                                SliverToBoxAdapter(
                                  child: _Row(
                                    rank: '#',
                                    label: 'Player',
                                    value: 'Rating',
                                    extra:
                                        wide
                                            ? const [
                                              'Born',
                                              'Peak rating',
                                              'Peak period',
                                            ]
                                            : null,
                                    header: true,
                                  ),
                                ),
                                SliverList.builder(
                                  itemCount: rows.players.length,
                                  itemBuilder:
                                      (_, index) => _PlayerRow(
                                        rows.players[index],
                                        widget.query.list,
                                        countryRanking:
                                            widget.query.country != null,
                                        rank:
                                            rows.term.isEmpty
                                                ? index + 1
                                                : rows.players[index].listRank,
                                        showDetails: true,
                                        wide: wide,
                                      ),
                                ),
                                if (status != null)
                                  SliverToBoxAdapter(child: status),
                              ],
                            ),
                          ),
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: PageGrid.space8,
                                bottom: PageGrid.space4,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const _Title(
                                    'About this ranking',
                                    small: true,
                                  ),
                                  const SizedBox(height: 10),
                                  widget.about(_all.players),
                                ],
                              ),
                            ),
                          ),
                          if (widget.footer case final footer?)
                            SliverToBoxAdapter(child: footer),
                          if (isCompactWebLayout(context))
                            const SliverToBoxAdapter(
                              child: _rankingSearchClearance,
                            ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
      ),
    );
  }
}

class _PlayerRow extends ConsumerWidget {
  const _PlayerRow(
    this.player,
    this.list, {
    this.rank,
    this.countryRanking = false,
    this.compact = false,
    this.showDetails = false,
    this.wide = false,
    this.row,
  });

  /// Shown instead of the player's rating row, for another kind of ranking.
  final Widget? row;
  final RankedPlayer player;
  final RankingList list;
  final int? rank;
  final bool countryRanking;
  final bool compact;
  final bool showDetails;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = stripDesktopPlayerTitlePrefix(player.name, player.title);
    final countryPath = countryRanking ? player.countryProfilePath : null;
    void open() {
      WebEvent.playerSelect.track(WebPlacement.player);
      final path = player.profilePath;
      if (!countryRanking && path != null) {
        final uri = Uri.tryParse(path);
        if (uri != null &&
            !uri.hasScheme &&
            !uri.hasAuthority &&
            uri.pathSegments.firstOrNull == 'player') {
          unawaited(
            openDesktopAttachment(
              Uri.https('chessever.com', uri.path),
              ProviderScope.containerOf(context, listen: false),
            ),
          );
          return;
        }
      }
      openPlayerProfile(
        ref,
        PlayerProfileArgs(
          playerName: name,
          fideId: player.id,
          canonicalPath: countryPath,
          title: player.title,
          federation: player.federation,
          rating: player.classical,
        ),
        focus: !isNewTabModifierPressed(),
      );
    }

    final displayName = _presentPlayerName(name, player.federation);
    final peak = player.peak(list);
    late final born = player.birthYear?.toString() ?? '–';
    late final peakRating = peak.rating?.toString() ?? '–';
    late final peakPeriod =
        peak.period == null
            ? '–'
            : DateFormat('MMM yyyy', 'en_US').format(peak.period!);
    late final phoneDetails = [
      if (player.birthYear != null) 'Born $born',
      if (peak.rating != null) 'Peak $peakRating',
      if (peak.period != null) peakPeriod,
    ].join(' · ');
    final row =
        this.row ??
        _Row(
          rank: rank == null ? null : desktopPlayerRankLabel(rank!),
          label: displayName,
          title: player.title,
          flag: player.federation,
          value: player.rating(list)?.toString() ?? '–',
          inactive: showDetails && player.inactive,
          subtitle:
              !showDetails || wide
                  ? null
                  : isCompactWebLayout(context)
                  ? (phoneDetails.isEmpty ? null : phoneDetails)
                  : 'Born $born  ·  Peak $peakRating  ·  $peakPeriod',
          extra: showDetails && wide ? [born, peakRating, peakPeriod] : null,
          compact: compact,
        );
    if (countryRanking && countryPath == null) return row;
    return GestureDetector(
      onSecondaryTapUp: (event) async {
        final favorites = ref.read(favoritePlayersProviderNew).valueOrNull;
        final favorite =
            favorites?.any(
              (entry) => favoritePlayerMatchesIdentity(
                entry,
                fideId: '${player.id}',
                playerName: name,
              ),
            ) ??
            false;
        final action = await showDesktopContextMenu<String>(
          context: context,
          position: event.globalPosition,
          entries: [
            const DesktopContextMenuItem(
              value: 'profile',
              label: 'Open profile',
              icon: FIcons.userRound,
            ),
            DesktopContextMenuItem(
              value: 'favorite',
              label: favorite ? 'Remove from favorites' : 'Add to favorites',
              icon: favorite ? FIcons.heartOff : FIcons.heart,
            ),
          ],
        );
        if (!context.mounted) return;
        if (action == 'profile') open();
        if (action == 'favorite') {
          await setDesktopPlayerFavorite(
            context,
            ref,
            favorite: !favorite,
            playerName: name,
            fideId: '${player.id}',
            countryCode: player.federation,
            rating: player.classical,
            title: player.title,
          );
        }
      },
      child: DesktopRankingsButton(onPress: open, child: row),
    );
  }
}

class _FederationRow extends StatelessWidget {
  const _FederationRow(
    this.entry,
    this.navigate, {
    this.showRank = true,
    this.directory = false,
  });

  final RankedFederation entry;
  final _Navigate navigate;
  final bool showRank;
  final bool directory;

  @override
  Widget build(BuildContext context) => DesktopRankingsButton(
    onPress:
        () =>
            navigate(rankingsLocation(RankingsPage.country, slug: entry.slug)),
    child: _Row(
      rank: showRank ? entry.rank?.toString() ?? '–' : null,
      flag: entry.code,
      label: entry.name,
      value: showRank ? entry.average?.toString() ?? '–' : entry.code,
      directory: directory,
      subtitle: directory ? '${entry.code} · Player rankings' : null,
    ),
  );
}

const _wideRankingTable = 850.0;
const _tableWidths = [76.0, 112.0, 102.0];
TextStyle _ratingText(BuildContext context) => TextStyle(
  color: context.chessColors.accent,
  fontWeight: FontWeight.w700,
  fontFeatures: [FontFeature.tabularFigures()],
);

class _Row extends StatelessWidget {
  const _Row({
    this.rank,
    required this.label,
    this.flag,
    this.value,
    this.title,
    this.subtitle,
    this.extra,
    this.header = false,
    this.compact = false,
    this.inactive = false,
    this.directory = false,
    this.leading,
    this.valueWidth = 72,
    this.dense = false,
  });

  /// One line per name on a phone too, in a list with photos.
  final bool dense;

  /// A photo before the flag.
  final Widget? leading;

  /// The value column's width beside [extra] columns.
  final double valueWidth;
  final String? rank;
  final String label;
  final String? flag;
  final String? value;
  final String? title;
  final String? subtitle;
  final List<String>? extra;
  final bool header;
  final bool compact;
  final bool inactive;
  final bool directory;

  @override
  Widget build(BuildContext context) =>
      extra == null
          ? _line(context, 1)
          : LayoutBuilder(
            builder:
                (context, bounds) => _line(
                  context,
                  PageGrid.columnGrowth(
                    bounds.maxWidth,
                    valueWidth +
                        _tableWidths
                            .take(extra!.length)
                            .fold(0, (sum, width) => sum + width),
                    // The row's padding, its rank and the gap before the
                    // numbers.
                    fixedWidth: 32 + 48 + 8,
                  ),
                ),
          );

  Widget _line(BuildContext context, double growth) => DecoratedBox(
    decoration: BoxDecoration(
      border:
          directory
              ? null
              : Border(bottom: BorderSide(color: context.chessColors.divider)),
    ),
    child: Padding(
      padding: EdgeInsets.symmetric(
        horizontal:
            isCompactWebLayout(context)
                ? 10
                : compact
                ? 14
                : 16,
        vertical:
            isCompactWebLayout(context) && !compact
                ? (header ? 3 : 7)
                : header || compact
                ? 10
                : 12,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: compact ? 28 : 26),
        child: Row(
          children: [
            if (rank != null)
              SizedBox(
                width:
                    compact
                        ? 26
                        : isCompactWebLayout(context)
                        ? (rank!.length > 4
                            ? 54
                            : dense
                            ? 26
                            : 32)
                        : (rank!.length > 5 ? 66 : 48),
                child: Text(
                  rank!,
                  style: TextStyle(
                    color: context.chessColors.secondary,
                    fontSize: header ? 11 : 13,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            if (leading != null) ...[
              leading!,
              SizedBox(width: isCompactWebLayout(context) ? 8 : 10),
            ],
            if (flag != null) ...[
              FederationFlag(
                federation: flag,
                width: directory ? 36 : 20,
                height: directory ? 24 : 14,
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text.rich(
                          TextSpan(
                            style: TextStyle(
                              color:
                                  header
                                      ? context.chessColors.secondary
                                      : context.chessColors.foreground,
                              fontSize: header ? 11 : 14,
                              fontWeight: FontWeight.w600,
                            ),
                            children: [
                              if (title case final title? when title.isNotEmpty)
                                TextSpan(
                                  text: '$title ',
                                  style: TextStyle(
                                    color: context.chessColors.accent,
                                  ),
                                ),
                              TextSpan(
                                text: header ? label.toUpperCase() : label,
                              ),
                            ],
                          ),
                          maxLines:
                              isCompactWebLayout(context) &&
                                      !compact &&
                                      !dense &&
                                      !directory
                                  ? 2
                                  : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (inactive && !isCompactWebLayout(context)) ...[
                        const SizedBox(width: 6),
                        const _Eyebrow('Inactive', muted: true),
                      ],
                    ],
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      maxLines:
                          isCompactWebLayout(context) && !directory && !compact
                              ? 2
                              : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.chessColors.secondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: extra != null ? valueWidth * growth : null,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      header ? value!.toUpperCase() : value!,
                      textAlign: TextAlign.right,
                      style:
                          header
                              ? TextStyle(
                                color: context.chessColors.secondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              )
                              : _ratingText(
                                context,
                              ).copyWith(fontSize: compact ? 14 : 16),
                    ),
                    if (inactive && isCompactWebLayout(context))
                      const _Eyebrow('Inactive', muted: true),
                    if (directory) const _Eyebrow('Top 10 avg.', muted: true),
                  ],
                ),
              ),
            ],
            if (extra case final values?)
              for (final (index, text) in values.indexed)
                SizedBox(
                  width: _tableWidths[index] * growth,
                  child: Text(
                    header ? text.toUpperCase() : text,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: context.chessColors.secondary,
                      fontSize: header ? 11 : 13,
                      fontWeight: header ? FontWeight.w700 : FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
          ],
        ),
      ),
    ),
  );
}

String _presentPlayerName(String name, [String? federation]) =>
    sharePosterName(name, federation: federation ?? '');

class _Message extends StatelessWidget {
  const _Message(this.label, {this.action});
  final String? label;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null)
          Text(label!, style: TextStyle(color: context.chessColors.secondary)),
        if (action != null) action!,
      ],
    ),
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.all(12),
    child: Center(
      child: SizedBox.square(
        dimension: 18,
        child: DesktopSpinner(strokeWidth: 2),
      ),
    ),
  );
}

@visibleForTesting
String desktopPlayerDisplayName(Map<String, dynamic> player) {
  return stripDesktopPlayerTitlePrefix(
    _stringField(player, const ['name', 'playerName']),
    _playerTitle(player),
  );
}

@visibleForTesting
String stripDesktopPlayerTitlePrefix(String name, String? title) {
  final trimmed = name.trim();
  final normalizedTitle = title?.trim();
  if (trimmed.isEmpty || normalizedTitle == null || normalizedTitle.isEmpty) {
    return trimmed;
  }

  return trimmed.replaceFirst(
    RegExp('^${RegExp.escape(normalizedTitle)}\\s+', caseSensitive: false),
    '',
  );
}

@visibleForTesting
String desktopPlayerRankLabel(int rank) {
  return rank.toString();
}

String? _playerTitle(Map<String, dynamic> player) {
  final title = _stringField(player, const ['title']);
  if (title.isEmpty || title == '-' || title.toLowerCase() == 'null') {
    return null;
  }
  return title;
}

String _stringField(Map<String, dynamic> player, List<String> keys) {
  for (final key in keys) {
    final value = player[key];
    if (value == null) continue;
    final text = value.toString().trim();
    if (text.isNotEmpty) return text;
  }
  return '';
}
