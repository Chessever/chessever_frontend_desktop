import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'federation_identities.dart';

enum RankingsPage {
  hub,
  players,
  category,
  federations,
  country,
  countryNews,
  countryGames,
  timeMachine,
  game,
  memorial;

  bool get isHistory => this == timeMachine || this == game;
}

enum RankingList {
  classical('Classical'),
  rapid('Rapid'),
  blitz('Blitz');

  const RankingList(this.label);
  final String label;
}

enum RankingGroup {
  open('Open', 'rating-leaders'),
  women('Women', 'women-leaders'),
  juniors('Juniors', 'junior-prospects'),
  girls('Girls', 'girls-prospects');

  const RankingGroup(this.label, this.suffix);
  final String label;
  final String suffix;
}

typedef RankingCategory =
    ({
      String slug,
      String label,
      String description,
      RankingList list,
      RankingGroup? group,
    });

RankingCategory rankingCategory(RankingList list, RankingGroup group) {
  final (title, audience) = switch (group) {
    RankingGroup.open => ('Rating Leaders', 'the strongest chess players'),
    RankingGroup.women => ("Women's Leaders", 'leading women chess players'),
    RankingGroup.juniors => (
      'Junior Rating Leaders',
      'under-20 junior chess players',
    ),
    RankingGroup.girls => (
      'Girls Rating Leaders',
      'under-20 girls chess players',
    ),
  };
  return (
    slug: '${list.name}-${group.suffix}',
    label: '${list.label} $title',
    description: 'FIDE ${list.name} ratings for $audience.',
    list: list,
    group: group,
  );
}

const featuredRankingCategories = <RankingCategory>[
  (
    slug: 'grandmaster-leaders',
    label: 'Grandmaster Leaders',
    description: 'Top FIDE-rated grandmasters by classical rating.',
    list: RankingList.classical,
    group: null,
  ),
  (
    slug: 'women-grandmaster-leaders',
    label: 'Women Grandmaster Leaders',
    description: 'Top FIDE-rated women grandmasters and WGM title holders.',
    list: RankingList.classical,
    group: null,
  ),
  (
    slug: 'federation-leaders',
    label: 'Federation Leaders',
    description: 'Compare the top FIDE federation leaders by classical rating.',
    list: RankingList.classical,
    group: null,
  ),
];

final rankingCategories = {
  for (final list in RankingList.values)
    for (final group in RankingGroup.values)
      rankingCategory(list, group).slug: rankingCategory(list, group),
  for (final category in featuredRankingCategories) category.slug: category,
};

typedef RankingsLocation =
    ({
      RankingsPage page,
      String? slug,
      RankingList list,
      bool all,
      String? anchor,
      int newsPage,
    });

RankingsLocation rankingsLocation(
  RankingsPage page, {
  String? slug,
  RankingList list = RankingList.classical,
  bool all = false,
  String? anchor,
  int newsPage = 1,
}) => (
  page: page,
  slug: slug,
  list: list,
  all: all,
  anchor: anchor,
  newsPage: newsPage,
);

final rankingsHome = rankingsLocation(RankingsPage.hub);

RankingsLocation playerPeakRankings(String? month) {
  final dated =
      month != null &&
      RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month) &&
      month.compareTo('1971-07') >= 0 &&
      month.compareTo(
            DateTime.now().toUtc().toIso8601String().substring(0, 7),
          ) <=
          0;
  return rankingsLocation(
    RankingsPage.timeMachine,
    anchor: dated ? 'players-$month' : null,
  );
}

// Scope phone focus to the mounted page. A hidden game in a different
// workspace must never hide the active workspace's navigation.
final rankingsFocusProvider = StateProvider.autoDispose
    .family<bool, (String, RankingsPage)>((_, _) => false);

final activeRankingsFocusProvider = Provider.autoDispose<bool>((ref) {
  final id = ref.watch(
    desktopTabsProvider.select(
      (tabs) => tabs.active?.kind == TabKind.rankings ? tabs.activeId : null,
    ),
  );
  if (id == null) return false;
  final page = ref.watch(
    rankingsLocationByTabProvider.select((pages) => pages[id]?.page),
  );
  return page != null &&
      page.isHistory &&
      ref.watch(rankingsFocusProvider((id, page)));
});

Uri rankingsFrameUri(RankingsLocation location) => Uri(
  path:
      '/rankings-history/${location.page == RankingsPage.game ? 'game' : 'time-machine'}.html',
  fragment: location.anchor,
);

final _rankingNames = {
  for (final identity in federationIdentities.values) identity.$1: identity.$2,
};

const _withArticle = {
  'BAH',
  'CAF',
  'CAY',
  'COD',
  'COM',
  'CZE',
  'DOM',
  'FAI',
  'GAM',
  'IOM',
  'ISV',
  'IVB',
  'MDV',
  'NED',
  'PHI',
  'SEY',
  'SOL',
  'UAE',
  'USA',
};

String rankingPlace(String code, String name) =>
    _withArticle.contains(code) ? 'the $name' : name;

/// Match the Worker title before any ranking data arrives. Keep player
/// names and dates in the batch, since they cannot be inferred from a route.
String? countryRankingTitle(String? code, RankingList control, bool all) {
  final name = _rankingNames[code];
  if (name == null) return null;
  final list = control.label;
  if (all) return '$name Chess Rankings – FIDE $list (All Players)';
  final place = rankingPlace(code!, name);
  return 'Top Chess Players in $place – FIDE $list Rankings';
}

