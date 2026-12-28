import 'package:chessever/desktop/auth/desktop_access_context.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'package:chessever/desktop/state/desktop_tabs.dart';
import 'package:chessever/repository/supabase/group_broadcast/group_broadcast.dart';
import 'package:chessever/screens/player_profile/player_profile_data_source.dart';
import 'package:chessever/screens/standings/player_standing_model.dart';
import 'package:chessever/screens/standings/score_card_screen.dart';
import 'package:chessever/screens/tour_detail/games_tour/models/games_tour_model.dart';
import 'package:chessever/screens/tour_detail/provider/tour_detail_mode_provider.dart';
import 'package:chessever/utils/country_utils.dart';

/// Args for a Player Profile tab. Mirrors the public surface of
/// `PlayerProfileScreen` so we can rebuild the screen verbatim per tab.
class PlayerProfileArgs {
  const PlayerProfileArgs({
    required this.playerName,
    this.fideId,
    this.canonicalPath,
    this.title,
    this.federation,
    this.rating,
    this.dataSource = PlayerProfileDataSource.twic,
    this.gamebasePlayerId,
    this.memorialSourceIdentity,
    this.memorialRouteId,
  });

  final String playerName;
  final int? fideId;

  /// Public profile path without the section, when supplied by a ranking.
  final String? canonicalPath;
  final String? title;
  final String? federation;
  final int? rating;
  final PlayerProfileDataSource dataSource;
  final String? gamebasePlayerId;
  final String? memorialSourceIdentity;
  final String? memorialRouteId;
}

/// Per-tab player-score-card args, keyed by [DesktopTab.id]. Mirrors the
/// `tournamentByTabIdProvider` pattern so users can open multiple score
/// cards side-by-side without them stepping on each other.
final playerScoreCardByTabIdProvider =
    StateProvider<Map<String, PlayerStandingModel>>(
      (_) => const <String, PlayerStandingModel>{},
    );

// Source admission survives the compact -> full card -> game path.
class PlayerScoreCardTabContext {
  const PlayerScoreCardTabContext({
    required this.hasEventContext,
    required this.profileDataSource,
    this.gamesContext,
    this.selectedBroadcast,
    this.tourId,
    this.accessContext,
  });

  final List<GamesTourModel>? gamesContext;
  final bool hasEventContext;
  final PlayerProfileDataSource profileDataSource;
  final GroupBroadcast? selectedBroadcast;

  /// The actual section, even if the user switches sections in another tab.
  final String? tourId;
  final DesktopAccessContext? accessContext;
}

/// Per-tab score-card context. The legacy mobile score card stores the active
/// event/list context in globals; desktop tabs need a snapshot so reopening a
/// player from a board game cannot inherit an unrelated "all games" context.
final playerScoreCardContextByTabIdProvider =
    StateProvider<Map<String, PlayerScoreCardTabContext>>(
      (_) => const <String, PlayerScoreCardTabContext>{},
    );

/// Per-tab player-profile args, keyed by [DesktopTab.id].
final playerProfileByTabIdProvider =
    StateProvider<Map<String, PlayerProfileArgs>>(
      (_) => const <String, PlayerProfileArgs>{},
    );

/// Selected section for each Player Profile tab.
///
/// This lives outside the profile widget because opening a game temporarily
/// replaces the tab's route. Browser-style Back then remounts the profile,
/// which should return to the selected section.
enum PlayerProfileSection { about, overview, games, events, news }

final playerProfileSectionByTabIdProvider =
    StateProvider<Map<String, PlayerProfileSection>>(
      (_) => const <String, PlayerProfileSection>{},
    );

/// Event listings know their exact tour. Never borrow a previously opened
/// board's games or a different section from the global tournament selection.
String openEventPlayerScoreCard(
  WidgetRef ref,
  PlayerStandingModel player, {
  required String tourId,
  required GroupBroadcast? broadcast,
  List<GamesTourModel>? games,
  DesktopAccessContext? accessContext,
}) => _openPlayerScoreCard(
  ref.read,
  player,
  fromTournamentContext: true,
  focus: true,
  eventContext: PlayerScoreCardTabContext(
    hasEventContext: true,
    profileDataSource: PlayerProfileDataSource.supabase,
    selectedBroadcast: broadcast,
    tourId: tourId.trim(),
    gamesContext: games,
    accessContext: accessContext,
  ),
);

/// Open (or reactivate) a Score Card tab focused on [player]. Mirrors
/// what mobile does when the user taps a player chip on the chessboard:
///  1. Stash a per-tab copy of the player so swapping tabs doesn't lose
///     state.
///  2. Push the same player onto the legacy `selectedPlayerProvider`
///     (which the shared mobile `ScoreCardScreen` reads).
///  3. Activate the relevant tab.
///
/// Reuse a card only for the same player and tournament section.
String openPlayerScoreCard(
  WidgetRef ref,
  PlayerStandingModel player, {
  bool fromTournamentContext = true,
  bool focus = true,
  DesktopAccessContext? accessContext,
}) => _openPlayerScoreCard(
  ref.read,
  player,
  fromTournamentContext: fromTournamentContext,
  focus: focus,
  accessContext: accessContext,
);

/// Container variant of [openPlayerScoreCard] for code without a widget,
/// such as the deep link router.
String openPlayerScoreCardFromContainer(
  ProviderContainer container,
  PlayerStandingModel player, {
  String? tourId,
  bool fromTournamentContext = true,
  bool focus = true,
  DesktopAccessContext? accessContext,
}) => _openPlayerScoreCard(
  container.read,
  player,
  tourId: tourId,
  fromTournamentContext: fromTournamentContext,
  focus: focus,
  accessContext: accessContext,
);

