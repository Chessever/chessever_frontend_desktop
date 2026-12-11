import 'dart:async';
import 'dart:math' as math;

import 'package:chessever/desktop/services/desktop_player_favorite_actions.dart';
import 'package:chessever/desktop/services/desktop_web_navigation.dart';
import 'package:chessever/desktop/state/active_player.dart';
import 'package:chessever/desktop/widgets/desktop_context_menu.dart';
import 'package:chessever/desktop/widgets/desktop_rankings_button.dart';
import 'package:chessever/desktop/widgets/desktop_search_field.dart';
import 'package:chessever/desktop/widgets/desktop_spinner.dart';
import 'package:chessever/desktop/widgets/new_tab_modifier.dart';
import 'package:chessever/providers/favorite_players_provider.dart';
import 'package:chessever/theme/app_theme.dart';
import 'package:chessever/widgets/federation_flag.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:forui/forui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:chessever/desktop/rankings/rankings_location.dart';
import 'package:chessever/desktop/rankings/rankings_reader.dart';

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
    void navigate(RankingsLocation next) =>
        setRankingsLocation(container, tabId, next);

    return ColoredBox(
      color: kBackgroundColor,
      child: switch (location.page) {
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
        RankingsPage.country => _CountryPage(
          location: location,
          navigate: navigate,
        ),
      },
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
    final scroll = useScrollController();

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

    return SingleChildScrollView(
      controller: scroll,
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Title('World Chess Rankings'),
              const SizedBox(height: 6),
              const Text(
                'Compare leading FIDE players and federations.',
                style: TextStyle(color: kWhiteColor70),
              ),
              const SizedBox(height: 16),
              _RankingsSearch(navigate: navigate),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (section, label) in [
                    ('players', 'Player rankings'),
                    ('federations', 'Federation rankings'),
                  ])
                    _Action(label, () {
                      navigate(
                        rankingsLocation(RankingsPage.hub, anchor: section),
                      );
                      goTo(section);
                    }),
                  _Action('Memorial', () => _openSite('/memorial')),
                ],
              ),
              const SizedBox(height: 24),
              _SectionHeading(
                key: players,
                title: 'Player rankings',
                action: _Action(
                  'View all player lists',
                  () => navigate(rankingsLocation(RankingsPage.players)),
                ),
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 12.0;
                  final width = constraints.maxWidth;
                  final columns = math.min(
                    3,
                    math.max(1, ((width + gap) / 275).floor()),
                  );
                  final cardWidth = (width - gap * (columns - 1)) / columns;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final list in RankingList.values)
                        SizedBox(
                          width: cardWidth,
                          child: _RankingPreview(
                            list: list,
                            navigate: navigate,
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              _SectionHeading(
                key: federations,
                title: 'Federation rankings',
                action: _Action(
                  'View all countries',
                  () => navigate(rankingsLocation(RankingsPage.federations)),
                ),
              ),
              const Text(
                'Official FIDE ranking by the average classical rating of each federation’s top 10 active players.',
                style: TextStyle(color: kWhiteColor70),
              ),
              const SizedBox(height: 8),
              _FederationList(navigate: navigate, preview: true),
            ],
          ),
        ),
      ),
    );
  }
}

class _RankingsSearch extends HookConsumerWidget {
  const _RankingsSearch({required this.navigate});