RankingsLocation? parseRankingsLocation(Uri uri) {
  final path = [...uri.pathSegments];
  if (path.lastOrNull == '') path.removeLast();
  final all = uri.queryParameters['scope'] == 'all';
  return switch (path) {
    ['memorial'] ||
    ['chess-memorial'] => rankingsLocation(RankingsPage.memorial),
    ['rankings', 'time-machine'] => rankingsLocation(
      RankingsPage.timeMachine,
      anchor: uri.fragment.isEmpty ? null : uri.fragment,
    ),
    ['rankings', 'game'] => rankingsLocation(
      RankingsPage.game,
      anchor: uri.fragment.isEmpty ? null : uri.fragment,
    ),
    ['rankings'] => rankingsLocation(
      RankingsPage.hub,
      anchor: switch (uri.fragment) {
        'players' || 'federations' => uri.fragment,
        _ => null,
      },
    ),
    ['chess-players'] => rankingsLocation(RankingsPage.players),
    ['chess-players', 'countries'] => rankingsLocation(
      RankingsPage.federations,
    ),
    ['chess-players', 'active-player-leaders'] => rankingsLocation(
      RankingsPage.category,
      slug: 'classical-rating-leaders',
    ),
    ['chess-players', 'junior-watchlist'] => rankingsLocation(
      RankingsPage.category,
      slug: 'classical-junior-prospects',
    ),
    ['chess-players', 'india-rating-leaders'] => rankingsLocation(
      RankingsPage.country,
      slug: 'india',
    ),
    ['chess-players', 'usa-rating-leaders'] => rankingsLocation(
      RankingsPage.country,
      slug: 'united-states',
    ),
    ['chess-players', final slug] => rankingsLocation(
      RankingsPage.category,
      slug: slug,
      all: all,
    ),
    ['chess-players', 'country', final slug, 'news'] => rankingsLocation(
      RankingsPage.countryNews,
      slug: slug.toLowerCase(),
      newsPage: _parseNewsPage(uri.queryParameters['page']),
    ),
    ['chess-players', 'country', final slug, 'games'] => rankingsLocation(
      RankingsPage.countryGames,
      slug: slug.toLowerCase(),
    ),
    ['chess-players', 'country', final slug] => rankingsLocation(
      RankingsPage.country,
      slug: slug.toLowerCase(),
      all: all,
      list:
          RankingList.values.asNameMap()[uri.queryParameters['list']] ??
          RankingList.classical,
    ),
    _ => null,
  };
}

int _parseNewsPage(String? raw) {
  final page = int.tryParse(raw ?? '');
  return page != null && page > 1 && page <= 9999 ? page : 1;
}

Uri rankingsUri(RankingsLocation location) {
  final path = switch (location.page) {
    RankingsPage.memorial => ['', 'memorial'],
    RankingsPage.hub => ['', 'rankings'],
    RankingsPage.timeMachine => ['', 'rankings', 'time-machine'],
    RankingsPage.game => ['', 'rankings', 'game'],
    RankingsPage.players => ['', 'chess-players'],
    RankingsPage.category => ['', 'chess-players', location.slug!],
    RankingsPage.federations => ['', 'chess-players', 'countries'],
    RankingsPage.country ||
    RankingsPage.countryNews ||
    RankingsPage.countryGames => [
      '',
      'chess-players',
      'country',
      location.slug!,
      if (location.page == RankingsPage.countryNews) 'news',
      if (location.page == RankingsPage.countryGames) 'games',
    ],
  };
  final query = {
    if (location.page == RankingsPage.countryNews && location.newsPage > 1)
      'page': '${location.newsPage}',
    if (location.page == RankingsPage.country &&
        location.list != RankingList.classical)
      'list': location.list.name,
    if (location.all &&
        (location.page == RankingsPage.category ||
            location.page == RankingsPage.country))
      'scope': 'all',
  };
  return Uri(
    pathSegments: path,
    queryParameters: query.isEmpty ? null : query,
    fragment:
        location.page == RankingsPage.hub || location.page.isHistory
            ? location.anchor
            : null,
  );
}

final rankingsLocationByTabProvider =
    StateProvider<Map<String, RankingsLocation>>((_) => const {});

void setRankingsLocation(
  ProviderContainer container,
  String tabId,
  RankingsLocation location,
) {
  container
      .read(rankingsLocationByTabProvider.notifier)
      .update((locations) => {...locations, tabId: location});
}

void openRankingsLocation(
  ProviderContainer container,
  RankingsLocation location, {
  bool inNewTab = false,
}) {
  final state = container.read(desktopTabsProvider);
  final locations = container.read(rankingsLocationByTabProvider);
  final tabs = container.read(desktopTabsProvider.notifier);
  final existing =
      inNewTab
          ? null
          : state.tabs
                  .where(
                    (tab) =>
                        tab.kind == TabKind.rankings &&
                        (locations[tab.id] ?? rankingsHome) == location,
                  )
                  .firstOrNull ??
              (state.active?.kind == TabKind.rankings ? state.active : null);
  final id = existing?.id ?? tabs.open(TabKind.rankings, reuseExisting: false);
  setRankingsLocation(container, id, location);
  if (existing != null) tabs.activate(id);
}