String _openPlayerScoreCard(
  T Function<T>(ProviderListenable<T> provider) read,
  PlayerStandingModel player, {
  String? tourId,
  required bool fromTournamentContext,
  required bool focus,
  DesktopAccessContext? accessContext,
  PlayerScoreCardTabContext? eventContext,
}) {
  final tabsNotifier = read(desktopTabsProvider.notifier);
  final tabsState = read(desktopTabsProvider);
  final byTab = read(playerScoreCardByTabIdProvider);
  final contexts = read(playerScoreCardContextByTabIdProvider);
  final context =
      eventContext ??
      PlayerScoreCardTabContext(
        gamesContext: read(scoreCardGamesContextProvider),
        tourId: fromTournamentContext ? tourId : null,
        hasEventContext: fromTournamentContext,
        profileDataSource: read(scoreCardPlayerProfileDataSourceProvider),
        selectedBroadcast:
            fromTournamentContext ? read(selectedBroadcastModelProvider) : null,
        accessContext: accessContext,
      );

  String? existingTabId;
  for (final entry in byTab.entries) {
    final p = entry.value;
    final previous = contexts[entry.key];
    if (p.name == player.name &&
        p.fideId == player.fideId &&
        previous?.hasEventContext == context.hasEventContext &&
        previous?.selectedBroadcast?.id == context.selectedBroadcast?.id &&
        (previous?.tourId ?? previous?.gamesContext?.firstOrNull?.tourId) ==
            (context.tourId ?? context.gamesContext?.firstOrNull?.tourId) &&
        _tabStillHostsKind(tabsState, entry.key, TabKind.playerScoreCard)) {
      existingTabId = entry.key;
      break;
    }
  }

  final String tabId;
  if (existingTabId != null) {
    if (focus) tabsNotifier.activate(existingTabId);
    tabId = existingTabId;
  } else {
    tabId = tabsNotifier.open(
      TabKind.playerScoreCard,
      title: player.name.isEmpty ? 'Score Card' : player.name,
      reuseExisting: false,
      focus: focus,
    );
  }

  read(
    playerScoreCardByTabIdProvider.notifier,
  ).update((m) => <String, PlayerStandingModel>{...m, tabId: player});
  read(
    playerScoreCardContextByTabIdProvider.notifier,
  ).update((m) => <String, PlayerScoreCardTabContext>{...m, tabId: context});

  // Mirror onto the legacy global the shared `ScoreCardScreen` reads.
  read(selectedPlayerProvider.notifier).state = player;
  // Tournament context drives whether the score card calculates per-event
  // performance. Tapping a player from a board game is "from tournament".
  read(scoreCardHasEventContextProvider.notifier).state = fromTournamentContext;
  return tabId;
}

/// Open (or reactivate) a Player Profile tab. Pairs with the score card's
/// "View profile" path.
String openPlayerProfile(
  WidgetRef ref,
  PlayerProfileArgs args, {
  bool focus = true,
  bool reuseExisting = true,
}) => _openPlayerProfile(
  ref.read,
  args,
  focus: focus,
  reuseExisting: reuseExisting,
);

/// Container variant of [openPlayerProfile] for code without a widget, such
/// as the deep link router.
String openPlayerProfileFromContainer(
  ProviderContainer container,
  PlayerProfileArgs args, {
  bool focus = true,
  bool reuseExisting = true,
}) => _openPlayerProfile(
  container.read,
  args,
  focus: focus,
  reuseExisting: reuseExisting,
);

String _openPlayerProfile(
  T Function<T>(ProviderListenable<T> provider) read,
  PlayerProfileArgs args, {
  required bool focus,
  required bool reuseExisting,
}) {
  final tabsNotifier = read(desktopTabsProvider.notifier);
  final tabsState = read(desktopTabsProvider);
  final byTab = read(playerProfileByTabIdProvider);
  final tabTitle = _playerProfileTabTitle(args);

  String? existingTabId;
  if (reuseExisting) {
    for (final entry in byTab.entries) {
      final a = entry.value;
      if (a.playerName == args.playerName &&
          a.fideId == args.fideId &&
          a.memorialSourceIdentity == args.memorialSourceIdentity &&
          _tabStillHostsKind(tabsState, entry.key, TabKind.playerProfile)) {
        existingTabId = entry.key;
        break;
      }
    }
  }

  final String tabId;
  if (existingTabId != null) {
    if (focus) tabsNotifier.activate(existingTabId);
    tabId = existingTabId;
    tabsNotifier.rename(tabId, title: tabTitle);
  } else {
    tabId = tabsNotifier.open(
      TabKind.playerProfile,
      title: tabTitle,
      reuseExisting: false,
      focus: focus,
    );
  }

  read(
    playerProfileByTabIdProvider.notifier,
  ).update((m) => <String, PlayerProfileArgs>{...m, tabId: args});
  return tabId;
}

bool _tabStillHostsKind(
  DesktopTabsState tabsState,
  String tabId,
  TabKind expectedKind,
) {
  for (final tab in tabsState.tabs) {
    if (tab.id == tabId) return tab.kind == expectedKind;
  }
  return false;
}

String _playerProfileTabTitle(PlayerProfileArgs args) {
  final parts = <String>[];
  final flag = CountryUtils.toFlagEmoji(args.federation?.trim() ?? '');
  if (flag.isNotEmpty) parts.add(flag);

  final title = args.title?.trim() ?? '';
  if (title.isNotEmpty) parts.add(title);

  final lastName = _playerProfileLastName(args.playerName);
  parts.add(lastName.isEmpty ? 'Profile' : lastName);
  return parts.join(' ');
}

String _playerProfileLastName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.contains(',')) return trimmed.split(',').first.trim();
  final parts = trimmed.split(RegExp(r'\s+'));
  return parts.isEmpty ? trimmed : parts.last.trim();
}