  final _Navigate navigate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController();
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
        input.length >= 2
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DesktopSearchField(
          controller: controller,
          onChanged: (_) {},
          hintText: 'Player name, FIDE ID, or country',
          maxWidth: 460,
        ),
        if (matchingFederations.isNotEmpty || query.length >= 3)
          SizedBox(
            width: 460,
            child: _Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final federation in matchingFederations)
                    _FederationRow(federation, navigate, showRank: false),
                  playerResults.when(
                    data:
                        (players) =>
                            players.isEmpty && matchingFederations.isEmpty
                                ? const _Message(
                                  'No matching players or federations.',
                                )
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
            ),
          ),
      ],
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
    final results = ref.watch(rankingPreviewProvider(category));
    return _Panel(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _Title(list.label, small: true),
            ),
            const SizedBox(height: 6),
            Wrap(
              children: [
                for (final option in RankingGroup.values)
                  _Action(
                    option.label,
                    () => group.value = option,
                    selected: group.value == option,
                  ),
              ],
            ),
            SizedBox(
              height: 120,
              child: results.when(
                data:
                    (page) =>
                        page.players.isEmpty
                            ? const _Message('No rated players.')
                            : Column(
                              children: [
                                for (final (index, player)
                                    in page.players.take(3).indexed)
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
            _Action(
              'Full list',
              () => navigate(
                rankingsLocation(RankingsPage.category, slug: category.slug),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryDirectory extends StatelessWidget {
  const _CategoryDirectory({required this.navigate});

  final _Navigate navigate;

  @override
  Widget build(BuildContext context) => _Directory(
    title: 'Player rankings',
    actions: [_Action('Rankings', () => navigate(rankingsHome))],
    children: [
      for (final (label, categories) in [
        for (final list in RankingList.values)
          (
            list.label,
            [
              for (final group in RankingGroup.values)
                rankingCategory(list, group),
            ],
          ),
        ('Featured', featuredRankingCategories),
      ]) ...[
        _Title(label, small: true),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final category in categories)
              _Action(
                category.label,
                () => navigate(
                  rankingsLocation(RankingsPage.category, slug: category.slug),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
      ],
    ],
  );
}

class _CategoryPage extends StatelessWidget {
  const _CategoryPage({required this.location, required this.navigate});

  final RankingsLocation location;
  final _Navigate navigate;

  @override
  Widget build(BuildContext context) {
    final category = rankingCategories[location.slug];
    final actions = [
      _Action(
        'All player lists',
        () => navigate(rankingsLocation(RankingsPage.players)),
      ),
    ];
    if (category == null) {
      return _Directory(
        title: 'Ranking list unavailable',
        actions: actions,
        children: const [_Message('This ranking list could not be found.')],
      );
    }

    return _Directory(
      title: category.label,
      actions: actions,
      body: _rankingTable((
        category: category.slug,
        country: null,
        list: category.list,
        all: location.all,
      )),
      children: [
        _ScopeOptions(
          location.all,
          (all) => navigate(
            rankingsLocation(
              RankingsPage.category,
              slug: category.slug,
              all: all,
            ),
          ),
        ),
      ],
    );
  }
}

class _FederationDirectory extends StatelessWidget {
  const _FederationDirectory({required this.navigate});

  final _Navigate navigate;

  @override
  Widget build(BuildContext context) => _Directory(
    title: 'FIDE country rankings',
    actions: [_Action('Rankings', () => navigate(rankingsHome))],
    body: _FederationList(navigate: navigate),
  );
}

class _FederationList extends ConsumerWidget {
  const _FederationList({required this.navigate, this.preview = false});

  final _Navigate navigate;
  final bool preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(rankedFederationsProvider)
        .when(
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
                preview
                    ? federations
                        .where(
                          (entry) =>
                              entry.rank != null && entry.average != null,
                        )
                        .take(10)
                        .toList()
                    : federations;
            if (rows.isEmpty) {
              return const _Message('No federation rankings available.');
            }
            final header = const _Row(
              rank: 'Rank',
              label: 'Federation',
              value: 'Top 10 avg.',
              header: true,
            );
            if (preview) {
              return _Panel(
                child: Column(
                  children: [
                    header,
                    for (final entry in rows) _FederationRow(entry, navigate),
                  ],
                ),
              );
            }
            return _Panel(
              child: Column(
                children: [
                  header,
                  Expanded(
                    child: ListView.builder(
                      itemCount: rows.length,
                      itemBuilder:
                          (_, index) => _FederationRow(rows[index], navigate),
                    ),
                  ),
                ],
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
  Widget build(BuildContext context, WidgetRef ref) {
    final back = _Action(
      'All countries',
      () => navigate(rankingsLocation(RankingsPage.federations)),
    );
    return ref
        .watch(rankedFederationsProvider)
        .when(
          loading:
              () => _Directory(
                title: 'Country rankings',
                actions: [back],
                body: const _Loading(),
              ),
          error:
              (_, _) => _Directory(
                title: 'Country rankings',
                actions: [back],
                body: _Message(
                  'Could not load the federation.',
                  action: _Action(
                    'Retry',
                    () => ref.invalidate(rankedFederationsProvider),
                  ),
                ),
              ),
          data: (federations) {
            final country =
                federations
                    .where((entry) => entry.slug == location.slug)
                    .firstOrNull;
            if (country == null) {
              return _Directory(
                title: 'Country rankings',
                actions: [back],
                body: const _Message('This federation could not be found.'),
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
            return _Directory(
              title: '${country.name} player rankings',
              actions: [
                back,
                _Action(
                  'Country news',
                  () =>
                      _openSite('/chess-players/country/${country.slug}/news'),
                ),
              ],
              body: _rankingTable((
                category: null,
                country: country.code,
                list: location.list,
                all: location.all,
              )),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final list in RankingList.values)
                      _Action(
                        list.label,
                        () => select(list, location.all),
                        selected: list == location.list,
                      ),
                    const SizedBox(width: 12),
                    _ScopeOptions(
                      location.all,
                      (all) => select(location.list, all),
                    ),
                  ],
                ),
              ],
            );
          },
        );
  }
}

Widget _rankingTable(RankingQuery query) =>
    _RankingTable(key: ValueKey(query), query: query);

class _RankingTable extends ConsumerStatefulWidget {
  const _RankingTable({required this.query, super.key});

  final RankingQuery query;

  @override
  ConsumerState<_RankingTable> createState() => _RankingTableState();
}

class _RankingTableState extends ConsumerState<_RankingTable> {
  final _players = <RankedPlayer>[];
  final _seenPlayers = <int>{};
  final _usedCursors = <String>{};
  String? _nextCursor;
  bool _loading = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading) return;
    final cursor = _nextCursor;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await ref
          .read(rankingsReaderProvider)
          .players(widget.query, cursor: cursor);
      if (!mounted) return;
      setState(() {
        _players.addAll(
          result.players.where((player) => _seenPlayers.add(player.id)),
        );
        if (cursor != null) _usedCursors.add(cursor);
        final next = result.nextCursor;
        _nextCursor = _usedCursors.contains(next) ? null : next;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final status =
        _loading
            ? const _Loading()
            : _failed
            ? _Message(
              'Could not load rankings.',
              action: _Action('Retry', _load),
            )
            : _players.isEmpty
            ? const _Message('No rated players in this list.')
            : _nextCursor != null
            ? _Message(null, action: _Action('Load more', _load))
            : null;
    return _Panel(
      child: Column(
        children: [
          _Row(
            rank: 'Rank',
            label: 'Player',
            value: widget.query.list.label,
            header: true,
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _players.length + (status == null ? 0 : 1),
              itemBuilder:
                  (_, index) =>
                      index == _players.length
                          ? status!
                          : _PlayerRow(
                            _players[index],
                            widget.query.list,
                            rank: index + 1,
                          ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerRow extends ConsumerWidget {
  const _PlayerRow(this.player, this.list, {this.rank, this.compact = false});

  final RankedPlayer player;
  final RankingList list;
  final int? rank;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = stripDesktopPlayerTitlePrefix(player.name, player.title);
    void open() {
      final path = player.profilePath;
      if (path != null) {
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
          title: player.title,
          federation: player.federation,
          rating: player.classical,
        ),
        focus: !isNewTabModifierPressed(),
      );
    }

    final row = DesktopRankingsButton(
      onPress: open,
      child: _Row(
        rank: rank == null ? null : desktopPlayerRankLabel(rank!),
        label: [
          if (player.title case final title? when title.isNotEmpty) title,
          name,
        ].join(' '),
        flag: player.federation,
        value: player.rating(list)?.toString(),
        compact: compact,
      ),
    );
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
              icon: favorite ? FIcons.starOff : FIcons.star,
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
      child: row,
    );
  }
}

class _FederationRow extends StatelessWidget {
  const _FederationRow(this.entry, this.navigate, {this.showRank = true});

  final RankedFederation entry;
  final _Navigate navigate;
  final bool showRank;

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
    ),
  );
}

class _Row extends StatelessWidget {
  const _Row({
    this.rank,
    required this.label,
    this.flag,
    this.value,
    this.header = false,
    this.compact = false,
  });

  final String? rank;
  final String label;
  final String? flag;
  final String? value;
  final bool header;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
    height: compact ? 40 : 44,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: kDividerColor)),
    ),
    child: Row(
      children: [
        if (rank != null)
          SizedBox(
            width: compact ? 24 : 48,
            child: Text(rank!, style: const TextStyle(color: kWhiteColor70)),
          ),
        if (flag != null) ...[
          FederationFlag(federation: flag, width: 18, height: 12),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              color: header ? kWhiteColor70 : kWhiteColor,
              fontWeight: header ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
        if (value != null) ...[
          const SizedBox(width: 8),
          Text(
            value!,
            style: TextStyle(
              color: header ? kWhiteColor70 : kWhiteColor,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ],
    ),
  );
}

class _Directory extends StatelessWidget {
  const _Directory({
    required this.title,
    required this.actions,
    this.children = const [],
    this.body,
  });

  final String title;
  final List<Widget> actions;
  final List<Widget> children;
  final Widget? body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: actions),
        const SizedBox(height: 12),
        _Title(title),
        const SizedBox(height: 12),
        if (body == null)
          Expanded(child: ListView(children: children))
        else ...[
          ...children,
          if (children.isNotEmpty) const SizedBox(height: 12),
          Expanded(child: body!),
        ],
      ],
    ),
  );
}

class _ScopeOptions extends StatelessWidget {
  const _ScopeOptions(this.all, this.select);
  final bool all;
  final ValueChanged<bool> select;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    children: [
      _Action('Active', () => select(false), selected: !all),
      _Action('All players', () => select(true), selected: all),
    ],
  );
}

class _Title extends StatelessWidget {
  const _Title(this.label, {this.small = false});
  final String label;
  final bool small;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      label,
      style: TextStyle(
        color: kWhiteColor,
        fontWeight: FontWeight.w700,
        fontSize: small ? 17 : 25,
      ),
    ),
  );
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.action, super.key});
  final String title;
  final Widget action;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 4,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [_Title(title, small: true), action],
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: kBlack2Color,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: kDividerColor),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

class _Action extends StatelessWidget {
  const _Action(this.label, this.onPress, {this.selected = false});
  final String label;
  final VoidCallback onPress;
  final bool selected;

  @override
  Widget build(BuildContext context) => DesktopRankingsButton(
    onPress: onPress,
    selected: selected,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      child: Text(
        label,
        style: TextStyle(
          color: selected ? kPrimaryColor : kWhiteColor70,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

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
          Text(label!, style: const TextStyle(color: kWhiteColor70)),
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

void _openSite(String path) {
  unawaited(
    launchUrl(
      Uri.https('chessever.com', path),
      mode: LaunchMode.externalApplication,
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
